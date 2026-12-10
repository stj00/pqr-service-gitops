# Componente 04 – Promoción a prod con aprobación manual

**Qué es:** ninguna versión llega a prod sin que una persona la apruebe. La aprobación ocurre **antes** del commit en Git;
lo aprobado es lo único que Argo CD despliega en prod.
**Obligatorio:** no. Sin él, prod se cambia con un commit manual en `environments/prod/values.yaml`.
**Depende de:** [02 pqr-service](02-pqr-service.md) con el ambiente prod entregado. Recomendado con
[03](03-despliegue-automatico-dev.md), que dispara la promoción en cada versión nueva de dev.
**Alcance:** por repositorio.

## Flujo

```
commit en environments/dev/values.yaml (versión nueva en dev)
   ├──► Argo CD despliega en dev (automático)
   └──► workflow "Promover a producción" (.github/workflows/promover-prod.yml)
          Job "Preparar"  → compara dev (candidata) con prod (actual) y publica un resumen
          Job "Promover"  → ⏸ ESPERA aprobación del environment "production"
                 ├─ Aprobar  → commit de image.tag en environments/prod/values.yaml → Argo CD despliega en prod
                 └─ Rechazar → prod no cambia (queda registrado quién, cuándo y por qué)
```

| Ambiente | Puerta antes de desplegar | Tipo |
|---|---|---|
| dev | Etapas del CI: pruebas, cobertura, SonarQube, CodeQL, Gitleaks, Trivy, k6 | Automática |
| prod | Lo anterior + dev sano + aprobación de una persona | Automática + manual |

## Pasos manuales

> [!IMPORTANT]
> **Una vez por repositorio.** El workflow ya está en Git, pero **sin el environment `production` con revisor
> obligatorio no hay puerta**: el job promovería a prod sin esperar a nadie.

En este repositorio: **Settings → Environments → New environment → `production` → Configure environment**

| Opción | Valor | Motivo |
|---|---|---|
| Required reviewers | `inggabrielr` | Nadie promueve sin aprobación explícita |
| Prevent self-review | Desactivado | Un solo desarrollador. En un equipo se activa (cuatro ojos) |
| Deployment branches and tags | *Selected branches* → `main` | Una rama de pruebas no puede promover a prod |

Verificar (debe listar `branch_policy` y `required_reviewers`):

```bash
gh api repos/inggabrielr/pqr-service-gitops/environments/production --jq '.name, [.protection_rules[].type]'
```

## Qué queda como código

`.github/workflows/promover-prod.yml`

| Decisión | Motivo |
|---|---|
| Disparo por `push` a `main` que cambia `environments/dev/values.yaml`, o `workflow_dispatch` | Cada versión nueva de dev inicia una promoción; también se puede lanzar a mano |
| `concurrency` con `cancel-in-progress` | Una candidata nueva reemplaza a la que esperaba aprobación |
| `contents: read` global, `write` solo en el job `promover` | Mínimo privilegio |
| Se promueve la versión calculada en `preparar` | Se despliega exactamente lo que vio el revisor |
| `if: candidata != actual` | Sin aprobaciones si prod ya tiene esa versión |
| Resumen con versiones, enlace a los cambios y checklist | El revisor decide con información |
| Commit con enlace a la ejecución | Auditoría |
| `GITHUB_TOKEN` (sin credenciales extra) | Los push con este token no disparan workflows: no hay bucles |

## Usar

Lanzar la promoción a mano:

```bash
gh workflow run "Promover a producción" -R inggabrielr/pqr-service-gitops
```

Ver las ejecuciones (una en espera aparece con `*`):

```bash
gh run list -R inggabrielr/pqr-service-gitops --workflow "Promover a producción" --limit 3
```

Aprobar o rechazar: **Actions → Promover a producción →** ejecución en espera → revisar el **Summary** →
**Review deployments** → marcar `production` → comentario → **Approve and deploy** o **Reject**.

| Acción | Efecto |
|---|---|
| No hacer nada | Espera hasta 30 días; una versión nueva la reemplaza |
| **Aprobar** | Commit en prod → Argo CD despliega |
| **Rechazar** | Ejecución en rojo (esperado), prod sin cambios, decisión registrada; se puede volver a promover después |
| Cancelar | Como rechazar, pero sin registro de decisión |

### Checklist del revisor

- [ ] dev desplegado y sano en Argo CD (`Synced` / `Healthy`)
- [ ] Error budget restante mayor que 0 (dashboard del [componente 06](06-dashboard-y-alertas-slo.md))
- [ ] Sin incidentes abiertos en producción
- [ ] Momento adecuado para el negocio

**Política de error budget:** con el budget restante ≤ 0, se rechaza toda promoción que no sea una corrección.

## Verificar

Último commit (`Promover pqr-service … a prod`):

```bash
gh api repos/inggabrielr/pqr-service-gitops/commits --jq '.[0] | .commit.author.name + " | " + .commit.message'
```

Versión de prod en el clúster:

```bash
kubectl get deployment pqr-service -n pqr-prod -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

## Rollback de prod

Revertir el commit de promoción; Argo CD vuelve a la versión anterior. Es intencional que no pase por la aprobación:
en un incidente, volver a la versión conocida debe ser inmediato. Queda registrado en Git.

```bash
git pull
```

```bash
git log --oneline -- environments/prod/values.yaml
```

```bash
git revert <sha-del-commit-de-promoción>
```

```bash
git push
```

## Desactivar

Borrar el environment `production` y el archivo `.github/workflows/promover-prod.yml`.

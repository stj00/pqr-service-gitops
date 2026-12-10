# pqr-service-gitops

Configuración de despliegue (CD) de [pqr-service](https://github.com/inggabrielr/pqr-service) con **GitOps**:
Argo CD despliega en Kubernetes exactamente lo que define este repositorio.

Taller CI/CD – Maestría en Arquitectura de Software, Universidad de La Sabana.

## Cómo funciona

```
 PUNTO DE PARTIDA                          ESTE REPOSITORIO                                  CLÚSTER
 commit en pqr-service (PR → main)
        │
        ▼
 CI valida y publica la imagen ───────►  environments/dev/values.yaml   ◄──── Argo CD lee Git ──► pqr-dev
 ghcr.io/inggabrielr/pqr-service:<sha>   (commit del bot: image.tag)
                                                 │
                                    workflow "Promover a producción"
                                    ⏸ espera aprobación de una persona
                                                 ▼
                                         environments/prod/values.yaml  ◄──── Argo CD lee Git ──► pqr-prod
```

- **Pull, no push:** el CI nunca ejecuta `kubectl`; Argo CD, dentro del clúster, jala los cambios desde Git.
- **Git es la única verdad:** un cambio manual en el clúster se revierte solo (`selfHeal`).
- **Agnóstico a la nube:** los mismos archivos sirven en local, DigitalOcean o GCP.
- **Modular:** cada componente se instala por separado; solo Argo CD es obligatorio.

## Dónde se hace cada commit

| Quiero… | Commit en | Archivo | Qué pasa después |
|---|---|---|---|
| Cambiar el código del servicio | `pqr-service` (PR → `main`) | `src/…` | CI → imagen → commit del bot en `environments/dev/` → Argo CD despliega en dev → promoción a prod queda en espera |
| Llevar una versión a prod | Ninguno: se **aprueba** en GitHub | El workflow escribe `environments/prod/values.yaml` | Argo CD despliega en prod |
| Cambiar la configuración de un ambiente | Este repositorio | `environments/<ambiente>/values.yaml` | Argo CD aplica en ese ambiente |
| Cambiar cómo se despliega el servicio | Este repositorio | `charts/pqr-service/…` | Argo CD aplica en **dev y prod a la vez** ([limitación](docs/problemas-y-soluciones.md#limitaciones-conocidas)) |
| Cambiar el monitoreo, el dashboard o las alertas | Este repositorio | `monitoring/…` | Argo CD aplica en el monitoreo |
| Revertir prod | Este repositorio | `git revert` del commit de promoción | Argo CD vuelve a la versión anterior |

Antes de editar este repositorio a mano, ejecutar `git pull`: el CI y el workflow de promoción hacen commits en `main`.

## ⚠️ Pasos manuales — sin ellos, nada de este repositorio llega al clúster

> [!IMPORTANT]
> Argo CD solo despliega lo que **ya conoce**. Cada componente necesita **una entrega manual inicial** (un `kubectl apply`,
> un Secret o una configuración en GitHub). Hasta que ese paso se ejecuta, el componente **no existe en el clúster**,
> aunque sus archivos estén en Git.
>
> Después de la entrega inicial, todo cambio se hace con **commits** y Argo CD lo aplica solo.

**Antes de cada paso manual en un clúster**, confirmar a cuál apunta `kubectl`:

```bash
kubectl config current-context
```

| Componente | Paso manual | Comando | Dónde | Frecuencia | Detalle |
|---|---|---|---|---|---|
| **01 Argo CD** | Instalar | `./bootstrap/argocd/install.sh` | Terminal, en la raíz del repo | Una vez **por clúster** | [01-argocd](docs/componentes/01-argocd.md#pasos-manuales) |
| **02 pqr-service** | Entregar la Application de cada ambiente | `kubectl apply -f apps/pqr-service-dev.yaml` · `kubectl apply -f apps/pqr-service-prod.yaml` | Terminal | Una vez por clúster **y ambiente** | [02-pqr-service](docs/componentes/02-pqr-service.md#pasos-manuales) |
| **03 Despliegue automático en dev** | Deploy key + secreto `GITOPS_DEPLOY_KEY` | `ssh-keygen` · `gh repo deploy-key add` · `gh secret set` | Terminal, cualquier carpeta | Una vez **por repositorio** | [03-despliegue-automatico-dev](docs/componentes/03-despliegue-automatico-dev.md#pasos-manuales) |
| **04 Promoción a prod** | Environment `production` con revisor obligatorio | GitHub → Settings → Environments | Navegador | Una vez **por repositorio** | [04-promocion-prod](docs/componentes/04-promocion-prod.md#pasos-manuales) |
| **05 Monitoreo** | Secret `grafana-admin` + entregar la Application | `kubectl create secret …` · `kubectl apply -f plataforma/monitoring.yaml` | Terminal | Una vez por clúster | [05-monitoreo](docs/componentes/05-monitoreo.md#pasos-manuales) |
| **06 Dashboard y alertas de SLO** | Entregar la Application | `kubectl apply -f plataforma/monitoring-config.yaml` | Terminal | Una vez por clúster | [06-dashboard-y-alertas-slo](docs/componentes/06-dashboard-y-alertas-slo.md#pasos-manuales) |
| **07 Alertas por correo** | Contraseña de aplicación + Secret `alertmanager-smtp` + **cambiar** la Application del monitoreo | `kubectl create secret …` · `kubectl apply -f plataforma/monitoring-con-correo.yaml` | Navegador + terminal | Una vez por clúster | [07-alertas-por-correo](docs/componentes/07-alertas-por-correo.md#pasos-manuales) |

> [!WARNING]
> **Argo CD no vigila las carpetas `apps/` ni `plataforma/`.** Esos archivos se entregan con `kubectl apply`.
> Si se modifica uno de ellos (por ejemplo, la versión del chart en `plataforma/monitoring.yaml`), el cambio
> **no se aplica solo**: hay que volver a ejecutar su `kubectl apply` en cada clúster.
> Todo lo demás (`charts/`, `environments/`, `monitoring/`) sí se aplica solo con cada commit.

### Lo que Argo CD no puede hacer por sí mismo

Estos pasos son manuales porque **Argo CD** no puede ejecutarlos. **Otra herramienta sí podría** automatizarlos;
en este proyecto se mantienen manuales y documentados porque los clústeres y repositorios se crean pocas veces.

| Paso | Por qué Argo CD no puede | Cómo se automatizaría |
|---|---|---|
| Instalar Argo CD | No puede instalarse a sí mismo: debe existir antes de desplegar algo (*bootstrap*) | Terraform con el provider de Helm |
| Entregar las Applications (`apps/`, `plataforma/`) | Solo gestiona lo que se le registra | Patrón *app of apps*: una Application raíz que vigila esas carpetas (queda un solo `apply`) |
| Secrets con credenciales (`grafana-admin`, `alertmanager-smtp`) | Las credenciales no pueden estar en Git | External Secrets, Sealed Secrets o Vault (que a su vez requieren su propio *bootstrap*) |
| Deploy key, secreto y environment de GitHub | Son configuración de GitHub, no del clúster | Terraform con el provider de GitHub, o un script con `gh` |
| Crear el clúster | Fuera del alcance de Argo CD | Terraform |

## Componentes: instalar solo lo que se necesita

Cada componente tiene su documento con: qué es, de qué depende, **pasos manuales**, qué queda como código,
cómo verificarlo, cómo usarlo y cómo desinstalarlo sin afectar a los demás.

```
01 Argo CD  (obligatorio: base de todo)
 ├── 02 pqr-service ─┬── 03 Despliegue automático en dev     (opcional)
 │                   └── 04 Promoción a prod con aprobación   (opcional; requiere el ambiente prod de 02)
 └── 05 Monitoreo ───┬── 06 Dashboard y alertas de SLO       (opcional)
                     └── 07 Alertas por correo               (opcional; útil con 06)
```

| # | Componente | Para qué | Obligatorio | Depende de |
|---|---|---|---|---|
| 01 | [Argo CD](docs/componentes/01-argocd.md) | Motor GitOps: aplica en el clúster lo que dice Git | **Sí** | Un clúster |
| 02 | [pqr-service](docs/componentes/02-pqr-service.md) | El microservicio en dev y/o prod (Helm) | No | 01 |
| 03 | [Despliegue automático en dev](docs/componentes/03-despliegue-automatico-dev.md) | Cada merge en pqr-service llega solo a dev | No | 02 (dev) |
| 04 | [Promoción a prod](docs/componentes/04-promocion-prod.md) | Una persona aprueba cada versión antes de prod | No | 02 (prod); recomendado 03 |
| 05 | [Monitoreo](docs/componentes/05-monitoreo.md) | Prometheus, Grafana y Alertmanager | No | 01 |
| 06 | [Dashboard y alertas de SLO](docs/componentes/06-dashboard-y-alertas-slo.md) | Dashboard de pqr-service y 4 alertas de SLO | No | 05; datos de 02 |
| 07 | [Alertas por correo](docs/componentes/07-alertas-por-correo.md) | Las alertas de pqr-service llegan a un correo | No | 05; las alertas de 06 |

Combinaciones posibles: solo 01 + 02 (dev); 01 + 02 + 03 + 04 (CD completo sin monitoreo); 01 + 05 + 06
(monitoreo sin correo); todo.

## Clústeres

| Clúster | Contexto | Preparación | Argo CD |
|---|---|---|---|
| Local (Colima) | `colima` | [clusteres/local](docs/clusteres/local.md) | Se instala con el componente 01 |
| DigitalOcean (equipo) | `team5` | [clusteres/equipo-digitalocean](docs/clusteres/equipo-digitalocean.md) | Ya instalado por el equipo: **no se reinstala** |
| GCP | (pendiente) | — | Se instalaría con el componente 01 |

## Estructura del repositorio

```
.github/workflows/promover-prod.yml     promoción a prod con aprobación manual            (componente 04)
bootstrap/argocd/                       instalación de Argo CD: versión fijada + valores  (componente 01) ← manual
charts/pqr-service/                     chart de Helm del servicio                        (componente 02)
environments/dev/  environments/prod/   valores de cada ambiente; image.tag               (componentes 02, 03, 04)
apps/                                   Applications de pqr-service                       (componente 02) ← manual
monitoring/kube-prometheus-stack/       values.yaml (base) + values-correo.yaml (capa)    (componentes 05, 07)
monitoring/config/                      dashboard (JSON) y alertas de SLO, con Kustomize  (componente 06)
plataforma/                             Applications del monitoreo                        (componentes 05, 06, 07) ← manual
docs/                                   conceptos, clústeres, componentes, flujo, problemas
```

## Documentación

| Documento | Contenido |
|---|---|
| [Conceptos](docs/conceptos.md) | GitOps, Helm, Argo CD, Prometheus, contextos, clústeres vs ambientes |
| [Clúster local](docs/clusteres/local.md) · [Clúster del equipo](docs/clusteres/equipo-digitalocean.md) | Preparar el clúster y el acceso |
| Componentes [01](docs/componentes/01-argocd.md) · [02](docs/componentes/02-pqr-service.md) · [03](docs/componentes/03-despliegue-automatico-dev.md) · [04](docs/componentes/04-promocion-prod.md) · [05](docs/componentes/05-monitoreo.md) · [06](docs/componentes/06-dashboard-y-alertas-slo.md) · [07](docs/componentes/07-alertas-por-correo.md) | Instalación por componente |
| [Flujo completo](docs/flujo-completo.md) | Del commit de código a prod, con las pruebas realizadas |
| [Problemas y soluciones](docs/problemas-y-soluciones.md) | Errores encontrados, causas, soluciones y limitaciones |

## Versiones

| Componente | Versión |
|---|---|
| Argo CD | v3.6.4 (chart `argo/argo-cd` 10.20.4) |
| kube-prometheus-stack | chart 94.5.0 (Prometheus Operator v0.95.2) |
| Helm | 3.x |
| Imagen del servicio | `ghcr.io/inggabrielr/pqr-service:<sha del commit>` |
| Clúster local | Colima + k3s (4 CPU, 8 GB) |

## Estado (Solo como referencia para el equipo)

| Componente | Local (`colima`) | Equipo (`team5`) |
|---|---|---|
| 01 Argo CD | ✅ | ✅ (instalado por el equipo) |
| 02 pqr-service dev | ✅ | ✅ |
| 02 pqr-service prod | ⏳ | ⏳ |
| 03 Despliegue automático en dev | ✅ (por repositorio) | ✅ (por repositorio) |
| 04 Promoción a prod | ✅ (por repositorio) | ✅ (por repositorio) |
| 05 Monitoreo | ✅ | ⏳ (coordinar con el equipo) |
| 06 Dashboard y alertas de SLO | ✅ | ⏳ |
| 07 Alertas por correo | ✅ | ⏳ |

## Seguridad

- Nunca subir kubeconfigs, tokens ni contraseñas. El `.gitignore` bloquea los kubeconfig más comunes.
- Credenciales fuera de Git: Secrets `grafana-admin` y `alertmanager-smtp` (creados a mano por clúster).
- El CI de pqr-service escribe en este repositorio con una **deploy key** limitada a este repositorio
  (*Settings → Deploy keys*), usada solo para `environments/dev/values.yaml`.
- El workflow de promoción usa el `GITHUB_TOKEN` temporal, con permiso de escritura solo en el job aprobado.

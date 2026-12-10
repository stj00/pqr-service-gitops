# Flujo completo: del commit de código a producción

Verificación de punta a punta: un cambio en el código de
[pqr-service](https://github.com/inggabrielr/pqr-service) llega a dev automáticamente y a prod después de una aprobación.

Requiere los componentes [01](componentes/01-argocd.md), [02](componentes/02-pqr-service.md) (dev y prod),
[03](componentes/03-despliegue-automatico-dev.md) y [04](componentes/04-promocion-prod.md).
La prueba de incidente requiere además [05](componentes/05-monitoreo.md), [06](componentes/06-dashboard-y-alertas-slo.md)
y, para los correos, [07](componentes/07-alertas-por-correo.md).

**Punto de partida:** un commit integrado a `main` en **pqr-service** (por PR).

## Cadena

```
1. merge a main en pqr-service
2. CI valida, publica ghcr.io/inggabrielr/pqr-service:<sha> y hace commit en environments/dev/values.yaml
3. Argo CD detecta el commit → despliega <sha> en pqr-dev (en todos los clústeres que vigilan este repositorio)
4. Workflow "Promover a producción" queda esperando aprobación
5. Aprobación → commit en environments/prod/values.yaml → Argo CD despliega <sha> en pqr-prod
```

## Prueba realizada

Cambio: se agregó `DATO_DE_PRUEBA` (`" | DATO-PRUEBA-1"`) al final de cada mensaje de `PqrService`
y se integró a `main` en pqr-service.

| # | Eslabón | Cómo verificar | Resultado esperado |
|---|---|---|---|
| 1 | CI de pqr-service | Actions → ejecución en `main` | Todos los pasos en verde |
| 2 | Commit en este repositorio | Commits de `main` | `github-actions[bot]`: "Desplegar pqr-service … en dev" |
| 3 | Argo CD (dev) | Tarjeta `pqr-service-dev` | `OutOfSync` → `Synced` / `Healthy`; nueva entrada en *History* |
| 3 | Kubernetes (dev) | Imagen del Deployment en `pqr-dev` | `ghcr.io/inggabrielr/pqr-service:<sha del merge>` |
| 3 | Servicio (dev) | `curl /pqr/PQR-1` | Respuesta con el sufijo `| DATO-PRUEBA-1` |
| 4 | Promoción | Actions → Promover a producción | Ejecución en espera con resumen y checklist |
| 5 | Commit de promoción | Commits de `main` | `github-actions[bot]`: "Promover pqr-service … a prod" |
| 5 | Kubernetes (prod) | Imagen del Deployment en `pqr-prod` | Mismo `<sha>` que dev, 2 réplicas reemplazadas sin corte |
| 5 | Servicio (prod) | `curl` por el puerto 8090 | Respuesta con el sufijo `| DATO-PRUEBA-1` |

## Comandos de verificación

Últimos commits de este repositorio (autor y mensaje):

```bash
gh api repos/inggabrielr/pqr-service-gitops/commits --jq '.[0:3][] | .commit.author.name + " | " + .commit.message'
```

Confirmar el clúster de destino:

```bash
kubectl config current-context
```

Imagen desplegada en dev:

```bash
kubectl get deployment pqr-service -n pqr-dev -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

Imagen desplegada en prod:

```bash
kubectl get deployment pqr-service -n pqr-prod -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

Eventos recientes de dev (descarga de la imagen nueva y arranque del contenedor):

```bash
kubectl get events -n pqr-dev --sort-by=.lastTimestamp | tail -10
```

Túnel a dev y prueba:

```bash
kubectl port-forward -n pqr-dev service/pqr-service 8080:80
```

```bash
curl http://localhost:8080/pqr/PQR-1
```

Túnel a prod y prueba:

```bash
kubectl port-forward -n pqr-prod service/pqr-service 8090:80
```

```bash
curl http://localhost:8090/pqr/PQR-1
```

## Un commit, varios clústeres

El Argo CD local (`colima`) y el del equipo (`team5`) vigilan este mismo repositorio:
el commit del CI despliega la versión nueva en ambos sin ninguna acción adicional.

```bash
kubectl config use-context team5 && kubectl get deployment pqr-service -n pqr-dev -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

## Evidencias

Guardar en `docs/evidencias/`:

| Archivo | Captura |
|---|---|
| `flujo-01-commit-dev.png` | Commit del bot en este repositorio (cambio de `image.tag` de dev) |
| `flujo-02-argocd-dev.png` | `pqr-service-dev` en `Synced` / `Healthy` o pestaña *History* |
| `flujo-03-respuesta-dev.png` | `curl` en dev con `| DATO-PRUEBA-1` |
| `flujo-04-aprobacion-pendiente.png` | Ejecución en espera con **Review deployments** y el resumen |
| `flujo-05-aprobacion.png` | Diálogo de aprobación del environment `production` |
| `flujo-06-commit-prod.png` | Commit "Promover pqr-service … a prod" |
| `flujo-07-respuesta-prod.png` | `curl` en prod con `| DATO-PRUEBA-1` |

## Prueba de incidente: caída de dev

Simulación de una caída **con un commit** (la única vía para cambiar el clúster), para comprobar la detección,
el aviso y la recuperación. Insumo para el postmortem.

| Momento | Acción / evidencia | Hora |
|---|---|---|
| T0 | Commit en este repositorio: `replicaCount: 0` en `environments/dev/values.yaml` | |
| T1 | `PqrSinPodsDisponibles` en **Pending** (Prometheus → Alerts) | |
| T2 | Alerta en **Firing** (2 min después de Pending) + correo `[FIRING]` | |
| T3 | Commit de corrección: `replicaCount` restaurado | |
| T4 | Pods de vuelta, alerta resuelta + correo `[RESOLVED]` | |

| Métrica | Cálculo |
|---|---|
| Tiempo de detección | T2 − T0 (incluye el `for: 2m`, intencional para evitar falsas alarmas) |
| Tiempo de recuperación | T4 − T3 |
| Duración total (MTTR) | T4 − T0 |

Simular la caída (anotar T0):

```bash
git add environments/dev/values.yaml && git commit -m "Simular caída de dev: 0 réplicas para probar la alerta de disponibilidad" && git push && date "+T0 %H:%M:%S"
```

Forzar la lectura de Git:

```bash
kubectl annotate application pqr-service-dev -n argocd argocd.argoproj.io/refresh=hard --overwrite
```

Restaurar (anotar T3):

```bash
git add environments/dev/values.yaml && git commit -m "Restaurar dev después de la prueba de la alerta de disponibilidad" && git push && date "+T3 %H:%M:%S"
```

Evidencias: `incidente-01-pending.png`, `incidente-02-firing.png`, `incidente-03-alertmanager.png`,
`incidente-04-correo-firing.png`, `incidente-05-correo-resolved.png`.

## Prueba de la puerta manual

1. Integrar un cambio en pqr-service (por ejemplo, `DATO-PRUEBA-2`).
2. Cuando la promoción quede en espera: **Review deployments → Reject** con un motivo.
3. Resultado: dev con la versión nueva, prod sin cambios, ejecución en rojo con la decisión registrada.

Evidencias: `promocion-01-en-espera.png`, `promocion-02-rechazo.png`.

## Clúster apagado

Si el clúster estuvo apagado mientras se hacían commits, al encenderlo Argo CD compara con Git y aplica directamente
la **última** versión, sin pasos intermedios ni reenvíos: el modelo *pull* recupera el estado deseado.

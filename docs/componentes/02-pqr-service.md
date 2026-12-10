# Componente 02 – pqr-service

**Qué es:** el microservicio desplegado con Helm, en dos ambientes independientes: dev (`pqr-dev`) y prod (`pqr-prod`).
**Obligatorio:** no. Se puede instalar solo dev, solo prod o ambos.
**Depende de:** [01 Argo CD](01-argocd.md).

## Pasos manuales

> [!IMPORTANT]
> **Una vez por clúster y por ambiente.** Argo CD solo despliega lo que se le registra: cada Application le indica
> qué chart, con qué valores y en qué namespace. Sin este `apply`, el ambiente no existe en el clúster.

Confirmar el clúster de destino:

```bash
kubectl config current-context
```

Confirmar que no hay commits sin subir (Argo CD lee GitHub, no la copia local):

```bash
git log origin/main..main --oneline
```

Entregar el ambiente **dev**:

```bash
kubectl apply -f apps/pqr-service-dev.yaml
```

Entregar el ambiente **prod** (opcional):

```bash
kubectl apply -f apps/pqr-service-prod.yaml
```

> Cambios en `apps/` **no se aplican solos**: volver a ejecutar el `apply` correspondiente en cada clúster.

## Qué queda como código

| Archivo | Contenido |
|---|---|
| `charts/pqr-service/Chart.yaml` | Metadatos del chart (`version` cambia cuando cambian las plantillas) |
| `charts/pqr-service/values.yaml` | Valores por defecto: imagen, puertos, sondas, recursos, seguridad, métricas |
| `charts/pqr-service/templates/` | `deployment.yaml`, `service.yaml`, `servicemonitor.yaml` (condicional) y `_helpers.tpl` |
| `environments/dev/values.yaml` | Override de dev: `image.tag`, réplicas, log `DEBUG` |
| `environments/prod/values.yaml` | Override de prod: `image.tag`, 2 réplicas, más memoria, log `INFO` |
| `apps/pqr-service-dev.yaml` · `apps/pqr-service-prod.yaml` | Applications: repo, chart, override, namespace, sincronización automática |

| Decisión del chart | Motivo |
|---|---|
| `image.tag` obligatorio (`required`) | Evita desplegar una versión desconocida |
| Sondas `liveness` (`/q/health/live`) y `readiness` (`/q/health/ready`) | Reiniciar si se cuelga; no enviar tráfico mientras arranca |
| Memoria: request 256 Mi, límite 512 Mi (prod 384/768 Mi); sin límite de CPU | Evitar OOMKilled ([P1](../problemas-y-soluciones.md)) y *throttling* de la JVM |
| `JAVA_MAX_MEM_RATIO: "50"` | Heap al 50 % del límite; el resto para memoria fuera del heap |
| `securityContext`: sin root, sin escalar privilegios, `drop: ALL` | Mínimo privilegio |
| Service `ClusterIP` | Solo accesible dentro del clúster |
| `ServiceMonitor` solo si el clúster tiene Prometheus Operator | El chart funciona con o sin el [componente 05](05-monitoreo.md) |

| Sincronización (en las dos Applications) | Efecto |
|---|---|
| `automated` | Aplica cada commit |
| `prune` | Borra del clúster lo que se quitó de Git |
| `selfHeal` | Revierte cambios manuales en el clúster |
| `CreateNamespace=true` | Crea `pqr-dev` / `pqr-prod` |

Validar el chart sin clúster (esperado `0 chart(s) failed`):

```bash
helm lint charts/pqr-service -f environments/dev/values.yaml
```

Ver el YAML final de un ambiente:

```bash
helm template pqr-service charts/pqr-service -f environments/dev/values.yaml
```

## Verificar

Estado de las Applications (`Synced` y `Healthy`):

```bash
kubectl get applications -n argocd
```

Pods de cada ambiente:

```bash
kubectl get pods -n pqr-dev
```

```bash
kubectl get pods -n pqr-prod
```

Versión desplegada en un ambiente:

```bash
kubectl get deployment pqr-service -n pqr-dev -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

## Usar

Túnel a dev:

```bash
kubectl port-forward -n pqr-dev service/pqr-service 8080:80
```

```bash
curl http://localhost:8080/pqr/PQR-1
```

Túnel a prod:

```bash
kubectl port-forward -n pqr-prod service/pqr-service 8090:80
```

```bash
curl http://localhost:8090/pqr/PQR-1
```

Métricas para Prometheus:

```bash
curl -s http://localhost:8080/q/metrics | grep http_server_requests_seconds_bucket | head -3
```

## Cambiar algo

| Cambio | Cómo |
|---|---|
| Versión de la imagen en dev | Automático con el [componente 03](03-despliegue-automatico-dev.md), o commit en `environments/dev/values.yaml` |
| Versión en prod | [Componente 04](04-promocion-prod.md) (aprobación) |
| Réplicas, variables, recursos de un ambiente | Commit en `environments/<ambiente>/values.yaml` |
| Plantillas | Commit en `charts/pqr-service/` y subir `version` en `Chart.yaml` (afecta a **dev y prod a la vez**) |

## Desinstalar

Borrar un ambiente (el *finalizer* elimina Deployment, Service y ServiceMonitor):

```bash
kubectl delete application pqr-service-dev -n argocd
```

## Problemas conocidos

[P1](../problemas-y-soluciones.md) OOMKilled · [P11](../problemas-y-soluciones.md) `NotFound` por tiempo de
sincronización · [P12](../problemas-y-soluciones.md) Application de prod no aplicada ·
[Limitación](../problemas-y-soluciones.md#limitaciones-conocidas): los cambios al chart no pasan por la aprobación

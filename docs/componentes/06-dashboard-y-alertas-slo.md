# Componente 06 – Dashboard y alertas de SLO

**Qué es:** el dashboard de Grafana de pqr-service y las 4 alertas de SLO, como código.
**Obligatorio:** no.
**Depende de:** [05 Monitoreo](05-monitoreo.md) (sin él, el clúster no conoce `PrometheusRule` y la sincronización falla).
Muestra datos cuando [02 pqr-service](02-pqr-service.md) está desplegado con la versión que expone `/q/metrics`.

## Pasos manuales

> [!IMPORTANT]
> **Una vez por clúster**, después del componente 05. A partir de aquí, cualquier cambio al dashboard o a las alertas
> es un commit en `monitoring/config/`.

Confirmar el clúster de destino:

```bash
kubectl config current-context
```

Entregar la Application:

```bash
kubectl apply -f plataforma/monitoring-config.yaml
```

## Qué queda como código

| Archivo | Contenido |
|---|---|
| `plataforma/monitoring-config.yaml` | Application que aplica `monitoring/config/` con Kustomize en `monitoring` |
| `monitoring/config/kustomization.yaml` | Genera el ConfigMap del dashboard (etiqueta `grafana_dashboard: "1"`) e incluye las alertas |
| `monitoring/config/dashboards/pqr-service.json` | El dashboard |
| `monitoring/config/alertas/pqr-service-slo.yaml` | `PrometheusRule` con las 4 alertas |
| `charts/pqr-service/templates/servicemonitor.yaml` | **Pertenece al componente 02**: le indica a Prometheus que lea `/q/metrics`. Se crea solo si el clúster tiene el componente 05 |

**Cómo llega el dashboard a Grafana:** Kustomize empaqueta el JSON en un ConfigMap con la etiqueta
`grafana_dashboard: "1"` → Argo CD lo crea → el sidecar de Grafana (`grafana-sc-dashboard`) lo detecta y lo carga.
Editar el dashboard: exportar el JSON desde Grafana, reemplazar el archivo y hacer commit.

Ver lo que genera Kustomize sin aplicar:

```bash
kubectl kustomize monitoring/config
```

### SLO

| SLO | Objetivo | Origen |
|---|---|---|
| Disponibilidad | ≥ 99 % de respuestas sin 5xx | Umbral de k6 en el CI (`http_req_failed < 1 %`) |
| Latencia | p95 < 500 ms | Umbral de k6 en el CI (`p(95) < 500`) |
| Error budget | 1 % de las peticiones en 7 días | Ventana = retención de Prometheus |

### Dashboard "pqr-service – SLO y operación"

Selector **Ambiente** (`pqr-dev` / `pqr-prod`).

| Fila | Paneles |
|---|---|
| SLO | Disponibilidad (5 min) · Latencia p95 · **Error budget restante (7 días)** · Pods respondiendo |
| Tráfico, errores y latencia | Peticiones por segundo por estado · Tasa de errores 5xx (línea en 1 %) · Latencia p50/p95/p99 (línea en 500 ms) |
| Recursos | Memoria del contenedor · Heap de la JVM |

### Alertas

| Alerta | Condición | Durante | Severidad |
|---|---|---|---|
| `PqrSinPodsDisponibles` | 0 réplicas disponibles (kube-state-metrics) | 2 min | critical |
| `PqrTasaErroresAlta` | Más del 1 % de respuestas 5xx | 5 min | critical |
| `PqrLatenciaP95Alta` | p95 > 500 ms | 5 min | warning |
| `PqrErrorBudgetAgotado` | Errores de 7 días > 1 % | 15 min | warning |

Todas se evalúan por `namespace` y llevan la etiqueta `servicio: pqr-service` (la usa el [componente 07](07-alertas-por-correo.md)
para decidir qué alertas van al correo).

## Verificar

ConfigMap del dashboard y regla de alertas:

```bash
kubectl get configmap -n monitoring grafana-dashboard-pqr-service --show-labels
```

```bash
kubectl get prometheusrules -n monitoring pqr-service-slo
```

- Grafana → **Dashboards** → "pqr-service – SLO y operación" → Ambiente `pqr-dev`.
- Prometheus → **Alerts** → filtro `pqr`: 4 alertas en **Inactive** (servicio sano).

Generar tráfico para ver datos (con el túnel a dev abierto):

```bash
for i in $(seq 1 300); do curl -s http://localhost:8080/pqr/PQR-$i > /dev/null; sleep 0.2; done
```

Probar una alerta: ver la prueba de caída en [flujo completo](../flujo-completo.md#prueba-de-incidente-caída-de-dev).

## Desinstalar

```bash
kubectl delete application monitoring-config -n argocd
```

## Problemas conocidos

[P11](../problemas-y-soluciones.md) `NotFound` por tiempo de sincronización

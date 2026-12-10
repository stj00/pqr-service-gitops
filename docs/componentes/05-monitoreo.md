# Componente 05 – Monitoreo (Prometheus, Grafana, Alertmanager)

**Qué es:** el sistema de monitoreo del clúster, instalado con el chart `kube-prometheus-stack` y gestionado por Argo CD.
**Obligatorio:** no.
**Depende de:** [01 Argo CD](01-argocd.md). No requiere pqr-service: monitorea el clúster aunque el servicio no esté.
**Alcance:** uno por clúster; observa todos los ambientes (`pqr-dev`, `pqr-prod`) a la vez.

> [!WARNING]
> Afecta a **todo el clúster**: crea tipos de objeto nuevos (CRD) y un pod en cada nodo. En un clúster compartido
> (`team5`), acordarlo antes con el equipo.

## ¿Con o sin correo?

Este componente se instala en una de dos variantes. **Las dos se llaman `monitoring`**: aplicar una reemplaza a la otra.

| Variante | Archivo | Cuándo |
|---|---|---|
| **Sin correo** | `plataforma/monitoring.yaml` | Por defecto. Las alertas se ven en Prometheus y Alertmanager, pero no salen del clúster |
| Con correo | `plataforma/monitoring-con-correo.yaml` | Si alguien debe recibir las alertas fuera del clúster → seguir el [componente 07](07-alertas-por-correo.md) |

Se puede empezar sin correo y agregarlo después (o quitarlo) sin reinstalar nada. La decisión completa está en el
[componente 07](07-alertas-por-correo.md#decidir-si-usar-correo).

## Pasos manuales

> [!IMPORTANT]
> **Una vez por clúster, en este orden.** El Secret va primero: la configuración le indica a Grafana que tome su
> contraseña de ahí. Sin el Secret, Grafana no arranca.

Confirmar el clúster de destino:

```bash
kubectl config current-context
```

Crear el namespace (Argo CD también lo crearía, pero el Secret debe existir antes; si ya existe, continuar):

```bash
kubectl create namespace monitoring
```

Crear el Secret `grafana-admin` con una contraseña aleatoria y mostrarla una vez para guardarla:

```bash
PASS=$(openssl rand -base64 24) && kubectl create secret generic grafana-admin -n monitoring --from-literal=admin-user=admin --from-literal=admin-password="$PASS" && echo "Contraseña de Grafana: $PASS" && unset PASS
```

Entregar la Application del monitoreo **sin correo** (para la variante con correo, ver el [componente 07](07-alertas-por-correo.md#pasos-manuales)):

```bash
kubectl apply -f plataforma/monitoring.yaml
```

> Cambios en `plataforma/` **no se aplican solos**: volver a ejecutar el `apply` correspondiente en cada clúster.
> Los cambios en `monitoring/kube-prometheus-stack/` sí se aplican solos.

## Qué queda como código

| Archivo | Contenido |
|---|---|
| `plataforma/monitoring.yaml` | Application con dos orígenes: el chart `kube-prometheus-stack` **94.5.0** (Prometheus Operator v0.95.2) del repositorio oficial y `values.yaml` de este repositorio. Opción `ServerSideApply=true` |
| `monitoring/kube-prometheus-stack/values.yaml` | Configuración **base**, común a las dos variantes |

| Decisión en `values.yaml` | Motivo |
|---|---|
| `serviceMonitorSelectorNilUsesHelmValues: false` (y los de PodMonitor y reglas) | Prometheus lee los `ServiceMonitor` y `PrometheusRule` de **cualquier** namespace, incluido el del chart de pqr-service |
| `retention: 7d` | Suficiente para el laboratorio; define la ventana del error budget |
| Recursos de Prometheus, Alertmanager y Grafana | Caber en 8 GB junto con Argo CD y pqr-service |
| Grafana con límite de 512 Mi | Con 256 Mi terminaba en OOMKilled ([P8](../problemas-y-soluciones.md)) |
| Grafana con `admin.existingSecret: grafana-admin` | Sin esto la contraseña cambiaba en cada sincronización ([P9](../problemas-y-soluciones.md)) |
| `kubeControllerManager`, `kubeScheduler`, `kubeEtcd`, `kubeProxy` desactivados | No accesibles en k3s ni en clústeres administrados: evitaría objetivos caídos y alertas falsas |
| Alertmanager sin `config` propia | Usa la del chart: recibe y muestra las alertas, pero no las envía |

## Verificar

Application (`Synced` y `Healthy`; la primera instalación tarda 2–5 minutos):

```bash
kubectl get applications -n argocd monitoring
```

Pods (todos `Running`):

```bash
kubectl get pods -n monitoring
```

| Pod | Componente |
|---|---|
| `monitoring-kube-prometheus-operator-…` | Operador |
| `prometheus-monitoring-kube-prometheus-prometheus-0` | Prometheus |
| `alertmanager-monitoring-kube-prometheus-alertmanager-0` | Alertmanager |
| `monitoring-grafana-…` | Grafana |
| `monitoring-kube-state-metrics-…` | Estado de Kubernetes |
| `monitoring-prometheus-node-exporter-…` | Métricas del nodo |

## Usar

| Herramienta | Túnel | URL |
|---|---|---|
| Grafana | `kubectl port-forward -n monitoring service/monitoring-grafana 3000:80` | `http://localhost:3000` |
| Prometheus | `kubectl port-forward -n monitoring service/monitoring-kube-prometheus-prometheus 9091:9090` | `http://localhost:9091` |
| Alertmanager | `kubectl port-forward -n monitoring service/monitoring-kube-prometheus-alertmanager 9093:9093` | `http://localhost:9093` |

Contraseña de Grafana (usuario `admin`):

```bash
kubectl get secret -n monitoring grafana-admin -o jsonpath="{.data.admin-password}" | base64 -d; echo
```

Si pqr-service está desplegado, en Prometheus → **Status → Target health** aparece `serviceMonitor/pqr-dev/pqr-service/0`
en **UP**: el chart de pqr-service creó su `ServiceMonitor` al detectar este componente.

## Actualizar la versión del chart

Cambiar `targetRevision` en **los dos** archivos (`plataforma/monitoring.yaml` y `plataforma/monitoring-con-correo.yaml`),
hacer commit y volver a aplicar la variante que use cada clúster.

## Desinstalar

> [!CAUTION]
> Borrar la Application elimina también los CRD del operador y, con ellos, **todos** los `ServiceMonitor` y
> `PrometheusRule` del clúster. Borrar antes el [componente 06](06-dashboard-y-alertas-slo.md).

```bash
kubectl delete application monitoring -n argocd
```

```bash
kubectl delete namespace monitoring
```

## Problemas conocidos

[P8](../problemas-y-soluciones.md) Grafana OOMKilled · [P9](../problemas-y-soluciones.md) contraseña regenerada ·
[P11](../problemas-y-soluciones.md) `NotFound` por tiempo de sincronización

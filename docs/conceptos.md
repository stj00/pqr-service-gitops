# Conceptos

Lo mínimo para entender este repositorio. Las instrucciones de instalación están en cada [componente](../README.md#componentes-instalar-solo-lo-que-se-necesita).

## Clústeres y ambientes

| Concepto | Pregunta | En este proyecto |
|---|---|---|
| **Clúster** | ¿**Dónde** corre? | local (Colima), DigitalOcean (`team5`), GCP |
| **Ambiente** | ¿En qué **etapa** está la versión? | dev, prod |

Cada clúster puede tener los dos ambientes como namespaces: `pqr-dev` y `pqr-prod`.
El chart, los valores y las Applications son los mismos en todos los clústeres.

## Contextos de kubectl

`kubectl` y `helm` leen el archivo `~/.kube/config`, que guarda:

| Parte | Qué guarda |
|---|---|
| `clusters` | URL y certificado de cada clúster |
| `users` | Credencial de acceso |
| `contexts` | Combinación clúster + usuario, con un nombre (`colima`, `team5`) |
| `current-context` | A cuál apunta `kubectl` ahora |

Todo comando va al clúster del contexto actual. **Revisarlo siempre antes de aplicar cambios:**

```bash
kubectl config current-context
```

## Helm

Kubernetes necesita YAML (Deployment, Service) que son casi iguales entre ambientes.
Helm separa lo que es igual (**plantillas**) de lo que cambia (**valores**).

| Concepto | Qué es | En este repo |
|---|---|---|
| Chart | Paquete: plantillas + valores por defecto + metadatos | `charts/pqr-service/` |
| Templates | YAML con huecos `{{ }}` | `templates/deployment.yaml`, `service.yaml` |
| Values | Datos que llenan los huecos | `charts/pqr-service/values.yaml` |
| Override | Valores que reemplazan solo algunos por defecto | `environments/<ambiente>/values.yaml` |
| Release | Una instalación del chart, con nombre y namespace | `pqr-service` en `pqr-dev` |

```
values.yaml (por defecto) + environments/dev/values.yaml (override, gana donde coinciden)
        → valores finales → plantillas → YAML listo para Kubernetes
```

### Objetos disponibles en las plantillas

| Objeto | De dónde sale |
|---|---|
| `.Values` | `values.yaml` + archivos de override |
| `.Chart` | `Chart.yaml` |
| `.Release` | El comando o la Application que instala (no es un archivo): `.Release.Name`, `.Release.Namespace` |

### `_helpers.tpl`

Define bloques de texto reutilizables (como métodos que devuelven texto):

- `{{ define "nombre" }} … {{ end }}` declara el bloque.
- `{{ include "nombre" . | nindent N }}` lo inserta con N espacios de sangría.

Las etiquetas de selección (`selectorLabels`) deben coincidir en el Deployment, los pods y el Service;
por eso se definen una sola vez. No incluyen la versión, para que no cambien entre despliegues.

## Objetos de Kubernetes del chart

```
Deployment → ReplicaSet → Pods        Service → reparte tráfico entre los Pods sanos
```

| Decisión del chart | Por qué |
|---|---|
| `image.tag` obligatorio | Evita desplegar una versión desconocida |
| Sondas `liveness` y `readiness` | Reiniciar si se cuelga; no enviar tráfico mientras arranca |
| `requests` y límite de memoria, sin límite de CPU | Reserva recursos y evita *throttling* de la JVM |
| `JAVA_MAX_MEM_RATIO: "50"` | Heap al 50 % del límite; el resto para memoria fuera del heap |
| `securityContext` sin root y `drop: ALL` | Mínimo privilegio |
| Service `ClusterIP` | Solo accesible dentro del clúster; para probar se usa `port-forward` |

## Argo CD

Corre dentro del clúster y repite un ciclo: lee Git → mira el clúster → compara → sincroniza.

| Componente | Función |
|---|---|
| `argocd-server` | Interfaz web y API |
| `argocd-repo-server` | Clona Git y ejecuta Helm para generar los YAML |
| `argocd-application-controller` | Compara Git con el clúster y sincroniza |
| `argocd-redis` | Caché interna |
| `argocd-applicationset-controller` | Genera Applications en serie (no se usa) |

Dex y notifications se desactivan en `bootstrap/argocd/values.yaml` porque no se usan.

### Application

Objeto de Argo CD que indica **qué** desplegar (repo, rama, chart, valores), **dónde** (clúster, namespace)
y **cómo** sincronizar. Equivale a un `helm install` declarativo que vive en Git:

```
helm install pqr-service charts/pqr-service -n pqr-dev --create-namespace -f environments/dev/values.yaml
             releaseName  path                namespace  CreateNamespace     valueFiles
```

| Opción | Efecto |
|---|---|
| `automated` | Sincroniza al detectar un commit |
| `prune` | Borra del clúster lo que se quitó de Git |
| `selfHeal` | Revierte cambios manuales en el clúster |
| `CreateNamespace=true` | Crea el namespace si no existe |
| Finalizer | Al borrar la Application, borra lo que desplegó |

### Dev y prod

| | dev | prod |
|---|---|---|
| Application | `apps/pqr-service-dev.yaml` | `apps/pqr-service-prod.yaml` |
| Namespace | `pqr-dev` | `pqr-prod` |
| Override | `environments/dev/values.yaml` | `environments/prod/values.yaml` |
| Quién cambia `image.tag` | El CI, en cada merge a `main` | Workflow de promoción con **aprobación manual** |
| Sincronización | Automática | Automática |

Prod también sincroniza automáticamente porque el control humano está **antes** del commit: una persona
revisa el estado del servicio, el error budget y el momento del negocio, y solo entonces se cambia el tag
de prod en Git. Si la aprobación estuviera en Argo CD (sincronización manual), Git y el clúster quedarían
distintos (`OutOfSync`) y Git dejaría de ser la verdad.

Argo CD usa Helm solo para generar los YAML y luego los aplica él mismo: `helm list` no muestra las releases de las Applications.

### Instalación de Argo CD como código

El único paso imperativo es instalar Argo CD (*bootstrap*). Se reduce a un script versionado
(`bootstrap/argocd/install.sh`) con la versión del chart fijada y su configuración en `values.yaml`.
`helm upgrade --install` es idempotente: instala si no existe y actualiza si existe.

### Qué vigila Argo CD y qué no

| Archivos | ¿Argo CD los vigila? | Cómo llegan al clúster |
|---|---|---|
| `apps/`, `plataforma/` (Applications) | **No** | `kubectl apply` manual; un cambio requiere volver a aplicarlo |
| `charts/`, `environments/`, `monitoring/` | **Sí**, a través de las Applications | Solos, con cada commit |
| `bootstrap/argocd/` | No | `install.sh` manual |

Si el clúster estuvo apagado, al volver Argo CD compara con Git y aplica directamente la **última** versión.

### Application con dos orígenes

Las Applications del monitoreo usan `sources` (plural): el chart se descarga del repositorio **oficial** de charts
y los valores salen de **este** repositorio. `ref: values` le pone el alias `$values` a este repositorio para usar
sus archivos con un chart externo.

## Kustomize

Herramienta integrada en `kubectl` y en Argo CD. En `monitoring/config/`, su `configMapGenerator` convierte el JSON
del dashboard en un ConfigMap y `resources` incluye las alertas. Argo CD la usa automáticamente al encontrar un
`kustomization.yaml`.

Ver lo que generaría, sin aplicar:

```bash
kubectl kustomize monitoring/config
```

## Monitoreo

| Pieza | Función |
|---|---|
| **Micrometer** (en pqr-service) | Mide peticiones HTTP, memoria de la JVM, etc., y las publica en `/q/metrics` |
| **Prometheus** | Visita cada pod cada 15 s (modelo *pull*), lee `/q/metrics` y guarda las series de tiempo |
| **Prometheus Operator** | Gestiona Prometheus con objetos de Kubernetes: `ServiceMonitor` (qué leer) y `PrometheusRule` (alertas) |
| **Alertmanager** | Recibe las alertas de Prometheus, las agrupa y las envía (por ejemplo, por correo) |
| **Grafana** | Dashboards sobre los datos de Prometheus |
| **kube-state-metrics / node-exporter** | Métricas del estado de Kubernetes (réplicas, reinicios) y de los nodos |

```
pqr-service /q/metrics ◄── Prometheus (ServiceMonitor) ──► Grafana (dashboard)
                                   │ PrometheusRule
                                   ▼
                            Alertmanager ──► correo (opcional)
```

### SLI, SLO y error budget

| Término | Significado | En pqr-service |
|---|---|---|
| **SLI** (indicador) | Lo que se mide | % de respuestas sin 5xx; latencia p95 |
| **SLO** (objetivo) | El valor que se promete | Disponibilidad ≥ 99 %; p95 < 500 ms (los mismos umbrales que k6 en el CI) |
| **Error budget** | Cuánto se puede fallar sin incumplir el SLO | 1 % de las peticiones en 7 días (la retención de Prometheus) |

Con el error budget agotado, se rechazan las promociones a prod que no sean correcciones.

### Por qué el p95 se calcula en Prometheus

pqr-service publica un **histograma** (buckets) de la latencia. Prometheus suma los buckets de todos los pods y
calcula el percentil del servicio completo. Un percentil calculado dentro de cada pod no se puede combinar.

### PromQL básico

| Expresión | Significado |
|---|---|
| `{namespace="pqr-dev", uri="/pqr/{id}"}` | Filtro por etiquetas |
| `rate(x[5m])` | Contador convertido a "por segundo", promediado en 5 minutos |
| `sum by (namespace) (…)` | Suma de los pods, un resultado por ambiente |
| `status=~"5.."` | Expresión regular: estados 500–599 |
| `histogram_quantile(0.95, sum by (le) (rate(…_bucket[5m])))` | Percentil 95 desde el histograma |

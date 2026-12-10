# Problemas y soluciones

| # | Problema | Causa | Solución | Componente |
|---|---|---|---|---|
| P1 | Pod de pqr-service en `CrashLoopBackOff` / `OOMKilled` | Límite de 256 Mi insuficiente: el heap (calculado por `run-java.sh` como % del límite) más la memoria fuera del heap superaban el límite | Límite de 512 Mi (prod 768 Mi) y `JAVA_MAX_MEM_RATIO: "50"` | [02](componentes/02-pqr-service.md) |
| P2 | `helm list -n argocd` vacío | Argo CD no estaba instalado en el clúster del contexto actual (o fue instalado sin Helm, como en `team5`) | Revisar el contexto y `kubectl get pods -n argocd`; instalar con `install.sh` | [01](componentes/01-argocd.md) |
| P3 | `tail: #: No such file or directory` al pegar comandos | zsh no acepta comentarios `#` en comandos interactivos por defecto | `setopt interactivecomments` en `~/.zshrc`, o pegar comandos sin comentarios | — |
| P4 | "La conexión no es privada" en `https://localhost:8081` | Argo CD usa un certificado autofirmado | Esperado en local: **Avanzado → Continuar** | [01](componentes/01-argocd.md) |
| P5 | Kubeconfig con token de DigitalOcean compartido por chat | El kubeconfig de DigitalOcean incluye un token de API de la cuenta | Revocar el token expuesto; acceso individual; `.gitignore` bloquea kubeconfigs | [Clúster del equipo](clusteres/equipo-digitalocean.md) |
| P6 | El `curl` responde desde el clúster equivocado | El `port-forward` abierto antes de cambiar de contexto sigue apuntando al clúster original | Cerrar los túneles al cambiar de clúster, o usar otro puerto | — |
| P7 | Usuario y contraseña de Argo CD desconocidos en el clúster del equipo | Argo CD instalado por otro integrante | Usuario `admin` (sin `accounts` en `argocd-cm`); contraseña en `argocd-initial-admin-secret` o con el administrador | [01](componentes/01-argocd.md) |
| P8 | Grafana en `CrashLoopBackOff`; `lastState.terminated.reason: OOMKilled` | Límite de 256 Mi insuficiente para Grafana | Límite de 512 Mi en `values.yaml` (commit; Argo CD lo aplica) | [05](componentes/05-monitoreo.md) |
| P9 | La contraseña de Grafana cambia y aparecen ReplicaSets nuevos sin commits | El chart genera una contraseña aleatoria; con `helm install` consulta la existente, pero Argo CD no puede, y genera otra en cada sincronización | Secret propio `grafana-admin` creado a mano + `grafana.admin.existingSecret` | [05](componentes/05-monitoreo.md) |
| P10 | `read: -p: no coprocess` | En zsh, `read -p` tiene otro significado | `read -s "?Mensaje: " VARIABLE` | [07](componentes/07-alertas-por-correo.md) |
| P11 | `NotFound` al buscar un objeto recién entregado (ConfigMap, ServiceMonitor), con la Application en `Synced` poco después | Argo CD revisa Git cada ~3 min y cada Application por separado | Esperar o forzar: `kubectl annotate application <nombre> -n argocd argocd.argoproj.io/refresh=hard --overwrite` | [02](componentes/02-pqr-service.md), [06](componentes/06-dashboard-y-alertas-slo.md) |
| P12 | `applications.argoproj.io "pqr-service-prod" not found` | La Application de prod nunca se entregó en ese clúster | `kubectl apply -f apps/pqr-service-prod.yaml` | [02](componentes/02-pqr-service.md) |
| P13 | Dev con una versión antigua después de encender el clúster | Comportamiento esperado: con el clúster apagado, Argo CD no vio los commits | Se pone al día solo al encender; acelerar con *hard refresh* | [Clúster local](clusteres/local.md) |
| P14 | Prometheus muestra el objetivo de prod en **DOWN** (`404`) | Prod corre una versión anterior a la que expone `/q/metrics` | Esperado hasta aprobar la promoción de esa versión | [04](componentes/04-promocion-prod.md) |

## Diagnóstico general

Motivo del último reinicio de cada contenedor de un pod:

```bash
kubectl get pod -n <namespace> <pod> -o jsonpath='{range .status.containerStatuses[*]}{.name}{" → "}{.lastState.terminated.reason}{"\n"}{end}'
```

Detalle y eventos de un pod (secciones **Events** y **Last State**):

```bash
kubectl describe pod -n pqr-dev -l app.kubernetes.io/name=pqr-service
```

Logs de la aplicación y del contenedor anterior a un reinicio:

```bash
kubectl logs -n pqr-dev deployment/pqr-service
```

```bash
kubectl logs -n pqr-dev deployment/pqr-service --previous
```

Estado, commit sincronizado y mensajes de una Application:

```bash
kubectl get application <nombre> -n argocd -o jsonpath='{.status.sync.status} | {.status.health.status} | {.status.sync.revision}{"\n"}{.status.conditions}'; echo
```

Objetos que gestiona una Application:

```bash
kubectl get application <nombre> -n argocd -o jsonpath='{range .status.resources[*]}{.kind}{"  "}{.namespace}{"/"}{.name}{"\n"}{end}'
```

| Estado del pod | Causa probable |
|---|---|
| `ImagePullBackOff` | Paquete de GHCR privado o tag inexistente |
| `CreateContainerConfigError` | Error de configuración (`securityContext`, Secret inexistente) |
| `CrashLoopBackOff` | La aplicación se cae o la `liveness` falla al arrancar |
| `OOMKilled` | Se superó el límite de memoria |

## Limitaciones conocidas

| Limitación | Impacto | Mitigación |
|---|---|---|
| Los cambios en `charts/pqr-service/` llegan a **dev y prod a la vez** | La aprobación manual controla solo `image.tag` de prod, no las plantillas | Revisar los cambios al chart con un PR en este repositorio antes de integrarlos |
| Argo CD no vigila `apps/` ni `plataforma/` | Un cambio en esos archivos no se aplica solo | Volver a ejecutar su `kubectl apply`; a futuro, patrón *app of apps* |
| La versión del chart de monitoreo está en dos archivos (`monitoring.yaml` y `monitoring-con-correo.yaml`) | Riesgo de que queden distintas | Actualizar ambos en el mismo commit |
| Error budget en ventana de 7 días | Lo habitual son 28–30 días | Limitado por `retention: 7d`; ampliar retención si se requiere |
| Rollback de prod sin aprobación (`git revert`) | Cambio en prod sin la puerta manual | Intencional: volver a la versión conocida debe ser inmediato; queda registrado en Git |

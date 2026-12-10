# Clúster del equipo (DigitalOcean)

Clúster compartido para pruebas y entregas. **Argo CD ya está instalado por el equipo: no se reinstala.**

## Qué componentes aplican en este clúster

| Componente | En `team5` |
|---|---|
| [01 Argo CD](../componentes/01-argocd.md) | ❌ **No ejecutar `install.sh`**: ya existe y lo administra el equipo |
| [02 pqr-service](../componentes/02-pqr-service.md) | ✅ Mismo paso manual que en local |
| [03 Despliegue automático](../componentes/03-despliegue-automatico-dev.md) · [04 Promoción](../componentes/04-promocion-prod.md) | ✅ Ya funcionan: se configuran por repositorio, no por clúster |
| [05 Monitoreo](../componentes/05-monitoreo.md) · [06](../componentes/06-dashboard-y-alertas-slo.md) · [07](../componentes/07-alertas-por-correo.md) | ⚠️ **Acordar antes con el equipo**: el monitoreo afecta a todo el clúster (CRD y un pod por nodo). Si el equipo ya tiene Prometheus Operator, no instalar 05: el `ServiceMonitor` de pqr-service se crea solo |

## Reglas

| Regla | Motivo |
|---|---|
| No ejecutar `bootstrap/argocd/install.sh` en este clúster | Cambiaría la configuración de Argo CD que usa el resto del equipo |
| Namespaces con prefijo `pqr-` (`pqr-dev`, `pqr-prod`) | No chocar con los de otros integrantes |
| Nunca subir el kubeconfig a un repositorio | Contiene una credencial de la cuenta de DigitalOcean |
| Revisar el contexto antes de cada `apply` | Evitar desplegar en el clúster equivocado |

## 1. Configurar el acceso

Cada integrante recibe un kubeconfig. Crear una carpeta para kubeconfigs, fuera de cualquier repo:

```bash
mkdir -p ~/.kube/clusters
```

Mover el archivo recibido a esa carpeta:

```bash
mv ~/Downloads/arqsoft-team5-kubeconfig.yaml ~/.kube/clusters/arqsoft-team5.yaml
```

Restringir la lectura al propio usuario:

```bash
chmod 600 ~/.kube/clusters/arqsoft-team5.yaml
```

Respaldar el kubeconfig actual:

```bash
cp ~/.kube/config ~/.kube/config.backup
```

Combinar el kubeconfig local con el del equipo en un solo archivo:

```bash
KUBECONFIG=~/.kube/config:~/.kube/clusters/arqsoft-team5.yaml kubectl config view --flatten > /tmp/kubeconfig-combinado
```

Reemplazar el kubeconfig y restringir permisos:

```bash
mv /tmp/kubeconfig-combinado ~/.kube/config && chmod 600 ~/.kube/config
```

Renombrar el contexto del equipo a un nombre corto:

```bash
kubectl config rename-context do-nyc1-arqsoft-team5 team5
```

Listar los contextos (el `*` marca el actual):

```bash
kubectl config get-contexts
```

## 2. Cambiar de clúster

Apuntar al clúster del equipo:

```bash
kubectl config use-context team5
```

Volver al clúster local:

Volver al clúster local para no aplicar algo aquí por error:

```bash
kubectl config use-context colima
```

## 3. Verificar el clúster del equipo

Ver los nodos (2 nodos `Ready`):

```bash
kubectl get nodes
```

Ver Argo CD (7 pods `Running`, instalación del equipo):

```bash
kubectl get pods -n argocd
```

Ver los namespaces existentes antes de crear los propios:

```bash
kubectl get namespaces
```

Ver la arquitectura de los nodos (la imagen es `amd64`):

```bash
kubectl get nodes -L kubernetes.io/arch
```

Ver las Applications existentes, para no repetir nombres:

```bash
kubectl get applications -n argocd
```

## 4. Desplegar pqr-service (componente 02)

> [!IMPORTANT]
> Paso manual del [componente 02](../componentes/02-pqr-service.md#pasos-manuales). El componente 01 (Argo CD) ya existe:
> **no ejecutar `bootstrap/argocd/install.sh` aquí.**

Las Applications son **las mismas** que en local; no se modifica ningún archivo. Confirmar el contexto (debe ser `team5`):

```bash
kubectl config current-context
```

Entregar la Application de dev al Argo CD del equipo:

```bash
kubectl apply -f apps/pqr-service-dev.yaml
```

Entregar la de prod (solo si se usará prod en este clúster):

```bash
kubectl apply -f apps/pqr-service-prod.yaml
```

Ver el estado (`Synced` y `Healthy`):

```bash
kubectl get applications -n argocd pqr-service-dev pqr-service-prod
```

Ver los pods y en qué nodo quedó cada uno:

```bash
kubectl get pods -n pqr-dev -o wide
```

```bash
kubectl get pods -n pqr-prod -o wide
```

## 5. Consumir el servicio

Cerrar antes cualquier túnel abierto hacia el clúster local (`Ctrl+C`): un `port-forward` sigue ligado al
clúster donde se abrió aunque se cambie de contexto.

Túnel al servicio de dev en DigitalOcean:

```bash
kubectl port-forward -n pqr-dev service/pqr-service 8080:80
```

```bash
curl http://localhost:8080/pqr/PQR-1
```

## 6. Interfaz de Argo CD del equipo

Usuario: `admin` (no hay cuentas adicionales). Para confirmarlo, revisar si existen claves `accounts.<nombre>`
o `admin.enabled: "false"` en la configuración:

```bash
kubectl get configmap argocd-cm -n argocd -o jsonpath='{.data}'; echo
```

Leer la contraseña inicial (si el Secret ya no existe o el login falla, la tiene quien administra Argo CD):

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

Túnel a la interfaz:

```bash
kubectl port-forward service/argocd-server -n argocd 8081:443
```

Abrir `https://localhost:8081`. Avisar al administrador del equipo antes de usar `admin`.

## 7. Volver al clúster local

Volver al clúster local para no aplicar algo aquí por error:

```bash
kubectl config use-context colima
```

## Pendiente

- Exponer el servicio sin túnel (Ingress o Service `LoadBalancer`).
- Acceso individual por integrante en lugar de un kubeconfig compartido.
- Usuarios individuales en Argo CD (`accounts` + RBAC) en lugar de compartir `admin`.

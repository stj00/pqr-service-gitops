# Componente 01 – Argo CD

**Qué es:** el motor GitOps. Corre dentro del clúster, lee este repositorio y mantiene el clúster igual a Git.
**Obligatorio:** sí. Todos los demás componentes se entregan a través de Argo CD.
**Depende de:** un clúster con el contexto de kubectl apuntando a él ([local](../clusteres/local.md)).

> En el clúster del equipo (`team5`) Argo CD **ya está instalado**: no ejecutar este componente allí.

## Pasos manuales

> [!IMPORTANT]
> **Una vez por clúster.** Argo CD no puede instalarse a sí mismo: este es el paso de arranque (*bootstrap*)
> sin el cual ningún otro componente puede desplegarse.

Confirmar el clúster de destino:

```bash
kubectl config current-context
```

Instalar Argo CD con la versión y la configuración del repositorio (muestra el contexto y pide confirmación: `s`):

```bash
./bootstrap/argocd/install.sh
```

Si el script no tiene permiso de ejecución (por ejemplo, recién clonado en otra máquina):

```bash
chmod +x bootstrap/argocd/install.sh
```

## Qué queda como código

| Archivo | Contenido |
|---|---|
| `bootstrap/argocd/install.sh` | `helm upgrade --install` del chart `argo/argo-cd` con la versión fijada (10.20.4 = Argo CD v3.6.4), confirmación del contexto y `--wait` |
| `bootstrap/argocd/values.yaml` | Override del chart oficial: Dex y notifications desactivados (no se usan) |

| Decisión | Motivo |
|---|---|
| Versión fijada en un solo lugar | Misma instalación en cualquier clúster; actualizar = cambiar una línea + commit + volver a ejecutar el script |
| `helm upgrade --install` | Idempotente: instala si no existe, actualiza si existe |
| Confirmación con el contexto | Evita instalar en el clúster equivocado |

> Cambios en `bootstrap/` **no se aplican solos**: después del commit, volver a ejecutar `install.sh` en cada clúster.

## Verificar

Los 5 pods en `Running` (sin `dex-server` ni `notifications-controller`):

```bash
kubectl get pods -n argocd
```

La release con el chart y la versión fijados:

```bash
helm list -n argocd
```

## Usar

Leer la contraseña inicial del usuario `admin`:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

Abrir un túnel a la interfaz (la terminal queda ocupada):

```bash
kubectl port-forward -n argocd service/argocd-server 8081:443
```

Abrir `https://localhost:8081`, aceptar el certificado autofirmado (**Avanzado → Continuar**) y entrar con `admin`.

Forzar que una Application vuelva a leer Git sin esperar los ~3 minutos (equivale a **Hard Refresh**):

```bash
kubectl annotate application <nombre> -n argocd argocd.argoproj.io/refresh=hard --overwrite
```

## Desinstalar

> Borrar primero las Applications de los demás componentes (sus *finalizers* eliminan lo que desplegaron).

```bash
helm uninstall argocd -n argocd
```

## Problemas conocidos

[P2](../problemas-y-soluciones.md) `helm list` vacío · [P4](../problemas-y-soluciones.md) certificado autofirmado ·
[P7](../problemas-y-soluciones.md) usuario y contraseña en el clúster del equipo

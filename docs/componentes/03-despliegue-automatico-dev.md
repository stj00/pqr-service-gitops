# Componente 03 – Despliegue automático en dev

**Qué es:** cada merge a `main` en [pqr-service](https://github.com/inggabrielr/pqr-service) termina desplegado en dev
sin intervención: el CI escribe el nuevo `image.tag` en este repositorio y Argo CD lo aplica.
**Obligatorio:** no. Sin él, la versión de dev se cambia a mano con un commit en `environments/dev/values.yaml`.
**Depende de:** [02 pqr-service](02-pqr-service.md) con el ambiente dev entregado en algún clúster.
**Alcance:** se configura **por repositorio**, no por clúster: todos los clústeres que vigilan este repositorio
reciben la versión nueva.

## Punto de partida

```
commit en pqr-service (PR → main)
   → CI: pruebas, SonarQube, CodeQL, Gitleaks, Trivy, k6 → publica ghcr.io/inggabrielr/pqr-service:<sha>
   → CI (con la deploy key): commit en ESTE repositorio
        environments/dev/values.yaml   image.tag: <sha>
        autor github-actions[bot] · "Desplegar pqr-service <sha> en dev" · enlace al commit de origen
   → Argo CD (cada ~3 min) detecta el commit → despliega <sha> en pqr-dev
```

El detalle del paso del CI está en la documentación de pqr-service
([Paso 12](https://github.com/inggabrielr/pqr-service/blob/main/docs/02-pipeline-ci.md)).

## Pasos manuales

> [!IMPORTANT]
> **Una vez por repositorio.** El `GITHUB_TOKEN` del CI solo puede escribir en su propio repositorio (pqr-service).
> Para escribir aquí se necesita una **deploy key**: una llave SSH limitada a este único repositorio.
> Sin ella, el CI publica la imagen pero dev no se actualiza.

| Parte | Dónde queda | Permiso |
|---|---|---|
| Llave pública | Este repositorio → Settings → Deploy keys | Lectura y escritura, solo este repositorio |
| Llave privada | pqr-service → Settings → Secrets → `GITOPS_DEPLOY_KEY` | Solo la usa el CI; cifrada |

Crear una carpeta temporal fuera de cualquier repositorio:

```bash
mkdir -p ~/llaves-temp && cd ~/llaves-temp
```

Generar el par de llaves (sin contraseña: la usa el CI):

```bash
ssh-keygen -t ed25519 -C "ci-pqr-service-a-gitops" -f gitops-deploy-key -N ""
```

Registrar la llave pública en este repositorio con permiso de escritura:

```bash
gh repo deploy-key add gitops-deploy-key.pub -R inggabrielr/pqr-service-gitops --allow-write --title "CI de pqr-service (actualiza image.tag de dev)"
```

Guardar la llave privada como secreto de pqr-service:

```bash
gh secret set GITOPS_DEPLOY_KEY -R inggabrielr/pqr-service < gitops-deploy-key
```

Probar la autenticación (responde con el nombre del repositorio, no del usuario):

```bash
ssh -i gitops-deploy-key -o IdentitiesOnly=yes -T git@github.com
```

Borrar las llaves locales:

```bash
cd ~ && rm -rf ~/llaves-temp
```

**Rotación:** generar un par nuevo, repetir el registro (el secreto se sobrescribe) y borrar la deploy key anterior
en *Settings → Deploy keys*.

## Qué queda como código

| Archivo | Repositorio | Contenido |
|---|---|---|
| `.github/workflows/ci.yml` (paso "Actualizar image.tag de dev en pqr-service-gitops") | pqr-service | Clona este repositorio, cambia `image.tag` con `yq`, hace commit y push |
| `environments/dev/values.yaml` | Este | El archivo que escribe el CI |

## Verificar

Último commit de este repositorio (autor `github-actions[bot]`, "Desplegar pqr-service … en dev"):

```bash
gh api repos/inggabrielr/pqr-service-gitops/commits --jq '.[0] | .commit.author.name + " | " + .commit.message'
```

Versión de dev en el clúster (debe coincidir con el último merge de pqr-service):

```bash
kubectl get deployment pqr-service -n pqr-dev -o jsonpath='{.spec.template.spec.containers[0].image}'; echo
```

## Desactivar

Borrar la deploy key (este repositorio → *Settings → Deploy keys*). El paso del CI fallará al hacer push;
quitarlo también de `ci.yml` en pqr-service.

## Problemas conocidos

| Error en el paso del CI | Causa | Solución |
|---|---|---|
| `Permission denied (publickey)` | La llave privada del secreto no coincide con la pública, o falta escritura | Regenerar el par y repetir los pasos manuales |
| `Host key verification failed` | No se pudo construir `known_hosts` | Revisar en el log la descarga de `api.github.com/meta` |
| Push rechazado al editar a mano este repositorio | El CI agregó un commit | `git pull --rebase && git push` |

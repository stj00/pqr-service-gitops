# Clúster local (Colima)

Clúster de Kubernetes en la propia máquina (macOS), para aprender y probar sin costo.
Después de prepararlo, instalar los [componentes](../../README.md#componentes-instalar-solo-lo-que-se-necesita) que se necesiten.

## 1. Herramientas

Instalar el cliente de Kubernetes:

```bash
brew install kubectl
```

Instalar Helm:

```bash
brew install helm
```

Instalar Colima (máquina virtual con Docker y Kubernetes) y el cliente de Docker:

```bash
brew install colima docker
```

Instalar el cliente de GitHub (lo usan los componentes 03 y 04):

```bash
brew install gh
```

Si la terminal es zsh, permitir comentarios `#` en los comandos pegados (opcional):

```bash
echo 'setopt interactivecomments' >> ~/.zshrc && source ~/.zshrc
```

## 2. Levantar el clúster

Detener Colima si está corriendo (los recursos solo cambian con la máquina apagada):

```bash
colima stop
```

Arrancar Colima con Kubernetes (k3s), 4 CPU y 8 GB de memoria (Argo CD, pqr-service y el monitoreo juntos):

```bash
colima start --kubernetes --cpu 4 --memory 8
```

Confirmar que kubectl apunta al clúster local (debe decir `colima`):

```bash
kubectl config current-context
```

Confirmar que el nodo está `Ready`:

```bash
kubectl get nodes
```

## 3. Clonar el repositorio

```bash
gh repo clone inggabrielr/pqr-service-gitops && cd pqr-service-gitops
```

## 4. Siguiente paso

Instalar el componente obligatorio: [01 Argo CD](../componentes/01-argocd.md).

## Apagar y encender

Detener la máquina virtual (el clúster y su contenido se conservan):

```bash
colima stop
```

Volver a encenderla:

```bash
colima start
```

Mientras estuvo apagado, Argo CD no vio los commits nuevos. Al encender, compara con Git y aplica la
**última** versión por su cuenta ([P13](../problemas-y-soluciones.md)).

## Cambiar entre clústeres

```bash
kubectl config use-context colima
```

Un `port-forward` queda ligado al clúster donde se abrió: cerrar los túneles (`Ctrl+C`) al cambiar de contexto
([P6](../problemas-y-soluciones.md)).

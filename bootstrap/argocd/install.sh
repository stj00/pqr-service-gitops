#!/usr/bin/env bash
# Instala o actualiza Argo CD en el clúster al que apunta el contexto actual de kubectl.
# Uso: ./bootstrap/argocd/install.sh
set -euo pipefail

# Versión fijada del chart oficial (chart 10.20.4 = Argo CD v3.6.4): la misma instalación en cualquier clúster.
ARGOCD_CHART_VERSION="10.20.4"

# Carpeta de este script, para encontrar values.yaml desde cualquier ubicación.
DIRECTORIO="$(cd "$(dirname "$0")" && pwd)"

# Protección: mostrar el clúster de destino y pedir confirmación antes de instalar.
CONTEXTO="$(kubectl config current-context)"
echo "Se instalará Argo CD (chart ${ARGOCD_CHART_VERSION}) en el contexto: ${CONTEXTO}"
read -r -p "¿Continuar? (s/N) " RESPUESTA
[[ "${RESPUESTA}" == "s" ]] || { echo "Cancelado."; exit 1; }

# Registrar el repositorio oficial de charts de Argo y actualizar su índice.
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo

# Instalar si no existe o actualizar si ya existe, y esperar a que los pods estén listos.
helm upgrade --install argocd argo/argo-cd \
  --namespace argocd --create-namespace \
  --version "${ARGOCD_CHART_VERSION}" \
  -f "${DIRECTORIO}/values.yaml" \
  --wait
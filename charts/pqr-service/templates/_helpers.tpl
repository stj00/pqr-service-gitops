{{/* Nombre base de los recursos: el nombre de la release (ej. pqr-service). */}}
{{- define "pqr-service.fullname" -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Etiquetas estándar de Kubernetes, comunes a todos los recursos. */}}
{{- define "pqr-service.labels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Values.image.tag | trunc 12 | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{/* Etiquetas que unen el Service con los pods. No deben cambiar entre versiones. */}}
{{- define "pqr-service.selectorLabels" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

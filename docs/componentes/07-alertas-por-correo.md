# Componente 07 – Alertas por correo

**Qué es:** Alertmanager envía por correo (Gmail) las alertas de pqr-service, y avisa también cuando se resuelven.
**Obligatorio:** no.
**Depende de:** [05 Monitoreo](05-monitoreo.md). Envía las alertas del [componente 06](06-dashboard-y-alertas-slo.md)
(sin 06, no hay alertas de pqr-service que enviar).

## Decidir si usar correo

| Sin correo (`plataforma/monitoring.yaml`) | Con correo (`plataforma/monitoring-con-correo.yaml`) |
|---|---|
| Las alertas se evalúan igual y se ven en Prometheus (**Alerts**) y Alertmanager | Además, llegan a un correo: `FIRING` al dispararse y `RESOLVED` al resolverse |
| Alguien tiene que estar mirando para enterarse | Aviso sin estar mirando |
| No requiere credenciales | Requiere una contraseña de aplicación de Gmail en un Secret |
| Ningún dato personal en Git | La dirección de correo queda en Git (repositorio público) |
| Adecuado para laboratorio local o pruebas | Adecuado para un clúster que otros usan o para demostrar el ciclo completo de un incidente |

**Usar correo si** se necesita detectar incidentes sin estar mirando el dashboard, o registrar la línea de tiempo de
un incidente (los correos `FIRING` y `RESOLVED` tienen la hora exacta, útil para un postmortem).
**No usarlo si** es un clúster de pruebas, no hay una cuenta de correo dedicada o no se quiere publicar la dirección.

La decisión es **por clúster** y **reversible**: se cambia con un `kubectl apply`, sin reinstalar el monitoreo.

## Cómo funciona

El monitoreo se configura con **capas** de valores de Helm. Helm las combina en orden y, si una clave se repite,
gana la última:

```
values.yaml           (base: Prometheus, Grafana, Alertmanager SIN envío)        ← siempre
   +
values-correo.yaml    (capa opcional: servidor SMTP, rutas, destinatario, Secret) ← solo con la variante con correo
   =
configuración final que Argo CD aplica
```

Las dos variantes de la Application solo se diferencian en la lista `valueFiles`:

| Archivo | `valueFiles` |
|---|---|
| `plataforma/monitoring.yaml` | `values.yaml` |
| `plataforma/monitoring-con-correo.yaml` | `values.yaml` + `values-correo.yaml` |

Las dos tienen el **mismo nombre** (`monitoring`). Por eso son excluyentes: `kubectl apply` de una **reemplaza** la
definición de la otra en Argo CD, que recalcula la configuración y actualiza Alertmanager. Prometheus, Grafana y sus
datos no se reinstalan.

**Por qué hacía falta separar el correo:** la configuración de correo le pide al operador montar el Secret
`alertmanager-smtp` en el pod de Alertmanager. Si esa configuración estuviera en la base y el Secret no existiera,
**Alertmanager no arrancaría**. Con la capa aparte, quien no usa correo no necesita ese Secret.

### Qué hace `values-correo.yaml`

| Parte | Función |
|---|---|
| `global.smtp_*` | Servidor `smtp.gmail.com:587` con TLS, remitente, usuario y **archivo** de la contraseña |
| `route.receiver: "null"` | Por defecto no se envía nada: las alertas propias del chart (por ejemplo `Watchdog`, siempre activa) no llenan el correo |
| `routes` con `servicio = "pqr-service"` | Solo las alertas de pqr-service van al correo |
| `group_by` · `group_wait: 30s` · `group_interval: 5m` · `repeat_interval: 4h` | Agrupan y limitan los correos |
| `send_resolved: true` | Correo también cuando el problema se resuelve |
| `alertmanagerSpec.secrets: [alertmanager-smtp]` | Monta el Secret en `/etc/alertmanager/secrets/alertmanager-smtp/`; la contraseña nunca aparece en la configuración |

## Pasos manuales

> [!IMPORTANT]
> **Una vez por clúster, en este orden:** contraseña → Secret → dirección en Git → aplicar la variante con correo.
> Si se aplica la variante con correo **sin** el Secret, Alertmanager no arranca.

### 1. Contraseña de aplicación de Gmail (una vez por cuenta)

Gmail no acepta la contraseña normal desde programas externos.

1. https://myaccount.google.com → **Seguridad** → la **Verificación en 2 pasos** debe estar activa.
2. Buscar **"Contraseñas de aplicaciones"** → nombre `alertmanager-pqr` → **Crear**.
3. Copiar la clave de 16 letras (sin espacios). Solo se muestra una vez.

Usar un correo personal o dedicado: los correos corporativos o universitarios suelen bloquear este acceso.

### 2. Secret `alertmanager-smtp` (una vez por clúster)

Confirmar el clúster de destino:

```bash
kubectl config current-context
```

Pedir la contraseña sin mostrarla (sintaxis de zsh; en bash: `read -s -p "…" SMTP_PASS`):

```bash
read -s "?Contraseña de aplicación de Gmail: " SMTP_PASS; echo
```

Confirmar que tiene 16 caracteres:

```bash
echo ${#SMTP_PASS}
```

Crear el Secret y borrar la variable:

```bash
kubectl create secret generic alertmanager-smtp -n monitoring --from-literal=password="$SMTP_PASS" && unset SMTP_PASS
```

### 3. Dirección de correo (una vez por repositorio)

En `monitoring/kube-prometheus-stack/values-correo.yaml`, reemplazar `TU_CORREO@gmail.com` (3 veces), hacer commit
y push. Todos los clústeres con correo usan esta dirección.

Comprobar que no quedó ningún marcador:

```bash
grep -n "TU_CORREO" monitoring/kube-prometheus-stack/values-correo.yaml
```

### 4. Cambiar a la variante con correo

```bash
kubectl apply -f plataforma/monitoring-con-correo.yaml
```

## Verificar

Configuración cargada sin errores (esperado `Completed loading of configuration file`):

```bash
kubectl logs -n monitoring alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager --tail=15
```

Archivos de valores que usa la Application (deben ser dos):

```bash
kubectl get application monitoring -n argocd -o jsonpath='{.spec.sources[0].helm.valueFiles}'; echo
```

Enviar una alerta de prueba (con el túnel a Alertmanager abierto en el puerto 9093):

```bash
curl -s -X POST http://localhost:9093/api/v2/alerts -H "Content-Type: application/json" -d '[{"labels":{"alertname":"PruebaDeCorreo","servicio":"pqr-service","namespace":"pqr-dev","severity":"warning"},"annotations":{"summary":"Alerta de prueba del envío por correo"}}]'
```

En ~30 s llega `[FIRING:1] PruebaDeCorreo` y, unos minutos después, `[RESOLVED]`. Revisar spam.

Prueba con una alerta real: [flujo completo](../flujo-completo.md#prueba-de-incidente-caída-de-dev).

## Volver a la variante sin correo

```bash
kubectl apply -f plataforma/monitoring.yaml
```

El Secret puede quedarse (no estorba) o borrarse:

```bash
kubectl delete secret -n monitoring alertmanager-smtp
```

## Problemas conocidos

| Error en el log de Alertmanager | Causa | Solución |
|---|---|---|
| `535 … Username and Password not accepted` | No es una contraseña de aplicación, o se copió con espacios | Crear otra, borrar el Secret y repetir el paso 2 |
| `no such file or directory` en `…/alertmanager-smtp/password` | Falta el Secret | Paso 2 |
| Pod de Alertmanager sin arrancar tras aplicar la variante con correo | Falta el Secret | Paso 2, o volver a la variante sin correo |
| Sin errores y sin correo | Filtro de spam | Revisar spam / promociones |

Ver también [P10](../problemas-y-soluciones.md) (`read -p` en zsh).

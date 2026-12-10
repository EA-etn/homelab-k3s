# 🔒 Un certificado HTTPS no se renueva

`CertificateExpiringSoon`, `CertificateNotReady`, `CertManagerMetricsAbsent` · 🟠 **aviso** (en silencio) · Regla: `platform/monitoring/certificates-alerts.yaml`

## ⚡ En 10 segundos

| | |
|---|---|
| 🌍 ¿La página está caída? | **No**: el certificado actual sigue valiendo |
| ⏱️ ¿Tengo que actuar ya? | **No**, hay margen de semanas (avisa con 21 días por delante) |
| 🔁 ¿Se arregla sola? | **No**: algo impide la renovación y hay que arreglarlo antes de que caduque |

Los certificados de Let's Encrypt duran 90 días y cert-manager los renueva cuando les quedan 30.
Si caducan, el navegador muestra un aviso de seguridad.

## 👉 Qué hacer

1. **Mira el error del último intento:**
   ```bash
   kubectl describe certificate -A | grep -A5 -i "message\|reason"
   kubectl describe challenge -A
   ```
2. **Busca el error en esta tabla:**
   | Error | Causa | Solución |
   |---|---|---|
   | `Authentication error` / `Invalid API token` | El token de Cloudflare caducó (dura 1 año) o se borró | Rótalo ([cómo](../tls.md#rotar-el-token-de-cloudflare-cada-año)) |
   | `zone not found` | Al token le falta `Zone · Read` o la zona `antoniocloud.dev` | Edita el token en Cloudflare |
   | `Waiting for DNS-01 challenge propagation` | El registro TXT aún no se ve | Espera unos minutos; si no avanza, borra en Cloudflare un `_acme-challenge` viejo |
   | `rateLimited` / `too many certificates` | Demasiados intentos | Espera unas horas |
3. **Si la alerta es `CertManagerMetricsAbsent`:** cert-manager está caído.
   `kubectl -n cert-manager get pods` y mira la Application `cert-manager` en ArgoCD.

## ✅ Cómo sé que está arreglado

`kubectl get certificate -A` muestra `READY True` en todos, y llega **✅ RESUELTO**.

<details>
<summary>🔎 Para investigar más</summary>

### Certificados del homelab
| Certificado | Namespace | Para qué |
|---|---|---|
| `lab-wildcard` (`*.lab.antoniocloud.dev`) | `kube-system` | Grafana y los servicios internos (solo VPN) |
| `demolab` (`demolab.antoniocloud.dev`) | `demo-api` | El origen de la página pública (Cloudflare *Full strict*) |

### La cadena que crea cert-manager
```bash
kubectl get certificaterequest,order,challenge -A
kubectl -n cert-manager logs deploy/cert-manager --tail=50
```

### Forzar una renovación (cuando la causa esté arreglada)
```bash
kubectl -n kube-system delete secret lab-wildcard-tls   # cert-manager lo vuelve a pedir al momento
kubectl -n kube-system get certificate lab-wildcard -w  # READY True en 1–2 min
```

</details>

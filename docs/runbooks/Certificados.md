# Certificados HTTPS (cert-manager)

Alertas: `CertificateExpiringSoon`, `CertificateNotReady`, `CertManagerMetricsAbsent` (severidad warning).

## Qué significa

El certificado `*.lab.antoniocloud.dev` (Grafana y los demás servicios internos) dura 90 días y
cert-manager lo renueva cuando le quedan 30. Si salta una de estas alertas, la renovación está
fallando o nadie la vigila. **No hay prisa inmediata**: el certificado actual sigue valiendo (se
avisa con 21 días de margen), pero hay que arreglarlo antes de que caduque.

## Impacto

Ninguno mientras no caduque. Si caduca, el navegador mostrará un aviso al abrir Grafana: el
servicio sigue funcionando, pero ya no es de confianza.

## Diagnóstico

```bash
# Estado del certificado y del último intento
kubectl -n kube-system get certificate lab-wildcard
kubectl -n kube-system describe certificate lab-wildcard

# La cadena que crea cert-manager: CertificateRequest → Order → Challenge
kubectl get certificaterequest,order,challenge -A
kubectl -n kube-system describe challenge    # aquí salen los errores de Cloudflare o de DNS

# cert-manager funcionando
kubectl -n cert-manager get pods
kubectl -n cert-manager logs deploy/cert-manager --tail=50
```

## Causas habituales

| Síntoma | Causa | Solución |
|---|---|---|
| `Authentication error` / `Invalid API token` en el Challenge | El token de Cloudflare caducó (dura 1 año) o se borró | Rotarlo ([tls.md](../tls.md#rotar-el-token-de-cloudflare-cada-año)) |
| `zone not found` / `could not find the zone` | Al token le falta `Zone · Read`, o no incluye `antoniocloud.dev` | Editar el token en Cloudflare |
| El Challenge espera en `Waiting for DNS-01 challenge propagation` | El registro TXT aún no se ve desde los DNS públicos | Esperar unos minutos; si no avanza, revisar en Cloudflare que no haya un `_acme-challenge` viejo |
| `CertManagerMetricsAbsent` | Pods de cert-manager caídos, o la Application `cert-manager` no está `Healthy` | `kubectl -n cert-manager get pods` y la Application en ArgoCD |
| `too many certificates` / `rateLimited` | Demasiados intentos contra Let's Encrypt | Esperar (los límites se renuevan en horas o días) y probar cambios con el emisor `letsencrypt-staging` |

## Forzar una renovación

Cuando la causa esté arreglada:

```bash
kubectl -n kube-system delete secret lab-wildcard-tls   # cert-manager lo vuelve a pedir al momento
kubectl -n kube-system get certificate lab-wildcard -w  # READY True en 1–2 min
```

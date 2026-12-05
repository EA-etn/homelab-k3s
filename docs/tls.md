# HTTPS con dominio propio (cert-manager + Let's Encrypt)

Grafana responde en **`https://grafana.lab.antoniocloud.dev`**, con un certificado válido de Let's
Encrypt, y **solo por la VPN**. El certificado se pide y se renueva solo.

```
grafana.lab.antoniocloud.dev ──DNS de Cloudflare──► 10.10.0.2 (la Pi en la VPN, IP privada)
   └─ solo con wg0 encendida ─► Traefik (certificado *.lab) ─► middleware solo-VPN ─► Grafana
```

## Las piezas

| Pieza | Dónde | Qué hace |
|---|---|---|
| Registro `*.lab` → `10.10.0.2` | Cloudflare, **nube gris** (*DNS only*) | Todo `algo.lab.antoniocloud.dev` lleva a la Pi por la VPN. Desde internet no lleva a ninguna parte |
| cert-manager (chart v1.21.3) | `apps/cert-manager.yaml` | Pide y renueva los certificados |
| ClusterIssuers `letsencrypt-staging` y `letsencrypt-prod` | `platform/certificates/` | Cómo pedirlos: ACME con el reto DNS-01 en Cloudflare |
| Certificado `*.lab.antoniocloud.dev` | `platform/certificates/lab-wildcard.yaml` (`kube-system`) | Uno solo para todos los servicios internos |
| TLSStore `default` de Traefik | El mismo archivo | Traefik sirve ese certificado a cualquier Ingress con `tls` y sin `secretName` |
| Secret `cert-manager/cloudflare-api-token` | Rol `cluster_secrets`, desde el vault | El token con el que cert-manager crea el registro del reto |
| `/etc/hosts` del portátil | Rol `workstation` | `grafana.lab.antoniocloud.dev` → `10.10.0.2`, por si el router de casa filtra respuestas DNS con IPs privadas (protección contra *DNS rebinding*) |

## Por qué así

- **Let's Encrypt y no autofirmado:** el cifrado es el mismo, pero el navegador confía en él sin
  instalar nada en cada dispositivo y sin acostumbrarse a ignorar el aviso de certificado.
- **DNS-01 y no HTTP-01:** HTTP-01 exige que Let's Encrypt llegue al servicio desde internet, y
  Grafana solo se ve por la VPN. Con DNS-01, cert-manager publica un registro TXT temporal
  (`_acme-challenge.lab.antoniocloud.dev`) y lo borra al terminar. Es además el único reto que
  permite certificados comodín.
- **Comodín `*.lab`:** un servicio nuevo no necesita ni registro DNS ni certificado nuevos, y en los
  registros públicos de certificados (*Certificate Transparency*) solo aparece `*.lab`, no la lista
  de servicios.
- **Nube gris:** con la naranja, Cloudflare haría de intermediario e intentaría conectar con
  `10.10.0.2`, una IP privada a la que no llega. Los certificados de Cloudflare (Universal SSL,
  Origin CA) solo sirven con la naranja.
- **Token mínimo:** solo `DNS · Edit` y `Zone · Read`, solo en `antoniocloud.dev`, y caduca en un
  año. Si se filtrara, lo peor sería que alguien cambie registros de ese dominio.

## Comprobar

```bash
kubectl get clusterissuer                          # los dos READY True
kubectl -n kube-system get certificate lab-wildcard  # READY True
curl -sI https://grafana.lab.antoniocloud.dev | head -1                       # HTTP/2 302 (login), por la VPN
curl -s -o /dev/null -w '%{http_code}\n' -k --resolve grafana.lab.antoniocloud.dev:443:216.45.53.36 \
  https://grafana.lab.antoniocloud.dev                                        # 403 desde fuera de la VPN
```

Si el certificado no sale `READY`, cert-manager cuenta por qué en la cadena de recursos que crea:

```bash
kubectl -n kube-system describe certificate lab-wildcard
kubectl get certificaterequest,order,challenge -A
kubectl -n kube-system describe challenge      # aquí salen los errores de Cloudflare o de DNS
```

## Alertas

Si una renovación falla, Telegram avisa con semanas de margen (`platform/monitoring/certificates-alerts.yaml`,
runbook [Certificados](runbooks/Certificados.md)):

| Alerta | Cuándo |
|---|---|
| `CertificateExpiringSoon` | Quedan menos de 21 días (debía renovarse a los 30) |
| `CertificateNotReady` | El certificado lleva 1 hora sin estar listo |
| `CertManagerMetricsAbsent` | cert-manager no envía métricas: nadie vigila las renovaciones |

## Rotar el token de Cloudflare (cada año)

1. Cloudflare → *Profile* → *API Tokens*: crear uno nuevo con los mismos permisos y borrar el viejo.
2. `EDITOR=nano ansible-vault edit group_vars/all/vault.yml` → `vault_cloudflare_api_token`.
3. `ansible-playbook site.yml --ask-become-pass --ask-vault-pass`: actualiza el Secret.

El certificado ya emitido sigue valiendo; el token solo hace falta para renovarlo.

## Añadir otro servicio interno

Un Ingress con el host `<nombre>.lab.antoniocloud.dev`, una sección `tls` con ese host (sin
`secretName`) y el middleware de solo VPN. Nada en Cloudflare.

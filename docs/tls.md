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

## demo-api pública: `demolab.antoniocloud.dev`

La demo se ve desde cualquier sitio, pero **siempre a través de Cloudflare**:

```
visitante ──HTTPS──► Cloudflare (nube naranja) ──HTTPS──► vps-lab (Traefik) ──► demo-api
```

| Pieza | Dónde | Qué hace |
|---|---|---|
| Registro `demolab` → IP de `vps-lab` | Cloudflare, **nube naranja** (*Proxied*) | El DNS responde con IPs de Cloudflare: nadie ve la IP de la VPS |
| Modo SSL/TLS **Full (strict)** | Cloudflare (toda la zona) | Cloudflare → VPS también cifrado, y comprueba que el certificado del origen es válido |
| Certificado `demolab.antoniocloud.dev` | `platform/demo-api-public/demolab.yaml` (`demo-api`) | El del origen, de Let's Encrypt por DNS-01. El que ve el visitante es el de Cloudflare |
| Middleware `solo-cloudflare` | `platform/demo-api-public/middlewares.yaml` | Traefik solo acepta conexiones desde los rangos de Cloudflare: directo a la IP, **403** |
| Middleware `solo-vpn` | El mismo archivo, aplicado al Ingress del chart desde `apps/demo-api.yaml` | `demo-api.home.arpa` ya no responde desde internet, solo por la VPN |

El filtro está en Traefik y no en `ufw`: k3s reenvía el tráfico de los Ingress a los pods con sus
propias reglas de iptables, y las de entrada de `ufw` no lo controlan de forma fiable.

Para que Traefik vea la IP real de quien conecta hacen falta dos cosas, las dos en
`platform/traefik/helmchartconfig.yaml`: `externalTrafficPolicy: Local` y la IP pública de `vps-lab`
en `externalIPs`. kube-proxy solo conserva el origen para las IPs que conoce como entrada del Service;
sin la pública, ese tráfico lo atendía el svclb de ServiceLB, que cambia el origen por una IP del
clúster (`10.42.x`), y el filtro daba 403 también a Cloudflare. Se ve en
`kubectl -n kube-system get svc traefik` (`EXTERNAL-IP` incluye `216.45.53.36`).

No se usa `node-external-ip` en el nodo (se probó): ServiceLB pasa a anunciar **solo** las IPs
públicas, quitaría la `10.10.0.2` de la Pi y Grafana por la VPN daría 403.

**Consecuencias:**

- Todo lo público en `vps-lab` tiene que ir por Cloudflare (nube naranja). Lo interno, por la VPN.
- Si Cloudflare publica rangos nuevos (pasa poco), las visitas que entren por ellos recibirían 403
  hasta actualizar la lista: `curl -s https://www.cloudflare.com/ips-v4`.
- Si Cloudflare cae, la demo no se ve. Para una demo es aceptable.
- Para depurar, se entra por la VPN (`demo-api.home.arpa`), no por la IP pública.

```bash
curl -sI https://demolab.antoniocloud.dev | grep -iE '^HTTP|^server'   # 200 · server: cloudflare
curl -s -o /dev/null -w '%{http_code}\n' -k --resolve demolab.antoniocloud.dev:443:216.45.53.36 \
  https://demolab.antoniocloud.dev                                       # 403: directo a la VPS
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

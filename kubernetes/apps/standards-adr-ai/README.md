# standards-adr-ai

Standards workbench at https://standards.snyderhomelab.com. On the LAN, split DNS
sends it straight to the gateway. From outside, it goes through a Pangolin resource
with auth ON: target `https://homelab-istio.istio-ingress.svc.cluster.local:443`,
TLS Server Name `standards.snyderhomelab.com`.
The app comes from github.com/snyderjk/standards-adr-ai (private). Its image
is built by that repo's CI.

```
browser -> gateway -> Service :80 -> pod
                                     ├─ oauth2-proxy :4180  (GitHub sign-in, snyderjk only)
                                     └─ app 127.0.0.1:8765  (loopback: reachable only through the proxy)
app -> Ollama on the desktop 10.17.1.10:11434 (local model), openrouter.ai (hosted model)
```

## One-time setup

### 1. GitHub OAuth app

Go to GitHub → Settings → Developer settings → OAuth Apps → New OAuth App:

- Homepage URL: `https://standards.snyderhomelab.com`
- Authorization callback URL: `https://standards.snyderhomelab.com/oauth2/callback`

Copy the client ID and generate a client secret.

### 2. Vault

```sh
# OAuth app + a cookie-signing secret (32 random bytes, URL-safe base64)
vault kv put secret/standards-adr-ai/oauth \
  client_id=<client id> \
  client_secret=- \
  cookie_secret="$(python3 -c 'import os,base64;print(base64.urlsafe_b64encode(os.urandom(32)).decode())')"
# (paste the client secret, then Ctrl-D)

# OpenRouter key from the desktop's key file, without echoing it
tr -d '\n' < ~/.config/standards-adr-ai/openrouter.key | \
  vault kv put secret/standards-adr-ai/openrouter api_key=-
```

The image pull reuses `secret/cloud-cost-estimator/ghcr`.

### 3. Data

The register and analysis results are built on the desktop. After the pod is
running, copy them into the volume. Run this again after every rebuild of the
register or the analysis:

```sh
cd ~/Repos/standards-adr-ai && scripts/push-data.sh
```

### 4. Desktop Ollama (recommended)

Ollama on the desktop is published on 0.0.0.0 by Docker, which bypasses ufw.
These rules limit it to the cluster nodes. The desktop itself keeps access
over localhost.

```sh
sudo iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdstport 11434 -j DROP
sudo iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdstport 11434 -s 10.77.1.0/24 -j ACCEPT
```

These rules are lost on reboot unless saved (`iptables-persistent`, or a
systemd unit).

## Notes

- Keep the GitHub sign-in even with Pangolin auth on. LAN requests skip
  Pangolin, so the proxy is the only thing protecting the app (and the
  OpenRouter key) there.

- The hosted model is allowed only for loopback requests, which here means
  requests that came through the proxy after GitHub sign-in. The person must
  also tick "my question contains only public information".
- Model calls go to `/data/llm-log/` on the volume (Retain). Hosted calls are
  logged with their full prompt and response.
- Chat on the local model fails with a clear message while the desktop is off.
  Every other page keeps working.

# standards-adr-ai

Standards workbench at https://standards.snyderhomelab.com. The app comes from
github.com/snyderjk/standards-adr-ai (private). Its image is built by that
repo's CI.

```
LAN/VPN:  browser -> split DNS -> gateway -> Service :80 -> app :8765    (no login)
Public:   browser -> Pangolin (SSO ON) -> newt -> gateway -> ...
app -> Ollama on the desktop 10.17.1.10:11434 (local model), openrouter.ai (hosted model)
```

The app has no login. Anyone on the LAN or VPN can use it, including the
hosted model (`SADR_REMOTE_CHAT=any`), which spends OpenRouter credit. Each
hosted call's client address is recorded in the audit log. Consider a credit
limit on the OpenRouter key.

## One-time setup

### 1. Vault

The OpenRouter key, piped from the desktop's key file so it is never shown:

```sh
tr -d '\n' < ~/.config/standards-adr-ai/openrouter.key | \
  vault kv put secret/standards-adr-ai/openrouter api_key=-
```

The image pull reuses `secret/cloud-cost-estimator/ghcr`.

### 2. Pangolin resource (public access)

- Hostname: `standards.snyderhomelab.com`
- Target: `https://homelab-istio.istio-ingress.svc.cluster.local:443`, with
  TLS Server Name `standards.snyderhomelab.com`
- SSO: on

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

- Model calls go to `/data/llm-log/` on the volume (Retain). Hosted calls are
  logged with their full prompt and response.
- Chat on the local model fails with a clear message while the desktop is off.
  Every other page keeps working.

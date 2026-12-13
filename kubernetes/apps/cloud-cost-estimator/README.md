# cloud-cost-estimator

[Cloud Cost Estimator](https://github.com/snyderjk/cloud-cost-estimator) at
`https://estimator.snyderhomelab.com`, LAN/VPN only.

- **api** (2 replicas): the API, which also serves the web app.
- **seed** (Argo Sync hook, every sync): runs migrations and loads `seed/`. It's idempotent.
- **pricesync** (CronJob, 03:00 Central): syncs list prices nightly.

One image runs all three: `ghcr.io/snyderjk/cloud-cost-estimator`, built by that repo's CI on every push to `main`.

**No sign-in yet.** Until the app's Phase 7 (Entra sign-in), `AUTH_DISABLED=true` makes every request a dev user with all roles. Keep it off the internet: no Pangolin resource.

## Data

The database is `estimator` on the shared `databases/pg-main` cluster, owned by the managed role `estimator`. See `infrastructure/databases/estimator.yaml` and the `managed.roles` block in `pg-main.yaml`. It's backed up with pg-main to S3.

## One-time setup (before the first sync)

Use the local `vault` CLI. `~/.zshrc` sets `VAULT_ADDR=https://vault.snyderhomelab.com` and `alias v=vault`. Values go in over stdin (`key=-`), so they stay out of argv and shell history. `kv put` takes only one `-` key, so the multi-key secret uses `put` first and then `patch`.

```bash
vault login -method=userpass username=YOURNAME   # prompts; token cached in ~/.vault-token

# 1. Database role password (generated; databases/ and this app both read it).
openssl rand -base64 32 | tr -d '/+=\n' | vault kv put secret/cloud-cost-estimator/db password=-

# 2. Pricing credentials, read-only. AWS: an IAM user with only
#    pricing:GetProducts, pricing:DescribeServices and pricing:GetAttributeValues.
#    GCP: an API key restricted to the Cloud Billing API.
#    (read -rs "S?prompt" is zsh: a hidden prompt.)
read -rs "S?aws_access_key_id: ";     echo; printf %s "$S" | vault kv put   secret/cloud-cost-estimator/pricing aws_access_key_id=-
read -rs "S?aws_secret_access_key: "; echo; printf %s "$S" | vault kv patch secret/cloud-cost-estimator/pricing aws_secret_access_key=-
read -rs "S?gcp_api_key: ";           echo; printf %s "$S" | vault kv patch secret/cloud-cost-estimator/pricing gcp_api_key=-

# 3. GHCR pull token: a classic PAT with read:packages only
#    (https://github.com/settings/tokens/new?scopes=read:packages).
read -rs "S?ghcr token: "; echo; printf %s "$S" | vault kv put secret/cloud-cost-estimator/ghcr username=snyderjk token=-
unset S

# Check (key names only, no values):
vault kv get -format=json secret/cloud-cost-estimator/pricing | jq -r '.data.data | keys[]'
```

Or use the UI at https://vault.snyderhomelab.com: KV `secret`, paths `cloud-cost-estimator/{db,pricing,ghcr}`, with the key names above.

Add a split-DNS record for `estimator.snyderhomelab.com` pointing at the gateway, the same as the other apps.

## Deploying a new version

CI pushes `sha-<short commit>` for each commit on `main`. To deploy one, set `images[0].newTag` in `kustomization.yaml` to that tag and merge. The seed hook migrates first, then the API rolls.

## Checks

```bash
kubectl -n cloud-cost-estimator get pods,jobs,cronjobs,externalsecrets
kubectl -n cloud-cost-estimator logs job/seed
kubectl -n cloud-cost-estimator create job --from=cronjob/pricesync pricesync-now   # run a sync now
kubectl -n databases get database estimator
```

## Monitoring

- **Metrics:** the API serves `/metrics` on port 8081 (Service port `metrics`, not on the HTTPRoute), scraped by `servicemonitor.yaml`. Request latency is labelled by route, and each provider's latest sync is labelled by provider and region type. The CronJob can't be scraped, so `pricesync` writes each run to the `sync_runs` table and the API serves it.
- **Dashboard:** Grafana, "Cloud Cost Estimator" (`dashboard.yaml`): sync age and status, duration, prices fetched, changed and flagged cells, API latency and errors, and logs.
- **Alerts** (`infrastructure/kube-prometheus-stack/config/cloud-cost-estimator-rules.yaml`, to Pushover): `EstimatorPriceSyncStale` fires when a provider hasn't synced successfully in 26 hours. `EstimatorSyncMetricsDown` fires when the API can't read `sync_runs`.

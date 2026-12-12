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

Log in and define `v` as in `infrastructure/vault/README.md` ("Using it from an app"). Every value goes in over stdin (`key=-`), so it stays out of argv and shell history. `kv put` takes only one `-` key, so the multi-key secrets use `put` first and `patch` for the rest.

```bash
# 1. Database role password (generated; databases/ and this app both read it).
openssl rand -base64 32 | tr -d '/+=\n' | v kv put secret/cloud-cost-estimator/db password=-

# 2. Pricing credentials, read-only. AWS: an IAM user with only
#    pricing:GetProducts, pricing:DescribeServices and pricing:GetAttributeValues.
#    GCP: an API key restricted to the Cloud Billing API.
ask() { printf '%s: ' "$1"; stty -echo; read -r S; stty echo; echo; }
ask aws_access_key_id;     printf %s "$S" | v kv put   secret/cloud-cost-estimator/pricing aws_access_key_id=-
ask aws_secret_access_key; printf %s "$S" | v kv patch secret/cloud-cost-estimator/pricing aws_secret_access_key=-
ask gcp_api_key;           printf %s "$S" | v kv patch secret/cloud-cost-estimator/pricing gcp_api_key=-; unset S

# 3. GHCR pull token: a classic PAT with read:packages only
#    (https://github.com/settings/tokens/new?scopes=read:packages).
ask token; printf %s "$S" | v kv put secret/cloud-cost-estimator/ghcr username=snyderjk token=-; unset S

# Check: lists the keys (values are masked only in the UI, so don't paste this output anywhere).
v kv metadata get secret/cloud-cost-estimator/pricing >/dev/null && echo pricing ok
```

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

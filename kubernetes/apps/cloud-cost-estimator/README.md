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

Run these in Vault (KV v2 at `secret/`):

```bash
# 1. Database role password. databases/ and this app both read it.
vault kv put secret/cloud-cost-estimator/db password="$(openssl rand -base64 32 | tr -d '/+=')"

# 2. Pricing credentials, read-only. AWS: an IAM user with only
#    pricing:GetProducts, pricing:DescribeServices and pricing:GetAttributeValues.
#    GCP: an API key restricted to the Cloud Billing API.
vault kv put secret/cloud-cost-estimator/pricing \
  aws_access_key_id=... aws_secret_access_key=... gcp_api_key=...

# 3. GHCR pull token: a classic PAT with read:packages only.
vault kv put secret/cloud-cost-estimator/ghcr username=snyderjk token=ghp_...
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

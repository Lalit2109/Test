# Runbook: Provision SonarQube on Azure

Target topology: SonarQube Developer Edition (or higher) on Azure Container Apps, Postgres Flexible Server, both inside a private VNet, fronted by Application Gateway / Front Door.

## Prereqs

- Existing VNet with two delegated subnets: `snet-aca` (for ACA env) and `snet-pg` (delegated to Postgres flexible server).
- Log Analytics workspace.
- Private DNS zone `privatelink.postgres.database.azure.com` linked to the VNet.
- Azure Key Vault for secrets.
- Azure CLI logged in, correct subscription selected.

## Deploy

```bash
export RG=rg-platform-sonarqube-prd
export LOCATION=westeurope
export VNET_ID=/subscriptions/<sub>/resourceGroups/rg-platform-net/providers/Microsoft.Network/virtualNetworks/vnet-platform
export LA_ID=/subscriptions/<sub>/resourceGroups/rg-platform-obs/providers/Microsoft.OperationalInsights/workspaces/log-platform
export PG_DNS_ZONE_ID=/subscriptions/<sub>/resourceGroups/rg-platform-net/providers/Microsoft.Network/privateDnsZones/privatelink.postgres.database.azure.com
export KV_NAME=kv-platform-prd

bash infra/sonarqube/deploy.sh
```

## Post-deploy bootstrap

1. SSH/jumphost to the VNet, open `https://<sonarFqdn>` from output.
2. Log in as `admin`/`admin`, immediately reset password.
3. Generate an admin token: User > My Account > Security > Generate token (name: `platform-bootstrap`, type: User token). Store in Key Vault as `sonarqube-admin-token`.
4. Install plugins: Administration > Marketplace > install `Community Branch Plugin`-equivalents if on Community (skip if Developer+), `OWASP Dependency-Check`, `Findbugs/SpotBugs`.
5. Configure Azure DevOps ALM:
   - Administration > Configuration > ALM Integrations > Azure DevOps > Add
   - URL: `https://dev.azure.com/<org>`
   - PAT: from a service principal user, scope `Code (read)`, `Code (status)`, `Pull request thread (read & write)`.
6. Apply platform quality gate:
   ```bash
   export SONAR_HOST_URL=https://<sonarFqdn>
   export SONAR_TOKEN=<admin-token-from-step-3>
   bash scripts/apply-sonar-quality-gate.sh policies/sonar-quality-gate.json
   ```
7. In Azure DevOps: Project settings > Service connections > New > SonarQube. Name MUST be `sonarqube-prod` (this matches `variables/sonarqube.yml`).

## Operations

- **Upgrades**: change `sonarImage` parameter, redeploy. The container restarts; DB migrates automatically.
- **Backups**: Postgres Flexible Server has automatic daily backups (14 days retention). Long-term: configure geo-redundant backup if cross-region DR needed.
- **Scale**: bump `cpu`/`memory` in `main.bicep` if analysis queue grows. For >200 concurrent analyses, move to Enterprise Edition + horizontal CE workers.
- **Monitoring**: container logs flow to Log Analytics. Alert on `SonarQube is up` health endpoint via Azure Monitor.

## Licensing

Developer Edition: roughly $150–$1500/yr per LOC band. Required for:
- Branch analysis (every feature/PR branch gets its own quality gate report)
- PR decoration in Azure DevOps (inline comments)
- Cross-project portfolio view

Community Edition is free but **does not support branch/PR analysis**; not viable at 350 repos.

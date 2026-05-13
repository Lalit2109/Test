#!/usr/bin/env bash
# One-shot SonarQube provisioning for Azure.
# Prereqs: az login, target subscription set, existing VNet + Log Analytics + Postgres private DNS zone.
set -euo pipefail

RG="${RG:-rg-platform-sonarqube-prd}"
LOCATION="${LOCATION:-westeurope}"
VNET_ID="${VNET_ID:?VNet resource id required}"
LA_ID="${LA_ID:?Log Analytics workspace id required}"
PG_DNS_ZONE_ID="${PG_DNS_ZONE_ID:?Postgres private DNS zone id required}"
KV_NAME="${KV_NAME:-kv-platform-prd}"

if ! az group show -n "$RG" >/dev/null 2>&1; then
  az group create -n "$RG" -l "$LOCATION" >/dev/null
fi

DB_PASSWORD=$(az keyvault secret show --vault-name "$KV_NAME" --name sonarqube-db-password --query value -o tsv 2>/dev/null || true)
if [[ -z "$DB_PASSWORD" ]]; then
  DB_PASSWORD=$(openssl rand -base64 32 | tr -d '/+=' | head -c 28)A1!
  az keyvault secret set --vault-name "$KV_NAME" --name sonarqube-db-password --value "$DB_PASSWORD" >/dev/null
  echo "Generated and stored DB password in $KV_NAME/sonarqube-db-password"
fi

az deployment group create \
  --resource-group "$RG" \
  --template-file "$(dirname "$0")/main.bicep" \
  --parameters \
      vnetId="$VNET_ID" \
      logAnalyticsWorkspaceId="$LA_ID" \
      postgresPrivateDnsZoneId="$PG_DNS_ZONE_ID" \
      dbAdminPassword="$DB_PASSWORD" \
  --query 'properties.outputs' -o jsonc

echo
echo "Next: bootstrap admin, install ALM (Azure DevOps), apply quality gate:"
echo "  SONAR_HOST_URL=<from output> SONAR_TOKEN=<admin-token> ./scripts/apply-sonar-quality-gate.sh"

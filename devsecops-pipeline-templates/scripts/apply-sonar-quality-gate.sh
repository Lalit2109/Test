#!/usr/bin/env bash
# Apply the platform quality gate to SonarQube via REST API.
# Requires: SONAR_HOST_URL, SONAR_TOKEN (admin), jq, curl.
set -euo pipefail

POLICY_FILE="${1:-policies/sonar-quality-gate.json}"
: "${SONAR_HOST_URL:?must be set}"
: "${SONAR_TOKEN:?must be set}"

[[ -f "$POLICY_FILE" ]] || { echo "Policy file not found: $POLICY_FILE" >&2; exit 1; }

GATE_NAME=$(jq -r .name "$POLICY_FILE")
echo "Ensuring quality gate '$GATE_NAME' on $SONAR_HOST_URL"

api() {
  local method="$1"; shift
  curl -fsS -u "$SONAR_TOKEN:" -X "$method" "$SONAR_HOST_URL$@"
}

list=$(api GET "/api/qualitygates/list")
gate_id=$(echo "$list" | jq -r --arg n "$GATE_NAME" '.qualitygates[]? | select(.name==$n) | .id // empty')

if [[ -z "$gate_id" ]]; then
  echo "Creating quality gate"
  gate_id=$(api POST "/api/qualitygates/create" --data-urlencode "name=$GATE_NAME" | jq -r .id)
fi
echo "Gate id: $gate_id"

existing=$(api GET "/api/qualitygates/show?id=$gate_id" | jq -c '.conditions // []')
echo "$existing" | jq -r '.[] | .id' | while read -r cid; do
  [[ -n "$cid" ]] && api POST "/api/qualitygates/delete_condition" --data-urlencode "id=$cid" >/dev/null
done

jq -c '.conditions[]' "$POLICY_FILE" | while read -r cond; do
  metric=$(echo "$cond" | jq -r .metric)
  op=$(echo    "$cond" | jq -r .op)
  err=$(echo   "$cond" | jq -r .error)
  api POST "/api/qualitygates/create_condition" \
    --data-urlencode "gateId=$gate_id" \
    --data-urlencode "metric=$metric" \
    --data-urlencode "op=$op" \
    --data-urlencode "error=$err" >/dev/null
  echo "  + condition $metric $op $err"
done

if [[ "$(jq -r .isDefault "$POLICY_FILE")" == "true" ]]; then
  api POST "/api/qualitygates/set_as_default" --data-urlencode "id=$gate_id" >/dev/null
  echo "Set as default"
fi

echo "Done."

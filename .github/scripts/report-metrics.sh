#!/bin/bash
# Publie des métriques dans la supervision. Le mot de passe vient de Vault, où le pipeline s'authentifie
# avec son jeton OIDC GitHub : aucun secret statique n'est enregistré dans le dépôt.
# Usage : report-metrics.sh GROUPE < métriques
set -euo pipefail

jwt=$(curl -sSf -H "Authorization: Bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
  "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=vault-secureiac" | jq -r .value)
echo "::add-mask::$jwt"
token=$(jq -n --arg jwt "$jwt" '{role: "pipeline", jwt: $jwt}' |
  curl -sSf "https://$PUBLIC_FQDN/v1/auth/github/login" --data @- | jq -r .auth.client_token)
echo "::add-mask::$token"
login=$(curl -sSf -H "X-Vault-Token: $token" "https://$PUBLIC_FQDN/v1/kv/data/pipeline/metrics" |
  jq -r '.data.data | "\(.username):\(.password)"')
echo "::add-mask::${login#*:}"
curl -sSf --config <(echo "user = \"$login\"") --data-binary @- "https://$PUBLIC_FQDN/push/metrics/job/$1"
[ -z "${ALERTS_FILE:-}" ] ||
  curl -sSf --config <(echo "user = \"$login\"") "https://$PUBLIC_FQDN/alerts/api/v2/alerts?active=true" -o "$ALERTS_FILE"

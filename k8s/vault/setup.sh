#!/bin/bash
# Initialise et configure Vault. Peut être relancé sans risque.
# Variables attendues : KEY_VAULT, TENANT_ID, APP_IDENTITY_ID, REPOSITORY_ID
set -euo pipefail
cd "$(dirname "$0")"

kubectl() { k3s kubectl "$@"; }
random() { openssl rand -hex 24; }

# Exécute un script dans le pod Vault. Le jeton passe par l'entrée standard, jamais par la ligne de commande.
in_vault() {
  { printf 'export VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=%q\nset -eu\n' "${TOKEN:-}"; cat; } |
    kubectl -n vault exec -i vault-0 -c vault -- sh -s
}

azure_token() {
  curl -sf -H Metadata:true "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net" |
    jq -r .access_token
}
key_vault() { # MÉTHODE SECRET [corps sur l'entrée standard]
  curl -sf -X "$1" -H @<(echo "Authorization: Bearer $(azure_token)") -H 'Content-Type: application/json' \
    "https://$KEY_VAULT.vault.azure.net/secrets/$2?api-version=7.4" "${@:3}"
}

echo "Attente de Vault"
for _ in $(seq 60); do
  phase=$(kubectl -n vault get pod vault-0 -o jsonpath='{.status.phase}' 2>/dev/null || true)
  [ "$phase" = Running ] && break
  sleep 5
done
[ "$phase" = Running ]

status=""
for _ in $(seq 24); do
  status=$(echo 'vault status -format=json || true' | in_vault 2>/dev/null || true)
  jq -e .version >/dev/null 2>&1 <<<"$status" && break
  sleep 5
done

root=false
if [ "$(jq -r .initialized <<<"$status")" = false ]; then
  echo "Initialisation"
  init=$(echo 'vault operator init -format=json -recovery-shares=3 -recovery-threshold=2' | in_vault)
  # Les clés de récupération rejoignent le coffre Azure ; elles ne touchent jamais le disque.
  jq '{value: (.recovery_keys_b64 | tojson), contentType: "application/json"}' <<<"$init" |
    key_vault PUT vault-recovery-keys --data @- >/dev/null
  TOKEN=$(jq -r .root_token <<<"$init")
  root=true
  unset init
else
  jwt=$(kubectl -n vault create token vault-configurator --duration=10m)
  TOKEN=$(echo "vault write -field=token auth/kubernetes/login role=configurator jwt=$jwt" | in_vault)
fi

for _ in $(seq 24); do
  echo 'vault status >/dev/null' | in_vault 2>/dev/null && break
  sleep 5
done

echo "Moteurs et méthodes d'authentification"
kubectl -n vault create serviceaccount vault-configurator --dry-run=client -o yaml | kubectl apply -f - >/dev/null
for policy in core-api portal pipeline configurator; do
  { echo "vault policy write $policy - <<'POLICY' >/dev/null"; cat "$policy.hcl"; echo POLICY; } | in_vault
done
in_vault <<EOF
mounts=\$(vault secrets list); auths=\$(vault auth list); audits=\$(vault audit list 2>/dev/null || true)
has() { printf '%s\n' "\$1" | grep -q "^\$2/"; }
has "\$audits" file || vault audit enable file file_path=/vault/audit/audit.log
has "\$mounts" kv || vault secrets enable -path=kv kv-v2
has "\$mounts" database || vault secrets enable database
has "\$auths" kubernetes || vault auth enable kubernetes
has "\$auths" azure || vault auth enable -path=azure jwt
has "\$auths" github || vault auth enable -path=github jwt

vault write auth/kubernetes/config kubernetes_host=https://kubernetes.default.svc >/dev/null
vault write auth/kubernetes/role/configurator bound_service_account_names=vault-configurator \
  bound_service_account_namespaces=vault token_policies=configurator token_ttl=10m >/dev/null
vault write auth/kubernetes/role/portal bound_service_account_names=portal \
  bound_service_account_namespaces=portal token_policies=portal token_ttl=1h >/dev/null

# Machine on-premise : reconnue par son identité Azure.
vault write auth/azure/config oidc_discovery_url="https://sts.windows.net/$TENANT_ID/" \
  bound_issuer="https://sts.windows.net/$TENANT_ID/" >/dev/null
vault write auth/azure/role/core-api - >/dev/null <<'JSON'
{"role_type": "jwt", "user_claim": "oid", "bound_audiences": ["https://management.azure.com/", "https://management.azure.com"],
 "bound_claims": {"oid": "$APP_IDENTITY_ID"}, "token_policies": ["core-api"], "token_ttl": "15m", "token_type": "batch"}
JSON

# Pipeline : reconnu par le jeton OIDC de GitHub, pour ce dépôt et sa branche principale seulement.
vault write auth/github/config oidc_discovery_url=https://token.actions.githubusercontent.com \
  bound_issuer=https://token.actions.githubusercontent.com >/dev/null
vault write auth/github/role/pipeline - >/dev/null <<'JSON'
{"role_type": "jwt", "user_claim": "repository", "bound_audiences": ["vault-secureiac"],
 "bound_claims": {"repository_id": "$REPOSITORY_ID", "ref": "refs/heads/main"},
 "token_policies": ["pipeline"], "token_ttl": "10m", "token_num_uses": 5}
JSON
EOF

echo "Jetons de la supervision"
if ! kubectl -n monitoring get secret pipeline-metrics >/dev/null 2>&1; then
  password=$(random)
  echo "vault kv put kv/pipeline/metrics username=pipeline password=$password >/dev/null" | in_vault
  kubectl -n monitoring create secret generic pipeline-metrics \
    --from-file=users=<(echo "pipeline:$(openssl passwd -apr1 -stdin <<<"$password")") >/dev/null
fi
if ! kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1; then
  password=$(random)
  echo "vault kv put kv/grafana username=admin password=$password >/dev/null" | in_vault
  kubectl -n monitoring create secret generic grafana-admin \
    --from-file=username=<(printf admin) --from-file=password=<(printf %s "$password") >/dev/null
fi

# connect NOM URL MOT_DE_PASSE RÔLE GROUPE : relie Vault à une base, puis change le mot de passe pour que
# Vault soit seul à le connaître.
connect() {
  if ! echo "vault read database/config/$1 >/dev/null 2>&1" | in_vault 2>/dev/null; then
    in_vault <<EOF
vault write database/config/$1 plugin_name=postgresql-database-plugin allowed_roles=$4 \
  connection_url='$2' username=vault_admin password='$3' password_authentication=scram-sha-256 >/dev/null
vault write -force database/rotate-root/$1 >/dev/null
EOF
    echo "Base $1 reliée, mot de passe initial remplacé"
  fi
  in_vault <<EOF
vault write database/roles/$4 - >/dev/null <<'JSON'
{"db_name": "$1", "default_ttl": "15m", "max_ttl": "1h",
 "creation_statements": ["CREATE ROLE \"{{name}}\" LOGIN PASSWORD '{{password}}' VALID UNTIL '{{expiration}}' IN ROLE $5;"],
 "revocation_statements": ["DROP ROLE IF EXISTS \"{{name}}\";"]}
JSON
EOF
}

if [ "${1:-}" = databases ]; then
  echo "Bases de données"
  connect corebank 'postgresql://{{username}}:{{password}}@10.20.20.4:5432/corebank?sslmode=require' \
    "$(key_vault GET postgres-bootstrap | jq -r .value)" core-api corebank_reader
  connect portal 'postgresql://{{username}}:{{password}}@portal-db.portal.svc:5432/portal?sslmode=disable' \
    "$(kubectl -n portal get secret portal-db-bootstrap -o jsonpath='{.data.vault-admin}' | base64 -d)" portal portal_writer
fi

if $root; then
  echo 'vault token revoke -self >/dev/null' | in_vault
  echo "Jeton root révoqué"
fi
echo "Vault est prêt"

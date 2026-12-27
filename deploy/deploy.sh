#!/bin/bash
# Configure les machines sans ouvrir SSH : chaque commande passe par l'API Azure et l'identité appelante.
# Usage : deploy/deploy.sh [fw k3s db app]    (toutes les machines par défaut)
set -euo pipefail
trap 'echo "Échec à la ligne $LINENO de deploy.sh" >&2' ERR
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

PROJECT=secureiac
REPO=$(git remote get-url origin)
REPO=${REPO%.git}
COMMIT=${COMMIT:-$(git rev-parse HEAD)}
MACHINES=("$@")
[ $# -gt 0 ] || MACHINES=(fw k3s db app)

resource_group() { [ "$1" = k3s ] && echo "rg-$PROJECT-cloud" || echo "rg-$PROJECT-onprem"; }

# run MACHINE VARIABLE=valeur... : exécute node.sh et échoue s'il échoue.
run() {
  local machine=$1 script output
  shift
  script=$(mktemp)
  # Sans cette première ligne, Azure exécute le script avec sh.
  { echo '#!/bin/bash'; printf 'export %q\n' "$@"; cat deploy/node.sh; } > "$script"
  # Azure n'accepte qu'une commande à la fois par machine : on attend la fin de la précédente.
  for _ in $(seq 60); do
    output=$(az vm run-command invoke --resource-group "$(resource_group "$machine")" --name "vm-$PROJECT-$machine" \
      --command-id RunShellScript --scripts "@$(cygpath -m "$script" 2>/dev/null || echo "$script")" \
      --query 'value[0].message' --output tsv 2>&1 | tr -d '\r') || true
    grep -q '(Conflict)' <<<"$output" || break
    sleep 10
  done
  rm -f "$script"
  printf '%s\n' "$output"
}

public_ip() { az network public-ip show --resource-group "rg-$PROJECT-$1" --name "pip-$1" --query "$2" --output tsv | tr -d '\r'; }
wireguard_key() {
  local output key
  output=$(run "$1" MODE=wireguard-key)
  key=$(sed -n 's/^PUBLIC_KEY=//p' <<<"$output")
  [ -n "$key" ] || { printf 'Clé VPN de %s introuvable :\n%s\n' "$1" "$output" >&2; return 1; }
  echo "$key"
}

echo "Lecture des paramètres"
cloud_ip=$(public_ip cloud ipAddress)
onprem_ip=$(public_ip onprem ipAddress)
fqdn=$(public_ip cloud dnsSettings.fqdn)
tenant_id=$(az account show --query tenantId --output tsv | tr -d '\r')
key_vault=$(az keyvault list --resource-group "rg-$PROJECT-mgmt" --query '[0].name' --output tsv | tr -d '\r')
app_identity=$(az identity show --resource-group "rg-$PROJECT-mgmt" --name "id-$PROJECT-vm-app" --query principalId --output tsv | tr -d '\r')
# Dans le pipeline, GitHub fournit cette valeur : son API anonyme y est vite limitée, car les runners partagent leurs adresses.
repository_id=${GITHUB_REPOSITORY_ID:-$(curl -sSf "https://api.github.com/repos/${REPO#https://github.com/}" | sed -nE '0,/"id"/s/.*"id": ([0-9]+).*/\1/p')}
[ -n "$repository_id" ] || { echo "Identifiant du dépôt introuvable" >&2; exit 1; }

peer_key_for_fw="" peer_key_for_k3s=""
for machine in "${MACHINES[@]}"; do
  case $machine in
    fw) peer_key_for_fw=$(wireguard_key k3s) ;;
    k3s) peer_key_for_k3s=$(wireguard_key fw) ;;
  esac
done

converge() {
  local machine=$1 peer_key="" peer_ip="" vars output
  [ "$machine" = fw ] && peer_key=$peer_key_for_fw peer_ip=$cloud_ip
  [ "$machine" = k3s ] && peer_key=$peer_key_for_k3s peer_ip=$onprem_ip

  vars=$(cat <<EOF
{"machine": "$machine", "peer_public_key": "$peer_key", "peer_public_ip": "$peer_ip", "public_fqdn": "$fqdn",
 "azure_tenant_id": "$tenant_id", "key_vault_name": "$key_vault", "app_identity_id": "$app_identity",
 "github_repository_id": "$repository_id"}
EOF
  )
  output=$(run "$machine" MODE=converge "REPO=$REPO" "COMMIT=$COMMIT" "VARS_B64=$(base64 -w0 <<<"$vars")")
  printf '== %s\n%s\n' "$machine" "$output"
  grep -q "^CONVERGED=$COMMIT" <<<"$output" || { echo "Échec de la configuration de $machine" >&2; return 1; }
}

wanted() { [[ " ${MACHINES[*]} " == *" $1 "* ]]; }

# Le pare-feu d'abord : il donne accès à Internet au site on-premise. Le cluster en dernier : Vault se connecte à la base.
if wanted fw; then converge fw; fi
jobs=()
for machine in db app; do
  if wanted "$machine"; then converge "$machine" & jobs+=($!); fi
done
for job in "${jobs[@]}"; do wait "$job"; done
if wanted k3s; then converge k3s; fi

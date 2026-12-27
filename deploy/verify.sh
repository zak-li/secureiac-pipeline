#!/bin/bash
# Vérifie l'infrastructure depuis Internet, comme le ferait un utilisateur ou un attaquant.
# Variable attendue : PUBLIC_FQDN. ONPREM_IP est facultative.
set -uo pipefail
failures=0
check() { # DESCRIPTION COMMANDE...
  if "${@:2}" >/dev/null 2>&1; then echo "OK     $1"; else echo "ÉCHEC  $1"; failures=$((failures + 1)); fi
}
closed() { ! timeout 4 bash -c "exec 3<>/dev/tcp/$1/$2"; }
status_is() { [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$2")" = "$1" ]; }
site=https://$PUBLIC_FQDN

check "Le portail répond en HTTPS avec un certificat valide" curl -sSf --retry 6 --retry-delay 10 --retry-all-errors "$site/"
check "Le portail lit le cœur bancaire par le VPN" bash -c "curl -s '$site/' | grep -q 'Compte courant'"
check "Le portail utilise un compte de base de données créé par Vault" bash -c "curl -s '$site/' | grep -q 'v-kubernet-portal'"
check "TLS 1.1 est refusé" bash -c "! curl -s --tls-max 1.1 '$site/'"
check "Les en-têtes de sécurité sont présents" bash -c "curl -sI '$site/' | grep -qi content-security-policy"
check "L'administration de Vault n'est pas exposée" bash -c "! curl -s '$site/v1/sys/health' | grep -q initialized"
check "La publication de métriques exige une authentification" status_is 401 "$site/push/metrics/job/test"
for port in 22 80 5432 6443 8200 30310 30820; do
  check "Le port $port du site cloud est fermé" closed "$PUBLIC_FQDN" "$port"
done
if [ -n "${ONPREM_IP:-}" ]; then
  for port in 22 443 5432 8080 9100; do
    check "Le port $port du site on-premise est fermé" closed "$ONPREM_IP" "$port"
  done
fi
[ "$failures" -eq 0 ] || { echo "$failures contrôle(s) en échec"; exit 1; }

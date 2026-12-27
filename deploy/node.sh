#!/bin/bash
# Exécuté sur chaque machine par « az vm run-command ». Variables attendues :
#   MODE   wireguard-key (affiche la clé publique) ou converge (applique la configuration)
#   REPO, COMMIT, VARS_B64   source du code et paramètres de la machine
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1 HOME=/root

apt_get() {
  local log
  log=$(apt-get -qq -o APT::Update::Error-Mode=any -o DPkg::Lock::Timeout=300 -o Dpkg::Use-Pty=0 "$@" 2>&1) || { tail -n 20 <<<"$log"; return 1; }
}

if [ "$MODE" = wireguard-key ]; then
  cloud-init status --wait >/dev/null 2>&1 || true
  command -v wg >/dev/null || { apt_get update; apt_get install --no-install-recommends wireguard-tools; }
  [ -s /etc/wireguard/private.key ] || (umask 077; wg genkey > /etc/wireguard/private.key)
  echo "PUBLIC_KEY=$(wg pubkey < /etc/wireguard/private.key)"
  exit 0
fi

cloud-init status --wait >/dev/null 2>&1 || true
install -d -m 0700 /etc/secureiac /var/log/secureiac
base64 -d <<<"$VARS_B64" > /etc/secureiac/vars.json
chmod 0600 /etc/secureiac/vars.json

if ! command -v ansible-playbook >/dev/null || ! command -v lynis >/dev/null; then
  apt_get update
  apt_get install --no-install-recommends ansible-core git lynis
fi

# Mesure de référence, avant tout durcissement.
[ -s /var/log/secureiac/lynis-before.dat ] ||
  lynis audit system --quick --quiet --no-colors --report-file /var/log/secureiac/lynis-before.dat >/dev/null 2>&1 || true

[ -d /opt/secureiac/.git ] || git clone --quiet "$REPO" /opt/secureiac
git -C /opt/secureiac fetch --quiet origin "$COMMIT"
git -C /opt/secureiac -c advice.detachedHead=false checkout --quiet --force "$COMMIT"

cd /opt/secureiac/ansible
if ansible-playbook -i localhost, -c local site.yml -e @/etc/secureiac/vars.json > /var/log/secureiac/converge.log 2>&1; then
  tail -n 2 /var/log/secureiac/converge.log
else
  tail -n 45 /var/log/secureiac/converge.log
  exit 1
fi

lynis audit system --quick --quiet --no-colors --report-file /var/log/secureiac/lynis-after.dat >/dev/null 2>&1 || true
for step in before after; do
  echo "LYNIS_${step}=$(sed -n 's/^hardening_index=//p' "/var/log/secureiac/lynis-${step}.dat")"
done
echo "CONVERGED=$COMMIT"

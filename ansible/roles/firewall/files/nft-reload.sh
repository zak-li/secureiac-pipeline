#!/bin/bash
# Charge les règles du code et enregistre leur empreinte de référence.
set -euo pipefail
nft -f /etc/nftables.conf
install -d -m 0700 /etc/secureiac
/usr/local/sbin/nft-fingerprint > /etc/secureiac/nftables.sha256

#!/bin/bash
# Publie l'état du tunnel pour Prometheus.
set -euo pipefail
out=/var/lib/prometheus/node-exporter/wireguard.prom

read -r handshake < <(wg show wg0 latest-handshakes | awk '{print $2}')
read -r received sent < <(wg show wg0 transfer | awk '{print $2, $3}')

cat > "$out.tmp" <<EOF
# HELP wireguard_latest_handshake_seconds Date de la derniere negociation du tunnel.
# TYPE wireguard_latest_handshake_seconds gauge
wireguard_latest_handshake_seconds ${handshake:-0}
# HELP wireguard_received_bytes_total Octets recus par le tunnel.
# TYPE wireguard_received_bytes_total counter
wireguard_received_bytes_total ${received:-0}
# HELP wireguard_sent_bytes_total Octets envoyes par le tunnel.
# TYPE wireguard_sent_bytes_total counter
wireguard_sent_bytes_total ${sent:-0}
EOF
mv "$out.tmp" "$out"

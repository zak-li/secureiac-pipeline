#!/bin/bash
# Publie les compteurs du pare-feu pour Prometheus.
set -euo pipefail
out=/var/lib/prometheus/node-exporter/nftables.prom

{
  echo "# HELP nftables_packets_total Paquets comptes par le pare-feu."
  echo "# TYPE nftables_packets_total counter"
  nft -j list counters | python3 -c '
import json, sys
for item in json.load(sys.stdin)["nftables"]:
    if "counter" in item:
        action, chain = item["counter"]["name"].split("_")
        print("nftables_packets_total{action=\"%s\",chain=\"%s\"} %d" % (action, chain, item["counter"]["packets"]))
'
} > "$out.tmp"
mv "$out.tmp" "$out"

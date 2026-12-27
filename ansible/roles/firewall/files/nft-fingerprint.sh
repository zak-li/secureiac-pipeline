#!/bin/bash
# Empreinte des règles réellement actives, sans les compteurs qui varient en permanence.
# Les autres tables n'entrent pas en compte : elles ne peuvent pas autoriser ce que les nôtres refusent.
set -euo pipefail
{ nft -s list table inet filter; nft -s list table ip nat; } | sha256sum | cut -d' ' -f1

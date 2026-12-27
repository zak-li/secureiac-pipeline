#!/bin/bash
# Empreinte des règles réellement actives, sans les compteurs qui varient en permanence.
set -euo pipefail
nft -s list ruleset | sha256sum | cut -d' ' -f1

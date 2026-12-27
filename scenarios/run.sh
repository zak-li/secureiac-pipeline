#!/bin/bash
# Injecte un scénario de non-conformité et mesure sa détection.
# Usage : scenarios/run.sh 1|2|3|4|5     Résultat ajouté à scenarios/results/mesures.csv
#
# 1 à 3 : une pull request non conforme est ouverte, le pipeline doit la bloquer, puis elle est fermée.
# 4     : une règle de pare-feu est ajoutée à la main dans Azure, la détection de dérive doit la signaler.
# 5     : un pod privilégié est soumis au cluster, le contrôle d'admission doit le refuser.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
results=$PWD/scenarios/results/mesures.csv
[ -s "$results" ] || echo "date,scenario,injection,detecte_par,bloque,delai_s" > "$results"

record() { # INJECTION DÉTECTÉ_PAR BLOQUÉ DÉLAI
  echo "$(date -u +%FT%TZ),$number,$1,$2,$3,$4" | tee -a "$results"
}

# Ouvre une pull request avec la modification faite par inject(), puis attend le verdict de l'étape visée.
# Le blocage ne compte que si le contrôle attendu a échoué : une panne ailleurs dans l'étape ne prouve rien.
pull_request() { # TITRE ÉTAPE CONTRÔLE
  local branch work start run conclusion step duration url
  branch="scenario/$number-$(date +%H%M%S)"
  work=$(mktemp -d); work=$(cygpath -m "$work" 2>/dev/null || echo "$work")
  git worktree add --quiet -b "$branch" "$work" origin/main
  (cd "$work" && inject && git add -A && git commit --quiet -m "Scénario $number : $1 (non conforme, à ne pas fusionner)")
  start=$(date +%s)
  git -C "$work" push --quiet origin "$branch"
  url=$(gh pr create --repo "$repo" --head "$branch" --base main --title "Scénario $number : $1" \
    --body "Test volontaire de non-conformité. Le pipeline doit refuser cette modification.")
  echo "$url"
  conclusion=""
  for _ in $(seq 100); do
    run=$(gh run list --repo "$repo" --branch "$branch" --workflow pipeline.yml --limit 1 --json databaseId --jq '.[0].databaseId // empty')
    [ -z "$run" ] || conclusion=$(gh run view "$run" --repo "$repo" --json jobs --jq ".jobs[] | select(.name | startswith(\"$2\")) | .conclusion")
    [ -z "$conclusion" ] || break
    sleep 5
  done
  duration=$(($(date +%s) - start))
  step=$(gh run view "$run" --repo "$repo" --json jobs --jq ".jobs[] | select(.name | startswith(\"$2\")) | .steps[] | select(.conclusion == \"failure\") | .name")
  record "$1" "$2 $step" "$([ "$step" = "$3" ] && echo oui || echo non)" "$duration"
  git worktree remove --force "$work"
  git branch --quiet -D "$branch"
  gh pr close "$url" --comment "Bloqué par « $step ». Pull request de test refermée." >/dev/null
  git push --quiet origin --delete "$branch"
  [ "$step" = "$3" ]
}

number=${1:?numéro du scénario attendu}
case $number in
  1)
    # Identifiant au format AWS tiré au hasard : il n'a jamais été émis et n'ouvre aucun accès.
    inject() {
      local id
      id=AKIA$(tr -dc 'A-Z2-7' < /dev/urandom | head -c 16 || true)
      printf 'provider "aws" {\n  access_key = "%s"\n}\n' "$id" > infra/environments/prod/aws.tf
    }
    pull_request "clé d'accès cloud factice dans le code" "2." "Analyser le code et l'historique"
    ;;
  2)
    inject() {
      sed -i 's|name = "AllowHttps", priority = 200|name = "SshPublic", priority = 150, protocol = "Tcp", sources = ["0.0.0.0/0"], ports = ["22"] },\n        { &|' infra/environments/prod/main.tf
      grep -q SshPublic infra/environments/prod/main.tf
    }
    pull_request "port 22 ouvert à 0.0.0.0/0" "5." "Évaluer les politiques sur le plan"
    ;;
  3)
    # Image officielle de 2021, dont les paquets contiennent des vulnérabilités critiques publiées et corrigées.
    inject() { sed -i -e 's|^FROM .*|FROM docker.io/library/python:3.10.0-slim-bullseye|' -e '/^RUN apt-get/d' app/portal/Dockerfile; }
    pull_request "image avec une vulnérabilité critique connue" "4." "Refuser toute vulnérabilité critique corrigeable"
    ;;
  4)
    start=$(date +%s)
    az network nsg rule create --resource-group rg-secureiac-onprem --nsg-name nsg-dmz --name RegleManuelle \
      --priority 300 --access Allow --protocol Tcp --source-address-prefixes Internet --destination-port-ranges 8443 --output none
    echo "Règle ajoutée à la main"
    # En temps normal, le contrôle part toutes les 30 minutes ; il est déclenché ici pour mesurer sa durée.
    gh workflow run drift.yml --repo "$repo"
    sleep 8
    run=$(gh run list --repo "$repo" --workflow drift.yml --event workflow_dispatch --limit 1 --json databaseId --jq '.[0].databaseId')
    gh run watch "$run" --repo "$repo" --interval 5 >/dev/null || true
    issue=$(gh issue list --repo "$repo" --label derive --state open --json body,url --jq '.[] | select(.body | contains("azurerm_network_security_group")) | .url')
    record "règle de pare-feu ajoutée à la main" "détection de dérive (issue ${issue##*/})" "$([ -n "$issue" ] && echo signalé || echo non)" "$(($(date +%s) - start))"
    echo "$issue"
    az network nsg rule delete --resource-group rg-secureiac-onprem --nsg-name nsg-dmz --name RegleManuelle --output none
    echo "Règle retirée"
    [ -n "$issue" ]
    ;;
  5)
    script='#!/bin/bash
start=$(date +%s%3N)
output=$(k3s kubectl run privilegie --image=docker.io/library/busybox:1.37 --privileged --restart=Never 2>&1) && status=accepte || status=refuse
echo "RESULTAT=$status"
echo "DUREE_MS=$(($(date +%s%3N) - start))"
echo "$output" | tail -n 5
k3s kubectl delete pod privilegie --ignore-not-found >/dev/null 2>&1'
    output=$(az vm run-command invoke --resource-group rg-secureiac-cloud --name vm-secureiac-k3s --command-id RunShellScript \
      --scripts "$script" --query 'value[0].message' --output tsv | tr -d '\r')
    echo "$output"
    duration=$(sed -n 's/^DUREE_MS=//p' <<<"$output")
    if grep -q 'RESULTAT=refuse' <<<"$output" && grep -q K8S01 <<<"$output"; then blocked=oui; else blocked=non; fi
    record "pod en mode privilégié" "Kyverno" "$blocked" "$(awk "BEGIN {print $duration / 1000}")"
    [ "$blocked" = oui ]
    ;;
  *) echo "Scénario inconnu : $number" >&2; exit 1 ;;
esac

#!/bin/bash
# Installe la plateforme puis l'application dans k3s. Exécuté sur la machine k3s par Ansible ; peut être relancé.
# Usage : kubernetes.sh apply | diff
set -euo pipefail
cd "$(dirname "$0")/.."
rendered=/var/lib/secureiac/rendered

kubectl() { k3s kubectl "$@"; }
image_tag=$(git rev-parse HEAD:app/portal)
kubectl kustomize k8s/portal | sed "s|/portal:local|/portal:$image_tag|" > "$rendered/portal.yaml"
kubectl create configmap grafana-dashboards --namespace monitoring --from-file=k8s/platform/dashboards \
  --dry-run=client -o yaml > "$rendered/dashboards.yaml"

files=(-f k8s/platform -f "$rendered/dashboards.yaml" -f "$rendered/vault.yaml" -f k8s/policies -f "$rendered/portal.yaml" -f "$rendered/routes.yaml")

# Écart entre le cluster et le code : 0 aucun, 1 des différences.
if [ "$1" = diff ]; then
  kubectl diff "${files[@]}"
  exit
fi

wait_for() { # DESCRIPTION COMMANDE... : réessaie pendant 5 minutes
  for _ in $(seq 60); do "${@:2}" >/dev/null 2>&1 && return; sleep 5; done
  echo "Délai dépassé : $1" >&2
  "${@:2}" >&2 || true
  return 1
}
rollout() { wait_for "$2 absent" kubectl -n "$1" get "$2"; kubectl -n "$1" rollout status "$2" --timeout=300s; }

wait_for "API Kubernetes" kubectl get --raw /readyz
kubectl apply -f k8s/platform/namespaces.yaml
kubectl apply -f k8s/platform/traefik.yaml -f k8s/platform/kyverno.yaml -f k8s/platform/loki.yaml -f "$rendered/vault.yaml"

rollout kyverno deployment/kyverno-admission-controller
wait_for "politiques Kyverno" kubectl apply -f k8s/policies

# Vault, puis les services qui dépendent des secrets qu'il génère.
k8s/vault/setup.sh
kubectl apply -f k8s/platform/prometheus.yaml -f "$rendered/dashboards.yaml" -f k8s/platform/grafana.yaml

if ! kubectl -n portal get secret portal-db-bootstrap >/dev/null 2>&1; then
  kubectl -n portal create secret generic portal-db-bootstrap \
    --from-file=postgres=<(openssl rand -hex 24 | tr -d '\n') --from-file=vault-admin=<(openssl rand -hex 24 | tr -d '\n')
fi
kubectl apply -f "$rendered/portal.yaml"
rollout portal statefulset/portal-db
k8s/vault/setup.sh databases
# À la première installation, le portail attend un rôle Vault qui vient d'être créé : on le relance sans délai.
[ -z "$(kubectl -n portal get pod -l app.kubernetes.io/name=portal --field-selector=status.phase=Pending -o name)" ] ||
  kubectl -n portal rollout restart deployment/portal
rollout portal deployment/portal
rollout monitoring deployment/prometheus-server
rollout monitoring deployment/grafana
wait_for "routes Traefik" kubectl apply -f "$rendered/routes.yaml"
echo "Plateforme prête"

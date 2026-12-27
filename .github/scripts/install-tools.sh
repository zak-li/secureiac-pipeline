#!/bin/bash
# Installe les outils demandés dans ~/tools, à une version fixe et après contrôle de leur empreinte SHA-256.
# Usage : install-tools.sh terraform conftest ...
set -euo pipefail
bin="$HOME/tools"
mkdir -p "$bin"
echo "$bin" >> "$GITHUB_PATH"

fetch() { # NOM URL SHA256
  local archive
  archive=$(mktemp -d)/$(basename "$2")
  curl -sSfL --retry 3 "$2" -o "$archive"
  echo "$3  $archive" | sha256sum --check --quiet
  case $archive in
    *.zip) unzip -oq "$archive" "$1" -d "$bin" ;;
    *) tar -xzf "$archive" -C "$bin" "$1" ;;
  esac
}

gh=https://github.com
for tool in "$@"; do
  case $tool in
    terraform) fetch terraform https://releases.hashicorp.com/terraform/1.17.3/terraform_1.17.3_linux_amd64.zip c020da3e2b9e6ab1484119034bfe4233aa2b1669fc10e2455edded020ccd0510 ;;
    tflint) fetch tflint $gh/terraform-linters/tflint/releases/download/v0.66.0/tflint_linux_amd64.zip 22be11cadc25cd02401e94c0ccc91aa63467debb8485c2a755d98f4c0a9d1e2e ;;
    gitleaks) fetch gitleaks $gh/gitleaks/gitleaks/releases/download/v8.30.1/gitleaks_8.30.1_linux_x64.tar.gz 551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb ;;
    trivy) fetch trivy $gh/aquasecurity/trivy/releases/download/v0.77.0/trivy_0.77.0_Linux-64bit.tar.gz c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6 ;;
    syft) fetch syft $gh/anchore/syft/releases/download/v1.58.0/syft_1.58.0_linux_amd64.tar.gz 8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8 ;;
    conftest) fetch conftest $gh/open-policy-agent/conftest/releases/download/v0.71.1/conftest_0.71.1_Linux_x86_64.tar.gz c3f6b2a753bd56e377a1e51a95ae3e057f926f2e9139f7d5b5dfbbaf810f7985 ;;
    kyverno) fetch kyverno $gh/kyverno/kyverno/releases/download/v1.20.0/kyverno-cli_v1.20.0_linux_x86_64.tar.gz 06b8f3ca7b5626473be8fb4d343ad54ab84e317142766f72420e7d44b80942e2 ;;
    *) echo "Outil inconnu : $tool" >&2; exit 1 ;;
  esac
done

#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="${SCRIPT_DIR}/../terraform"

log() { echo "[destroy] $*"; }

read -r -p "[destroy] Remove Vault, KMS key, and IAM roles? [y/N] " reply
case "${reply}" in
  [yY][eE][sS]|[yY]) ;;
  *) log "Aborted."; exit 0 ;;
esac

cd "${TERRAFORM_DIR}"
terraform destroy -auto-approve

kubectl delete namespace vault --ignore-not-found || true
log "Vault removed. KMS key scheduled for deletion (7-day waiting period)."

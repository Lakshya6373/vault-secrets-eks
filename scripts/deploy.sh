#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TERRAFORM_DIR="${SCRIPT_DIR}/../terraform"

log() { echo "[deploy] $*"; }

log "Verifying cluster access..."
kubectl get nodes > /dev/null 2>&1 || { echo "ERROR: Cannot reach cluster."; exit 1; }

log "Initializing Terraform..."
cd "${TERRAFORM_DIR}"
terraform init

log "Applying Vault infrastructure (KMS + IAM + Helm)..."
terraform apply -auto-approve

log "Waiting for Vault pods to start..."
kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=vault -n vault --timeout=180s || true

log "Vault deployed."
echo ""
echo "Next steps:"
echo "  1. Initialize Vault (first time only):"
echo "     kubectl exec -n vault vault-0 -- vault operator init -format=json > init-keys.json"
echo ""
echo "  2. Access Vault UI:"
echo "     kubectl port-forward svc/vault -n vault 8200:8200"
echo "     Open: http://localhost:8200"
echo ""
echo "  3. Configure auth and secrets:"
echo "     bash scripts/configure-vault.sh"

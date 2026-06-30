#!/usr/bin/env bash
# configure-vault.sh — Post-deployment configuration
#
# Run this AFTER vault is initialized and unsealed.
# Requires: VAULT_ADDR and VAULT_TOKEN environment variables set.
#
# Usage:
#   export VAULT_ADDR=http://localhost:8200
#   export VAULT_TOKEN=<root-token-from-init>
#   bash scripts/configure-vault.sh

set -euo pipefail

log() { echo "[configure] $*"; }

if [ -z "${VAULT_ADDR:-}" ] || [ -z "${VAULT_TOKEN:-}" ]; then
  echo "ERROR: Set VAULT_ADDR and VAULT_TOKEN before running."
  echo "  export VAULT_ADDR=http://localhost:8200"
  echo "  export VAULT_TOKEN=<root-token>"
  exit 1
fi

# ---------------------------------------------------------------------------
# Enable KV v2 secrets engine
# ---------------------------------------------------------------------------
log "Enabling KV v2 secrets engine at secret/..."
vault secrets enable -path=secret kv-v2 2>/dev/null || echo "Already enabled"

# ---------------------------------------------------------------------------
# Create sample secrets
# ---------------------------------------------------------------------------
log "Writing sample secrets..."
vault kv put secret/sample-app/db \
  host="db.sample-app.internal" \
  username="app_user" \
  password="super-secret-password-change-me" \
  database="sample_app_db" \
  port="5432"

vault kv put secret/sample-app/api \
  api_key="sk-example-key-12345" \
  api_url="https://api.example.com"

# ---------------------------------------------------------------------------
# Enable Kubernetes auth method
# ---------------------------------------------------------------------------
log "Enabling Kubernetes auth method..."
vault auth enable kubernetes 2>/dev/null || echo "Already enabled"

log "Configuring Kubernetes auth..."
vault write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc.cluster.local:443"

# ---------------------------------------------------------------------------
# Create policy
# ---------------------------------------------------------------------------
log "Creating sample-app policy..."
vault policy write sample-app-policy - <<EOF
path "secret/data/sample-app/*" {
  capabilities = ["read"]
}

path "secret/metadata/sample-app/*" {
  capabilities = ["list", "read"]
}
EOF

# ---------------------------------------------------------------------------
# Create Kubernetes auth role
# ---------------------------------------------------------------------------
log "Creating Kubernetes auth role: sample-app..."
vault write auth/kubernetes/role/sample-app \
  bound_service_account_names=sample-app \
  bound_service_account_namespaces=sample-app-dev,sample-app-staging,sample-app-prod \
  policies=sample-app-policy \
  ttl=1h

# ---------------------------------------------------------------------------
# Enable audit logging
# ---------------------------------------------------------------------------
log "Enabling file audit log..."
vault audit enable file file_path=/vault/audit/vault-audit.log 2>/dev/null || echo "Already enabled"

log "Configuration complete."
echo ""
echo "Test secret access:"
echo "  vault kv get secret/sample-app/db"
echo ""
echo "Test Kubernetes auth (from a pod with sample-app SA):"
echo "  vault write auth/kubernetes/login role=sample-app jwt=\$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"

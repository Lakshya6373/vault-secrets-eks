# HashiCorp Vault on EKS — Secrets Management

A production-grade deployment of HashiCorp Vault on EKS using Terraform and Helm,
with auto-unseal via AWS KMS, integrated with Kubernetes for pod secret injection.

---

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [What You Will Learn](#what-you-will-learn)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Project Structure](#project-structure)
- [Key Concepts](#key-concepts)
- [Injecting Secrets into Pods](#injecting-secrets-into-pods)
- [Secret Engines](#secret-engines)
- [Policies and Auth Methods](#policies-and-auth-methods)
- [Accessing Vault](#accessing-vault)
- [Cost Estimate](#cost-estimate)
- [Destroy Everything](#destroy-everything)
- [Troubleshooting](#troubleshooting)
- [References](#references)

---

## Overview

This project deploys Vault in HA mode on EKS with:

- Auto-unseal using AWS KMS (no manual unseal keys needed)
- Kubernetes authentication (pods prove their identity to Vault via ServiceAccount)
- Vault Agent Injector (sidecars inject secrets into pod filesystems)
- Secret engines: KV (key-value), AWS (dynamic IAM credentials), Database
- Policies that scope secrets per namespace/team
- Audit logging enabled
- Terraform for all infrastructure (KMS key, IAM roles, Helm release)

---

## Architecture

```
EKS Cluster (devops-lab)
│
├── Namespace: vault
│   ├── Vault Server (StatefulSet, 3 replicas — HA mode)
│   │   ├── Auto-unseals via AWS KMS
│   │   ├── Storage backend: Integrated Raft (no external Consul needed)
│   │   ├── Exposes API on port 8200
│   │   └── PVC: 10GB per replica
│   │
│   └── Vault Agent Injector (Deployment)
│       ├── Mutating webhook
│       ├── Watches pods with annotations vault.hashicorp.com/agent-inject
│       └── Injects init + sidecar containers that fetch secrets from Vault
│
├── AWS KMS
│   └── vault-unseal-key (auto-unseal)
│
├── Application Pods (any namespace)
│   ├── Annotation: vault.hashicorp.com/agent-inject: "true"
│   ├── Annotation: vault.hashicorp.com/role: "sample-app"
│   └── Secrets rendered to /vault/secrets/<name>
│
└── Vault Auth Methods:
    ├── Kubernetes (pods authenticate via SA token)
    └── Userpass (for admin CLI access during learning)
```

---

## What You Will Learn

- How Vault manages secrets lifecycle (create, rotate, revoke)
- Auto-unseal with AWS KMS (why manual unseal is unacceptable in production)
- Kubernetes auth method (pod-level identity for secret access)
- Vault Agent Injector pattern (secrets as files, not env vars)
- Secret engines: static KV, dynamic AWS credentials, database credentials
- Policies: who can read which secrets
- Audit logging: every secret access is recorded
- How Vault replaces hardcoded secrets in ConfigMaps and K8s Secrets

---

## Prerequisites

- **terraform-aws-foundation** applied (EKS running)
- kubectl configured for the cluster
- Helm 3.14+

---

## Quick Start

```bash
cd vault-secrets-eks

# Deploy Vault + KMS key + IAM roles
bash scripts/deploy.sh

# Access Vault UI
kubectl port-forward svc/vault -n vault 8200:8200

# Initialize (first time only)
kubectl exec -n vault vault-0 -- vault operator init -format=json > init-keys.json

# Open http://localhost:8200
# Login with root token from init-keys.json
```

---

## Project Structure

```
vault-secrets-eks/
├── terraform/
│   ├── main.tf                  # Helm release for Vault
│   ├── kms.tf                   # AWS KMS key for auto-unseal
│   ├── iam.tf                   # IRSA role for Vault to access KMS
│   ├── variables.tf
│   ├── outputs.tf
│   ├── providers.tf
│   ├── versions.tf
│   └── values/
│       └── vault.yaml           # Helm values (HA mode, KMS unseal)
├── manifests/
│   ├── namespace.yaml
│   ├── sample-app-sa.yaml       # ServiceAccount for the sample app
│   ├── vault-policy.yaml        # Example policy (Vault CLI commands)
│   └── sample-app-injected.yaml # Deployment with Vault agent injection
├── scripts/
│   ├── deploy.sh
│   ├── configure-vault.sh       # Post-deploy: enable auth, create secrets
│   └── destroy.sh
├── .gitignore
└── README.md
```

---

## Key Concepts

### Auto-Unseal (KMS)

When Vault starts, its data is encrypted. It needs an "unseal key" to decrypt.

- Manual unseal: requires 3 of 5 human operators to provide their key share on every restart
- KMS auto-unseal: Vault uses an AWS KMS key to unseal itself automatically

This project uses KMS auto-unseal. The Vault pods can restart without human intervention.

### Kubernetes Auth

Pods authenticate to Vault by presenting their Kubernetes ServiceAccount JWT token.
Vault validates the token against the K8s API server and grants a Vault token with
the appropriate policies attached.

Flow:
1. Pod starts with annotation `vault.hashicorp.com/role: "sample-app"`
2. Vault Agent Injector adds a sidecar container
3. Sidecar presents the pod's SA token to Vault
4. Vault verifies the token, returns secrets
5. Sidecar writes secrets to `/vault/secrets/` in the pod filesystem

### Secret Engines

| Engine | What it does | Example |
|--------|-------------|---------|
| KV v2 | Static key-value store with versioning | Database passwords, API keys |
| AWS | Generates temporary IAM credentials on demand | S3 access for a specific pod |
| Database | Generates temporary DB credentials (auto-rotated) | Postgres user per pod |

---

## Injecting Secrets into Pods

Add these annotations to any Deployment:

```yaml
metadata:
  annotations:
    vault.hashicorp.com/agent-inject: "true"
    vault.hashicorp.com/role: "sample-app"
    vault.hashicorp.com/agent-inject-secret-db-creds: "secret/data/sample-app/db"
    vault.hashicorp.com/agent-inject-template-db-creds: |
      {{- with secret "secret/data/sample-app/db" -}}
      DB_HOST={{ .Data.data.host }}
      DB_USER={{ .Data.data.username }}
      DB_PASS={{ .Data.data.password }}
      {{- end -}}
spec:
  serviceAccountName: sample-app
```

The secret is written to `/vault/secrets/db-creds` as a file. Your app reads it.
No Kubernetes Secret object involved. No env var exposure in `kubectl describe pod`.

---

## Policies and Auth Methods

Vault policy example (who can read what):

```hcl
# sample-app can only read its own secrets
path "secret/data/sample-app/*" {
  capabilities = ["read"]
}

# Cannot list other apps' secrets
path "secret/data/*" {
  capabilities = ["deny"]
}
```

Bound to the Kubernetes auth role:
```bash
vault write auth/kubernetes/role/sample-app \
  bound_service_account_names=sample-app \
  bound_service_account_namespaces=sample-app-dev,sample-app-staging,sample-app-prod \
  policies=sample-app-policy \
  ttl=1h
```

---

## Accessing Vault

```bash
# Vault UI
kubectl port-forward svc/vault -n vault 8200:8200
# Open: http://localhost:8200

# Vault CLI (from local machine)
export VAULT_ADDR=http://localhost:8200
export VAULT_TOKEN=<root-token-from-init>
vault status
vault secrets list
vault kv get secret/sample-app/db
```

---

## Cost Estimate

| Resource | Cost |
|----------|------|
| KMS Key | $1/month + $0.03 per 10,000 requests |
| EBS PVCs (3 x 10GB) | ~$3/month |
| Vault pods (run on existing nodes) | $0 |

Total additional: ~$4/month.

---

## Destroy Everything

```bash
bash scripts/destroy.sh
```

This removes Vault, KMS key, and IAM roles. All secrets stored in Vault are permanently lost.

---

## Troubleshooting

| Issue | Cause | Fix |
|-------|-------|-----|
| Vault pod CrashLoopBackOff | KMS access denied | Verify IRSA role has kms:Encrypt,Decrypt |
| `permission denied` on secret read | Policy not attached to role | Check `vault read auth/kubernetes/role/<name>` |
| Agent injector not adding sidecar | Missing annotation or wrong namespace | Verify annotations and that injector is running |
| `seal/unseal` errors after KMS delete | KMS key was destroyed | Vault data is unrecoverable without the key |
| Raft leader election failing | Network policy blocking port 8201 | Ensure pods can reach each other on 8201 |

---

## References

- [Vault on Kubernetes Guide](https://developer.hashicorp.com/vault/docs/platform/k8s)
- [Vault Helm Chart](https://github.com/hashicorp/vault-helm)
- [Kubernetes Auth Method](https://developer.hashicorp.com/vault/docs/auth/kubernetes)
- [Agent Injector](https://developer.hashicorp.com/vault/docs/platform/k8s/injector)
- [AWS KMS Auto-Unseal](https://developer.hashicorp.com/vault/docs/configuration/seal/awskms)
- [Vault Policies](https://developer.hashicorp.com/vault/docs/concepts/policies)

# Vault Namespace + Helm Release

resource "kubernetes_namespace" "vault" {
  metadata {
    name = var.vault_namespace
    labels = {
      "app.kubernetes.io/managed-by" = "terraform"
    }
  }
}

resource "helm_release" "vault" {
  name       = "vault"
  repository = "https://helm.releases.hashicorp.com"
  chart      = "vault"
  version    = "0.28.0"
  namespace  = kubernetes_namespace.vault.metadata[0].name

  values = [
    templatefile("${path.module}/values/vault.yaml", {
      kms_key_id      = aws_kms_key.vault_unseal.key_id
      aws_region      = var.aws_region
      vault_role_arn  = aws_iam_role.vault_kms.arn
    })
  ]

  timeout = 600
  depends_on = [kubernetes_namespace.vault]
}

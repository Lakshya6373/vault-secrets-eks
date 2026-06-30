output "vault_ui_command" {
  value = "kubectl port-forward svc/vault -n vault 8200:8200"
}

output "vault_init_command" {
  value = "kubectl exec -n vault vault-0 -- vault operator init -format=json"
}

output "kms_key_id" {
  value = aws_kms_key.vault_unseal.key_id
}

output "vault_irsa_role_arn" {
  value = aws_iam_role.vault_kms.arn
}

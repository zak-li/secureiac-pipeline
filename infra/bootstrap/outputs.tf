output "state_storage_account" {
  description = "Compte de stockage de l'état, à passer à terraform init."
  value       = azurerm_storage_account.state.name
}

output "pipeline_client_ids" {
  description = "Identifiants client des identités plan et apply, à déclarer en variables GitHub."
  value       = { for name, identity in azurerm_user_assigned_identity.pipeline : name => identity.client_id }
}

output "key_vault_name" {
  description = "Coffre Azure utilisé par HashiCorp Vault."
  value       = azurerm_key_vault.this.name
}

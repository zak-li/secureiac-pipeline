# Tests hors ligne : le provider est simulé, aucune ressource Azure n'est créée.

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000000"
      object_id       = "00000000-0000-0000-0000-000000000001"
      tenant_id       = "00000000-0000-0000-0000-000000000004"
    }
  }
  mock_resource "azurerm_resource_group" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg" }
  }
  mock_resource "azurerm_storage_account" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/stsecureiac" }
  }
  mock_resource "azurerm_storage_container" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/stsecureiac/blobServices/default/containers/tfstate" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = {
      id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id"
      principal_id = "00000000-0000-0000-0000-000000000002"
      client_id    = "00000000-0000-0000-0000-000000000003"
    }
  }
  mock_resource "azurerm_key_vault" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.KeyVault/vaults/kv" }
  }
}

mock_provider "random" {}
mock_provider "time" {}

variables {
  owner                 = "test"
  key_vault_allowed_ips = ["203.0.113.10"]
  github                = { owner = "octo", owner_id = 1, repo = "demo", repo_id = 2 }
}

run "moindre_privilege_du_pipeline" {
  command = plan

  assert {
    condition = [
      for credential in local.federated_credentials : credential.subject if credential.identity == "apply"
    ] == ["repo:octo@1/demo@2:environment:production"]
    error_message = "Seul l'environnement production, soumis à approbation, peut écrire dans Azure."
  }

  assert {
    condition = alltrue([
      for key, assignment in azurerm_role_assignment.site : assignment.role_definition_name == "Reader" if endswith(key, "-plan")
    ])
    error_message = "L'identité plan doit rester en lecture seule."
  }

  assert {
    condition     = azurerm_key_vault.this.network_acls[0].default_action == "Deny"
    error_message = "Le coffre doit refuser toute adresse non déclarée."
  }

  assert {
    condition     = azurerm_storage_account.state.shared_access_key_enabled == false && azurerm_storage_account.state.allow_nested_items_to_be_public == false
    error_message = "L'état ne doit être accessible ni par clé partagée ni publiquement."
  }
}

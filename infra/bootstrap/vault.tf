# Coffre Azure : déverrouille HashiCorp Vault et garde les clés de récupération.
# Les secrets applicatifs vivent dans HashiCorp Vault, pas ici.

locals {
  # Machines qui s'authentifient par identité managée, sans secret stocké.
  machines = toset(["k3s", "app", "db"])

  key_vault_roles = {
    k3s-unseal   = { machine = "k3s", role = "Key Vault Crypto Service Encryption User" }
    k3s-recovery = { machine = "k3s", role = "Key Vault Secrets Officer" }
  }
}

resource "azurerm_user_assigned_identity" "machine" {
  for_each = local.machines

  name                = "id-${var.project}-vm-${each.key}"
  resource_group_name = azurerm_resource_group.mgmt.name
  location            = azurerm_resource_group.mgmt.location
  tags                = azurerm_resource_group.mgmt.tags
}

# Permet au pipeline d'attacher ces identités aux machines, sans pouvoir les modifier.
resource "azurerm_role_assignment" "machine_operator" {
  for_each = local.machines

  scope                = azurerm_user_assigned_identity.machine[each.key].id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.pipeline["apply"].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_key_vault" "this" {
  name                = "kv-${var.project}-${local.name_suffix}"
  resource_group_name = azurerm_resource_group.mgmt.name
  location            = azurerm_resource_group.mgmt.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  tags                = azurerm_resource_group.mgmt.tags

  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = true
  soft_delete_retention_days = 7

  network_acls {
    default_action = "Deny"
    bypass         = "None"
    ip_rules       = var.key_vault_allowed_ips
  }
}

resource "azurerm_role_assignment" "key_vault_operator" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Administrator"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "key_vault_machine" {
  for_each = local.key_vault_roles

  scope                = azurerm_key_vault.this.id
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.machine[each.value.machine].principal_id
  principal_type       = "ServicePrincipal"
}

# Azure met jusqu'à quelques minutes à appliquer un nouveau rôle.
resource "time_sleep" "role_propagation" {
  create_duration = "90s"
  depends_on      = [azurerm_role_assignment.key_vault_operator]
}

resource "azurerm_key_vault_key" "unseal" {
  name         = "vault-unseal"
  key_vault_id = azurerm_key_vault.this.id
  key_type     = "RSA"
  key_size     = 2048
  key_opts     = ["wrapKey", "unwrapKey"]
  tags         = azurerm_resource_group.mgmt.tags

  depends_on = [time_sleep.role_propagation]
}

# Mot de passe initial du compte que Vault utilise sur PostgreSQL. Il est éphémère : absent de l'état
# Terraform, il devient inutilisable dès que Vault le remplace (rotate-root).
ephemeral "random_password" "postgres_bootstrap" {
  length  = 32
  special = false
}

resource "azurerm_key_vault_secret" "postgres_bootstrap" {
  name             = "postgres-bootstrap"
  key_vault_id     = azurerm_key_vault.this.id
  value_wo         = ephemeral.random_password.postgres_bootstrap.result
  value_wo_version = 1
  content_type     = "password"
  tags             = azurerm_resource_group.mgmt.tags

  depends_on = [time_sleep.role_propagation]
}

resource "azurerm_role_assignment" "postgres_bootstrap" {
  scope                = azurerm_key_vault_secret.postgres_bootstrap.resource_versionless_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.machine["db"].principal_id
  principal_type       = "ServicePrincipal"
}

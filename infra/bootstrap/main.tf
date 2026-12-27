data "azurerm_client_config" "current" {}

locals {
  tags = {
    project     = var.project
    environment = "prod"
    owner       = var.owner
    managed_by  = "terraform"
  }

  github_subject = "repo:${var.github.owner}@${var.github.owner_id}/${var.github.repo}@${var.github.repo_id}"

  # plan : lecture seule, pour les pull requests et la détection de dérive sur main.
  # apply : écriture, uniquement après approbation de l'environnement GitHub « production ».
  federated_credentials = {
    plan-pull-request = { identity = "plan", subject = "${local.github_subject}:pull_request" }
    plan-main         = { identity = "plan", subject = "${local.github_subject}:ref:refs/heads/main" }
    apply-production  = { identity = "apply", subject = "${local.github_subject}:environment:production" }
  }

  name_suffix = substr(sha1(data.azurerm_client_config.current.subscription_id), 0, 8)

  site_roles  = { plan = "Reader", apply = "Contributor" }
  state_roles = { plan = "Storage Blob Data Reader", apply = "Storage Blob Data Contributor" }

  site_assignments = {
    for pair in setproduct(["cloud", "onprem"], ["plan", "apply"]) :
    "${pair[0]}-${pair[1]}" => { site = pair[0], identity = pair[1] }
  }
}

# Groupe séparé : l'identité apply n'y a aucun droit et ne peut donc pas élargir ses propres accès.
resource "azurerm_resource_group" "mgmt" {
  name     = "rg-${var.project}-mgmt"
  location = var.cloud_location
  tags     = merge(local.tags, { zone = "management" })
}

resource "azurerm_resource_group" "site" {
  for_each = {
    cloud  = var.cloud_location
    onprem = var.onprem_location
  }

  name     = "rg-${var.project}-${each.key}"
  location = each.value
  tags     = merge(local.tags, { zone = each.key })
}

# --- État distant : chiffré, versionné, verrouillé par bail de blob, sans clé partagée ---

# Accès réseau ouvert, car les adresses des runners GitHub changent à chaque exécution. L'accès aux données
# exige une identité Entra ID et un rôle sur ce conteneur ; les clés partagées sont désactivées.
#trivy:ignore:AZU-0012
resource "azurerm_storage_account" "state" {
  name                = "st${var.project}${local.name_suffix}"
  resource_group_name = azurerm_resource_group.mgmt.name
  location            = azurerm_resource_group.mgmt.location
  tags                = azurerm_resource_group.mgmt.tags

  account_tier                      = "Standard"
  account_replication_type          = "LRS"
  min_tls_version                   = "TLS1_2"
  https_traffic_only_enabled        = true
  shared_access_key_enabled         = false
  default_to_oauth_authentication   = true
  allow_nested_items_to_be_public   = false
  infrastructure_encryption_enabled = true

  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 14
    }

    container_delete_retention_policy {
      days = 14
    }
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_storage_container" "state" {
  name                  = "tfstate"
  storage_account_id    = azurerm_storage_account.state.id
  container_access_type = "private"
}

# --- Identités du pipeline : fédération OIDC, aucun secret statique ---

resource "azurerm_user_assigned_identity" "pipeline" {
  for_each = local.site_roles

  name                = "id-${var.project}-${each.key}"
  resource_group_name = azurerm_resource_group.mgmt.name
  location            = azurerm_resource_group.mgmt.location
  tags                = azurerm_resource_group.mgmt.tags
}

resource "azurerm_federated_identity_credential" "github" {
  for_each = local.federated_credentials

  name                      = each.key
  user_assigned_identity_id = azurerm_user_assigned_identity.pipeline[each.value.identity].id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = each.value.subject
}

resource "azurerm_role_assignment" "site" {
  for_each = local.site_assignments

  scope                = azurerm_resource_group.site[each.value.site].id
  role_definition_name = local.site_roles[each.value.identity]
  principal_id         = azurerm_user_assigned_identity.pipeline[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "state" {
  for_each = local.state_roles

  scope                = azurerm_storage_container.state.id
  role_definition_name = each.value
  principal_id         = azurerm_user_assigned_identity.pipeline[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Lecture du groupe de gestion : Terraform y retrouve les identités des machines.
resource "azurerm_role_assignment" "mgmt_reader" {
  for_each = local.site_roles

  scope                = azurerm_resource_group.mgmt.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.pipeline[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

# Accès à l'état pour la personne qui exécute l'amorçage.
resource "azurerm_role_assignment" "state_operator" {
  scope                = azurerm_storage_container.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = data.azurerm_client_config.current.object_id
}

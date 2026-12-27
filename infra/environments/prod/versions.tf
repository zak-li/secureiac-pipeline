terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  # storage_account_name est fourni à l'initialisation (sortie du module bootstrap).
  backend "azurerm" {
    container_name   = "tfstate"
    key              = "prod.tfstate"
    use_azuread_auth = true
  }
}

provider "azurerm" {
  features {}

  # L'identité du pipeline n'a pas le droit d'enregistrer des fournisseurs : bootstrap s'en charge.
  resource_provider_registrations = "none"
}

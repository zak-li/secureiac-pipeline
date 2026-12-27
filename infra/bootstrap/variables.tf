variable "project" {
  description = "Préfixe des ressources."
  type        = string
  default     = "secureiac"

  validation {
    condition     = can(regex("^[a-z0-9]{3,12}$", var.project))
    error_message = "3 à 12 caractères, minuscules et chiffres uniquement."
  }
}

variable "owner" {
  description = "Valeur de l'étiquette owner (nom du binôme)."
  type        = string
}

variable "cloud_location" {
  description = "Région du site cloud."
  type        = string
  default     = "swedencentral"
}

variable "onprem_location" {
  description = "Région qui simule le site on-premise."
  type        = string
  default     = "italynorth"
}

variable "github" {
  description = <<-EOT
    Dépôt autorisé à se connecter à Azure. Les identifiants numériques sont obligatoires :
    les dépôts créés depuis juillet 2026 les incluent dans le sujet de leur jeton OIDC.
    Pour les obtenir : gh api repos/OWNER/REPO --jq '.owner.id, .id'
  EOT
  type = object({
    owner    = string
    owner_id = number
    repo     = string
    repo_id  = number
  })
}

variable "key_vault_allowed_ips" {
  description = "Adresses publiques admises par le coffre : les deux extrémités du VPN et, pendant l'amorçage, votre poste."
  type        = list(string)

  validation {
    condition     = alltrue([for ip in var.key_vault_allowed_ips : can(cidrnetmask("${ip}/32"))])
    error_message = "Indiquer des adresses IPv4 simples, sans masque."
  }
}

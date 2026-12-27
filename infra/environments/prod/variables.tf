variable "project" {
  description = "Préfixe des ressources, identique à celui de bootstrap."
  type        = string
  default     = "secureiac"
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
  description = "Région qui simule le site on-premise. Distincte du cloud : le quota est de 6 vCPU par région."
  type        = string
  default     = "italynorth"

  validation {
    condition     = var.onprem_location != var.cloud_location
    error_message = "Les deux sites doivent être dans des régions différentes : 8 vCPU au total pour un quota de 6 par région."
  }
}

variable "ssh_public_key" {
  description = "Clé publique SSH des administrateurs."
  type        = string
}

variable "admin_cidrs" {
  description = "Adresses autorisées en SSH, en /32. Liste vide : aucun accès SSH depuis l'extérieur."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.admin_cidrs : can(cidrnetmask(cidr)) && endswith(cidr, "/32")])
    error_message = "Chaque entrée doit être une adresse unique en /32."
  }
}

variable "name" {
  description = "Nom du site, utilisé dans le nom des ressources."
  type        = string
}

variable "resource_group_name" {
  description = "Groupe de ressources du site."
  type        = string
}

variable "location" {
  description = "Région Azure."
  type        = string
}

variable "address_space" {
  description = "Plage CIDR du réseau virtuel."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.address_space))
    error_message = "address_space doit être un CIDR IPv4 valide."
  }
}

variable "subnets" {
  description = "Sous-réseaux par zone. routes associe un nom à un préfixe et à l'IP du pare-feu à traverser."
  type = map(object({
    cidr = string
    routes = optional(map(object({
      prefix      = string
      next_hop_ip = string
    })), {})
  }))
}

variable "tags" {
  description = "Étiquettes obligatoires."
  type        = map(string)
}

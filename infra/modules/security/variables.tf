variable "name" {
  description = "Zone protégée, utilisée dans le nom du NSG."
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

variable "subnet_id" {
  description = "Sous-réseau auquel le NSG est appliqué."
  type        = string
}

variable "inbound_rules" {
  description = "Flux entrants autorisés. Tout le reste est refusé."
  type = list(object({
    name     = string
    priority = number
    protocol = string
    sources  = list(string)
    ports    = list(string)
  }))

  validation {
    condition     = alltrue([for rule in var.inbound_rules : rule.priority >= 100 && rule.priority < 4096])
    error_message = "Les priorités vont de 100 à 4095 ; 4096 est réservée au refus par défaut."
  }
}

variable "outbound_rules" {
  description = "Flux sortants à ajouter aux règles Azure par défaut, qui n'acceptent que les sources du réseau virtuel."
  type = list(object({
    name         = string
    priority     = number
    sources      = list(string)
    destinations = list(string)
    ports        = list(string)
  }))
  default = []
}

variable "tags" {
  description = "Étiquettes obligatoires."
  type        = map(string)
}

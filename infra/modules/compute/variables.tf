variable "name" {
  description = "Nom de la machine."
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

variable "size" {
  description = "Taille de la VM. B1s et B1ms sont bloquées dans les régions du compte étudiant."
  type        = string
  default     = "Standard_B2ats_v2"
}

variable "subnet_id" {
  description = "Sous-réseau de la machine."
  type        = string
}

variable "private_ip" {
  description = "Adresse IP privée statique."
  type        = string
}

variable "public_ip_id" {
  description = "Adresse IP publique. null pour une machine interne."
  type        = string
  default     = null
}

variable "ip_forwarding" {
  description = "Autorise la machine à router du trafic (pare-feu, VPN)."
  type        = bool
  default     = false
}

variable "disk_size_gb" {
  description = "Taille du disque système."
  type        = number
  default     = 30
}

variable "admin_username" {
  description = "Compte d'administration."
  type        = string
  default     = "secops"
}

variable "ssh_public_key" {
  description = "Clé publique SSH. L'authentification par mot de passe est désactivée."
  type        = string
}

variable "identity_id" {
  description = "Identité managée attachée à la machine. null si elle n'en a pas besoin."
  type        = string
  default     = null
}

variable "tags" {
  description = "Étiquettes obligatoires."
  type        = map(string)
}

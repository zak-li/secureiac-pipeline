# Les règles sont déclarées dans le NSG, et non en ressources séparées : une règle ajoutée
# à la main apparaît alors comme un écart dans terraform plan (scénario 4).
resource "azurerm_network_security_group" "this" {
  name                = "nsg-${var.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  dynamic "security_rule" {
    for_each = var.inbound_rules

    content {
      name                       = security_rule.value.name
      priority                   = security_rule.value.priority
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = security_rule.value.protocol
      source_port_range          = "*"
      destination_address_prefix = "*"

      # Azure n'accepte les balises (« Internet ») et « * » que dans les attributs au singulier.
      source_address_prefix   = length(security_rule.value.sources) == 1 ? security_rule.value.sources[0] : null
      source_address_prefixes = length(security_rule.value.sources) == 1 ? null : security_rule.value.sources
      destination_port_range  = length(security_rule.value.ports) == 1 ? security_rule.value.ports[0] : null
      destination_port_ranges = length(security_rule.value.ports) == 1 ? null : security_rule.value.ports
    }
  }

  dynamic "security_rule" {
    for_each = var.outbound_rules

    content {
      name                         = security_rule.value.name
      priority                     = security_rule.value.priority
      direction                    = "Outbound"
      access                       = "Allow"
      protocol                     = "Tcp"
      source_port_range            = "*"
      source_address_prefixes      = security_rule.value.sources
      destination_address_prefixes = security_rule.value.destinations
      destination_port_ranges      = security_rule.value.ports
    }
  }

  # Remplace la règle Azure par défaut qui autorise tout le trafic interne au réseau virtuel.
  security_rule {
    name                       = "DenyAllInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    source_address_prefix      = "*"
    destination_port_range     = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  subnet_id                 = var.subnet_id
  network_security_group_id = azurerm_network_security_group.this.id
}

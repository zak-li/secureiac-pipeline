locals {
  routed_subnets = { for name, subnet in var.subnets : name => subnet if length(subnet.routes) > 0 }
}

resource "azurerm_virtual_network" "this" {
  name                = "vnet-${var.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each = var.subnets

  name                            = "snet-${each.key}"
  resource_group_name             = var.resource_group_name
  virtual_network_name            = azurerm_virtual_network.this.name
  address_prefixes                = [each.value.cidr]
  default_outbound_access_enabled = false
}

# Force le trafic entre zones et vers l'extérieur à traverser le pare-feu.
resource "azurerm_route_table" "this" {
  for_each = local.routed_subnets

  name                = "rt-${var.name}-${each.key}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  dynamic "route" {
    for_each = each.value.routes

    content {
      name                   = route.key
      address_prefix         = route.value.prefix
      next_hop_type          = "VirtualAppliance"
      next_hop_in_ip_address = route.value.next_hop_ip
    }
  }
}

resource "azurerm_subnet_route_table_association" "this" {
  for_each = local.routed_subnets

  subnet_id      = azurerm_subnet.this[each.key].id
  route_table_id = azurerm_route_table.this[each.key].id
}

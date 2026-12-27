# Tests hors ligne : le provider est simulé, aucune ressource Azure n'est créée.

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = { subscription_id = "00000000-0000-0000-0000-000000000000" }
  }
  mock_data "azurerm_user_assigned_identity" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id" }
  }
  mock_resource "azurerm_subnet" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/snet" }
  }
  mock_resource "azurerm_network_security_group" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/networkSecurityGroups/nsg" }
  }
  mock_resource "azurerm_route_table" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/routeTables/rt" }
  }
  mock_resource "azurerm_network_interface" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/networkInterfaces/nic" }
  }
  mock_resource "azurerm_public_ip" {
    defaults = {
      id         = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/publicIPAddresses/pip"
      ip_address = "203.0.113.50"
    }
  }
}

variables {
  owner          = "test"
  ssh_public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGNst6+3zDm40TU7m2XRjJyBNK3xxN7wITnpJLx5DZI9 test"
}

run "filtrage_par_defaut" {
  assert {
    condition = alltrue([
      for zone in module.security : anytrue([for rule in zone.rules : rule.access == "Deny" && rule.priority == 4096 && rule.source_address_prefix == "*"])
    ])
    error_message = "Chaque zone doit finir par un refus de tout trafic entrant."
  }

  assert {
    condition = toset(flatten([
      for name, zone in module.security : [
        for rule in zone.rules : "${name}:${rule.destination_port_range}"
        if rule.access == "Allow" && contains(["Internet", "*", "0.0.0.0/0"], coalesce(rule.source_address_prefix, "-"))
      ]
    ])) == toset(["k3s:443"])
    error_message = "Seul le port 443 du site cloud peut être ouvert à Internet."
  }

  # Sans cette règle, le trafic sorti du tunnel est bloqué par les règles sortantes d'Azure.
  assert {
    condition = anytrue([
      for rule in module.security["dmz"].rules :
      rule.direction == "Outbound" && rule.access == "Allow" &&
      contains(rule.source_address_prefixes, "10.99.0.0/30") && contains(rule.destination_port_ranges, "5432")
    ])
    error_message = "Le pare-feu doit pouvoir transmettre le trafic du VPN vers les zones internes."
  }

  assert {
    condition = alltrue([
      for name in ["k3s", "dmz"] : alltrue([for rule in module.security[name].rules : rule.destination_port_range != "22"])
    ])
    error_message = "Sans admin_cidrs, aucun accès SSH ne doit être ouvert sur les machines exposées."
  }

  assert {
    condition = alltrue([
      for name in ["k3s", "dmz"] : alltrue([
        for rule in module.security[name].rules : rule.source_address_prefix == "203.0.113.50" if rule.destination_port_range == "51820"
      ])
    ])
    error_message = "Le VPN ne doit accepter que l'autre extrémité."
  }
}

run "trafic_force_par_le_pare_feu" {
  assert {
    condition = alltrue([
      for zone in ["app", "db"] : alltrue([for route in module.network_onprem.routes[zone] : route.next_hop_in_ip_address == "10.20.0.4"])
    ])
    error_message = "Les zones app et db doivent sortir par le pare-feu."
  }

  assert {
    condition     = output.private_ips == { k3s = "10.10.1.4", fw = "10.20.0.4", app = "10.20.10.4", db = "10.20.20.4" }
    error_message = "Le plan d'adressage ne correspond pas à la documentation."
  }
}

run "ssh_limite_aux_administrateurs" {
  variables {
    admin_cidrs = ["203.0.113.10/32"]
  }

  assert {
    condition = alltrue([
      for name in ["k3s", "dmz"] : length([
        for rule in module.security[name].rules : rule if rule.destination_port_range == "22" && rule.source_address_prefix == "203.0.113.10/32"
      ]) == 1
    ])
    error_message = "L'adresse déclarée doit pouvoir se connecter en SSH, et elle seule."
  }
}

run "refuse_ssh_ouvert_a_tous" {
  command = plan

  variables {
    admin_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.admin_cidrs]
}

run "refuse_deux_sites_dans_la_meme_region" {
  command = plan

  variables {
    onprem_location = "swedencentral"
  }

  expect_failures = [var.onprem_location]
}

data "azurerm_client_config" "current" {}

locals {
  tags = {
    project     = var.project
    environment = "prod"
    owner       = var.owner
    managed_by  = "terraform"
  }

  sites = {
    cloud = {
      resource_group = "rg-${var.project}-cloud"
      location       = var.cloud_location
      cidr           = "10.10.0.0/16"
    }
    onprem = {
      resource_group = "rg-${var.project}-onprem"
      location       = var.onprem_location
      cidr           = "10.20.0.0/16"
    }
  }

  zones = {
    k3s = "10.10.1.0/24"
    dmz = "10.20.0.0/24"
    app = "10.20.10.0/24"
    db  = "10.20.20.0/24"
  }

  # Azure réserve les quatre premières adresses de chaque sous-réseau.
  hosts = { for zone, cidr in local.zones : zone => cidrhost(cidr, 4) }

  # Nom public du site cloud, nécessaire au certificat TLS.
  dns_label = "${var.project}-${substr(sha1(data.azurerm_client_config.current.subscription_id), 0, 8)}"

  vpn_cidr = "10.99.0.0/30"
  vpn_port = "51820"

  # Le trafic des pods sort par le tunnel avec l'adresse VPN du nœud k3s.
  cloud_sources = [local.zones.k3s, local.vpn_cidr]
}

# --- Adresses publiques : une par extrémité du VPN ---

resource "azurerm_public_ip" "gateway" {
  for_each = local.sites

  name                = "pip-${each.key}"
  resource_group_name = each.value.resource_group
  location            = each.value.location
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = each.key == "cloud" ? local.dns_label : null
  tags                = merge(local.tags, { zone = each.key })
}

# Identités créées par bootstrap : le pipeline peut les attacher, pas les modifier.
data "azurerm_user_assigned_identity" "machine" {
  for_each = toset(["k3s", "app", "db"])

  name                = "id-${var.project}-vm-${each.key}"
  resource_group_name = "rg-${var.project}-mgmt"
}

# --- Réseaux : aucun peering, les deux sites ne communiquent que par le VPN ---

module "network_cloud" {
  source = "../../modules/network"

  name                = "cloud"
  resource_group_name = local.sites.cloud.resource_group
  location            = local.sites.cloud.location
  address_space       = local.sites.cloud.cidr
  tags                = merge(local.tags, { zone = "cloud" })

  subnets = {
    k3s = { cidr = local.zones.k3s }
  }
}

module "network_onprem" {
  source = "../../modules/network"

  name                = "onprem"
  resource_group_name = local.sites.onprem.resource_group
  location            = local.sites.onprem.location
  address_space       = local.sites.onprem.cidr
  tags                = merge(local.tags, { zone = "onprem" })

  subnets = {
    dmz = { cidr = local.zones.dmz }
    app = {
      cidr = local.zones.app
      routes = {
        default = { prefix = "0.0.0.0/0", next_hop_ip = local.hosts.dmz }
        to-db   = { prefix = local.zones.db, next_hop_ip = local.hosts.dmz }
      }
    }
    db = {
      cidr = local.zones.db
      routes = {
        default = { prefix = "0.0.0.0/0", next_hop_ip = local.hosts.dmz }
        to-app  = { prefix = local.zones.app, next_hop_ip = local.hosts.dmz }
      }
    }
  }
}

# --- Filtrage par zone ---

locals {
  ssh_from_admins = length(var.admin_cidrs) == 0 ? [] : [
    { name = "AllowSshFromAdmins", priority = 100, protocol = "Tcp", sources = var.admin_cidrs, ports = ["22"] },
  ]

  firewall_zones = {
    k3s = {
      site      = "cloud"
      subnet_id = module.network_cloud.subnet_ids.k3s
      rules = concat(local.ssh_from_admins, [
        { name = "AllowHttps", priority = 200, protocol = "Tcp", sources = ["Internet"], ports = ["443"] },
        { name = "AllowVpnFromOnprem", priority = 210, protocol = "Udp", sources = [azurerm_public_ip.gateway["onprem"].ip_address], ports = [local.vpn_port] },
      ])
    }

    dmz = {
      site      = "onprem"
      subnet_id = module.network_onprem.subnet_ids.dmz
      rules = concat(local.ssh_from_admins, [
        { name = "AllowVpnFromCloud", priority = 200, protocol = "Udp", sources = [azurerm_public_ip.gateway["cloud"].ip_address], ports = [local.vpn_port] },
        # Trafic routé entre zones : le filtrage fin est fait par nftables sur le pare-feu.
        { name = "AllowInternalZones", priority = 210, protocol = "*", sources = [local.zones.app, local.zones.db], ports = ["*"] },
      ])
      # Le trafic sorti du tunnel garde l'adresse du VPN, inconnue du réseau virtuel : Azure le refuserait.
      outbound = [
        { name = "AllowCloudToZones", priority = 100, sources = local.cloud_sources, destinations = [local.zones.app, local.zones.db], ports = ["5432", "8080", "9100"] },
      ]
    }

    app = {
      site      = "onprem"
      subnet_id = module.network_onprem.subnet_ids.app
      rules = [
        { name = "AllowSshFromFirewall", priority = 100, protocol = "Tcp", sources = ["${local.hosts.dmz}/32"], ports = ["22"] },
        { name = "AllowApiFromCloud", priority = 200, protocol = "Tcp", sources = local.cloud_sources, ports = ["8080"] },
        { name = "AllowMetricsFromCloud", priority = 210, protocol = "Tcp", sources = local.cloud_sources, ports = ["9100"] },
      ]
    }

    db = {
      site      = "onprem"
      subnet_id = module.network_onprem.subnet_ids.db
      rules = [
        { name = "AllowSshFromFirewall", priority = 100, protocol = "Tcp", sources = ["${local.hosts.dmz}/32"], ports = ["22"] },
        { name = "AllowPostgresFromApp", priority = 200, protocol = "Tcp", sources = [local.zones.app], ports = ["5432"] },
        # Vault crée et révoque les comptes dynamiques à travers le VPN.
        { name = "AllowPostgresFromVault", priority = 210, protocol = "Tcp", sources = local.cloud_sources, ports = ["5432"] },
        { name = "AllowMetricsFromCloud", priority = 220, protocol = "Tcp", sources = local.cloud_sources, ports = ["9100"] },
      ]
    }
  }
}

module "security" {
  source   = "../../modules/security"
  for_each = local.firewall_zones

  name                = each.key
  resource_group_name = local.sites[each.value.site].resource_group
  location            = local.sites[each.value.site].location
  subnet_id           = each.value.subnet_id
  inbound_rules       = each.value.rules
  outbound_rules      = try(each.value.outbound, [])
  tags                = merge(local.tags, { zone = each.key })
}

# --- Machines ---

locals {
  machines = {
    k3s = {
      site          = "cloud"
      subnet_id     = module.network_cloud.subnet_ids.k3s
      size          = "Standard_B2as_v2"
      disk_size_gb  = 64
      public_ip_id  = azurerm_public_ip.gateway["cloud"].id
      ip_forwarding = true
    }
    fw = {
      zone          = "dmz"
      site          = "onprem"
      subnet_id     = module.network_onprem.subnet_ids.dmz
      public_ip_id  = azurerm_public_ip.gateway["onprem"].id
      ip_forwarding = true
    }
    app = {
      site      = "onprem"
      subnet_id = module.network_onprem.subnet_ids.app
    }
    db = {
      site      = "onprem"
      subnet_id = module.network_onprem.subnet_ids.db
    }
  }
}

module "compute" {
  source   = "../../modules/compute"
  for_each = local.machines

  name                = "${var.project}-${each.key}"
  resource_group_name = local.sites[each.value.site].resource_group
  location            = local.sites[each.value.site].location
  size                = try(each.value.size, "Standard_B2ats_v2")
  disk_size_gb        = try(each.value.disk_size_gb, 30)
  subnet_id           = each.value.subnet_id
  private_ip          = local.hosts[try(each.value.zone, each.key)]
  public_ip_id        = try(each.value.public_ip_id, null)
  ip_forwarding       = try(each.value.ip_forwarding, false)
  identity_id         = try(data.azurerm_user_assigned_identity.machine[each.key].id, null)
  ssh_public_key      = var.ssh_public_key
  tags                = merge(local.tags, { zone = try(each.value.zone, each.key) })

  # Aucune machine ne démarre dans un sous-réseau non filtré.
  depends_on = [module.security]
}

output "public_ips" {
  description = "Adresses publiques des deux extrémités du VPN."
  value       = { for site, ip in azurerm_public_ip.gateway : site => ip.ip_address }
}

output "cloud_fqdn" {
  description = "Nom public de l'application."
  value       = azurerm_public_ip.gateway["cloud"].fqdn
}

output "private_ips" {
  description = "Adresses privées des machines, pour l'inventaire Ansible."
  value       = { for name, machine in module.compute : name => machine.private_ip }
}

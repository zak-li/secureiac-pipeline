output "private_ip" {
  description = "Adresse IP privée."
  value       = azurerm_network_interface.this.ip_configuration[0].private_ip_address
}

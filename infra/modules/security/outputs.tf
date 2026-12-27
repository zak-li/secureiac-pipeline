output "rules" {
  description = "Règles effectives du NSG."
  value       = azurerm_network_security_group.this.security_rule
}

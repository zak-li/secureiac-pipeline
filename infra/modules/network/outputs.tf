output "subnet_ids" {
  description = "Identifiants des sous-réseaux, par zone."
  value       = { for name, subnet in azurerm_subnet.this : name => subnet.id }
}

output "routes" {
  description = "Routes imposées, par zone."
  value       = { for name, table in azurerm_route_table.this : name => table.route }
}

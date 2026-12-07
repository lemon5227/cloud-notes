# Printed after `tofu apply`; read again any time with `tofu output`.
output "resource_group" {
  value = azurerm_resource_group.main.name
}

output "vm_name" {
  value = azurerm_linux_virtual_machine.app.name
}

output "public_ip" {
  value = azurerm_public_ip.app.ip_address
}

output "app_url" {
  description = "The web application (answers after the first pipeline run)."
  value       = "http://${azurerm_public_ip.app.fqdn}"
}

output "deployer_role_assigned" {
  value = length(azurerm_role_assignment.deployer) == 1
}

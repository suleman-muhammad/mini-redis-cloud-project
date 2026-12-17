output "resource_group_name" {
  description = "Name of the provisioned Azure resource group."
  value       = azurerm_resource_group.app.name
}

output "vm_name" {
  description = "Name of the provisioned Linux VM."
  value       = azurerm_linux_virtual_machine.app.name
}

output "public_ip_address" {
  description = "Static Public IP of the VM (point your A record here)."
  value       = azurerm_public_ip.app.ip_address
}

output "azure_fqdn" {
  description = "Azure-managed FQDN for the VM Public IP (can be used as a CNAME target)."
  value       = azurerm_public_ip.app.fqdn
}

output "app_url" {
  description = "Public HTTPS URL of the web application once DNS is pointed and CI/CD deploys."
  value       = "https://${var.app_domain}"
}

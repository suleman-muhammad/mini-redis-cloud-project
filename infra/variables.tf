variable "resource_group_name" {
  description = "Name of the Azure resource group for the deployment."
  type        = string
  default     = "rg-miniredis-cloud"
}

variable "location" {
  description = "Azure region for all provisioned resources."
  type        = string
  default     = "swedencentral"
}

variable "vm_name" {
  description = "Name of the Linux virtual machine."
  type        = string
  default     = "vm-miniredis-cloud"
}

variable "vm_size" {
  description = "Azure VM SKU (Gen2 compatible)."
  type        = string
  default     = "Standard_B2ts_v2"
}

variable "admin_username" {
  description = "Linux admin username on the VM."
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  description = "Local path to an SSH public key required by Azure VM creation (SSH port 22 remains closed in NSG)."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "dns_label" {
  description = "Region-unique DNS label for the Azure Static Public IP."
  type        = string
}

variable "app_domain" {
  description = "Custom public domain pointed to this VM for Caddy HTTPS."
  type        = string
  default     = "redis.suleman.app"
}

variable "environment" {
  description = "Deployment environment tag."
  type        = string
  default     = "prod"
}

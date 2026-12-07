# Input variables. Values come from terraform.tfvars (not in Git; copy
# terraform.tfvars.example). Only subscription_id and location have no default.

variable "subscription_id" {
  description = "Azure subscription ID (az account show --query id -o tsv)."
  type        = string
}

variable "location" {
  description = "Azure region allowed by your subscription's policy, e.g. polandcentral."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group that holds every resource of this project. The pipeline uses the same name."
  type        = string
  default     = "cloud-notes-rg"
}

variable "vm_name" {
  description = "Name of the VM. The pipeline uses the same name."
  type        = string
  default     = "cloud-notes-vm"
}

variable "vm_size" {
  description = "VM size: 2 vCPU burstable, 1 GiB memory (the size used in the labs)."
  type        = string
  default     = "Standard_B2ats_v2"
}

variable "admin_username" {
  description = "Linux admin user. Needed by Azure, but SSH is not opened (no port 22 rule)."
  type        = string
  default     = "azureuser"
}

variable "vnet_cidr" {
  description = "Address space of the virtual network."
  type        = string
  default     = "10.10.0.0/16"
}

variable "subnet_cidr" {
  description = "Address range of the VM's subnet."
  type        = string
  default     = "10.10.1.0/24"
}

variable "http_source" {
  description = "Who may reach port 80. \"Internet\" for the public demo; a CIDR such as \"203.0.113.7/32\" to restrict it."
  type        = string
  default     = "Internet"
}

variable "deployer_object_id" {
  description = "Object ID of the GitHub Actions service principal (az ad sp show --id <appId> --query id -o tsv). If set, it gets 'Virtual Machine Contributor' on the resource group. Leave empty to skip."
  type        = string
  default     = ""
}

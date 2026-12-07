# The resource group: one folder for everything this project creates.
# `tofu destroy` (or deleting the group) removes all of it.
resource "azurerm_resource_group" "main" {
  name     = var.resource_group_name
  location = var.location
  tags     = local.tags
}

locals {
  tags = {
    project = "cloud-notes"
    course  = "elte-cloud-native-2026"
  }
}

# A short random suffix for the globally unique DNS name of the public IP.
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

# Which plugins (providers) OpenTofu downloads at `tofu init`, and their versions.
# .terraform.lock.hcl pins the exact versions and is committed to Git.
terraform {
  required_version = ">= 1.8.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}

# Authenticates with your `az login` session (Azure CLI); no secret in files.
provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

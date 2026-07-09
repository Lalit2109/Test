terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.100"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 1.13"
    }
  }

  # No backend configured here on purpose — wire this into whatever backend
  # (azurerm/remote/etc.) the rest of your Terraform estate already uses,
  # e.g. via a backend.hcl passed to `terraform init -backend-config=`.
}

provider "azurerm" {
  features {}
}

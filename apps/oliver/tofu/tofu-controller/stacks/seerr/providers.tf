terraform {
  required_version = ">= 1.12.1"

  required_providers {
    seerr = {
      source  = "registry.opentofu.org/josh-archer/seerr"
      version = "2.5.2"
    }
  }

  backend "kubernetes" {
    secret_suffix = "seerr"
    namespace     = "tofu"
  }
}

provider "seerr" {
  url     = var.seerr_endpoint
  api_key = var.seerr_api_key
}

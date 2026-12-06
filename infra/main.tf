terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  # El bucket de estado se crea una sola vez a mano (ver README).
  backend "s3" {
    bucket       = "embalses-colombia-tfstate-025627370678"
    key          = "embalses/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "embalses-colombia"
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "actual" {}

locals {
  cuenta           = data.aws_caller_identity.actual.account_id
  bucket_datos     = "embalses-colombia"
  bucket_dashboard = "embalses-colombia-dashboard-${local.cuenta}"
}

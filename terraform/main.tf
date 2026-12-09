terraform {
  required_version = "~> 1.17.0"

  # Partial configuration; values come from the ignored `backend.hcl`.
  backend "oci" {}

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = "~> 9.15.0"
    }
  }
}

provider "oci" {
  region = var.region
}

variable "compartment_ocid" {
  description = "This setup uses the tenancy root."
  type        = string
}

variable "region" {
  description = ""
  type        = string
}

variable "availability_domain" {
  description = ""
  type        = string
}

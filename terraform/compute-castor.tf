resource "oci_core_instance" "castor" {
  compartment_id      = var.compartment_ocid
  availability_domain = var.availability_domain
  display_name        = "castor"

  source_details {
    source_type                     = "image"
    source_id                       = var.image_id_castor
    boot_volume_size_in_gbs         = 50
    is_preserve_boot_volume_enabled = false
  }

  create_vnic_details {
    display_name   = "castor"
    hostname_label = "castor"
    private_ip     = var.private_ip_castor
  }

  availability_config {
    is_live_migration_preferred = true
    recovery_action             = "RESTORE_INSTANCE"
  }

  state = "RUNNING"

  lifecycle {
    prevent_destroy = true
  }
}

variable "image_id_castor" {
  description = "Boot image OCID currently used by castor."
  type        = string
  # Oldest "Ubuntu 24 Minimal" image for AMD64
  default = "ocid1.image.oc1.phx.aaaaaaaa7lrrikhww2qdgf2wuayxyqulse65engkl4sfvi3wradgqbcdtfzq"
}

variable "private_ip_castor" {
  description = "Private IP address for castor."
  type        = string
}

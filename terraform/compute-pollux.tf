resource "oci_core_instance" "pollux" {
  compartment_id      = var.compartment_ocid
  availability_domain = var.availability_domain
  display_name        = "pollux"

  source_details {
    source_type                     = "image"
    source_id                       = var.image_id_pollux
    boot_volume_size_in_gbs         = 50
    is_preserve_boot_volume_enabled = false
  }

  create_vnic_details {
    display_name   = "pollux"
    hostname_label = "pollux"
    private_ip     = var.private_ip_pollux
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

variable "image_id_pollux" {
  description = "Boot image OCID currently used by pollux."
  type        = string
  # Oldest "Ubuntu 24 Minimal" image for AMD64
  default = "ocid1.image.oc1.phx.aaaaaaaa7lrrikhww2qdgf2wuayxyqulse65engkl4sfvi3wradgqbcdtfzq"
}

variable "private_ip_pollux" {
  description = "Private IP address for pollux."
  type        = string
}


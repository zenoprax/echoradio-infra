resource "oci_core_instance" "atlas" {
  compartment_id      = var.compartment_ocid
  availability_domain = var.availability_domain
  display_name        = "atlas"

  source_details {
    source_type                     = "image"
    source_id                       = var.image_id_atlas
    boot_volume_size_in_gbs         = 50
    is_preserve_boot_volume_enabled = false
  }

  create_vnic_details {
    display_name   = "atlas"
    hostname_label = "atlas"
    private_ip     = var.private_ip_atlas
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

variable "image_id_atlas" {
  description = "Boot image OCID currently used by atlas."
  type        = string
  # Oldest "Ubuntu 24 Minimal" image for ARM64
  default = "ocid1.image.oc1.phx.aaaaaaaame5af3onauf35n5nth4efynuag67gkakivhvp26othxzjfvj4ria"
}

variable "private_ip_atlas" {
  description = "Private IP address for atlas."
  type        = string
}

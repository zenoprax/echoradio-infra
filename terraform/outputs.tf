# Values consumed after an apply, e.g. `mise run tf:output` or Ansible inventory.
# Keep the instance map in sync with compute.tf.

locals {
  instances = {
    atlas  = oci_core_instance.atlas
    castor = oci_core_instance.castor
    pollux = oci_core_instance.pollux
  }
}

data "oci_core_image" "instances" {
  for_each = local.instances
  image_id = each.value.source_details[0].source_id
}

output "instances" {
  description = "Image name and IP addresses per instance, for inventory generation."

  value = {
    for name, instance in local.instances : name => {
      image_name = data.oci_core_image.instances[name].display_name
      public_ip  = instance.public_ip
      private_ip = instance.private_ip
    }
  }
}


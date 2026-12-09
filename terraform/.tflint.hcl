# TFLint configuration.
# `mise run lint:terraform` passes this file with an absolute path, because
# `tflint --chdir` changes the working directory before loading the config.
# Docs: https://github.com/terraform-linters/tflint/blob/master/docs/user-guide/config.md

tflint {
  required_version = ">= 0.60"
}

config {
  format           = "compact"
  call_module_type = "local"
  force            = false
}

# Bundled with TFLint; no `tflint --init` step is needed.
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

locals {
  grok_region = "us-chicago-1"
  grok_config = {
    region         = local.grok_region
    model          = "xai.grok-4.7"
    compartment_id = oci_identity_compartment.grok.id
    project_id     = oci_generative_ai_project.grok.id
  }
}

# Keep the key-management and Responses API grants inside this stack's own compartment.
resource "oci_identity_compartment" "grok" {
  provider       = oci.home
  compartment_id = var.compartment_ocid
  name           = "${var.name_prefix}-genai"
  description    = "Generative AI project and API keys for this Grok Build lab"
  enable_delete  = true
  freeform_tags  = local.tags
}

resource "oci_generative_ai_project" "grok" {
  provider       = oci.grok
  compartment_id = oci_identity_compartment.grok.id
  display_name   = "${var.name_prefix}-grok-build"
  freeform_tags  = local.tags

  lifecycle {
    precondition {
      # The OCI provider exposes the API subscription status as state.
      condition = anytrue([
        for subscription in data.oci_identity_region_subscriptions.tenancy.region_subscriptions :
        subscription.region_name == local.grok_region && subscription.state == "READY"
      ])
      error_message = "Grok Buildの自動設定には、テナンシでChicago (us-chicago-1) リージョンのサブスクリプションが必要です。"
    }
  }
}

resource "oci_identity_policy" "grok" {
  provider       = oci.home
  compartment_id = oci_identity_compartment.grok.id
  name           = "${var.name_prefix}-grok-access"
  description    = "Allow this VM to provision keys and allow API key authentication for Responses"
  statements = [
    "Allow any-user to {GENERATIVE_AI_APIKEY_CREATE, GENERATIVE_AI_APIKEY_INSPECT, GENERATIVE_AI_APIKEY_DELETE} in compartment id ${oci_identity_compartment.grok.id} where all {request.principal.type = 'instance', request.principal.id = '${oci_core_instance.dev.id}'}",
    "Allow any-user to manage generative-ai-response in compartment id ${oci_identity_compartment.grok.id} where all {request.principal.type = 'generativeaiapikey', request.principal.compartment.id = '${oci_identity_compartment.grok.id}'}",
  ]
  freeform_tags = local.tags
}

# API keys are created using OCI SDK on the VM. Remove them before deleting their
# compartment or the VM. Playbook-only updates do not replace this resource.
resource "terraform_data" "grok_key_cleanup" {
  depends_on = [oci_identity_policy.grok, oci_resourcemanager_private_endpoint.provisioner]
  input = {
    host           = data.oci_resourcemanager_private_endpoint_reachable_ip.vm.ip_address
    ssh_key        = tls_private_key.provisioner.private_key_openssh
    region         = local.grok_config.region
    compartment_id = local.grok_config.compartment_id
    project_id     = local.grok_config.project_id
  }
  triggers_replace = {
    instance = oci_core_instance.dev.id
    project  = oci_generative_ai_project.grok.id
  }
  connection {
    type        = "ssh"
    host        = self.input.host
    user        = "opc"
    agent       = false
    private_key = self.input.ssh_key
    timeout     = "5m"
  }
  provisioner "remote-exec" {
    when = destroy
    inline = [
      "if [ -x /opt/apexlang/apex-grok ] && [ -x /opt/apexlang/venv/bin/python ] && [ -f /etc/apexlang/grok.json ]; then /opt/apexlang/apex-grok --remove-managed-keys ${self.input.region} ${self.input.compartment_id} ${self.input.project_id}; fi",
    ]
  }
}

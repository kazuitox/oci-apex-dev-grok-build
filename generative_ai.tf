locals {
  grok_region   = "us-chicago-1"
  grok_key_name = "apex-grok-${substr(sha256("${oci_generative_ai_project.grok.id}:${oci_core_instance.dev.id}"), 0, 24)}"
  grok_config = {
    region         = local.grok_region
    model          = "xai.grok-4.7"
    compartment_id = var.compartment_ocid
    project_id     = oci_generative_ai_project.grok.id
    key_name       = local.grok_key_name
  }
}

resource "oci_generative_ai_project" "grok" {
  provider       = oci.grok
  compartment_id = var.compartment_ocid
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
  compartment_id = var.compartment_ocid
  name           = "${local.iam_policy_name_prefix}-grok-access"
  description    = "Allow only the development VM to create its Generative AI API key"
  statements = [
    "Allow any-user to {GENERATIVE_AI_APIKEY_CREATE, GENERATIVE_AI_APIKEY_INSPECT} in compartment id ${var.compartment_ocid} where request.instance.id = '${oci_core_instance.dev.id}'",
  ]
  freeform_tags = local.tags
}

# List the key metadata after Ansible provisions it. The secret is returned only
# to the VM by CreateApiKey or RenewApiKey and stays out of Terraform.
data "oci_generative_ai_apikeys" "grok" {
  provider       = oci.grok
  compartment_id = var.compartment_ocid
  display_name   = local.grok_key_name
  depends_on     = [terraform_data.configure]
}

locals {
  grok_key_ids = [
    for key in data.oci_generative_ai_apikeys.grok.api_key_collection[0].items :
    key.id if key.display_name == local.grok_key_name
  ]
  grok_key_id = try(one(local.grok_key_ids), null)
}

resource "oci_identity_policy" "grok_key" {
  provider       = oci.home
  compartment_id = var.compartment_ocid
  name           = "${local.iam_policy_name_prefix}-grok-key"
  description    = "Authorize only this Grok Build API key for Responses and limit key maintenance to the VM"
  statements = [
    "Allow any-user to manage generative-ai-response in compartment id ${var.compartment_ocid} where all {request.principal.type = 'generativeaiapikey', request.principal.id = '${coalesce(local.grok_key_id, "missing")}'}",
    "Allow any-user to manage generative-ai-apikey in compartment id ${var.compartment_ocid} where all {request.instance.id = '${oci_core_instance.dev.id}', target.resource.id = '${coalesce(local.grok_key_id, "missing")}', request.operation = 'RenewApiKey'}",
    "Allow any-user to {GENERATIVE_AI_APIKEY_DELETE} in compartment id ${var.compartment_ocid} where all {request.instance.id = '${oci_core_instance.dev.id}', target.resource.id = '${coalesce(local.grok_key_id, "missing")}'}",
  ]
  freeform_tags = local.tags

  lifecycle {
    precondition {
      condition     = length(local.grok_key_ids) == 1
      error_message = "Grok Build用のAPIキーを一意に確認できません。VMの構成処理とGenerative AI APIキーの一覧を確認してください。"
    }
  }
}

# Preserve the maintenance policy and SSH path until the API key is deleted.
resource "terraform_data" "grok_key_cleanup" {
  depends_on = [oci_identity_policy.grok_key, oci_resourcemanager_private_endpoint.provisioner]
  input = {
    host           = data.oci_resourcemanager_private_endpoint_reachable_ip.vm.ip_address
    ssh_key        = tls_private_key.provisioner.private_key_openssh
    region         = local.grok_config.region
    compartment_id = local.grok_config.compartment_id
    project_id     = local.grok_config.project_id
    key_id         = local.grok_key_id
  }
  triggers_replace = {
    instance = oci_core_instance.dev.id
    project  = oci_generative_ai_project.grok.id
    key      = local.grok_key_id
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
      "if [ -x /opt/apexlang/apex-grok ] && [ -x /opt/apexlang/venv/bin/python ] && [ -f /etc/apexlang/grok.json ]; then /opt/apexlang/apex-grok --remove-managed-keys ${self.input.region} ${self.input.compartment_id} ${self.input.project_id} ${lookup(self.input, "key_id", "")}; fi",
    ]
  }
}

data "oci_identity_region_subscriptions" "tenancy" {
  tenancy_id = var.tenancy_ocid
}

# Uses the default OCI provider for the selected Compute and ADB region.
data "oci_identity_availability_domains" "deployment" {
  compartment_id = var.tenancy_ocid
}

# Lookup a user-selected, fixed image, not a rolling latest-image list.
data "oci_core_image" "selected" {
  image_id = var.image_ocid
}

locals {
  home_region = one([
    for subscription in data.oci_identity_region_subscriptions.tenancy.region_subscriptions :
    subscription.region_name if subscription.is_home_region
  ])
  availability_domains = [for domain in data.oci_identity_availability_domains.deployment.availability_domains : domain.name]
  selected_availability_domain = one([
    for name in local.availability_domains : name
    if name == var.availability_domain || endswith(name, "-${var.availability_domain}")
  ])
  allowed_cidrs = distinct([for entry in split(",", var.allowed_client_cidrs) : trimspace(entry)])
  subnet_cidr   = cidrsubnet(var.vcn_cidr, 8, 0)
  tags          = { project = "APEXlang", stack = var.name_prefix }
}

resource "terraform_data" "guardrails" {
  lifecycle {
    precondition {
      condition = anytrue([
        for subscription in data.oci_identity_region_subscriptions.tenancy.region_subscriptions :
        subscription.region_name == var.region && subscription.state == "READY"
      ])
      error_message = "Compute・ADBの配置先には、このテナンシで利用可能な購読済みリージョンを選択してください。"
    }
    precondition {
      condition     = !var.initialize_apex || var.create_wallet_iam
      error_message = "APEX自動初期化にはWallet自動取得が必要です。手動Wallet構成ではinitialize_apexもfalseにしてください。"
    }
    precondition {
      condition     = local.selected_availability_domain != null
      error_message = "配置リージョン ${var.region} に指定した可用性ドメイン ${var.availability_domain} がありません。このリージョンの候補: ${join(", ", local.availability_domains)}"
    }
    precondition {
      condition = (
        data.oci_core_image.selected.operating_system == "Oracle Linux" &&
        startswith(data.oci_core_image.selected.operating_system_version, "8") &&
        can(regex("^Oracle-Linux-8\\.[0-9]+-[0-9]", data.oci_core_image.selected.display_name))
      )
      error_message = "選択したComputeシェイプに対応する標準Oracle Linux 8 x86_64プラットフォームイメージを選択してください。"
    }
  }
}

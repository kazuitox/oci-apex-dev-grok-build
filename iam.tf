resource "oci_identity_policy" "wallet" {
  provider       = oci.home
  count          = var.create_wallet_iam ? 1 : 0
  compartment_id = var.compartment_ocid
  name           = "${var.name_prefix}-wallet-download"
  description    = "Download only this database wallet from the development VM"
  # request.instance.id is available only for instance principals.
  statements = [
    "Allow any-user to read autonomous-databases in compartment id ${var.compartment_ocid} where all {request.instance.id = '${oci_core_instance.dev.id}', target.id = '${oci_database_autonomous_database.lab.id}', request.operation = 'GenerateAutonomousDatabaseWallet'}"
  ]
  freeform_tags = local.tags
}

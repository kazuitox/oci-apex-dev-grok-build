output "ssh_command" {
  description = "許可CIDRからSSH鍵で接続。必要に応じて-iを追加してください。"
  value       = "ssh opc@${oci_core_instance.dev.public_ip}"
}

output "vm_public_ip" {
  value = oci_core_instance.dev.public_ip
}

output "deployment_region" {
  value = var.region
}

output "deployment_availability_domain" {
  value = local.selected_availability_domain
}

output "adb_ocid" {
  value = oci_database_autonomous_database.lab.id
}

output "apex_url" {
  value = oci_database_autonomous_database.lab.connection_urls[0].apex_url
}

output "database_actions_url" {
  value = oci_database_autonomous_database.lab.connection_urls[0].sql_dev_web_url
}

output "adb_low_service" {
  value = "${lower(local.effective_adb_name)}_low"
}

output "adb_database_name" {
  description = "実際に使用するADB名。自動命名時の乱数はstateに保存され、通常の再Applyでは変わりません。"
  value       = local.effective_adb_name
}

output "adb_display_name" {
  description = "OCIコンソール表示用のハイフン付き名称。SQL接続にはadb_database_nameを使用。"
  value       = local.adb_display_name
}

output "next_steps" {
  value      = var.initialize_apex ? "APEXLABのDBユーザー・Workspace・APEX画面用ユーザーを作成・検証済み。初期パスワードはRMに入力したADB ADMINと同じ。VMにopcでSSHし、grokでGrok Buildを起動できます。" : "VMにopcでSSHし、grokでGrok Buildを起動できます。APEXのWorkspaceとスキーマはREADMEの手順で準備してください。"
  depends_on = [oci_identity_policy.grok_key]
}

output "apex_login" {
  description = "パスワードの実値は出力しません。ブラウザでのログイン試験は別途必要です。"
  value = var.initialize_apex ? {
    workspace        = "APEXLAB"
    username         = "APEXLAB"
    database_user    = "APEXLAB"
    initial_password = "RMで指定したADB ADMINパスワードと同じ"
  } : null
  depends_on = [terraform_data.configure]
}

output "grok_start_command" {
  description = "opcでVMにSSHログインして実行。自動設定したOCI Generative AIを使い、AGENTS.mdを配置したディレクトリで起動します。"
  value       = "grok"
  depends_on  = [oci_identity_policy.grok_key]
}

output "grok_api_key_id" {
  description = "ChicagoのGenerative AIで手動削除するGrok用APIキーのOCID"
  value       = local.grok_key_id
  depends_on  = [oci_identity_policy.grok_key]
}

output "wallet_iam_enabled" {
  value = var.create_wallet_iam
}

output "deployment_mode" {
  description = "Autonomous Databaseの料金と容量の構成。"
  value       = "Paid ADB: 2 ECPU / 20 GB (LICENSE_INCLUDED)"
}

output "provisioning_status" {
  description = "Ansibleが完了した場合だけ成功状態を出力します。"
  value       = var.initialize_apex ? "Ansible completed: tools, wallet and APEXLAB ready; DB login and APEX account password verified" : (var.create_wallet_iam ? "Ansible completed: tools and wallet ready; APEX initialization disabled" : "Ansible completed: tools ready; manual wallet import required")
  depends_on  = [terraform_data.configure]
}

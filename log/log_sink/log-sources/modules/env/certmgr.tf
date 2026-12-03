# [一覧No.23] Certificate Manager（リージョン、自己管理証明書）
#   管理操作 → Admin Activity（serviceName="certificatemanager.googleapis.com"）
#   有効期限ログ → log_id("certificatemanager.googleapis.com/certificates_expiry")（state=CLOSE_TO_EXPIRY / EXPIRED）
#   【要確認】有効期限ログが「いつ・どの証明書（自己管理／リージョン）」に出るかは公式ドキュメントで未確認。
#   有効期間の短い自己署名証明書をアップロードして、実際に出るかを見る。

resource "tls_private_key" "cert" {
  for_each = var.cert_validity_hours

  algorithm   = "ECDSA"
  ecdsa_curve = "P256"
}

resource "tls_self_signed_cert" "cert" {
  for_each = var.cert_validity_hours

  private_key_pem       = tls_private_key.cert[each.key].private_key_pem
  validity_period_hours = each.value

  subject {
    common_name  = "${each.key}.${local.p}.example.internal"
    organization = "logsink-verify"
  }

  dns_names    = ["${each.key}.${local.p}.example.internal"]
  allowed_uses = ["digital_signature", "key_encipherment", "server_auth"]
}

resource "google_certificate_manager_certificate" "this" {
  for_each = var.cert_validity_hours

  name     = "${local.p}-${each.key}"
  location = var.region

  self_managed {
    pem_certificate = tls_self_signed_cert.cert[each.key].cert_pem
    pem_private_key = tls_private_key.cert[each.key].private_key_pem
  }
}

# [一覧No.24] Certificate Authority Service
#   CA プール・CA の作成 → Admin Activity
#   証明書の発行（CreateCertificate）→ Data Access の DATA_WRITE（監査設定はルートの apis.tf）
#   証明書の発行は検証手順で gcloud から行う（DevOps 階層は証明書を保存しないため Terraform では管理しない）

resource "google_privateca_ca_pool" "this" {
  count = var.enable_cas ? 1 : 0

  name     = "${local.p}-ca-pool-01"
  location = var.region
  tier     = "DEVOPS"

  publishing_options {
    publish_ca_cert = false
    publish_crl     = false
  }
}

resource "google_privateca_certificate_authority" "this" {
  count = var.enable_cas ? 1 : 0

  pool                     = google_privateca_ca_pool.this[0].name
  certificate_authority_id = "${local.p}-root-ca-01"
  location                 = var.region
  type                     = "SELF_SIGNED"
  lifetime                 = "31536000s" # 1 年

  config {
    subject_config {
      subject {
        common_name  = "${local.p} root CA (logsink-verify)"
        organization = "logsink-verify"
      }
    }
    x509_config {
      ca_options {
        is_ca = true
      }
      key_usage {
        base_key_usage {
          cert_sign = true
          crl_sign  = true
        }
        extended_key_usage {}
      }
    }
  }

  key_spec {
    algorithm = "EC_P256_SHA256"
  }

  # 検証用: destroy で即時削除する（既定は 30 日の猶予期間）
  deletion_protection                    = false
  skip_grace_period                      = true
  ignore_active_certificates_on_deletion = true
}

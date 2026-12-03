terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 7.0, < 8.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = ">= 4.0, < 5.0"
    }
  }

  # 検証用のためローカル state（.gitignore 済み）。証明書の秘密鍵が state に入るので共有しない。
}

provider "google" {
  project = var.project_id
  default_labels = {
    purpose = "logsink-verify"
  }
}

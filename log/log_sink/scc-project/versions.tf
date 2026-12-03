terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 7.0, < 8.0"
    }
  }

  # 検証用のためローカル state（.gitignore 済み）
}

provider "google" {
  project = var.project_id
  # SCC API はユーザー認証情報だと quota project が必須（無いと 403 SERVICE_DISABLED）
  user_project_override = true
  billing_project       = var.project_id
  default_labels = {
    purpose = "logsink-verify"
  }
}

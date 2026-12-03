variable "project_id" {
  description = "検証用プロジェクト ID"
  type        = string
}

# 命名規則: <sys>-<env>-<種別>-<連番>（例: demo-h-web-01, demo-d-ilb-fr-01）
#   env: h = 本番（東京）, d = 災対（大阪）。同じプロジェクトに同居させ、名前の接頭辞でログを振り分けられるかを検証する
variable "sys" {
  description = "システム識別子"
  type        = string
  default     = "demo"
}

variable "envs" {
  description = "作る環境。キーが環境識別子（h / d）"
  type = map(object({
    region                 = string
    zones                  = list(string) # [0] に web-01 と batch-01、[1] に web-02
    subnet_cidr            = string
    proxy_only_subnet_cidr = string
    enable_cas             = optional(bool, true)
    enable_test_traffic    = optional(bool, true)
  }))
  default = {
    h = {
      region                 = "asia-northeast1"
      zones                  = ["asia-northeast1-a", "asia-northeast1-b"]
      subnet_cidr            = "10.10.0.0/24"
      proxy_only_subnet_cidr = "10.10.255.0/24"
    }
  }
}

variable "machine_type" {
  type    = string
  default = "e2-micro"
}

variable "scheduler_time_zone" {
  type    = string
  default = "Asia/Tokyo"
}

# Certificate Manager の有効期限ログ（CLOSE_TO_EXPIRY / EXPIRED）を出すための自己署名証明書の有効期間
variable "cert_validity_hours" {
  type = map(number)
  default = {
    "cert-01" = 480 # 20 日: 期限間近（CLOSE_TO_EXPIRY）を想定
    "cert-02" = 3   # 3 時間: 期限切れ（EXPIRED）を想定
    "cert-03" = 120 # 5 日: 作成直後から「期限の 10 日前」に入る（CLOSE_TO_EXPIRY が 1 日 1 回出るはず）
  }
}

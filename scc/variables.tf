variable "project_id" {
  type = string
}

# Cloud Run ジョブ（確認用ランナー）の地域
variable "region" {
  type    = string
  default = "asia-northeast1"
}

# 確認用ジョブでログを遡る期間。_Default の保持は 30 日なので、それ以下にする
variable "freshness" {
  type    = string
  default = "10d"
}

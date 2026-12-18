variable "project_id" {
  description = "検証用 GCP プロジェクト ID"
  type        = string
}

variable "region" {
  type    = string
  default = "asia-northeast1"
}

variable "zone" {
  type    = string
  default = "asia-northeast1-a"
}

variable "name_prefix" {
  description = "リソース名の接頭辞（wli = windows language issue）"
  type        = string
  default     = "wli"
}

variable "subnet_cidr" {
  type    = string
  default = "10.60.0.0/24"
}

variable "image" {
  description = "公開イメージの最新（2026-12-16 作成）。本番相当の LCU（26100.34034）に近いものを、KB を当てずに用意するため"
  type        = string
  default     = "windows-cloud/windows-server-2025-dc-v20261216"
}

variable "machine_type" {
  description = "本番相当のマシンタイプは不明。当初は e2-standard-4。2026-12-18 午後に e2 の在庫切れで起動できず n2d-standard-2 に変更"
  type        = string
  default     = "n2d-standard-2"
}

variable "boot_disk_gb" {
  description = "イメージは 50GB。ISO（約 6.4GB）と展開したファイル（最大で同じくらい）、言語パックの追加の分を見込む"
  type        = number
  default     = 120
}

variable "boot_disk_type" {
  type    = string
  default = "pd-balanced"
}

variable "admin_user" {
  description = "SSH（メタデータの鍵）と RDP（reset-windows-password）で使うローカル管理者"
  type        = string
  default     = "wliadmin"
}

variable "ssh_public_key_path" {
  description = "本検証専用のパスフレーズなしの鍵（scratchpad に作る。リポジトリの外）"
  type        = string
}

# ---- 状態を切り替える変数（手順は README §5） ----
variable "vm_running" {
  description = "false で VM を止める（スナップショットを整合した状態で取るため）"
  type        = bool
  default     = true
}

variable "snapshots" {
  description = "作るスナップショットの名前の接尾辞（例: [\"base\", \"repro\"] → wli-win-base、wli-win-repro）。そのときのブートディスクから作る。消すとスナップショットも消える"
  type        = list(string)
  default     = []
}

variable "restore_snapshot" {
  description = "ブートディスクを作り直す元のスナップショットの接尾辞（null ならイメージから）。値を変えると、ディスクと VM が作り直される。同じ値で戻し直すときは -replace を使う"
  type        = string
  default     = null
}

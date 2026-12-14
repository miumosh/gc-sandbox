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
  description = "リソース名の接頭辞（wpt = windows patch）"
  type        = string
  default     = "wpt"
}

variable "subnet_cidr" {
  type    = string
  default = "10.40.0.0/24"
}

variable "image" {
  description = "検証依頼で指定されたイメージ（2026-10-26 作成、現在は DEPRECATED。作成はできる）"
  type        = string
  default     = "windows-cloud/windows-server-2025-dc-v20261026"
}

variable "machine_type" {
  description = "検証依頼の指定（N2 カスタム 6 vCPU／32GB）"
  type        = string
  default     = "n2-custom-6-32768"
}

variable "boot_disk_gb" {
  description = "イメージは 50GB。LCU（約 2.5GB の MSU）の展開とコンポーネントストアの増加に備えて 100GB にする"
  type        = number
  default     = 100
}

variable "boot_disk_type" {
  type    = string
  default = "pd-balanced"
}

variable "admin_user" {
  description = "SSH（メタデータ鍵）と RDP（reset-windows-password）で使うローカル管理者"
  type        = string
  default     = "wptadmin"
}

variable "ssh_public_key_path" {
  description = "本検証専用のパスフレーズなし鍵（scratchpad に作る。リポジトリの外）"
  type        = string
}

# ---- 状態を切り替える変数（手順は README §4） ----
variable "vm_running" {
  description = "false で VM を停止する（スナップショットを整合した状態で取るため）"
  type        = bool
  default     = true
}

variable "create_pre_patch_snapshot" {
  description = "true でパッチ適用前のスナップショット（<prefix>-win-pre-patch）を作る"
  type        = bool
  default     = false
}

variable "restore_from_snapshot" {
  description = "true でブートディスクをスナップショットから作り直す（ディスクと VM を置き換える）。2 回目以降の切り戻しは -replace を使う"
  type        = bool
  default     = false
}

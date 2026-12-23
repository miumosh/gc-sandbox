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
  description = "リソース名の接頭辞（ptc = patch）"
  type        = string
  default     = "ptc"
}

# 2 つのサブネットに分ける。Cloud NAT はサブネット単位でしか絞れないため、
# インターネットに出てよい Yum/Squid サーバだけを svc サブネットに置く。
variable "svc_cidr" {
  description = "Yum/Squid サーバ用サブネット（Cloud NAT あり）"
  type        = string
  default     = "10.30.0.0/24"
}

variable "client_cidr" {
  description = "クライアント用サブネット（閉域。NAT なし、限定公開の Google アクセスなし）"
  type        = string
  default     = "10.30.1.0/24"
}

variable "yum_ip" {
  description = "Yum/Squid サーバの内部 IP（クライアントの repo 定義に書くため固定）"
  type        = string
  default     = "10.30.0.10"
}

variable "image_rhel8" {
  description = "RHEL 8（ファミリー rhel-8 = 最新マイナーの 8.10）。8.8 は SAP 版しかないため使わない"
  type        = string
  default     = "rhel-cloud/rhel-8"
}

variable "image_rhel102" {
  description = "RHEL 10.2 の公開イメージは EUS 版"
  type        = string
  default     = "rhel-cloud/rhel-10-2-eus"
}

variable "yum_machine_type" {
  description = "dnf の依存解決と createrepo_c 用に 8GB メモリ"
  type        = string
  default     = "n2d-standard-2"
}

variable "client_machine_type" {
  type    = string
  default = "n2d-standard-2"
}

variable "yum_boot_disk_gb" {
  description = "Yum サーバのシステムディスク。/repo もここに置く（データディスクは分けない）。縮小はできない。T10 のオンライン拡張で 1000→1010 にしたので合わせてある（1000 のままだと plan に 1010→1000 の縮小が出て、apply は失敗する）"
  type        = number
  default     = 1010
}

variable "yum_boot_disk_type" {
  description = "停止中もかかるディスク代を抑えるため pd-standard（pd-balanced の約 4 割の単価）"
  type        = string
  default     = "pd-standard"
}

variable "ssh_user" {
  description = "VM に作るログインユーザー（metadata ssh-keys。sudo 可）"
  type        = string
  default     = "ptcadmin"
}

variable "ssh_public_key_path" {
  description = "本検証専用のパスフレーズなし鍵（scratchpad に作る。リポジトリの外）"
  type        = string
}

variable "create_rhel10_std" {
  description = "EUS → 標準 RHUI の切り替え検証（eus-to-rhui.md）用に、標準版の RHEL 10 を一時的に作る。証明書を取り出したら false に戻して削除する"
  type        = bool
  default     = false
}

variable "image_rhel10_std" {
  description = "標準版（非 EUS）の RHEL 10。ファミリー rhel-10 は最新マイナー"
  type        = string
  default     = "rhel-cloud/rhel-10"
}

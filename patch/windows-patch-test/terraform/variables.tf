variable "project_id" {
  description = "検証用 GCP プロジェクト ID"
  type        = string
}

variable "name_prefix" {
  description = "リソース名の接頭辞（wsp = WSUS patch）。Windows のコンピューター名（15 文字まで）にもなるので短くする"
  type        = string
  default     = "wsp"
}

# h = 本番（東京）、d = 災対（大阪）。同じプロジェクト・同じ VPC にリージョンで分けて置く
variable "sites" {
  description = "拠点ごとのリージョン、ゾーン、サブネット、固定 IP"
  type = map(object({
    label     = string
    region    = string
    zone      = string
    wsus_cidr = string # WSUS 用（Cloud NAT あり）
    srv_cidr  = string # DC とクライアント用（閉域）
    wsus_ip   = string
    dc_ip     = string
    client_ip = string
  }))
  default = {
    h = {
      label     = "本番"
      region    = "asia-northeast1"
      zone      = "asia-northeast1-a"
      wsus_cidr = "10.50.0.0/24"
      srv_cidr  = "10.50.1.0/24"
      wsus_ip   = "10.50.0.10"
      dc_ip     = "10.50.1.10"
      client_ip = "10.50.1.20"
    }
    d = {
      label     = "災対"
      region    = "asia-northeast2"
      zone      = "asia-northeast2-a"
      wsus_cidr = "10.50.10.0/24"
      srv_cidr  = "10.50.11.0/24"
      wsus_ip   = "10.50.10.10"
      dc_ip     = "10.50.11.10"
      client_ip = "10.50.11.20"
    }
  }
}

variable "vpc_cidr" {
  description = "VPC 内の通信の許可に使う集約範囲（上の 4 サブネットを含む）"
  type        = string
  default     = "10.50.0.0/16"
}

variable "image" {
  description = "Windows Server 2025 Datacenter の最新（ファミリー指定。2026-12-15 時点で windows-server-2025-dc-v20261210）"
  type        = string
  default     = "windows-cloud/windows-2025"
}

variable "machine_types" {
  description = "役割ごとのマシンタイプ。WSUS＋WID はメモリ 8GB を目安にする"
  type        = map(string)
  default = {
    wsus   = "e2-standard-2"
    dc     = "e2-standard-2"
    client = "e2-standard-2"
  }
}

variable "boot_disk_gb" {
  description = "イメージの既定（50GB）のまま"
  type        = number
  default     = 50
}

variable "wsus_data_disk_gb" {
  description = "WSUS のコンテンツ（W:\\WSUS）用のデータディスク。メタデータ中心なら小さくてよい。停止中もかかるので pd-standard"
  type        = number
  default     = 100
}

variable "admin_user" {
  description = "SSH（メタデータの鍵）と RDP（reset-windows-password）で使う管理者"
  type        = string
  default     = "wspadmin"
}

variable "ssh_public_key_path" {
  description = "本検証専用のパスフレーズなし鍵（scratchpad に作る。リポジトリの外）"
  type        = string
}

variable "vm_running" {
  description = "false で全 VM を停止する（停止中はディスクと NAT の IP だけかかる）"
  type        = bool
  default     = true
}

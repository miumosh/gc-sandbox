variable "project_id" {
  type = string
}

# 命名は log-sources と同じ <sys>-<env>-...。SCC はプロジェクト共通だが、置き場所として h（本番）側に寄せる
variable "sys" {
  type    = string
  default = "demo"
}

variable "env" {
  type    = string
  default = "h"
}

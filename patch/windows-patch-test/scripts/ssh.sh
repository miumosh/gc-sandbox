#!/usr/bin/env bash
# IAP トンネル経由で検証 VM に SSH する（Windows 側のシェルは既定で cmd.exe）。
#   使い方: ./ssh.sh <VM 名> [コマンド...]
#   例:     ./ssh.sh wsp-h-cli powershell -NoProfile -Command "Get-HotFix"
# ゾーンは VM 名から決める（-h- = 東京 asia-northeast1-a、-d- = 大阪 asia-northeast2-a）。
# 鍵は検証専用（パスフレーズなし、リポジトリ外）。WSP_SSH_KEY で変更できる。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"
vm=${1:?VM 名を指定してください}; shift
exec ssh "${SSH_OPTS[@]}" -o ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=$(zone_of "$vm") --verbosity=error" \
  "$WSP_USER@$vm" "$@"

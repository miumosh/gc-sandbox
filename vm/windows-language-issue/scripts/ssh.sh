#!/usr/bin/env bash
# IAP トンネル経由で wli-win に SSH する（Windows 側のシェルは既定で cmd.exe）。
#   使い方: ./ssh.sh [コマンド...]       例: ./ssh.sh powershell -NoProfile -Command "Get-HotFix"
# 鍵は検証専用（パスフレーズなし、リポジトリ外）。WLI_SSH_KEY で変更できる。
set -euo pipefail
key=${WLI_SSH_KEY:-/tmp/claude-1000/s/513699608615/scratchpad/wli_ed25519}
zone=${WLI_ZONE:-asia-northeast1-a}
vm=${WLI_VM:-wli-win}
exec ssh -i "$key" -o IdentitiesOnly=yes \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=$zone --verbosity=warning" \
  "wliadmin@$vm" "$@"

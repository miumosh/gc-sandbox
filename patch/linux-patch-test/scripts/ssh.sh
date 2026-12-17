#!/usr/bin/env bash
# IAP トンネル経由で検証 VM に SSH する。
#   使い方: ./ssh.sh <VM 名> [コマンド...]
# 鍵は検証専用（パスフレーズなし、リポジトリ外）。PTC_SSH_KEY で変更できる。
set -euo pipefail
vm=$1; shift
key=${PTC_SSH_KEY:-/tmp/claude-1000/s/882575249374/scratchpad/ptc_ed25519}
zone=${PTC_ZONE:-asia-northeast1-a}
exec ssh -i "$key" -o IdentitiesOnly=yes \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=$zone --verbosity=warning" \
  "ptcadmin@$vm" "$@"

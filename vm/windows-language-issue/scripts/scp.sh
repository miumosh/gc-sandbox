#!/usr/bin/env bash
# IAP 経由の scp。使い方: ./scp.sh <ローカル> wliadmin@wli-win:<リモート>（逆向きも可）
set -euo pipefail
key=${WLI_SSH_KEY:-/tmp/claude-1000/s/513699608615/scratchpad/wli_ed25519}
zone=${WLI_ZONE:-asia-northeast1-a}
exec scp -i "$key" -o IdentitiesOnly=yes \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=$zone --verbosity=warning" "$@"

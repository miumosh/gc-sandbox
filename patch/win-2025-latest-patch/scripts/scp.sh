#!/usr/bin/env bash
# IAP 経由の scp。使い方: ./scp.sh <ローカル> wptadmin@wpt-win:<リモート>（逆向きも可）
set -euo pipefail
key=${WPT_SSH_KEY:-/tmp/claude-1000/s/465289459682/scratchpad/wpt_ed25519}
zone=${WPT_ZONE:-asia-northeast1-a}
exec scp -i "$key" -o IdentitiesOnly=yes \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=$zone --verbosity=warning" "$@"

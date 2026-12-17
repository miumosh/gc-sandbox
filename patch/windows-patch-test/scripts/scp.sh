#!/usr/bin/env bash
# IAP 経由の scp。使い方: ./scp.sh <VM 名> <ローカル> <リモート>   例: ./scp.sh wsp-h-dc ps/dc-post.ps1 C:/wsp/
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"
vm=$1 src=$2 dst=$3
exec scp "${SSH_OPTS[@]}" -o ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=$(zone_of "$vm") --verbosity=error" \
  "$src" "$WSP_USER@$vm:$dst"

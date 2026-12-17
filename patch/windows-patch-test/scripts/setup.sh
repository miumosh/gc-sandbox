#!/usr/bin/env bash
# OS 内の設定を IAP 経由の SSH で流し込む（Terraform の apply の後に実行する）。
#
#   ./setup.sh all        下の wait → forest → post → replica → join → wsus → clients を順に実行
#   ./setup.sh <step>     1 ステップだけ実行（途中から再開できる。各スクリプトは何度実行してもよい）
#
#   wait     全台   : SSH に入れるまで待つ（初回起動は 5〜10 分）
#   forest   h-dc   : AD DS を入れて新しいフォレストを作る → 再起動を待つ
#   post     h-dc   : wspadmin を Domain Admins・Enterprise Admins に入れる → DNS フォワーダー、サイト、OU、WSUS の GPO（本番／災対）
#   replica  d-dc   : DNS を h-dc に向けて、追加の DC に昇格（サイト Osaka）→ 再起動を待つ
#   join     WSUS・クライアント : DNS を DC に向けてドメインに参加（クライアントは OU を指定）→ 再起動を待つ
#   wsus     WSUS 2 台 : WSUS の役割（WID）と初期設定 → 製品・分類の設定 → 同期を開始（メタデータだけ）
#   clients  クライアント 2 台 : GPO と WSUS の向き先を確認し、スキャン（WSUS に登録される）
#   status   WSUS 2 台 : 同期と登録の状態
#
# パスワード（ドメインの Administrator と DSRM）は $WSP_SECRETS（既定は scratchpad）に作って保存する。リポジトリには入れない。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"

DOMAIN=${WSP_DOMAIN:-corp.wsp.test}
NETBIOS=${WSP_NETBIOS:-WSP}
P=${WSP_PREFIX:-wsp}
H_DC_IP=10.50.1.10
D_DC_IP=10.50.11.10
DN=$(echo "$DOMAIN" | sed 's/^/DC=/; s/\./,DC=/g')
OU_PROD="OU=Prod,OU=PatchTargets,$DN"
OU_DR="OU=DR,OU=PatchTargets,$DN"

WSP_SECRETS=${WSP_SECRETS:-/tmp/claude-1000/s/154421275479/scratchpad/wsp-secrets.env}
if [ ! -f "$WSP_SECRETS" ]; then
  # cmd.exe 経由で渡すので記号は避ける（英大小文字＋数字＋ハイフン。複雑さの要件は満たす）
  gen() { echo "Wsp-$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 20)-9a"; }
  umask 077
  printf 'WSP_ADMIN_PW=%s\nWSP_DSRM_PW=%s\n' "$(gen)" "$(gen)" > "$WSP_SECRETS"
  echo ">> パスワードを作成しました: $WSP_SECRETS"
fi
. "$WSP_SECRETS"

log() { printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }

ssh_vm() { local vm=$1; shift; "$here/ssh.sh" "$vm" "$@"; }

# ps/<script>.ps1 を C:\wsp に送って実行する。引数は -Name Value の形で渡す
run() {
  local vm=$1 ps=$2; shift 2
  ssh_vm "$vm" 'if not exist C:\wsp mkdir C:\wsp' >/dev/null
  "$here/scp.sh" "$vm" "$here/ps/$ps" "C:/wsp/$ps" >/dev/null
  ssh_vm "$vm" powershell -NoProfile -ExecutionPolicy Bypass -File "C:\\wsp\\$ps" "$@" | tr -d '\r'
}

# 期待する行（正規表現）が出なければ止める
expect() {
  local pat=$1; shift
  local out; out=$(run "$@") || true
  echo "$out" | sed 's/^/   | /'
  echo "$out" | grep -Eq "$pat" || { echo "!! 期待した出力（$pat）がありません: $*" >&2; exit 1; }
}

wait_ssh() {
  local vm=$1 i
  for i in $(seq 1 60); do
    if ssh_vm "$vm" 'echo ready' 2>/dev/null | grep -q ready; then echo "   $vm: SSH OK"; return 0; fi
    sleep 15
  done
  echo "!! $vm に SSH できません（シリアルポートの出力を確認: gcloud compute instances get-serial-port-output $vm --zone $(zone_of "$vm")）" >&2
  exit 1
}

# 再起動の指示（shutdown /t 15〜30）の後、落ちるのを待ってから戻りを待つ
wait_reboot() { sleep 90; wait_ssh "$1"; }

ALL=("$P-h-dc" "$P-d-dc" "$P-h-wsus" "$P-d-wsus" "$P-h-cli" "$P-d-cli")

step_wait() { log "全台の SSH を待つ"; for v in "${ALL[@]}"; do wait_ssh "$v"; done; }

step_forest() {
  log "$P-h-dc: 新しいフォレスト $DOMAIN を作る"
  local out
  for _ in 1 2 3; do
    out=$(run "$P-h-dc" dc-forest.ps1 -DomainName "$DOMAIN" -NetbiosName "$NETBIOS" -AdminPassword "$WSP_ADMIN_PW" -SafeModePassword "$WSP_DSRM_PW") || true
    echo "$out" | sed 's/^/   | /'
    case "$out" in
      *ALREADY_DC*) return 0 ;;
      *PROMOTED_REBOOTING*) wait_reboot "$P-h-dc"; return 0 ;;
      *NEEDS_REBOOT*) wait_reboot "$P-h-dc" ;;
      *) echo "!! 昇格に失敗しました" >&2; exit 1 ;;
    esac
  done
}

step_post() {
  log "$P-h-dc: AD の起動を待ち、wspadmin を Domain Admins と Enterprise Admins に入れる（サイトは構成パーティションにあり、Enterprise Admins が必要）"
  for _ in $(seq 1 40); do
    ssh_vm "$P-h-dc" "powershell -NoProfile -Command \"Get-ADDomain | Out-Null; 'AD_OK'\"" 2>/dev/null | grep -q AD_OK && break
    sleep 15
  done
  # cmd.exe が | を解釈しないよう、PowerShell のコマンド全体を "" で囲んで 1 つの引数で渡す
  ssh_vm "$P-h-dc" "powershell -NoProfile -Command \"foreach (\$g in 'Domain Admins','Enterprise Admins') { if (-not (Get-ADGroupMember \$g | Where-Object SamAccountName -eq '$WSP_USER')) { Add-ADGroupMember \$g -Members '$WSP_USER' }; \$g + ': ' + ((Get-ADGroupMember \$g).SamAccountName -join ',') }\"" | tr -d '\r' | sed 's/^/   /'
  log "$P-h-dc: DNS フォワーダー、サイト、OU、WSUS の GPO"
  # SSH の鍵認証（S4U）のトークンにはドメインのグループが入らないので、Administrator の資格情報で WinRM 経由で実行する
  "$here/scp.sh" "$P-h-dc" "$here/ps/dc-post.ps1" "C:/wsp/dc-post.ps1" >/dev/null
  expect '^DONE' "$P-h-dc" run-as-admin.ps1 -Script dc-post.ps1 -Domain "$DOMAIN" -AdminPassword "$WSP_ADMIN_PW" \
    -ArgList "http://$P-h-wsus.$DOMAIN:8530,http://$P-d-wsus.$DOMAIN:8530"
}

step_replica() {
  log "$P-d-dc: DNS を $P-h-dc に向けて、追加の DC に昇格"
  expect '^DONE' "$P-d-dc" set-dns.ps1 -Servers "$H_DC_IP"
  local out
  for _ in 1 2 3; do
    out=$(run "$P-d-dc" dc-replica.ps1 -DomainName "$DOMAIN" -AdminPassword "$WSP_ADMIN_PW" -SafeModePassword "$WSP_DSRM_PW") || true
    echo "$out" | sed 's/^/   | /'
    case "$out" in
      *ALREADY_DC*) break ;;
      *PROMOTED_REBOOTING*) wait_reboot "$P-d-dc"; break ;;
      *NEEDS_REBOOT*) wait_reboot "$P-d-dc" ;;
      *) echo "!! 昇格に失敗しました" >&2; exit 1 ;;
    esac
  done
  log "DC の DNS を自拠点優先に（h-dc: 自分→d-dc、d-dc: 自分→h-dc）"
  expect '^DONE' "$P-d-dc" set-dns.ps1 -Servers "$D_DC_IP,$H_DC_IP"
  expect '^DONE' "$P-h-dc" set-dns.ps1 -Servers "$H_DC_IP,$D_DC_IP"
}

step_join() {
  local vm dns ou
  for vm in "$P-h-wsus" "$P-h-cli" "$P-d-wsus" "$P-d-cli"; do
    case "$vm" in *-h-*) dns="$H_DC_IP,$D_DC_IP" ;; *) dns="$D_DC_IP,$H_DC_IP" ;; esac
    case "$vm" in "$P-h-cli") ou=$OU_PROD ;; "$P-d-cli") ou=$OU_DR ;; *) ou="" ;; esac
    log "$vm: DNS を $dns に向けてドメインに参加${ou:+（$ou）}"
    expect '^DONE' "$vm" set-dns.ps1 -Servers "$dns"
    if [ -n "$ou" ]; then
      expect 'JOINED_REBOOTING|ALREADY_JOINED' "$vm" win-join.ps1 -DomainName "$DOMAIN" -AdminPassword "$WSP_ADMIN_PW" -OUPath "\"$ou\""
    else
      expect 'JOINED_REBOOTING|ALREADY_JOINED' "$vm" win-join.ps1 -DomainName "$DOMAIN" -AdminPassword "$WSP_ADMIN_PW"
    fi
  done
  for vm in "$P-h-wsus" "$P-h-cli" "$P-d-wsus" "$P-d-cli"; do wait_reboot "$vm"; done
}

step_wsus() {
  local vm
  for vm in "$P-h-wsus" "$P-d-wsus"; do
    log "$vm: WSUS（WID）のインストールと初期設定"
    expect '^DONE' "$vm" wsus-install.ps1
  done
  for vm in "$P-h-wsus" "$P-d-wsus"; do
    log "$vm: 製品・分類の設定と同期の開始（カテゴリの同期は 5〜20 分）"
    expect 'SYNC_STARTED' "$vm" wsus-sync.ps1
  done
}

step_clients() {
  local vm
  for vm in "$P-h-cli" "$P-d-cli"; do
    log "$vm: GPO・向き先の確認とスキャン"
    run "$vm" win-wu-check.ps1 | sed 's/^/   | /'
  done
}

step_status() {
  local vm
  for vm in "$P-h-wsus" "$P-d-wsus"; do log "$vm: 状態"; run "$vm" wsus-status.ps1 | sed 's/^/   | /'; done
}

case "${1:-}" in
  all) step_wait; step_forest; step_post; step_replica; step_join; step_wsus; step_clients ;;
  wait|forest|post|replica|join|wsus|clients|status) "step_$1" ;;
  *) sed -n '2,16p' "$0"; exit 2 ;;
esac

#!/usr/bin/env bash
# IAP トンネル経由で検証 VM に RDP する（WSL / Linux 用）。
#
#   ./rdp.sh <VM 名>                   トンネルを張ってリモートデスクトップ（mstsc.exe）を起動する
#   ./rdp.sh <VM 名> --reset-password  先にパスワードを作り直し、表示してクリップボードにコピーしてから接続する
#   ./rdp.sh <VM 名> --no-mstsc        トンネルだけ張る（RDP クライアントは自分で起動する）
#   ./rdp.sh <VM 名> --port 23389      ローカルのポートを変える（既定 13389）
#
# 終了するときは Ctrl+C（トンネルが閉じる）。
# 環境変数: WSP_USER（既定 wspadmin）。ゾーンは VM 名から決める（lib.sh）
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd); . "$here/lib.sh"
vm=${1:?VM 名を指定してください}; shift
zone=$(zone_of "$vm")
user=$WSP_USER
port=13389
reset=false
launch=true

while [ $# -gt 0 ]; do
  case "$1" in
    --reset-password) reset=true ;;
    --no-mstsc)       launch=false ;;
    --port)           port=$2; shift ;;
    -h|--help)        sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "不明なオプション: $1" >&2; exit 2 ;;
  esac
  shift
done

# 1) VM の状態
status=$(gcloud compute instances describe "$vm" --zone="$zone" --format='value(status)')
if [ "$status" != "RUNNING" ]; then
  echo "VM $vm は $status です。起動してから実行してください（terraform apply -var vm_running=true）。" >&2
  exit 1
fi

# 2) パスワード（任意）
if $reset; then
  echo ">> $user のパスワードを作り直します"
  pw=$(gcloud compute reset-windows-password "$vm" --zone="$zone" --user="$user" --quiet --format='value(password)')
  echo "   ユーザー名: $user"
  echo "   パスワード: $pw"
  if command -v clip.exe >/dev/null 2>&1; then
    printf '%s' "$pw" | clip.exe && echo "   （Windows のクリップボードにコピーしました）"
  fi
fi

# 3) ポートが空いているか
if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
  echo "ローカルの $port 番は使用中です。既にトンネルがあるか、--port で別の番号を指定してください。" >&2
  exit 1
fi

# 4) IAP トンネル（バックグラウンド。スクリプトの終了時に閉じる）
echo ">> IAP トンネルを張ります: localhost:$port → $vm:3389"
gcloud compute start-iap-tunnel "$vm" 3389 --local-host-port="localhost:$port" --zone="$zone" --verbosity=warning \
  2> >(grep -vE 'NumPy|increase the performance|tcp_upload_bandwidth|^$' >&2) &
tunnel=$!
trap 'kill $tunnel 2>/dev/null; echo; echo ">> トンネルを閉じました"' EXIT

for _ in $(seq 1 30); do
  (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break
  kill -0 $tunnel 2>/dev/null || { echo "トンネルの起動に失敗しました（上のエラーを確認）" >&2; exit 1; }
  sleep 1
done
echo "   準備できました"

# 5) リモートデスクトップを起動（WSL なら Windows の mstsc.exe）
if $launch && command -v mstsc.exe >/dev/null 2>&1; then
  # ユーザー名を入れた .rdp を Windows の TEMP に作る（パスワードは入れない）
  wintemp=$(wslpath "$(cmd.exe /c 'echo %TEMP%' 2>/dev/null | tr -d '\r')")
  rdpfile="$wintemp/$vm.rdp"
  # redirectclipboard を明示する（書かないと、コピー＆ペーストが効かなかった）
  printf 'full address:s:localhost:%s\r\nusername:s:%s\r\nprompt for credentials:i:1\r\nauthentication level:i:0\r\nredirectclipboard:i:1\r\n' "$port" "$user" > "$rdpfile"
  echo ">> リモートデスクトップを起動します（ユーザー名 $user は入力済み）"
  mstsc.exe "$(wslpath -w "$rdpfile")" &
else
  echo ">> RDP クライアントで localhost:$port に接続してください（ユーザー名 $user）"
fi

echo ">> 終わったら Ctrl+C でトンネルを閉じます"
wait $tunnel

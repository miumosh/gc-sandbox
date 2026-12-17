# ssh.sh / scp.sh / setup.sh の共通設定（source して使う）
WSP_SSH_KEY=${WSP_SSH_KEY:-/tmp/claude-1000/s/154421275479/scratchpad/wsp_ed25519}
WSP_USER=${WSP_USER:-wspadmin}
SSH_OPTS=(-i "$WSP_SSH_KEY" -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
  -o LogLevel=ERROR -o ConnectTimeout=20 -o ServerAliveInterval=15)

zone_of() {
  case "$1" in
    *-h-*) echo asia-northeast1-a ;;
    *-d-*) echo asia-northeast2-a ;;
    *) echo "VM 名から拠点を判断できません: $1" >&2; return 1 ;;
  esac
}

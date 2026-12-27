#!/usr/bin/env bash
# Только на отдельном хосте. --render не трогает системные файлы и службы.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ ${1:-} == --render ]]; then
  out=$2
  shift 2
  render=yes
else
  out=$(mktemp -d)
  trap 'rm -rf -- "$out"' EXIT
  render=no
fi
if [[ $# != 2 ]]; then
  echo "usage: $0 [--render DIR] HTTPS_ORIGIN ED25519_PUBLIC_KEY" >&2
  exit 2
fi
domain=$(cd "$here" && python3 -BEs -c 'from preview import validate_origin; import sys; print(validate_origin(sys.argv[1]))' "$1")
mapfile -t lines < "$2"
[[ ${#lines[@]} == 1 ]]
read -r type key _ <<< "${lines[0]}"
[[ $type == ssh-ed25519 && $key =~ ^[A-Za-z0-9+/]+={0,2}$ ]]
ssh-keygen -l -f "$2" >/dev/null
mkdir -p "$out"
printf '%s\n' "$1" > "$out/origin"
printf 'restrict,command="/usr/bin/python3 -Es /var/lib/g1-preview/host.py" ssh-ed25519 %s\n' "$key" > "$out/authorized_keys"
cat > "$out/g1-preview.caddy" <<CADDY
$domain {
    root * /srv/g1-preview/public
    header Cache-Control "no-store"
    header X-Content-Type-Options "nosniff"
    @workers header Service-Worker script
    respond @workers 403
    file_server
}
CADDY
if [[ $render == yes ]]; then exit 0; fi

[[ $EUID == 0 && -f /etc/caddy/Caddyfile ]]
caddy validate --config "$out/g1-preview.caddy" --adapter caddyfile
home=/var/lib/g1-preview
if ! id g1-preview >/dev/null 2>&1; then
  useradd --system --user-group --home-dir "$home" --no-create-home --shell /bin/sh g1-preview
fi
[[ $(getent passwd g1-preview | cut -d: -f6) == "$home" ]]
install -d -o root -g root -m 755 "$home" "$home/.ssh"
install -o root -g root -m 644 "$here/host.py" "$here/preview.py" "$out/origin" "$home/"
install -o root -g root -m 644 "$out/authorized_keys" "$home/.ssh/authorized_keys"
install -d -o g1-preview -g g1-preview -m 755 /srv/g1-preview /srv/g1-preview/public
install -m 644 "$out/g1-preview.caddy" /etc/caddy/g1-preview.caddy
if ! grep -Fxq 'import /etc/caddy/g1-preview.caddy' /etc/caddy/Caddyfile; then
  printf '\nimport /etc/caddy/g1-preview.caddy\n' >> /etc/caddy/Caddyfile
fi
caddy validate --config /etc/caddy/Caddyfile
systemctl reload caddy

#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

die() { printf 'Error: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || die "Run this script as root."
source /etc/os-release
[[ ${ID:-} == rocky && ${VERSION_ID%%.*} == 9 ]] \
  || die "Rocky Linux 9 is required."

PUBLIC_IP="${PUBLIC_IP:-}"
LISTEN_IP="${LISTEN_IP:-0.0.0.0}"
PORT="${PORT:-443}"
SNI="${SNI:-www.cloudflare.com}"
XRAY=/usr/local/bin/xray
CONFIG=/usr/local/etc/xray/config.json
CLIENT=/root/clash-verge-reality.yaml

valid_ipv4() {
  local ip="$1" octet
  local -a octets
  [[ $ip =~ ^(0|[1-9][0-9]{0,2})(\.(0|[1-9][0-9]{0,2})){3}$ ]] || return 1
  IFS=. read -r -a octets <<< "$ip"
  for octet in "${octets[@]}"; do
    (( octet <= 255 )) || return 1
  done
}

valid_ipv4 "$PUBLIC_IP" && [[ $PUBLIC_IP != 0.0.0.0 ]] \
  || die "Set PUBLIC_IP to the VPS public IPv4 address."
valid_ipv4 "$LISTEN_IP" || die "LISTEN_IP must be a valid IPv4 address."
[[ $PORT =~ ^[1-9][0-9]{0,4}$ ]] && (( PORT <= 65535 )) \
  || die "PORT must be an integer from 1 to 65535."
[[ $SNI =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ && $SNI == *.* ]] \
  || die "SNI must be a hostname."

if [[ -e $XRAY || -e $CONFIG || -e $CLIENT ]] ||
   systemctl cat xray.service >/dev/null 2>&1; then
  die "Existing Xray installation or client file found. Refusing to overwrite it."
fi

command -v ss >/dev/null || die "Install iproute before running this script."
listeners="$(ss -H -ltn "sport = :$PORT")"
[[ -z $listeners ]] || die "TCP port $PORT is busy. Try PORT=8443."

dnf install -y ca-certificates curl openssl
curl --proto '=https' --tlsv1.2 -sS \
  --connect-timeout 8 --max-time 15 -o /dev/null "https://$SNI/" \
  || die "Could not establish HTTPS to $SNI."

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

curl --proto '=https' --tlsv1.2 -fsSL \
  https://raw.githubusercontent.com/XTLS/Xray-install/main/install-release.sh \
  -o "$tmp/install-release.sh"
bash "$tmp/install-release.sh" install
systemctl stop xray.service

uuid="$("$XRAY" uuid)"
short_id="$(openssl rand -hex 8)"
key_output="$("$XRAY" x25519)"
private_key="$(awk -F ': *' '/^(PrivateKey|Private key):/{print $2; exit}' <<< "$key_output")"
public_key="$(awk -F ':[[:space:]]*' '
  $1 ~ /^(Password|PublicKey|Public key|Password \(PublicKey\))$/ {
    print $2
    exit
  }
' <<< "$key_output")"

unset key_output
[[ $private_key =~ ^[A-Za-z0-9_-]{43}$ && $public_key =~ ^[A-Za-z0-9_-]{43}$ ]] \
  || die "Unrecognized output from xray x25519."

cat > "$tmp/config.json" <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [{
    "listen": "$LISTEN_IP",
    "port": $PORT,
    "protocol": "vless",
    "settings": {
      "clients": [{ "id": "$uuid", "flow": "xtls-rprx-vision" }],
      "decryption": "none"
    },
    "streamSettings": {
      "network": "raw",
      "security": "reality",
      "realitySettings": {
        "target": "$SNI:443",
        "serverNames": ["$SNI"],
        "privateKey": "$private_key",
        "shortIds": ["$short_id"]
      }
    }
  }],
  "outbounds": [{ "protocol": "freedom" }]
}
EOF
unset private_key

"$XRAY" run -test -config "$tmp/config.json"

service_user="$(systemctl show -p User --value xray.service)"
service_group="$(systemctl show -p Group --value xray.service)"
service_user="${service_user:-root}"
service_group="${service_group:-$(id -gn "$service_user")}"
install -o root -g "$service_group" -m 0640 "$tmp/config.json" "$CONFIG"

show_logs() { journalctl -u xray.service -n 30 --no-pager >&2 || true; }

if ! systemctl start xray.service; then
  show_logs
  die "Could not start xray.service."
fi

probe_ip="$LISTEN_IP"
if [[ "$probe_ip" == 0.0.0.0 ]]; then
  probe_ip=127.0.0.1
fi

ready=0
for ((attempt = 0; attempt < 15; attempt++)); do
  if systemctl is-active --quiet xray.service &&
     timeout 2s bash -c 'exec 3<>"/dev/tcp/$1/$2"' bash \
       "$probe_ip" "$PORT" 2>/dev/null; then
    ready=1
    break
  fi
  sleep 1
done

if (( ! ready )); then
  show_logs
  die "Xray did not accept an IPv4 TCP connection at $probe_ip:$PORT (configured listen address: $LISTEN_IP)."
fi

systemctl enable xray.service

if systemctl is-active --quiet firewalld.service; then
  command -v firewall-cmd >/dev/null || die "firewall-cmd is not available."
  firewall_zone="${FIREWALL_ZONE:-$(firewall-cmd --get-default-zone)}"
  firewall_rule="${PORT}/tcp"

  firewall-cmd --zone="$firewall_zone" --query-port="$firewall_rule" >/dev/null ||
    firewall-cmd --zone="$firewall_zone" --add-port="$firewall_rule"

  firewall-cmd --permanent --zone="$firewall_zone" --query-port="$firewall_rule" >/dev/null ||
    firewall-cmd --permanent --zone="$firewall_zone" --add-port="$firewall_rule"

  printf 'firewalld: opened %s in zone %s (runtime and permanent).\n' \
    "$firewall_rule" "$firewall_zone"
else
  printf 'Warning: firewalld is inactive; no firewall rule was added.\n' >&2
fi

cat > "$CLIENT" <<EOF
proxies:
  - name: "VPS A - Public REALITY"
    type: vless
    server: "$PUBLIC_IP"
    port: $PORT
    uuid: "$uuid"
    network: tcp
    udp: true
    tls: true
    flow: xtls-rprx-vision
    servername: "$SNI"
    client-fingerprint: chrome
    reality-opts:
      public-key: "$public_key"
      short-id: "$short_id"
EOF

printf '\nXray is listening on %s:%s.\n' "$LISTEN_IP" "$PORT"
printf 'Client endpoint: %s:%s\n' "$PUBLIC_IP" "$PORT"
printf 'Clash Verge snippet: %s (contains credentials)\n' "$CLIENT"

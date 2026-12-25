# Xray REALITY on Rocky Linux 9

Install Xray-core with VLESS, TCP, REALITY, and XTLS Vision on a
Rocky Linux 9 VPS. The installer generates a Clash Verge node snippet
that connects to the VPS public IPv4 address. 

## Install directly from GitHub

On your VPS, replace `YOUR_PUBLIC_IPV4` below.

```bash
(
  set -e
  installer="$(mktemp)"
  trap 'rm -f -- "$installer"' EXIT
  curl --proto '=https' --tlsv1.2 -fsSL \
    https://raw.githubusercontent.com/phpev/rocky9-xray-installer/main/rocky9-xray-install.sh \
    -o "$installer"
  cat "$installer"
  read -r -p "Run the downloaded installer as root? [y/N] " answer
  [[ "$answer" == y || "$answer" == Y ]] || exit 0
  sudo env PUBLIC_IP=YOUR_PUBLIC_IPV4 bash "$installer"
)
```

If you are already logged in as root, omit `sudo`. For a repeatable
deployment, replace `main` in the URL with a reviewed commit SHA.
The script also downloads and runs the upstream XTLS installer as root;
that upstream download is not pinned by this repository.

## Options

| Variable | Default | Description |
| --- | --- | --- |
| `PUBLIC_IP` | Required | Public IPv4 entered in the Clash Verge node. |
| `PORT` | `443` | TCP port used by Xray. |
| `LISTEN_IP` | `0.0.0.0` | Local IPv4 bind address. |
| `SNI` | `www.cloudflare.com` | REALITY target hostname and client SNI. |

To use TCP port `8443`, replace the install command inside the block with:

```bash
sudo env PUBLIC_IP=YOUR_PUBLIC_IPV4 PORT=8443 bash "$installer"
```

`PUBLIC_IP` is the address clients dial. `LISTEN_IP` is an address on the
VPS itself. If your provider uses NAT and the public IP is not assigned to
the VPS network interface, keep `LISTEN_IP=0.0.0.0`.

## Firewall

Allow the selected **inbound TCP** port in your cloud firewall and, if
active, in `firewalld`. Restrict the source addresses if possible.
You do not need to open the same port for inbound UDP.

The installer does not change firewall rules or stop Shadowsocks.

## Configure Clash Verge

1. On the VPS, read the generated snippet with
   `sudo cat /root/clash-verge-reality.yaml`.
2. Copy the node entry into the existing `proxies:` list in your profile.
   Do not duplicate the top-level `proxies:` key.
3. Add `VPS A - Public REALITY` to the desired proxy group's `proxies:`
   list, reload the profile, and select the node.

The generated YAML is a node snippet, not a complete profile.
`server` is the VPS public IPv4 address; `servername` is the REALITY SNI.

## Verify

On the VPS:

```bash
systemctl status xray.service --no-pager
sudo journalctl -u xray.service -n 50 --no-pager
ss -ltn 'sport = :443'
```

From a client outside the VPS network:

```bash
nc -vz YOUR_PUBLIC_IPV4 443
```

Use your configured port in both tests. `nc` checks TCP reachability,
not the REALITY handshake. If TCP works but Clash Verge does not
connect, compare the node settings with the generated YAML and check
the Xray journal.

## Existing installations and credentials

The installer refuses to overwrite an existing Xray installation.
It does not roll back a partial installation. If a run fails after
the upstream installer starts, inspect the service and logs before
retrying. Do not run it over an existing Tailscale-based Xray setup.

Do not commit `/root/clash-verge-reality.yaml` or
`/usr/local/etc/xray/config.json`. They contain connection credentials;
the server configuration also contains the REALITY private key.

To stop Xray and disable startup at boot:

```bash
sudo systemctl disable --now xray.service
```

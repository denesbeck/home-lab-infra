# Tailscale Configuration

## Overview

Tailscale provides remote access to the home lab. The server acts as a subnet router, advertising its LAN IP (`<server-lan-ip>/32`) so remote clients can reach services via their `*.<your-domain>` domain names.

## How It Works

1. Pi-hole resolves all `*.<your-domain>` subdomains to `<server-lan-ip>` (LAN IP)
2. The server advertises `<server-lan-ip>/32` as a subnet route to the Tailnet
3. Remote Tailscale clients query Pi-hole at `<server-tailscale-ip>`, get back `<server-lan-ip>`, and reach it via the subnet route

## ACL Policy

The Tailnet uses tag-based access controls. Tags are assigned to devices in the [Tailscale admin console](https://login.tailscale.com/admin/machines).

### Tags

| Tag | Purpose |
|---|---|
| `tag:server` | The Ubuntu server running all services (Pi-hole, Jellyfin, Grafana, etc.) |
| `tag:trusted` | Personal devices with full access to the server |

### Rules

```json
{
  "action": "accept",
  "src": ["tag:trusted"],
  "dst": ["tag:server:*", "<server-lan-ip>/32:*"]
}
```

This single rule allows trusted devices to reach the server via both its Tailscale IP and the subnet route, on all ports. All other traffic is denied by default.

### Auto-Approvers

```json
{
  "autoApprovers": {
    "routes": {
      "<server-lan-ip>/32": ["tag:server"]
    }
  }
}
```

Automatically approves the subnet route when advertised by a `tag:server` node, removing the need to manually approve it in the admin console.

## Ansible Variables (`vars/tailscale.yml`)

| Variable | Description |
|---|---|
| `tailscale_auth_key` | One-time auth key from the [Tailscale admin console](https://login.tailscale.com/admin/settings/keys) |
| `tailscale_advertise_routes` | Subnet route to advertise (e.g. `<server-lan-ip>/32`) |

## Cloudflare DNS

Pi-hole only returns A (IPv4) records for `*.<your-domain>`. If a proxied wildcard (`*`) DNS record exists in Cloudflare, its proxy will inject AAAA (IPv6) responses. Clients that prefer IPv6 will connect to Cloudflare instead of the home lab server, bypassing Pi-hole entirely.

To avoid this, ensure there are **no proxied wildcard DNS records** in Cloudflare for `<your-domain>`. Only keep records that are needed for publicly accessible services (e.g., the apex domain).

## Manual Steps

After running the playbook for the first time:

1. Tag the server as `tag:server` in the Tailscale admin console
2. Tag your devices as `tag:trusted`
3. Apply the ACL policy above in [Access Controls](https://login.tailscale.com/admin/acls)
4. If not using `autoApprovers`: approve the subnet route under the server's route settings
5. In the [Tailscale DNS settings](https://login.tailscale.com/admin/dns), add `<server-tailscale-ip>` as a global nameserver so remote clients use Pi-hole for DNS resolution
6. Ensure no proxied wildcard DNS records exist in Cloudflare (see [Cloudflare DNS](#cloudflare-dns))

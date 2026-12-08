# 🏗️ home-lab-infra

Ansible automation for provisioning and configuring a single-node Ubuntu home lab server. Manages Docker containers, networking, storage, security, monitoring, and media services under the `arcade-lab.io` domain.

## Architecture

All services run on a single Ubuntu server. Docker containers are bound exclusively to `127.0.0.1` and exposed through an NGINX reverse proxy with SSL termination. Remote access is provided via Tailscale VPN with subnet routing, and Pi-hole handles local DNS resolution for all subdomains.

```
Internet / Tailscale VPN
         │
    ┌────▼─────┐
    │  NGINX   │  (reverse proxy, SSL)
    │  :80/443 │
    └────┬─────┘
         │  127.0.0.1
         ├──► Pi-hole        (:800)    DNS + ad blocking
         ├──► Portainer      (:9000)   container management
         ├──► Grafana        (:3000)   dashboards
         ├──► Prometheus     (:9090)   metrics
         ├──► qBittorrent    (:8081)   torrent client
         ├──► Filebrowser    (:8080)   web file manager
         ├──► Jellyfin       (:8096)   media server
         └──► Vaultwarden    (:8888)   password manager
```

```mermaid
graph TD
    subgraph Clients
        A1[Browser]
        A2[Mobile App]
    end

    subgraph Network
        B[Tailscale VPN / LAN]
    end

    subgraph Home Lab Server
        C[Pi-hole :800<br/>DNS + ad blocking]
        D[NGINX :80/443<br/>SSL termination<br/>Let's Encrypt via Cloudflare]

        subgraph Docker Containers
            E1[Portainer :9000]
            E2[Grafana :3000]
            E3[Prometheus :9090]
            E4[qBittorrent :8081]
            E5[Filebrowser :8080]
            E6[Jellyfin :8096]
            E8[Vaultwarden :8888]
        end

        subgraph Native Services
            F1[Samba<br/>SMB3 file sharing]
            F2[UPS Monitor<br/>power outage detection]
        end

        subgraph Storage
            G1["/mnt/private"]
            G2["/mnt/photos"]
            G3["/mnt/movies"]
            G5["/mnt/downloads"]
            G4["/mnt/backups"]
        end
    end

    subgraph AWS
        H[(S3<br/>Vaultwarden backups)]
    end

    A1 & A2 --> B
    B --> C
    C --> D
    D -->|127.0.0.1| E1 & E2 & E3 & E4 & E5 & E6 & E8
    E5 --> G1 & G2
    E6 --> G3
    E4 --> G5
    F1 --> G1 & G2 & G3
    E8 -->|hourly backup| H
```

## Services

| Service | Type | Subdomain | Description |
|---|---|---|---|
| **Pi-hole** | Docker | `pi-hole.arcade-lab.io` | DNS server with ad blocking and local DNS records |
| **Portainer** | Docker | `portainer.arcade-lab.io` | Docker container management UI |
| **Grafana** | Docker | `grafana.arcade-lab.io` | Monitoring dashboards |
| **Prometheus** | Docker | `prometheus.arcade-lab.io` | Metrics collection |
| **qBittorrent** | Docker | `qbittorrent.arcade-lab.io` | BitTorrent client |
| **Filebrowser** | Docker | `filebrowser.arcade-lab.io` | Web-based file manager (FileBrowser Quantum) for photos and private storage |
| **Jellyfin** | Docker | `jellyfin.arcade-lab.io` | Media server (4GB RAM, 4 CPU limit) |
| **Vaultwarden** | Docker | `vaultwarden.arcade-lab.io` | Self-hosted Bitwarden-compatible password manager |
| **Keycloak** | Docker | `keycloak.arcade-lab.io` | Identity provider (GitHub login + local password/TOTP fallback); admin console tailnet-only |
| **NGINX** | Native | — | Reverse proxy with SSL for all services |
| **Samba** | Native | — | SMB3 file sharing (3 shares: private, photos, movies) |
| **Tailscale** | Native | — | VPN with subnet routing for remote access |
| **UPS Monitor** | Native | — | Router ping-based power outage detection with graceful shutdown |

## Project Structure

```
├── ansible.cfg              # Ansible configuration
├── config/                  # Jinja2 templates
│   ├── cloudflare.ini.j2    # Certbot Cloudflare DNS credentials
│   ├── nginx.conf.j2        # NGINX reverse proxy virtual hosts
│   ├── smb.conf.j2          # Samba shares configuration
│   └── ssh.j2               # Hardened sshd_config
├── docs/                    # Documentation
│   └── tailscale.md         # Tailscale subnet routing architecture
├── inventory/
│   └── hosts.ini            # Single-host inventory
├── playbooks/               # Service playbooks
│   ├── main.yml             # Master orchestrator
│   ├── backup.yml           # Photo + private snapshots with rotation + daily restart cron
│   ├── backup-vaultwarden.yml # Vaultwarden S3 backup setup (AWS CLI, script, cron)
│   ├── backup-offsite.yml   # Off-site S3 copy of photos (Deep Archive) + private (age-encrypted)
│   ├── cloudwatch-agent.yml  # CloudWatch heartbeat agent for DR failover detection
│   ├── disk-health.yml      # Disk presence + SMART metrics for Prometheus
│   ├── docker.yml           # Docker CE installation
│   ├── filebrowser.yml      # Original Filebrowser container (superseded, kept for rollback)
│   ├── filebrowser-quantum.yml # FileBrowser Quantum container (password + enforced 2FA)
│   ├── jellyfin.yml         # Jellyfin media server container
│   ├── keycloak.yml         # Keycloak + Postgres, home-lab realm, GitHub identity provider
│   ├── monitoring.yml       # Prometheus/Grafana stack
│   ├── nginx.yml            # NGINX reverse proxy + SSL
│   ├── pihole.yml           # Pi-hole DNS container
│   ├── portainer.yml        # Portainer container
│   ├── samba.yml            # Samba file sharing
│   ├── ssh.yml              # SSH hardening
│   ├── tailscale.yml        # Tailscale VPN
│   ├── qbittorrent.yml      # qBittorrent container
│   ├── vaultwarden.yml      # Vaultwarden password manager container
│   ├── ufw.yml              # UFW firewall rules
│   ├── update.yml           # System updates
│   ├── update-images.yml    # Pull latest container images and recreate
│   ├── ups-monitor.yml      # UPS power outage monitor
│   └── volumes.yml          # Disk mounts via fstab
├── scripts/
│   └── wait_for_network.sh  # Network readiness check for Docker
├── terraform/               # AWS infrastructure (S3, IAM)
│   ├── versions.tf          # Terraform + provider versions, S3 backend
│   ├── provider.tf          # AWS provider (SSO profile)
│   ├── variables.tf         # Input variables
│   ├── outputs.tf           # Bucket names, access keys
│   ├── s3.tf                # Terraform state, Vaultwarden backup and off-site backup buckets
│   ├── iam.tf               # Upload-only IAM users + access keys for the backups
│   └── vaultwarden-dr/      # DR failover infrastructure
│       ├── cloudwatch.tf    # Heartbeat alarm (failover + recovery)
│       ├── ec2.tf           # Launch template (spot) + security group
│       ├── iam.tf           # Lambda role, EC2 instance profile
│       ├── lambda.tf        # Function + SNS trigger
│       ├── lambda/failover.py # Lambda handler (failover + teardown)
│       ├── sns.tf           # Alarm + notification topics
│       ├── ssm.tf           # Tailscale API key, Discord webhook, Cloudflare token
│       └── variables.tf     # Input variables
├── tasks/                   # Reusable task files
│   ├── generate-password.yml
│   ├── reset-docker.yml
│   ├── restart.yml
│   └── update-packages.yml
└── vars/                    # Variables (gitignored, contains secrets)
    ├── certbot.yml
    ├── filebrowser.yml
    ├── filebrowser-quantum.yml
    ├── fstab.yml
    ├── containers.yml       # Container names and image tags (shared by all service playbooks)
    ├── jellyfin.yml
    ├── keycloak.yml
    ├── pihole.yml
    ├── portainer.yml
    ├── ssh.yml
    ├── tailscale.yml
    ├── qbittorrent.yml
    ├── cloudwatch.yml
    ├── vaultwarden.yml
    ├── offsite-backup.yml
    ├── disk-health.yml      # Expected disk serials
    └── ups-monitor.yml
```

## Prerequisites

- Ansible installed on the control machine
- SSH access to the target server (public key authentication)
- A `vars/` directory populated with the required variable files (see [Variables](#variables))

## Usage

### Full provisioning

Run the master playbook to provision everything in the correct order:

```bash
ansible-playbook playbooks/main.yml
```

The master playbook executes in this order: system updates, volume mounts, Samba, Docker, NGINX, SSH hardening, UFW firewall, qBittorrent, Filebrowser (Quantum), backup, monitoring, disk health, and Portainer.

### Individual services

Run any service playbook independently:

```bash
ansible-playbook playbooks/pihole.yml
ansible-playbook playbooks/jellyfin.yml
ansible-playbook playbooks/tailscale.yml
ansible-playbook playbooks/vaultwarden.yml
ansible-playbook playbooks/keycloak.yml
ansible-playbook playbooks/ups-monitor.yml
ansible-playbook playbooks/backup-vaultwarden.yml
ansible-playbook playbooks/backup-offsite.yml
ansible-playbook playbooks/cloudwatch-agent.yml
```

> **Filebrowser first login:** 2FA is enforced, and Quantum 2.1.0 can't do the forced admin password change and 2FA setup in one login. Run `ansible-playbook playbooks/filebrowser-quantum.yml -e filebrowser_quantum_enforce_otp=false` once, change the password and set up 2FA under Profile → Security, then re-run without `-e`. The initial admin password is in `docker logs filebrowser-quantum`. Changing the TOTP secret in `vars/` locks out every enrolled user.

> **Note:** Pi-hole, Jellyfin, Tailscale, Vaultwarden, Keycloak, UPS Monitor, Vaultwarden backup, off-site backup, and CloudWatch agent are not included in `main.yml` and must be run separately.

### Utility tasks

```bash
# Restart the server
ansible-playbook tasks/restart.yml

# Full Docker cleanup (removes all containers, volumes, networks, images)
ansible-playbook tasks/reset-docker.yml
```

## Variables

All variable files live in `vars/` and are gitignored to protect secrets. You need to create these files before running the playbooks:

| File | Required Variables |
|---|---|
| `vars/certbot.yml` | Cloudflare email, API token |
| `vars/fstab.yml` | fstab lines (device and mount point) for each volume |
| `vars/ssh.yml` | SSH port, auth settings, timeouts |
| `vars/tailscale.yml` | Auth key, advertised routes |
| `vars/containers.yml` | Container names and image tags for all Docker services |
| `vars/pihole.yml` | DNS config, local DNS records, ports |
| `vars/keycloak.yml` | Hostname, realm, Ansible bootstrap client secret, master admin and its initial password, DB password, realm username, GitHub OAuth app client ID/secret |
| `vars/jellyfin.yml` | Timezone, paths, resource limits |
| `vars/qbittorrent.yml` | Ports, paths, timezone |
| `vars/filebrowser.yml` | Paths |
| `vars/filebrowser-quantum.yml` | Paths, admin username, JWT and TOTP secrets |
| `vars/portainer.yml` | Data path |
| `vars/vaultwarden.yml` | Data path, port, AWS credentials, S3 bucket/region |
| `vars/offsite-backup.yml` | Off-site S3 bucket/region, upload-only AWS credentials, age public key |
| `vars/cloudwatch.yml` | Namespace, metric name, heartbeat interval |
| `vars/ups-monitor.yml` | Router IP for ping monitoring |
| `vars/disk-health.yml` | Label and serial of every disk that should be attached |

## Security

- **SSH:** Non-standard port, public key authentication only, root login disabled, restricted user access
- **Firewall (UFW):** Default deny incoming; allows only SSH, SMB, HTTP/HTTPS, and Tailscale traffic
- **Containers:** All bound to `127.0.0.1`, accessible only through the NGINX reverse proxy. Images are pinned to versions in `vars/containers.yml`
- **Portainer:** Reachable only from Tailscale addresses (`100.64.0.0/10`, `fd7a:115c:a1e0::/48`), since it controls the Docker socket
- **Samba:** SMB3-only, restricted to LAN and Tailscale subnets
- **Remote access:** Tailscale VPN with tag-based ACLs
- **Secrets:** Variable files are gitignored rather than vault-encrypted

## Storage

Five ext4 LVM volumes are mounted via fstab (by LVM path). Four are on the `media` volume group (Seagate IronWolf 8 TB, USB), and the snapshots are on the NVMe, so they don't share a disk with what they back up:

| Mount Point | Volume | Purpose |
|---|---|---|
| `/mnt/private` | `media/private` | Private files (Samba + Filebrowser) |
| `/mnt/photos` | `media/photos` | Photo storage (Samba + Filebrowser + backup source) |
| `/mnt/movies` | `media/movies` | Media library (Samba + Jellyfin) |
| `/mnt/downloads` | `media/downloads` | qBittorrent downloads, kept apart so they can't fill the library |
| `/mnt/backups` | `ubuntu-vg/backups` | Local snapshot destination (hardlinked rsync snapshots, 120 kept per source) |

Grow a volume online with `sudo lvextend -r -L +100G media/<name>`.

## Backup

**Local snapshots:** Every 6 hours (photos at :15, private at :45) `rsync` snapshots `/mnt/photos` and `/mnt/private` into `/mnt/backups`, hardlinking unchanged files against the previous snapshot and keeping the last 120 (30 days). The server is also configured to restart daily at 3:00 AM.

**Vaultwarden backup:** An hourly cron job creates a consistent SQLite backup using `sqlite3 .backup` on the host, archives the full data directory, and uploads it to S3. Old backups are automatically expired by a 3-day S3 lifecycle rule (~72 restore points). AWS infrastructure (S3 bucket, IAM user, policy) is managed via Terraform in `terraform/`.

**Off-site backup:** Cron jobs copy the *live* `/mnt/photos` and `/mnt/private` to S3, not the snapshots in `/mnt/backups`. Photos go file by file with `aws s3 sync` into Glacier Deep Archive (hourly at :05, about $0.35/month for 165 GB). Private is tarred, encrypted with [age](https://age-encryption.org) to a public key, and uploaded as a single Standard-IA object, but only when the tree has changed (10:50 UTC). The server holds no private key, so it can write that archive but never read it. The IAM key can list and upload but **not delete**, and the bucket is versioned, so overwritten objects stay recoverable for 180 days. The flip side is that files deleted locally are kept off-site. Each run writes `offsite_{photos,private}_backup_*` metrics for the alerts in `home-lab-monitoring`.

Setup:

```bash
# 1. On your own machine, never on the server. Keep offsite-backup.key somewhere
#    that survives the server dying (it is the ONLY way to read the private archive).
age-keygen -o offsite-backup.key            # prints "Public key: age1..."

# 2. Bucket, upload-only user and a monthly AWS budget alert
cd terraform
cp terraform.tfvars.example terraform.tfvars   # set budget_alert_email
terraform apply
terraform output offsite_backup_access_key_id
terraform output -raw offsite_backup_secret_access_key

# 3. Put the keys and the age1... public key in vars/offsite-backup.yml, then
ansible-playbook playbooks/backup-offsite.yml --ask-become-pass
```

Restore (with the `admin` profile; the backup key cannot read or restore):

```bash
B=home-lab-offsite-backup-<suffix>

# Private: one object, readable immediately
aws s3 cp s3://$B/private/private.tar.age - | age -d -i offsite-backup.key | tar -C /mnt/private -xf -
# Older versions: aws s3api list-object-versions --bucket $B --prefix private/

# Photos: Deep Archive objects must be restored before download (Bulk: <=48h, ~$0.0025/GB)
aws s3api list-objects-v2 --bucket $B --prefix photos/ --query 'Contents[].Key' --output text \
  | tr '\t' '\n' | while read -r k; do
      aws s3api restore-object --bucket $B --key "$k" \
        --restore-request '{"Days":7,"GlacierJobParameters":{"Tier":"Bulk"}}'
    done
# ...once restored:
aws s3 sync s3://$B/photos/ /mnt/photos/ --force-glacier-transfer
```

**Vaultwarden DR failover:** A CloudWatch heartbeat agent sends a custom metric every 60 seconds. If heartbeats stop for ~3 minutes, a CloudWatch alarm triggers a Lambda function that launches an EC2 spot instance, restores the latest S3 backup, connects to Tailscale, obtains a Let's Encrypt certificate via Cloudflare DNS-01 challenge, updates the DNS record to the Tailscale IP, and serves Vaultwarden behind nginx with TLS at `https://vaultwarden-dr.arcade-lab.io`. When heartbeats resume for 3 consecutive minutes, the failover instance is automatically terminated. Infrastructure is managed via Terraform in `terraform/vaultwarden-dr/`.

## Monitoring

The Prometheus and Grafana stack is managed via a separate repository ([home-lab-monitoring](https://github.com/denesbeck/home-lab-monitoring)) which is cloned and started with `docker compose`. The UPS monitor, backup jobs, disk health exporter (`disk-health.yml`: presence, SMART attributes, self-tests, NVMe health every 10 minutes) and TLS certificate check (`nginx.yml`: expiry of the certificate nginx serves, hourly) export metrics to Prometheus via the node_exporter textfile collector.

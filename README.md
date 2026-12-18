# 🏗️ home-lab-infra

Ansible automation for provisioning and configuring a single-node Ubuntu home lab server. Manages Docker containers, networking, storage, security, monitoring, and media services.

## Architecture

All services run on a single Ubuntu server. Docker containers are bound to `127.0.0.1` and exposed through an NGINX reverse proxy with SSL termination. Remote access is provided via Tailscale VPN with subnet routing, and Pi-hole handles local DNS resolution for all subdomains.

```
Internet / Tailscale VPN
         │
    ┌────▼─────┐
    │  NGINX   │  (reverse proxy, SSL)
    └────┬─────┘
         │  127.0.0.1
         ├──► Pi-hole        DNS + ad blocking
         ├──► Portainer      container management
         ├──► Grafana        dashboards
         ├──► Prometheus     metrics
         ├──► qBittorrent    torrent client
         ├──► Filebrowser    web file manager
         ├──► Jellyfin       media server
         ├──► Vaultwarden    password manager
         └──► Keycloak       identity provider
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
        C[Pi-hole<br/>DNS + ad blocking]
        D[NGINX<br/>SSL termination<br/>Let's Encrypt via Cloudflare]

        subgraph Docker Containers
            E1[Portainer]
            E2[Grafana]
            E3[Prometheus]
            E4[qBittorrent]
            E5[Filebrowser]
            E6[Jellyfin]
            E8[Vaultwarden]
            E9[Keycloak]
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
        H[(S3<br/>backups)]
    end

    A1 & A2 --> B
    B --> C
    C --> D
    D -->|127.0.0.1| E1 & E2 & E3 & E4 & E5 & E6 & E8 & E9
    E5 --> G1 & G2 & G3 & G5
    E6 --> G3
    E4 --> G5
    F1 --> G1 & G2 & G3
    E8 --> H
```

## Services

| Service | Type | Description |
|---|---|---|
| **Pi-hole** | Docker | DNS server with ad blocking and local DNS records |
| **Portainer** | Docker | Docker container management UI |
| **Grafana** | Docker | Monitoring dashboards |
| **Prometheus** | Docker | Metrics collection |
| **qBittorrent** | Docker | BitTorrent client |
| **Filebrowser** | Docker | Web-based file manager (FileBrowser Quantum) |
| **Jellyfin** | Docker | Media server |
| **Vaultwarden** | Docker | Self-hosted Bitwarden-compatible password manager |
| **Keycloak** | Docker | Identity provider (GitHub and Google login) |
| **Immich** | Docker | Photo and video library over `/mnt/photos` (timeline, search, faces, duplicates) |
| **NGINX** | Native | Reverse proxy with SSL for all services |
| **Samba** | Native | SMB3 file sharing |
| **Tailscale** | Native | VPN with subnet routing for remote access |
| **UPS Monitor** | Native | Ping-based power outage detection with graceful shutdown |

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
│   ├── backup.yml           # Local snapshots of photos + private, with rotation
│   ├── backup-vaultwarden.yml # Vaultwarden S3 backup
│   ├── backup-offsite.yml   # Off-site S3 copy of photos + private (age-encrypted)
│   ├── cloudwatch-agent.yml  # CloudWatch heartbeat for DR failover detection
│   ├── disk-health.yml      # Disk presence + SMART metrics for Prometheus
│   ├── docker.yml           # Docker CE installation
│   ├── docker-watchdog.yml  # Docker daemon self-heal + Pi-hole DNS check
│   ├── filebrowser.yml      # Original Filebrowser container (superseded, kept for rollback)
│   ├── filebrowser-quantum.yml # FileBrowser Quantum container (password + enforced 2FA)
│   ├── immich.yml           # Immich photo library over /mnt/photos
│   ├── jellyfin.yml         # Jellyfin media server container
│   ├── keycloak.yml         # Keycloak + Postgres, realm, GitHub identity provider, DB dumps, health probe
│   ├── monitoring.yml       # Prometheus/Grafana stack
│   ├── network.yml          # Static IP on the ethernet port, wifi off, rollback guard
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
│   ├── restore-drill.sh     # Test-restore the Immich and Keycloak dumps
│   ├── verify_offsite_photos.py # Off-site photo copy verification
│   └── wait_for_network.sh  # Network readiness check for Docker
├── terraform/               # AWS infrastructure (S3, IAM)
│   ├── versions.tf          # Terraform + provider versions, S3 backend
│   ├── provider.tf          # AWS provider (SSO profile)
│   ├── variables.tf         # Input variables
│   ├── outputs.tf           # Bucket names, access keys
│   ├── s3.tf                # Terraform state and backup buckets
│   ├── iam.tf               # Upload-only IAM users + access keys for the backups
│   └── vaultwarden-dr/      # DR failover infrastructure
│       ├── cloudwatch.tf    # Heartbeat alarm (failover + recovery)
│       ├── ec2.tf           # Launch template (spot) + security group
│       ├── iam.tf           # Lambda role, EC2 instance profile
│       ├── lambda.tf        # Function + SNS trigger
│       ├── lambda/failover.py # Lambda handler (failover + teardown)
│       ├── sns.tf           # Alarm + notification topics
│       ├── ssm.tf           # Tailscale credentials, Discord webhook, Cloudflare token
│       └── variables.tf     # Input variables
├── tasks/                   # Reusable task files
│   ├── generate-password.yml
│   ├── postgres-backup.yml  # Verified 6-hourly Postgres dump (Immich, Keycloak)
│   ├── reset-docker.yml
│   ├── restart.yml
│   └── update-packages.yml
└── vars/                    # Variables (gitignored, contains secrets)
    ├── certbot.yml
    ├── filebrowser.yml
    ├── filebrowser-quantum.yml
    ├── fstab.yml
    ├── containers.yml       # Container names and image tags (shared by all service playbooks)
    ├── immich.yml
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
- A DHCP reservation in the router for the server's IP, bound to its ethernet MAC, so a fresh install comes up at the inventory address before `network.yml` pins it

## Usage

### Full provisioning

Run the master playbook to provision everything in the correct order:

```bash
ansible-playbook playbooks/main.yml
```

The master playbook executes in this order: network, system updates, volume mounts, Samba, Docker, NGINX, SSH hardening, UFW firewall, qBittorrent, Filebrowser (Quantum), backup, monitoring, disk health, and Portainer.

### Individual services

Run any service playbook independently:

```bash
ansible-playbook playbooks/pihole.yml
ansible-playbook playbooks/immich.yml
ansible-playbook playbooks/jellyfin.yml
ansible-playbook playbooks/tailscale.yml
ansible-playbook playbooks/vaultwarden.yml
ansible-playbook playbooks/keycloak.yml
ansible-playbook playbooks/ups-monitor.yml
ansible-playbook playbooks/backup-vaultwarden.yml
ansible-playbook playbooks/backup-offsite.yml
ansible-playbook playbooks/cloudwatch-agent.yml
```

> **Filebrowser first login:** 2FA is enforced, and FileBrowser Quantum can't do the forced admin password change and 2FA setup in one login. Run `ansible-playbook playbooks/filebrowser-quantum.yml -e filebrowser_quantum_enforce_otp=false` once, change the password and set up 2FA under Profile → Security, then re-run without `-e`. The initial admin password is in the container logs. Changing the TOTP secret in `vars/` locks out every enrolled user.

> **Note:** Pi-hole, Immich, Jellyfin, Tailscale, Vaultwarden, Keycloak, UPS Monitor, Vaultwarden backup, off-site backup, and CloudWatch agent are not included in `main.yml` and must be run separately.

### Utility tasks

```bash
# Restart the server
ansible-playbook tasks/restart.yml

# Full Docker cleanup (removes all containers, volumes, networks, images)
ansible-playbook tasks/reset-docker.yml
```

## Variables

All variable files live in `vars/` and are gitignored. You need to create these files before running the playbooks:

| File | Required Variables |
|---|---|
| `vars/certbot.yml` | Cloudflare email, API token |
| `vars/fstab.yml` | fstab lines (device and mount point) for each volume |
| `vars/ssh.yml` | SSH port, auth settings, timeouts |
| `vars/tailscale.yml` | Auth key, advertised routes |
| `vars/containers.yml` | Container names and image tags for all Docker services |
| `vars/pihole.yml` | DNS config, local DNS records, ports |
| `vars/keycloak.yml` | Hostname, realm, Ansible bootstrap client secret, master admin and its initial password, DB password, realm username, GitHub and Google OAuth client IDs/secrets, Immich URL and OIDC client secret, Google login users |
| `vars/immich.yml` | LV name and size, paths, DB password, resource limits |
| `vars/jellyfin.yml` | Timezone, paths, resource limits |
| `vars/qbittorrent.yml` | Ports, paths, timezone |
| `vars/filebrowser.yml` | Paths |
| `vars/filebrowser-quantum.yml` | Paths, admin username, JWT and TOTP secrets |
| `vars/portainer.yml` | Data path |
| `vars/vaultwarden.yml` | Data path, port, AWS credentials, S3 bucket/region |
| `vars/offsite-backup.yml` | Off-site S3 bucket/region, upload-only AWS credentials, age public key |
| `vars/cloudwatch.yml` | Namespace, metric name, heartbeat interval |
| `vars/ups-monitor.yml` | Router IP for ping monitoring |
| `vars/network.yml` | Ethernet interface, static address, gateway, DNS servers |
| `vars/disk-health.yml` | Label and serial of every disk that should be attached |

## Security

- **SSH:** Public key authentication only, root login disabled, restricted user access
- **Firewall (UFW):** Default deny incoming
- **Containers:** Bound to `127.0.0.1`, accessible only through the NGINX reverse proxy. Images are pinned to versions in `vars/containers.yml`
- **Remote access:** Tailscale VPN with tag-based ACLs

## Storage

ext4 volumes on LVM, mounted via fstab:

| Mount Point | Purpose |
|---|---|
| `/mnt/private` | Private files (Samba + Filebrowser) |
| `/mnt/photos` | Photos (Samba + Filebrowser + backup source) |
| `/mnt/movies` | Media library (Samba + Jellyfin + Filebrowser) |
| `/mnt/downloads` | qBittorrent downloads (Filebrowser) |
| `/mnt/backups` | Local snapshots and Immich/Keycloak database dumps, on a different disk than their sources |
| `/mnt/immich` | Immich thumbnails and previews (regenerable, not backed up) |

## Backup

**Local snapshots:** `rsync` snapshots `/mnt/photos` and `/mnt/private` into `/mnt/backups` on a schedule, hardlinking unchanged files against the previous snapshot and rotating old ones.

**Immich database:** `backup-immich-db.sh` dumps the Immich database (`pg_dumpall`, gzip) into `/mnt/backups/immich-db` at 00:35, 06:35, 12:35 and 18:35 UTC, checks the dump is complete, and keeps 28 (7 days). `immich.yml` also runs it before touching any container, so an upgrade always starts from a fresh dump. Immich's own 02:00 backup is turned off in its settings because the server is often off at night.

**Keycloak database:** `backup-keycloak-db.sh` does the same for Keycloak (`pg_dump`) into `/mnt/backups/keycloak-db` at :40, keeping 120 (30 days). Restoring a dump keeps user IDs, so apps linked to Keycloak logins keep working; a rebuild from code would give every user a new ID. Both scripts come from `tasks/postgres-backup.yml`.

**Restore drill:** `scripts/restore-drill.sh` (copy it to the server, run with `sudo`) restores the newest Immich and Keycloak dumps into throwaway databases, compares every table's row count with the live ones and drops the copies. Small differences are rows written since the dump, such as Keycloak login events. First run 2026-12-13: all 85 Immich tables matched; Keycloak differed only by 2 newer login events.

Restore:

```bash
# Immich: the script restores into immich_drill without the dump's cluster-level
# statements; swap it in, keeping the old database until Immich looks right
sudo IMMICH_DUMP=/mnt/backups/immich-db/immich-db_<time>.sql.gz ./restore-drill.sh --keep-immich
docker stop immich-server immich-ml
docker exec immich-db psql -U postgres -c 'ALTER DATABASE immich RENAME TO immich_old' -c 'ALTER DATABASE immich_drill RENAME TO immich'
docker start immich-ml immich-server
docker exec immich-db dropdb -U postgres immich_old

# Keycloak
docker stop keycloak
sudo gunzip -c /mnt/backups/keycloak-db/keycloak-db_<time>.sql.gz | docker exec -i keycloak-db psql -U keycloak -d keycloak
docker start keycloak
```

**Vaultwarden backup:** A cron job creates a consistent SQLite backup using `sqlite3 .backup`, archives the data directory, and uploads it to S3, where a lifecycle rule expires old backups. The S3 bucket, IAM user and policy are managed via Terraform in `terraform/`.

**Off-site backup:** Cron jobs copy the live `/mnt/photos` and `/mnt/private` to S3. Photos are synced file by file into Glacier Deep Archive. Private is tarred, encrypted with [age](https://age-encryption.org) to a public key, and uploaded as a single object when it has changed. The newest Immich and Keycloak database dumps are age-encrypted and uploaded daily, one object each; versioning keeps the older ones. The server holds no private key, so it can write that archive but never read it. The IAM key can list and upload but not delete, and the bucket is versioned, so overwritten objects stay recoverable. Each run writes metrics for the alerts in `home-lab-monitoring`. A systemd timer checks every off-site photo against its S3 ETag on Sundays and catches up at the next boot if the server was off.

Setup:

```bash
# 1. On your own machine, never on the server. Keep the key somewhere that
#    survives the server: it is the only way to read the private archive.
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

Restore (with an admin profile; the backup key cannot read or restore):

```bash
B=<offsite-bucket>

# Private: one object, readable immediately
aws s3 cp s3://$B/private/private.tar.age - | age -d -i offsite-backup.key | tar -C /mnt/private -xf -
# Older versions: aws s3api list-object-versions --bucket $B --prefix private/

# Immich database: newest dump; older ones via list-object-versions --prefix immich-db/
aws s3 cp s3://$B/immich-db/immich-db.sql.gz.age - | age -d -i offsite-backup.key > immich-db.sql.gz

# Keycloak database: same, under keycloak-db/
aws s3 cp s3://$B/keycloak-db/keycloak-db.sql.gz.age - | age -d -i offsite-backup.key > keycloak-db.sql.gz

# Photos: Deep Archive objects must be restored before download
aws s3api list-objects-v2 --bucket $B --prefix photos/ --query 'Contents[].Key' --output text \
  | tr '\t' '\n' | while read -r k; do
      aws s3api restore-object --bucket $B --key "$k" \
        --restore-request '{"Days":7,"GlacierJobParameters":{"Tier":"Bulk"}}'
    done
# ...once restored:
aws s3 sync s3://$B/photos/ /mnt/photos/ --force-glacier-transfer
```

**Vaultwarden DR failover:** A CloudWatch agent sends a heartbeat metric. If heartbeats stop, a CloudWatch alarm triggers a Lambda function that launches an EC2 spot instance, restores the latest S3 backup, connects to Tailscale, obtains a Let's Encrypt certificate via a Cloudflare DNS-01 challenge, points the DNS record at the instance, and serves Vaultwarden behind nginx with TLS. When heartbeats resume, the failover instance is terminated. Infrastructure is managed via Terraform in `terraform/vaultwarden-dr/`.

## Immich

Immich runs over `/mnt/photos` as an external library, reachable from the LAN and the tailnet only. Its own data (thumbnails, previews) lives on `/mnt/immich`, and Postgres and the ML model cache on the NVMe under `/home/immich`.

**Library:** `immich_photos_read_only: false` mounts `/mnt/photos` writable, so duplicates can be removed: emptying Immich's trash (or its 30-day expiry) deletes the original file, and resolving duplicates writes `.xmp` sidecars next to the kept photo. Deleted files stay in the local snapshots for 30 days and in S3 for good. Set it to `true` to make Immich browse-only again.

**Machine learning:** smart search, faces, OCR and duplicate detection. `immich_ml_enabled: false` removes the `immich-ml` container; turn ML off under Administration → Settings → Machine Learning too. Video transcoding is off (policy `disabled`), so the library isn't copied a second time; some HEVC clips may not play in every browser.

**Resources:** 1 CPU each for the server and ML, so imports run slower instead of competing with Jellyfin. Memory stays at 4 GB for the server (it peaked at 3.7 GB during the first scan) and 3 GB for ML.

**Login:** through Keycloak. `keycloak.yml` creates the `immich` OIDC client; Immich's side is set in its UI (Administration → Settings → Authentication → OAuth) with issuer `https://<keycloak-host>/realms/home-lab`, client `immich`, the secret from `vars/keycloak.yml`, and auto-register off (its default is on). A Keycloak user is linked to the Immich user with the same email on first login. Password login is off for everyone, admin included; to get it back over SSH when Keycloak is down:

```bash
docker exec immich-server immich-admin enable-password-login
```

**Google login:** only allowed emails can log in with Google. Add the person to `keycloak_google_users` with their Google email and run `keycloak.yml`; their first Google login links to that user, any other Google account is refused, and only admins can change emails. Away from home, Immich needs Tailscale. In Immich, create a user with the same email and a storage quota of 0 (uploads would land on the non-backed-up `/mnt/immich`), then share your library with them under Account Settings → Partner Sharing.

**Upgrade:** Immich is pinned and not in `update-images.yml`, because some releases require manual steps.

1. Read the release notes for every version you skip, especially breaking changes.
2. Compare the release's `docker-compose.yml` with `vars/containers.yml`: if its Valkey or Postgres image changed, copy the new tag and digest.
3. Bump `immich_server_image` and `immich_ml_image` (always the same tag).
4. `ansible-playbook playbooks/immich.yml --ask-become-pass`: it dumps the database first, recreates the containers, waits for the server and fails if the running version isn't the pinned one.

To roll back, restore the pre-upgrade dump from `/mnt/backups/immich-db` before starting the old version: database migrations only go forward.

**Backup:** see [Backup](#backup): the database is dumped every 6 hours and copied to S3 daily; `/mnt/immich` is regenerable and not backed up.

## Monitoring

The Prometheus and Grafana stack is managed via a separate repository ([home-lab-monitoring](https://github.com/denesbeck/home-lab-monitoring)), which is cloned and started with `docker compose`. The UPS monitor, backup jobs, disk health exporter and TLS certificate check export metrics to Prometheus via the node_exporter textfile collector.

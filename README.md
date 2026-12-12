# Vigi-Pi

Self-hosted network monitoring, privacy and security stack running on a Raspberry Pi 4.

This repository holds the configuration of a small homelab built around three goals: observability of the local network, reduction of the data leaving it, and detection of suspicious activity. Every service runs in Docker, every change is versioned, and no port is exposed to the Internet.

## Goals

- **Observability**: collect metrics, logs and network flows in one place
- **Privacy**: filter and encrypt DNS, avoid vendor cloud services on network equipment
- **Security**: harden the host, detect intrusions, alert on anomalies

## Architecture

```mermaid
flowchart TB
    internet((Internet))
    upstream["Upstream DNS resolver<br/>encrypted (DoT)"]
    admin["Admin devices"]
    telegram["Telegram"]
    backup["Off-site backup target"]

    subgraph home["Home network"]
        isp["ISP box"]
        router["Router<br/>DHCP · Wi-Fi · firewall"]
        clients["LAN clients"]
    end

    subgraph pi["Raspberry Pi 4 · Docker"]
        subgraph edge["Edge"]
            caddy["Caddy<br/>reverse proxy · HTTPS"]
            adguard["AdGuard Home<br/>DNS filtering"]
        end
        subgraph obs["Observability"]
            flows["Flow collector"]
            prometheus["Prometheus<br/>+ exporters"]
            loki["Loki<br/>+ Alloy"]
            grafana["Grafana"]
        end
        subgraph sec["Detection"]
            crowdsec["CrowdSec"]
            suricata["Suricata"]
        end
        restic["restic"]
    end

    internet --- isp --- router --- clients
    clients -->|DNS queries| adguard
    adguard -->|filtered queries| upstream
    admin -.->|Tailscale| caddy
    caddy -->|HTTPS| grafana
    caddy -->|HTTPS| adguard

    router -.->|NetFlow| flows
    router -.->|syslog| loki
    flows --> loki
    adguard & caddy -->|logs| loki
    caddy -->|access logs| crowdsec
    crowdsec & suricata -->|security events| loki

    prometheus & loki --> grafana
    grafana -->|alerts| telegram
    restic -->|encrypted · via Tailscale| backup

    classDef planned stroke-dasharray: 5 5
    class upstream,telegram,backup,flows,prometheus,loki,grafana,crowdsec,suricata,restic planned
```

*Dashed boxes: planned components.*

## Stack

| Layer | Components | Status |
|---|---|---|
| Host | Raspberry Pi OS Lite 64-bit (Debian 13), Docker | Done |
| Remote access | Tailscale (WireGuard mesh) | Done |
| Reverse proxy | Caddy | In progress |
| DNS filtering | AdGuard Home | In progress |
| Metrics | Prometheus, Node Exporter, cAdvisor, Grafana | Planned |
| Logs | Loki, Grafana Alloy | Planned |
| Backups | restic | Planned |
| Network flows | NetFlow export from the router | Planned |
| Detection | CrowdSec, Suricata | Planned |
| Alerting | Grafana alerting to Telegram | Planned |

## Hardware

- Raspberry Pi 4 Model B, 8 GB RAM
- 1 TB USB SSD for boot and data (no microSD)
- Consumer Wi-Fi 6 router behind the ISP box

## Design principles

- **No inbound ports**: remote administration goes through Tailscale only
- **Minimal attack surface**: unused services are disabled (e.g. Avahi/mDNS)
- **No secrets in Git**: `.env` files are ignored, `.env.example` documents required variables
- **Reproducible**: host configuration lives in `host/`, each service in its own folder
- **Tested backups**: a backup only counts once a restore has been verified

## Host hardening

- SSH: key-only authentication, root login disabled, limited auth attempts (`host/ssh/`)
- Automatic security updates with unattended-upgrades
- TRIM enabled on the USB SSD through a udev rule (`host/udev/`)

## Repository layout

```
.
├── host/            # Host-level configuration (SSH, udev)
├── caddy/           # Reverse proxy
├── adguard/         # DNS filtering
└── docs/decisions/  # Architecture decision records
```

## Deployment

Each service is a self-contained Docker Compose project attached to a shared `proxy` network:

```bash
docker network create proxy
cd <service> && docker compose up -d
```

## Roadmap

- [x] Base system: SSD boot, SSH hardening, TRIM, Tailscale, Docker
- [ ] Reverse proxy and DNS filtering
- [ ] Metrics, logs and alerting
- [ ] Backups with tested restore
- [ ] Network flows and intrusion detection

## Architecture decisions

Key choices and their trade-offs are documented in [`docs/decisions/`](docs/decisions/).

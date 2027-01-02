# Halaqaty — Deployment Strategy

> **Version:** 1.0 | **Status:** Planning Phase | **Last Updated:** 2026

**Related Documents:** [../../management/product/PRD.md](../../management/product/PRD.md) · [architecture/ARCHITECTURE.md](../architecture/ARCHITECTURE.md) · [../../management/planning/PROJECT_PLAN.md](../../management/planning/PROJECT_PLAN.md) · [../../../DEVELOPMENT.md](../../../DEVELOPMENT.md) · [collaboration/AGENT_COLLABORATION_GUIDE.md](../collaboration/AGENT_COLLABORATION_GUIDE.md)

---

## Table of Contents

1. [Deployment Philosophy](#1-deployment-philosophy)
2. [Phase 1 — MVP (10–50 Users)](#2-phase-1--mvp-10-50-users)
3. [Phase 2 — Growth (100–500 Users)](#3-phase-2--growth-100-500-users)
4. [Phase 3 — Scale (500–5,000 Users)](#4-phase-3--scale-500-5000-users)
5. [Phase 4 — Global (5,000+ Users)](#5-phase-4--global-5000-users)
6. [Docker Compose Configuration](#6-docker-compose-configuration)
7. [Monitoring Strategy](#7-monitoring-strategy)
8. [Backup Strategy](#8-backup-strategy)
9. [SSL/TLS and DNS](#9-ssltls-and-dns)
10. [CI/CD Pipeline](#10-cicd-pipeline)

---

## 1. Deployment Philosophy

**Start lean. Scale when needed. Never over-engineer early.**

The API image is built from [`docker/api.Dockerfile`](../../../docker/api.Dockerfile). It installs FFprobe and QPDF because chat attachment validation rejects malformed audio and PDFs before staging (ADR-022).

Our deployment strategy follows these principles:
1. **Phase 1 runs on about €14/month plus the domain.** We will not invest in complex infrastructure before proving the product.
2. **Docker Compose first.** Easy to manage, easy to debug, sufficient for hundreds of users.
3. **Kubernetes when necessary.** Only when Docker Compose is a genuine bottleneck.
4. **Self-hosted first, cloud second.** Hetzner over AWS for cost efficiency. Move to AWS/GCP only when Hetzner capacity is insufficient.
5. **No vendor lock-in.** RustFS instead of S3, LiveKit instead of Twilio, Firebase only for Auth/FCM (easily replaceable).

### Deployment Phase Progression

```mermaid
flowchart LR
    P1["🟢 Phase 1 — MVP\n~€14/mo\nHetzner CX23\nDocker Compose\n10–50 users"]
    P2["🟡 Phase 2 — Growth\n~€25/mo\n2× Hetzner CX33\nDocker Compose\n100–500 users"]
    P3["🟠 Phase 3 — Scale\n$60–80/mo\nKubernetes\nLoad balancer\n500–5K users"]
    P4["🔴 Phase 4 — Global\n$500+/mo\nAWS/GCP multi-region\n5K+ users"]

    P1 -->|"Trigger:\nRAM > 70%\nor sessions > 5\nor P95 > 500ms\nor storage > 35GB"| P2
    P2 -->|"Trigger:\nConcurrent sessions > 20\nor response time degrading\nor single server bottleneck"| P3
    P3 -->|"Trigger:\n5K+ DAU\nor global latency issues\nor multi-region requirement"| P4

    style P1 fill:#e8f5e9,stroke:#4CAF50,stroke-width:2px
    style P2 fill:#fff9c4,stroke:#F9A825,stroke-width:2px
    style P3 fill:#fff3e0,stroke:#FF9800,stroke-width:2px
    style P4 fill:#ffebee,stroke:#f44336,stroke-width:2px
```

> **Default posture:** stay on Phase 1 until a trigger fires. Premature scaling wastes engineering time and money.

---

## 2. Phase 1 — MVP (10–50 Users)

**Timeline:** Months 1–5 | **Cost:** ~€14/month plus the domain

### Infrastructure

**Single Hetzner CX23 server:**

| Spec | Value |
|------|-------|
| Provider | Hetzner Cloud |
| Server Type | CX23 |
| vCPU | 2 (Intel or AMD) |
| RAM | 4 GB |
| Storage | 40 GB NVMe SSD |
| Bandwidth | 20 TB/month |
| Location | Nuremberg, Germany (low latency for EU/MENA) |
| **Cost** | **€5.99/month**, public IPv4 included |

**Additional costs:**
- Cloudflare (Free tier): DNS + SSL/TLS
- Hetzner server backups: from €1.10/month. Snapshots are paid too: €0.0143 per GB per month
- Hetzner Object Storage for the backups outside the server: €6.49/month, 1 TB included
- Firebase (free Spark plan): Auth + FCM
- Domain: ~$12/year (halaqaty.app or similar)
- **Total: ~€14/month plus the domain**

Prices read on 2027-01-01 from [Hetzner Cloud](https://www.hetzner.com/cloud/cost-optimized) and
[Object Storage](https://www.hetzner.com/storage/object-storage/), without VAT. That day the page
marked CX23 and CX33 as unavailable, so check both again before ordering. Phases 3 and 4 below were not
rechecked. Cheaper options and the history are in the
[technology register](../../management/arabic/TECHNOLOGY_AR.md) (Arabic).

### Services on Phase 1 Server

All services run in Docker containers on a single server:

```mermaid
graph TD
    CF["☁️ Cloudflare\nDNS · TLS · DDoS protection"]

    subgraph Server["🖥️ Hetzner CX23 — Single Server\n2 vCPU · 4 GB RAM · 40 GB SSD · €5.99/mo"]
        Nginx["⚙️ Nginx (Reverse Proxy)\napi.halaqaty.app → Go API\nfiles.halaqaty.app → RustFS\nlk.halaqaty.app → LiveKit"]
        Go["🟦 Go Backend\n(REST API + WebSocket Hub)"]
        LK["🎙️ LiveKit SFU\n(WebRTC · audio-only MVP)"]
        RustFS["📦 RustFS\n(voice notes · images · files)"]
        PG[("🐘 PostgreSQL 18\nPrimary Database\nsource of truth")]
    end

    Internet(["🌍 Internet"]) --> CF --> Nginx
    Nginx --> Go
    Nginx --> RustFS
    Nginx -->|"signalling (wss)"| LK
    Internet -->|"audio: UDP 7882, TCP 7881\n(direct, DNS only)"| LK
    Go <--> PG
    Go <--> LK
    Go <--> RustFS
```

### Phase 1 Capacity Estimates

| Resource | Estimate | Notes |
|----------|---------|-------|
| Concurrent live sessions | 2–5 | MVP assumes audio-only sessions; video remains post-MVP feature-flagged |
| Simultaneous WebSocket connections | 100 | Go handles this easily |
| Database connections | 50 | PostgreSQL on same server |
| Daily active users | 50 | Phase 1 target |
| Storage (RustFS) | < 10 GB | Voice notes, images; 40 GB SSD sufficient |

### Phase 1 Risks & Mitigations

| Risk | Likelihood | Impact | Mitigation |
|------|-----------|--------|-----------|
| RAM exhaustion during large sessions | Low | High | Monitor; add swap; upgrade to CX33 if needed |
| Accidental video enablement in MVP | Low | High | Keep video feature flag OFF by default until post-MVP capacity upgrade |
| Server lost or its disk damaged | Medium | High | Nightly copies outside the server (section 8) |
| LiveKit + Go + PostgreSQL on same server | Accepted | Medium | Acceptable for pilot; separate in Phase 2 |

---

## 3. Phase 2 — Growth (100–500 Users)

**Timeline:** Months 6–9 | **Cost:** ~€25/month plus server backups

### Trigger to Move to Phase 2

Move when **any** of:
- Concurrent live sessions consistently > 5
- RAM usage on CX23 consistently > 70%
- Response times degrading (P95 > 500ms)
- Storage approaching 35 GB

### Infrastructure

**Two Hetzner servers:**

| Server | Type | Role | Cost |
|--------|------|------|------|
| App Server | CX33 (4 vCPU, 8 GB RAM) | Go Backend + PostgreSQL + RustFS | €8.99/month |
| LiveKit Server | CX33 (4 vCPU, 8 GB RAM) | LiveKit SFU (dedicated) | €8.99/month |
| Object Storage | 1 TB | Backups outside the server | €6.49/month |
| **Cloudflare** | Free | DNS + CDN + SSL | $0 |
| **Total** | | | **~€25/month** |

### Why Separate LiveKit?

LiveKit SFU is CPU and bandwidth intensive during active sessions. By separating it:
- App server is not affected by session load spikes
- LiveKit server can be independently upgraded
- LiveKit can be geographically closer to users in future

### Phase 2 Architecture

```mermaid
graph LR
    CF["☁️ Cloudflare\nDNS · TLS"]

    subgraph App["🖥️ App Server — Hetzner CX33\n4 vCPU · 8 GB RAM · €8.99/mo"]
        Go["🟦 Go Backend\n(REST API + WebSocket Hub)"]
        PG[("🐘 PostgreSQL 18")]
        RustFS["📦 RustFS\n(File Store)"]
    end

    subgraph LKServer["🎙️ LiveKit Server — Hetzner CX33\n4 vCPU · 8 GB RAM · €8.99/mo"]
        LK["LiveKit SFU\nUDP 7882 · TCP 7881 · TCP 443"]
    end

    Internet(["🌍 Internet"]) --> CF
    CF -->|"HTTPS / WSS"| Go
    CF -->|"UDP/TCP — DNS only\n(WebRTC needs direct connection)"| LK
    Go <-->|"LiveKit SDK\n(room mgmt · token gen)"| LK
    Go <--> PG
    Go <--> RustFS
```

### Phase 2 Capacity

| Resource | Estimate |
|----------|---------|
| Concurrent live sessions | 10–20 |
| Daily active users | 200–500 |
| Concurrent WebSocket connections | 500 |
| Storage | 50–200 GB (add Hetzner Volumes: ~$5/month per 100 GB) |

> Note: The above estimates assume audio-only sessions in MVP. Enabling video post-MVP materially increases bandwidth and SFU CPU needs; re-baseline before toggling the video feature flag.

---

## 4. Phase 3 — Scale (500–5,000 Users)

**Timeline:** Months 10–18 | **Cost:** ~$100–200/month

### Trigger to Move to Phase 3

Move when **any** of:
- Concurrent live sessions > 20
- PostgreSQL becomes a bottleneck (query latency P95 > 100ms)
- A single LiveKit server is insufficient for peak load
- Need for zero-downtime deployments (rolling updates)

### Infrastructure: Kubernetes on Hetzner or DigitalOcean

**Option A: Hetzner Kubernetes (HKS)** — Recommended (cost-efficient)
- 3-node cluster: CX33 (4 vCPU, 8 GB) × 3 = ~$30/month
- Hetzner managed Kubernetes control plane: free
- Hetzner Load Balancer: ~$6/month
- Hetzner Volumes for PostgreSQL: ~$20/month
- RustFS distributed on cluster: included
- **Total: ~$60–80/month**

**Option B: DigitalOcean Kubernetes (DOKS)** — Simpler managed experience
- 3-node cluster: s-2vcpu-4gb × 3 = ~$72/month
- Managed PostgreSQL: ~$30/month
- Spaces (S3-compatible, replaces RustFS): ~$5/month
- Load Balancer: ~$12/month
- **Total: ~$120–150/month**

### Phase 3 Architecture

```mermaid
graph TD
    CF["☁️ Cloudflare CDN\n(Global Edge · DDoS · TLS)"]
    LB["⚖️ Load Balancer\n(Hetzner / DO LB)"]

    subgraph K8s["☸️ Kubernetes Cluster"]
        P1["🟦 Go Backend Pod 1\n(API + WS)"]
        P2["🟦 Go Backend Pod 2\n(API + WS)"]
        P3["🟦 Go Backend Pod N...\n(HPA: 2–10 pods)"]
    end

    subgraph Data["🗄️ Stateful Services"]
        PG[("🐘 PostgreSQL\nPrimary + Read Replica")]
        RustFS["📦 RustFS\nDistributed Storage"]
        LK["🎙️ LiveKit\n2+ nodes for scale"]
    end

    Internet(["🌍 Internet"]) --> CF --> LB
    LB --> P1
    LB --> P2
    LB --> P3
    P1 & P2 & P3 <--> PG
    P1 & P2 & P3 <--> RustFS
    P1 & P2 & P3 <--> LK
```

### Phase 3 Features Enabled by Kubernetes

- **Rolling deployments:** zero downtime updates
- **Auto-scaling:** Go backend pods scale up/down based on load
- **Health checks:** Kubernetes restarts crashed containers automatically. Use `/health` for readiness only: it fails when the database is down, and a restart does not repair that
- **Horizontal Pod Autoscaler:** Go backend 2–10 pods based on CPU/connection count
- **Persistent Volumes:** PostgreSQL and RustFS data survives pod restarts

---

## 5. Phase 4 — Global (5,000+ Users)

**Timeline:** Month 18+ | **Cost:** $500+/month

### Infrastructure: AWS / GCP Multi-Region

At this scale, the platform serves users across multiple continents. Latency to the media server (LiveKit) becomes critical for audio quality.

**AWS Architecture:**
- EKS (Elastic Kubernetes Service) clusters in 2–3 regions
- RDS PostgreSQL (Multi-AZ): primary in eu-west-1, read replica in us-east-1
- S3 for file storage (replacing RustFS)
- CloudFront CDN for static assets
- LiveKit nodes deployed in multiple regions for geographic proximity
- Route 53 with latency-based routing → users connect to nearest LiveKit node
- **Cost:** $500–2,000+/month depending on usage

### Global LiveKit Topology

```
User in Egypt ────────────────────────► LiveKit Node (Frankfurt/Bahrain)
User in Malaysia ───────────────────────► LiveKit Node (Singapore)
User in USA ────────────────────────────► LiveKit Node (Virginia)

All LiveKit nodes → Go Backend → PostgreSQL (primary in EU)
```

---

## 6. Docker Compose Configuration

This is the Phase 1 setup. It matches the settings the API reads in
`backend/internal/platform/config/`. Replace `halaqaty.app` with the real domain.
It has been tested on one computer with dummy values, not yet on a real server.

The server keeps these files in `/app`:

| Path | What it is |
|---|---|
| `docker-compose.yml`, `nginx.conf` | The two examples below |
| `cloudflare-ips.conf` | Cloudflare's addresses, made in "First start" below |
| `.env` | Settings and secrets, `chmod 600`. Never commit it |
| `firebase-service-account.json` | Firebase Admin key of the release project. The API runs as user 10001, so run `chown 10001 firebase-service-account.json` and `chmod 400 firebase-service-account.json`. Never commit it |
| `src/` | A checkout of this repository at the release commit, for the image builds and the migrations |
| `backup.sh` | A link to `src/docs/engineering/deployment/backup.sh` (section 8) |

```yaml
# /app/docker-compose.yml (Phase 1)
name: halaqaty

x-database-url: &database-url postgres://halaqaty:${DB_PASSWORD:?}@postgres:5432/halaqaty?sslmode=disable

# Logs go to the host's journal, so they outlive the container (section 7.5).
x-logging: &journal
  driver: journald
  options:
    tag: "{{.Name}}"

services:
  # Go Backend (REST API + WebSocket)
  api:
    image: halaqaty/api:${API_TAG:?}
    build:
      context: ./src
      dockerfile: docker/api.Dockerfile
    restart: always
    # backup.sh archives the audit log by this tag, also when the restore
    # command runs in a container of its own.
    logging:
      driver: journald
      options:
        tag: halaqaty-api
    ports:
      # Only the server itself reaches the API directly; users come through
      # nginx. The restore and rollout runbooks rely on this to start the API
      # with the service closed.
      - "127.0.0.1:8080:8080"
    volumes:
      - ./firebase-service-account.json:/run/secrets/firebase-service-account.json:ro
    environment:
      DATABASE_URL: *database-url
      FIREBASE_PROJECT_ID: ${FIREBASE_PROJECT_ID:?}
      GOOGLE_APPLICATION_CREDENTIALS: /run/secrets/firebase-service-account.json
      METRICS_TOKEN: ${METRICS_TOKEN:?}
      # Firebase UID of a dedicated test account in the release project. The
      # erasure worker stays off until it is found (SP-005, rollout step 2).
      ERASURE_KNOWN_FIREBASE_UID: ${ERASURE_KNOWN_FIREBASE_UID:-}
      # Key for the fingerprint of the email of an erased account that staff had
      # closed (7.7). At least 32 characters.
      CLOSED_EMAIL_KEY: ${CLOSED_EMAIL_KEY:-}
      # Cloudflare, then nginx. nginx.conf refuses API calls that skip
      # Cloudflare; without that, callers could forge their address and avoid
      # the per-address limit.
      AUTH_TRUSTED_PROXY_COUNT: "2"
      # Realtime limits read by the WebSocket hub: open connections per user
      # and messages per connection each minute. Defaults 3 and 30.
      AUTH_WS_MAX_CONNECTIONS_PER_USER: ${AUTH_WS_MAX_CONNECTIONS_PER_USER:-3}
      AUTH_WS_MAX_MESSAGES_PER_MIN: ${AUTH_WS_MAX_MESSAGES_PER_MIN:-30}
      # Oldest build of the mobile app that still works; 0 stops none. See
      # "Stopping an old version of the app".
      MIN_APP_BUILD: ${MIN_APP_BUILD:-0}
      # The API hands this address to phones and also calls it itself, so it is
      # the public one. Anything but https or wss is refused.
      LIVEKIT_ENDPOINT: wss://lk.halaqaty.app
      LIVEKIT_API_KEY: ${LIVEKIT_API_KEY:?}
      LIVEKIT_API_SECRET: ${LIVEKIT_API_SECRET:?}
      SESSION_MEDIA_ROOM_HMAC_KEY: ${SESSION_MEDIA_ROOM_HMAC_KEY:?}
      # File links are signed for this host and opened by phones, so it is the
      # public one too: host only, no scheme.
      CHAT_MEDIA_ENDPOINT: files.halaqaty.app
      CHAT_MEDIA_USE_SSL: "true"
      CHAT_MEDIA_ACCESS_KEY_ID: ${RUSTFS_ACCESS_KEY:?}
      CHAT_MEDIA_SECRET_ACCESS_KEY: ${RUSTFS_SECRET_KEY:?}
      CHAT_MEDIA_BUCKET: halaqaty-chat
      # Off-server copy of the erased and pending list (section 8, SP-002):
      # the backup bucket in Hetzner Object Storage, host without scheme. TLS
      # stays on unless ERASED_LIST_EXPORT_USE_SSL=false.
      ERASED_LIST_EXPORT_ENDPOINT: ${ERASED_LIST_EXPORT_ENDPOINT:?}
      ERASED_LIST_EXPORT_ACCESS_KEY_ID: ${ERASED_LIST_EXPORT_ACCESS_KEY_ID:?}
      ERASED_LIST_EXPORT_SECRET_ACCESS_KEY: ${ERASED_LIST_EXPORT_SECRET_ACCESS_KEY:?}
      ERASED_LIST_EXPORT_BUCKET: halaqaty-backups
    depends_on:
      postgres:
        condition: service_healthy
      rustfs-init:
        condition: service_completed_successfully
      nginx-internal:
        condition: service_started
    networks:
      - halaqaty

  # PostgreSQL Database
  postgres:
    image: postgres:18-alpine
    restart: always
    logging: *journal
    # Keep personal data out of the server log (F-001 CQ25). By default an
    # error logs the whole failing row, such as a message text, and slow-query
    # logging logs parameter values.
    command:
      - postgres
      - -c
      - log_error_verbosity=terse
      - -c
      - log_min_error_statement=panic
      - -c
      - log_parameter_max_length=0
    volumes:
      - postgres_data:/var/lib/postgresql
    environment:
      POSTGRES_DB: halaqaty
      # backup.sh and the runbooks use this name.
      POSTGRES_USER: halaqaty
      POSTGRES_PASSWORD: ${DB_PASSWORD:?}
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U halaqaty -d halaqaty"]
      interval: 5s
      timeout: 5s
      retries: 10
    networks:
      - halaqaty

  # Run by hand: docker compose run --rm migrate up
  migrate:
    image: migrate/migrate:v4.18.3
    profiles: ["tools"]
    entrypoint: ["migrate", "-path", "/migrations", "-database", *database-url]
    volumes:
      - ./src/backend/migrations:/migrations:ro
    depends_on:
      postgres:
        condition: service_healthy
    networks:
      - halaqaty

  # LiveKit SFU Server. nginx serves its port 7880 as lk.halaqaty.app; audio
  # goes straight to 7882/udp, or 7881/tcp where UDP is blocked.
  livekit:
    image: livekit/livekit-server:v1.14.1
    restart: always
    logging: *journal
    ports:
      - "7881:7881"
      - "7882:7882/udp"
    environment:
      # The configuration is here and not in a livekit.yaml, so the key in
      # `keys`, the webhook key and the API's key are always the same one.
      LIVEKIT_CONFIG: |
        port: 7880
        rtc:
          tcp_port: 7881
          udp_port: 7882
          # The address phones send audio to.
          node_ip: ${SERVER_PUBLIC_IP:?}
        keys:
          "${LIVEKIT_API_KEY:?}": "${LIVEKIT_API_SECRET:?}"
        room:
          auto_create: false  # rooms only created via API
        webhook:
          # Reports departures at once. Without it the API still notices them,
          # within about 90 seconds, when its recovery sweep checks who is
          # connected.
          api_key: "${LIVEKIT_API_KEY:?}"
          urls:
            - http://api:8080/api/v1/webhooks/livekit
    networks:
      - halaqaty

  # RustFS object storage, pinned by digest (ADR-047). Only the server itself
  # reaches the port, for backup.sh; files go to users through nginx. The console
  # is off, and an empty log directory sends logs to Docker.
  rustfs:
    image: rustfs/rustfs:1.1.0@sha256:2b7ab5b97481d4670de29826b09999ec809ad94e1825cec39642023477742620
    restart: always
    logging: *journal
    ports:
      - "127.0.0.1:9000:9000"
    volumes:
      - rustfs_data:/data
    environment:
      RUSTFS_ACCESS_KEY: ${RUSTFS_ACCESS_KEY:?}
      RUSTFS_SECRET_KEY: ${RUSTFS_SECRET_KEY:?}
      RUSTFS_CONSOLE_ENABLE: "false"
      RUSTFS_OBS_LOG_DIRECTORY: ""
      # The web app's address: only its pages may read files from a script.
      RUSTFS_CORS_ALLOWED_ORIGINS: https://halaqaty.app
    healthcheck:
      test: ["CMD-SHELL", "curl -fsS http://localhost:9000/health/ready || exit 1"]
      interval: 5s
      timeout: 5s
      retries: 10
    networks:
      - halaqaty

  # Creates the private chat bucket with versioning, then exits. The API does
  # not start without both.
  rustfs-init:
    image: rustfs/rustfs:1.1.0@sha256:2b7ab5b97481d4670de29826b09999ec809ad94e1825cec39642023477742620
    depends_on:
      rustfs:
        condition: service_healthy
    environment:
      RUSTFS_ACCESS_KEY: ${RUSTFS_ACCESS_KEY:?}
      RUSTFS_SECRET_KEY: ${RUSTFS_SECRET_KEY:?}
    entrypoint:
      - /bin/sh
      - -ec
      - |
        rc alias set chatmedia http://rustfs:9000 "$$RUSTFS_ACCESS_KEY" "$$RUSTFS_SECRET_KEY"
        rc bucket create --ignore-existing chatmedia/halaqaty-chat
        rc bucket version enable chatmedia/halaqaty-chat
    networks:
      - halaqaty

  # Nginx Reverse Proxy: the public door. Stopping it closes the service.
  nginx:
    image: nginx:1.30-alpine
    restart: always
    logging: *journal
    ports:
      - "80:80"
      - "443:443"
    volumes: &nginx-volumes
      - ./nginx.conf:/etc/nginx/nginx.conf:ro
      - ./cloudflare-ips.conf:/etc/nginx/cloudflare-ips.conf:ro
      - certbot_data:/etc/letsencrypt:ro
      - certbot_webroot:/var/www/certbot:ro
    depends_on:
      - api
      - livekit
      - rustfs
    networks:
      - halaqaty

  # The same nginx for the API alone, with no published ports. The API reaches
  # the public names of LiveKit and RustFS here, without leaving the server. It
  # checks the chat bucket at startup and exits if it cannot reach it, so keep
  # this one running when the runbooks stop `nginx` and start the API.
  nginx-internal:
    image: nginx:1.30-alpine
    restart: always
    logging: *journal
    volumes: *nginx-volumes
    networks:
      halaqaty:
        aliases:
          - lk.halaqaty.app
          - files.halaqaty.app

  # Run by hand, see "First start" and section 9
  certbot:
    image: certbot/certbot:latest
    profiles: ["tools"]
    volumes:
      - certbot_data:/etc/letsencrypt
      - certbot_webroot:/var/www/certbot

volumes:
  postgres_data:
  rustfs_data:
  certbot_data:
  certbot_webroot:

networks:
  halaqaty:
    driver: bridge
```

### Settings (`.env`)

Compose stops with the name of the missing setting if a required one is empty.
Dummy values are shown; `openssl rand -hex 32` makes a good password or secret.

```bash
API_TAG=<release commit>
SERVER_PUBLIC_IP=203.0.113.10
# Goes inside a database URL: letters and digits only.
DB_PASSWORD=<openssl rand -hex 32>
FIREBASE_PROJECT_ID=<release project>
ERASURE_KNOWN_FIREBASE_UID=<UID, rollout step 2>
# Do not change it: fingerprints made with the old key stop matching (7.7).
CLOSED_EMAIL_KEY=<openssl rand -hex 32>
METRICS_TOKEN=<openssl rand -hex 32>
LIVEKIT_API_KEY=<name of your choice, letters and digits>
LIVEKIT_API_SECRET=<openssl rand -hex 32>
# Base64 of at least 32 random bytes. Do not change it while a session is live.
SESSION_MEDIA_ROOM_HMAC_KEY=<openssl rand -base64 32>
RUSTFS_ACCESS_KEY=<name of your choice>
RUSTFS_SECRET_KEY=<openssl rand -hex 32>
# The bucket halaqaty-backups must exist (section 8).
ERASED_LIST_EXPORT_ENDPOINT=<object storage host>
ERASED_LIST_EXPORT_ACCESS_KEY_ID=<key that can only write erased-hourly/>
ERASED_LIST_EXPORT_SECRET_ACCESS_KEY=<its secret>
# backup.sh calls this address when every copy worked (section 8).
BACKUP_PING_URL=<address from the monitoring service>
```

The other optional settings in [`.env.example`](../../../.env.example) keep
their defaults. To change one, add it to `api.environment` too: Compose passes
only what is listed there. The API stops at startup when a LiveKit or
`CHAT_MEDIA_*` setting is wrong; the log names it.

### Nginx Configuration (`nginx.conf`)

```nginx
# /app/nginx.conf
events {}

http {
  # Docker's own name server. With the names in variables, nginx finds a
  # container again after it is recreated.
  resolver 127.0.0.11 valid=10s;

  # No query strings: they hold signed file links and connection tokens.
  log_format no_query '$remote_addr [$time_local] "$request_method $uri" $status $body_bytes_sent';
  access_log /dev/stdout no_query;

  map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
  }

  ssl_certificate     /etc/letsencrypt/live/halaqaty/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/halaqaty/privkey.pem;
  ssl_protocols       TLSv1.2 TLSv1.3;
  add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;

  # Chat uploads reach 21 MB with their form fields; the API sets the exact limit.
  client_max_body_size 25m;

  proxy_http_version 1.1;
  # File links are signed for the public host name, so it must arrive unchanged.
  proxy_set_header Host $http_host;
  proxy_set_header Upgrade $http_upgrade;
  proxy_set_header Connection $connection_upgrade;
  # AUTH_TRUSTED_PROXY_COUNT=2 counts on this line.
  proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  # Longer than the API's 90-second limit for a silent WebSocket, and than the 65
  # seconds an upload can take there (section 7.5).
  proxy_read_timeout 120s;
  # nginx receives a whole request before it calls the API, so it is what cuts off
  # a slow client: the headers in the API's 15 seconds, and a body that stops for
  # 60 seconds.
  client_header_timeout 15s;
  client_body_timeout 60s;

  server {
    listen 80 default_server;
    location /.well-known/acme-challenge/ { root /var/www/certbot; }
    location / { return 301 https://$host$request_uri; }
  }

  # Any other name
  server {
    listen 443 ssl default_server;
    return 444;
  }

  server {
    listen 443 ssl;
    server_name api.halaqaty.app;
    # Cloudflare only: `allow` lines, then deny everyone else.
    include /etc/nginx/cloudflare-ips.conf;
    deny all;
    # Read metrics on the server itself, at 127.0.0.1:8080/metrics.
    location = /metrics { return 404; }
    location / {
      set $api http://api:8080;
      proxy_pass $api;
    }
  }

  server {
    listen 443 ssl;
    server_name files.halaqaty.app;
    # The chat bucket only. RustFS answers its admin API on this same port, so
    # everything else is closed here (ADR-047). nginx matches the cleaned path
    # but forwards the original one, so the original is checked too.
    if ($request_uri !~ "^/halaqaty-chat(/|\?|$)") { return 404; }
    location / { return 404; }
    location ~ ^/halaqaty-chat(/|$) {
      set $files http://rustfs:9000;
      proxy_pass $files;
    }
  }

  server {
    listen 443 ssl;
    server_name lk.halaqaty.app;
    location / {
      set $lk http://livekit:7880;
      proxy_pass $lk;
    }
  }
}
```

### First start

Set up DNS first (section 9). In the Hetzner firewall, open only SSH, 80/tcp,
443/tcp, 7881/tcp and 7882/udp. Then, in `/app`:

```bash
# Cloudflare's addresses. Repeat, and restart `nginx`, when Cloudflare changes
# them: a missing range locks out the people behind it.
curl -fsS https://www.cloudflare.com/ips-v4 | sed 's/.*/allow &;/' > cloudflare-ips.conf

docker compose config --quiet          # names any missing setting
docker compose build api
docker compose run --rm -p 80:80 certbot certonly --standalone --agree-tos \
  -m <operator email> --cert-name halaqaty \
  -d api.halaqaty.app -d files.halaqaty.app -d lk.halaqaty.app
docker compose run --rm migrate up
docker compose up -d
```

Check that the files host opens the chat bucket only. This must print `404`:

```bash
curl -s -o /dev/null -w '%{http_code}\n' https://files.halaqaty.app/health
```

Later releases follow the rollout runbook (section 10).

### Mobile API URL and Metrics

Release builds must set `API_BASE_URL` to the versioned API root, for example
`https://api.halaqaty.app/api/v1` (or the equivalent staging URL). The local
default is `http://localhost:8080/api/v1`.

Set `STORE_URL` with `--dart-define` to the app's page in the store, for example
`https://play.google.com/store/apps/details?id=<application id>`. The "Update the app"
page then has a button that opens it. Without it, the page asks the person to get the
new version from where they got the app.

### Stopping an old version of the app

Only needed when an installed version can no longer work with the server. By default no
version is stopped, and [the contract rules](../../contracts/README.md#old-versions-of-the-app)
keep old versions working.

1. Each release raises the number after `+` in `mobile/pubspec.yaml` and
   `currentAppBuild` in `mobile/lib/app/app_update.dart` together; a test compares them.
   Do not override it with `--build-number`.
2. Wait until the new version can be downloaded in the store. Otherwise people are
   stopped with nothing to install.
3. Set `MIN_APP_BUILD` in `.env` to the oldest build that still works, and restart the
   API. Every answer then names it, and an older app shows the "Update the app" page.
   It does not interrupt a live session. Signing out and closing the account stay
   possible. Someone who signs out there cannot sign in again on that version, so they
   cannot close the account in the app until they update it.
4. To undo it, set `MIN_APP_BUILD=0` and restart. The page goes away with "Try again" or
   when the app is opened again.

Apps from before this page was added ignore the number.

When `METRICS_TOKEN` is set, the API exposes `GET /metrics` outside the
versioned product API. The caller must send `Authorization: Bearer <METRICS_TOKEN>`.
Keep this token in deployment secrets. `nginx.conf` hides `/metrics` from the
internet, so read it on the server or through an SSH tunnel.

---

## 7. Monitoring Strategy

### Phase 1: Minimal Monitoring

| Tool | Purpose | Cost |
|------|---------|------|
| Hetzner Cloud Graphs | CPU, RAM, network | Free (built-in) |
| UptimeRobot | HTTP uptime checks (every 5 min) on `/health`, which answers 503 when the API cannot use its database | Free tier |
| PostgreSQL logs | Query analysis, slow queries (settings in section 6 keep values out) | Built-in |
| Docker logs | Application logs, kept in the server's journal (7.5) | Built-in |
| Heartbeat check | `backup.sh` calls it after a complete backup; it alerts when a night passes without a call (section 8). The tool is not chosen yet | Free tier |

### Phase 2+: Full Observability Stack

```mermaid
graph TD
    subgraph Sources["📡 Metric & Log Sources"]
        Go["🟦 Go Backend\n/metrics (Prometheus exporter)"]
        PGExp["🐘 PostgreSQL Exporter\n(query stats · connections)"]
        Docker["🐳 Docker containers\n(logs via Promtail)"]
    end

    subgraph Collection["🔄 Collection Layer"]
        Prom["📊 Prometheus\n(metrics scrape & store)"]
        Promtail["📝 Promtail\n(log shipping agent)"]
        Loki["📋 Loki\n(log aggregation)"]
    end

    Grafana["📈 Grafana\nDashboards · Alerts"]

    Go -->|"scrape /metrics"| Prom
    PGExp -->|"scrape /metrics"| Prom
    Docker -->|"tail logs"| Promtail
    Promtail -->|"push logs"| Loki
    Prom -->|"metrics"| Grafana
    Loki -->|"logs"| Grafana
```

**Key Metrics to Track:**

| Metric | Alert Threshold | Action |
|--------|----------------|--------|
| API response time P95 | > 500ms | Investigate slow queries |
| WebSocket connections | > 1000 (Phase 2) | Scale Go backend |
| Active LiveKit sessions | > 15 (Phase 2 CX33) | Add LiveKit node |
| PostgreSQL queries/sec | > 500 | Add read replica |
| RAM usage | > 80% | Upgrade server or scale |
| Disk usage | > 75% | Add volume or migrate |
| Error rate (5xx) | > 1% | Immediate investigation |
| `erasure.OldestOverdueSeconds` | > 86400 for 2 hours | Personal data of a deleted account is still stored a day after its date (F-001 SC-008). See below |
| `erasure.DatabaseFailures`, `FileFailures`, `IdentityFailures` | Rising for 3 hours | One step of the erasure keeps failing. See below |
| `erasure.ExportFailures` | Any rise | The erased and pending list did not reach object storage, or no destination is set; a restore now could lose deletion requests (SP-002, SP-003). See below |
| `erasure.ProjectCheckFailures` | Any rise | The erasure worker did not find the known account in the Firebase project and erased nothing (SP-005). See rollout step 2 |
| `erasure.LastMeasuredUnix` | More than 2 hours old, or 0 an hour after startup | The worker has stopped or never finishes a run, so the values above are stale (F-001 FR-050). It measures at the start and end of every run |
| `reports.OverdueReports` | Above 0 | A chat report has waited 24 hours without review. Staff commit to handling every report within 48 hours (OQ-073). See 7.7 |
| `reports.LastMeasuredUnix` | More than 1 hour old, or 0 15 minutes after startup | The report watch has stopped, so `reports.OverdueReports` is stale. It measures at startup and every 15 minutes |

**Account erasure:** the worker runs at startup and then every hour. `erasure.OverdueAccounts`
counts accounts past their erasure date with any step unfinished. A healthy account needs
two runs, because the Firebase UID is cleared only after Firebase reports the identity as
gone, at least 10 minutes after it was removed. Right after the first rollout, accounts closed under the old rule show their old
closing date until those two runs finish.

To find the cause, search the log for `account_deletion_cleanup_failed`. `stage` names the
step: `database_erasure`, `file_purge`, `firebase_identity_removal`, or `firebase_uid_clear`.
`operation_id` is the user ID, or the upload ID for `file_purge`. The worker retries by
itself, so repair the service and do not erase by hand.

Before its first run the worker looks up the account named by `ERASURE_KNOWN_FIREBASE_UID`
in the configured Firebase project. Until it is found, every run stops before any step and
logs `account_erasure_firebase_project_unconfirmed` (error level) with `failure_class`:
`not_configured` (the setting is empty), `known_account_missing` (wrong project or the
account was deleted) or `provider` (Firebase could not be reached; the next run checks
again). The log never holds the UID. Once found, the check is not repeated until restart.
The API and sign-in do not wait for this check.

At the end of every run, even one stopped by that check, the worker writes the erased and
pending list to `hetzner:halaqaty-backups/erased-hourly/` when it changed since its last
write (section 8). A failure logs `account_erasure_list_export_failed` with `failure_class`
`not_configured` (the `ERASED_LIST_EXPORT_*` settings are empty; warning level, every run),
`store` (the database) or `storage` (the bucket), and the next run writes again. The log
never holds an account ID.

**Alerting:** Grafana AlertManager → Telegram bot notification to dev team channel.

---

### 7.5 Structured Logging & Request Tracing

**Logging format (Go backend):**

All logs must include request ID, timestamp, level, and context:

```json
{
  "timestamp": "2026-08-16T14:32:05.123Z",
  "level": "INFO",
  "request_id": "req-abc123xyz789",
  "user_id": "user-uuid",
  "circle_id": "circle-uuid",
  "action": "session.start",
  "duration_ms": 145,
  "status": "success",
  "message": "Session started successfully"
}
```

**What the backend logs today:**
- One `http_request` line per request: `request_id`, `method`, `path`, `status`, `duration`
  (nanoseconds), `user_id` when signed in, and `error` with the cause of a failure. Its
  level is `ERROR` for 5xx, `WARN` for 429, otherwise `INFO`. A 5xx caused
  by the client leaving (`context canceled`) is also `INFO`.
- `request failed after its answer`: the request timed out (503) and its handler failed later.
- `panic recovered`: the request ID, path and `stack`.
- `realtime connection closed` or `refused`, with `reason`; `realtime topic refused`; and
  `realtime session ... failed` or `realtime chat command failed`.
- Every line logged with a request context has the same `request_id`, which the client also
  gets as `X-Request-ID`. Audit lines have it too.

**Time limits.** Each limit is a little longer than the one behind it, so the error of the
inner one arrives.

| Limit | Ordinary request | Upload |
|---|---|---|
| The API answers 503 `ERR_REQUEST_TIMEOUT` | 15 s (`AUTH_REQUEST_TIMEOUT`) | 60 s |
| The API closes the connection | 5 s later | 5 s later |
| The mobile app stops waiting | 20 s | after 70 s without progress or an answer |
| The web app stops waiting | the browser's own limit | the same 70 s |

If you raise `AUTH_REQUEST_TIMEOUT`, raise the mobile app's 20 seconds too. The API's clock
starts when nginx passes the request on. The work may have finished although the client got
this error, so both apps treat it as a lost answer.

Request logs hold IDs only. A cause goes through `logging.SafeError`, which keeps the
operation's words and facts such as `[postgres 23505 constraint=...]` and drops every
quoted value. `[*errors.errorString]` means that the rest of the text was dropped.

**Request ID propagation:**
- Generated at API entry point (middleware) as UUID
- Passed to all subsystems: database, cache, external APIs
- Included in WebSocket frames for session tracking
- Logged on every operation

**Trace headers (OpenTelemetry format):**
- `X-Trace-ID`: matches request_id
- `X-Span-ID`: generated per operation (database query, API call)
- Propagated to downstream services (LiveKit, RustFS)

**Log levels:**
- `DEBUG`: Detailed request/response bodies (dev only, redact PII)
- `INFO`: Successful operations, deployments, user actions
- `WARN`: Transient errors, retries, rate limit approaches
- `ERROR`: Permanent failures, data loss risks, auth failures
- `FATAL`: Unrecoverable system errors

**Where logs are kept (Phase 1).** The Compose file sends container logs to the
server's journal, so they stay when a container is replaced. Set the limits once:

```ini
# /etc/systemd/journald.conf.d/halaqaty.conf, then: systemctl restart systemd-journald
[Journal]
Storage=persistent
MaxRetentionSec=30day
# Only whole files are deleted, so start a new one each day.
MaxFileSec=1day
SystemMaxUse=2G
# Do not drop lines when many arrive at once.
RateLimitIntervalSec=0
```

Read them with `docker compose logs`, or with
`journalctl CONTAINER_TAG=halaqaty-api --since "1 hour ago" -o cat`.

**Audit log archive.** `backup.sh` (section 8) copies the `audit_event` lines of
the API every night to `hetzner:halaqaty-log-archive`, one file for each UTC day,
and today's lines so far in a `part` file. Other log lines are not archived. A
missed night is caught up while the journal still holds it.

**Retention:** 30 days in the journal, or less if it reaches 2 GB. An archived
audit line is deleted 90 days after the day it was written, so 90 days is the
total, not 30 plus 90 (OQ-071, SP-001, F-001 T147). Loki in Phase 2 must keep to
the same periods.

### 7.6 Metric Naming & Dashboard Guidance

**Metric categories:**

| Category | Examples | Dashboard |
|----------|----------|-----------|
| **Request metrics** | api_request_duration_seconds, api_errors_total, api_response_size_bytes | API Performance |
| **Database metrics** | pg_query_duration_seconds, pg_connections, pg_transaction_failures | Database |
| **Session metrics** | active_sessions, avg_session_duration_minutes, livekit_participant_count | Sessions & Recitations |
| **Message metrics** | messages_sent_total, message_delivery_latency_ms, message_failures | Messaging |
| **Business metrics** | users_total, circles_active, memorization_progress_ayahs | Growth & Engagement |

**Metric naming convention:**
```
<service>_<resource>_<operation>_<unit>
  e.g., api_session_create_duration_seconds
        pg_query_select_duration_seconds
        livekit_room_participant_count
```

**Dashboard per feature:**
- F-001 Auth: login success %, failed login %, session lifetime distribution
- F-005 Live Sessions: active sessions by circle, participant count distribution, session uptime %
- F-003 Queue/Recitations: recitation queue depth, grading latency
- F-007 Progress: avg Ayahs memorized/week, completion rate by tier

### 7.7 Chat reports and closed accounts (app staff)

People report a message or a person from the app (F-004 T102 and T104, [ADR-042](../architecture/adr/ADR-042-chat-reports-and-blocks.md)). App staff review reports **in the app**, under Account → Reports (F-022, OQ-080, [ADR-045](../architecture/adr/ADR-045-account-moderation.md)). Do not decide a report with SQL: that skips the record, the notices and the checks.

**Response time (OQ-073).** Staff handle every report within 48 hours. Each app staff member gets a notification for a new report. `reports.OverdueReports` on `/metrics` counts open reports that have waited 24 hours, and any value above 0 alerts the team channel (7.4). `reports.OldestOpenSeconds` is the age of the oldest open report. State the 48 hours in the App Review notes.

**Give or remove the app staff mark.** Only on the server. The person needs an account first. The change acts at the next request; ask them to open the app again to see the page.

```sql
SELECT id FROM users WHERE email = '<their email>';
UPDATE users SET is_staff = TRUE WHERE id = '<user id>' AND deleted_at IS NULL;
UPDATE users SET is_staff = FALSE WHERE id = '<user id>';
SELECT u.id, p.display_name FROM users u LEFT JOIN profiles p ON p.user_id = u.id WHERE u.is_staff;
```

Keep at least two: nobody can decide a report about themselves, and nobody can warn or close another app staff account; only their reported message can be removed. For a report about app staff, remove that person's mark first. Write each change of the mark in the team log; the app does not record it.

**Decide.**

1. Open the report. Read the content only to decide; do not copy it elsewhere.
2. **Dismiss** when there is no breach.
3. **Warn** for a first breach. A teacher's report is enough for a warning after you have read it.
4. **Close the account** after a repeat while a warning counts, or the first time for sexual content, threats, or child safety. The server refuses any other closure. Be sure of the evidence, also when a teacher reported.
5. When the account is already closed, remove the message alone. If a closure that also removes messages fails because of the file store, close without removing them, then remove each message from its report.
6. The explanation is shown to the person. Do not name the reporter in it.

Closing signs the person out everywhere, stops sign-in and restore, ends their live sessions, and archives their circles. A current teacher or supervisor may take a circle over at once.

**Objection.** The person may write to the support address within 30 days. Another app staff member should read it when there is one. If the decision was wrong, open the reviewed report, choose "reverse", and write why. This opens the account and the circles the closure archived that the person still owns, and the other reports open again. If the person had asked for deletion, the account keeps its date and the circles stay archived: the person must sign in and cancel the deletion. A circle someone took over stays with its new owner. The app does not tell the person, so answer their email.

The decision is on every report about that person. If none is left, reverse it on the server:

```sql
BEGIN;
UPDATE users SET deleted_at = CASE WHEN deleted_at = closed_by_staff_at AND erase_after IS NULL THEN NULL ELSE deleted_at END,
    closed_by_staff_at = NULL, updated_at = NOW()
WHERE id = '<user id>' AND closed_by_staff_at IS NOT NULL AND erased_at IS NULL;
UPDATE circles SET is_archived = FALSE, updated_at = NOW()
WHERE teacher_id = '<user id>' AND id IN (SELECT unnest(archived_circle_ids) FROM account_actions
    WHERE user_id = '<user id>' AND kind = 'closure' AND reversed_at IS NULL)
  AND EXISTS (SELECT 1 FROM users WHERE id = '<user id>' AND deleted_at IS NULL);
UPDATE account_actions SET reversed_at = NOW(), reversed_by = '<staff id>', reversal_note = '<why>'
WHERE user_id = '<user id>' AND kind = 'closure' AND reversed_at IS NULL;
COMMIT;
```

**Audit.** Each step writes an audit line with the staff ID, the person, and the report or action ID: `report.read`, `report.dismiss`, `report.remove_message`, `account.warn`, `account.close_by_staff`, `account.action_reverse`. The decisions themselves are in `account_actions`.

**Email fingerprint.** `CLOSED_EMAIL_KEY` in `.env` is the key for the one-year fingerprint kept when a closed account is erased. Without it the server starts with a warning and keeps no fingerprint. If the key changes, old fingerprints stop matching. It does not stop another email address. A person refused by mistake writes to the support address. The database cannot show which row is theirs without the key; compute it on the server, then delete that row:

```bash
# Prints the fingerprint. The email is trimmed and in lower case.
printf '%s' '<email>' | openssl dgst -sha256 -hmac "$CLOSED_EMAIL_KEY"
# psql: DELETE FROM closed_email_fingerprints WHERE fingerprint = decode('<fingerprint>', 'hex');
```

**Support address.** The app shows it only when the release is built with `--dart-define=SUPPORT_EMAIL=<address>`. **Do not release without it:** a closed person would be told to write to the team with no address, and both stores ask for a contact.

**Erasure.** A closed person may ask for deletion from the closed page; the 30 days run and the account stays closed. Reports and decisions about an erased account are deleted with it, so handle every open report about a closed account before its `erase_after` date. A closed account must not reach erasure while a report about it concerns abuse material; such evidence may have to be kept by law. See 7.8. A report whose reporter was erased stays, with the reporter and note empty; handle it like any other (OQ-077). The `chat.report` audit line still links the report ID to the reporter until archived logs are deleted after 90 days (7.5), so do not join the two.

### 7.8 Requests about personal data (app staff)

The terms and the privacy policy let people write to the support address about their data (F-001 FR-078). **Until a lawyer sets the time limit, aim to answer within 7 days;** the published text must give the same time (T176).

**For every request**

1. Write the date, the kind of request and the account ID in the team log. Not the content, and no identity document.
2. Check who is asking. The request must come from the account's own email address. If it comes from another address, answer only to the account's address and ask for a confirmation there. Never say to another address whether an account exists. The app does not check that an email address is real or belongs to the person, so for a copy of the data also ask for something only they would know, such as the name of a circle and its teacher.
3. Do it, answer in the person's language, and write the date of the answer in the log.

**A copy of the data.** Run the export on the server. It reads only.

```bash
docker compose exec -T postgres psql -U <user> -d halaqaty -qAt -v id=<user id> < personal_data_export.sql > copy.json
```

[personal_data_export.sql](personal_data_export.sql) leaves out what belongs to other people: messages others sent, and reports about the person. If they ask about reports, say that we do not share them, so that nobody learns who reported. Read the file before sending, and take out anything about someone else in a teacher's note. For voice messages, pictures and files, copy each `object_key` that has no `file_removed_at` from the bucket. When the message has a `deleted_at`, the file is behind a delete marker, so copy its previous version. Send it to the account's email address, as a file with a password that you send separately, then delete it from the server and your computer.

**A correction.** The person edits their name, phone, bio, country and language in the app. A grade, a note or attendance belongs to the teacher, who corrects it in the circle; staff do not change it. Only the year of birth is stored. If it is wrong, and the person is 13 or over by the new date:

```sql
UPDATE profiles SET birth_year = <year>, updated_at = NOW() WHERE user_id = '<user id>';
```

**Deletion, or withdrawing consent.** The person deletes the account in the app. If they cannot sign in, help them reset the password first. Do not erase by hand. The server still refuses the teacher or supervisor of an active circle until F-001 T140 is turned on: send that request to Karim, and tell the person that it has arrived and is not done yet.

**A guardian's request**

1. The guardian writes from their own address, so step 2 above does not fit. Ask the account's address to confirm that this is the guardian. If the student does not answer or disagrees, do not act and do not share anything; ask Karim. What proof is enough is a question for the lawyer (question 3 in [the legal README](../../management/legal/README.md)).
2. For a copy or a correction, follow the steps above. Take `reports_sent`, `people_blocked` and private messages (`"private": true`) out of the guardian's copy: a report may be about someone at home. Send them only to the student, unless the student agrees in writing.
3. For deletion, ask the guardian to delete the account in the app together with the student.

**An account that belongs to a child under 13.** The terms say that we close it and erase its data. Sign-up refuses an age under 13, so this means a wrong date was given.

1. Be sure first: ask the account's address. A complaint alone is not enough. Do not ask the teacher about a student's age.
2. Look for reports by the child or about them in the app. If any of them may concern abuse, stop and ask Karim: the erasure in step 5 removes the child's messages, the reports about them, and their name and note from the reports they sent.
3. If no open report about the person exists, add one on the server, because an account is closed only from a report:

   ```sql
   INSERT INTO chat_reports (reported_user_id, reason) VALUES ('<user id>', 'other');
   ```

4. In the app, open the report and close the account with the reason "child safety". Write a kind explanation: Halaqaty is for 13 and over for now, and the data will be erased in 30 days.
5. Start the 30 days, as the closed page does. This changes nothing on an account that staff did not close:

   ```sql
   UPDATE users SET erase_after = NOW() + INTERVAL '720 hours', keep_name = FALSE, updated_at = NOW()
   WHERE id = '<user id>' AND closed_by_staff_at IS NOT NULL AND erase_after IS NULL AND erased_at IS NULL;
   ```

6. Erasure keeps the email fingerprint for a year, which would refuse the child at 13. After the erasure date, delete it as in 7.7. The email is gone from the database by then, so ask them to write to us when they want to join.

**Content that exploits a child: not ready.** Who must be told, how long evidence is kept, and by whom wait for the lawyer (question 7). **Do not open the app to the public before that is written here.** If it happens in the closed trial:

1. Tell Karim at once. If a child is in danger now, contact the police first.
2. Close the account from the report with the reason "child safety", and remove the message in the same step. It disappears for everyone at once. The text and the file stay hidden on the server until the account is erased, so the evidence is not lost.
3. Do not download, copy or forward the content. Write only the report ID and the time in the log.
4. If the person has asked for deletion, check the `erase_after` date and get the lawyer's answer before it. Erasure removes the reports about them.

---

## 8. Backup Strategy

### Database Backups

**Phase 1 (Docker Compose):**

Every dump has an erased-account list beside it (F-001 FR-053). The list holds
people erased in the last 35 days and people waiting for erasure, with three
columns only: account ID, erasure date (`erase_after`) and the `keep_name`
answer (OQ-071, SP-002, SP-003). It is taken right after the dump, so it
includes every erasure the dump holds and any that finished during it. A
restore needs the newest list, whatever dump it restores.

Retention (OQ-071, SP-001, F-001 T147): daily dumps 7 days, weekly dumps 4
weeks, no monthly dumps, each kept on the server and in object storage. The
Sunday dump is also the weekly dump. Old files are found by the date in their
name, not by file age, so a late or repeated run never deletes one too many.
Each copy is pruned on its own: losing `/backups` never deletes anything in
object storage.

#### The nightly script

[`backup.sh`](backup.sh) is the only scheduled backup job. Its steps do not stop
each other:

| Step | What it does |
|---|---|
| `database` | The dump, the list beside it, and their pruning |
| `chat_files` | The copy of the chat bucket (next heading) |
| `chat_files_complete` | Compares the copy with the database, and fails if a file is missing |
| `audit_log` | The audit log archive (7.5) |

Set it up once, as root:

1. Install `rclone` 1.76 or later from rclone.org. The packages of Debian and
   Ubuntu can be too old to read hidden files.
2. Add the remote `hetzner` with `rclone config`, using the key that can read and
   delete copies. The script reads the key of the chat bucket from `.env`.
3. Create the private buckets `halaqaty-backups` and `halaqaty-log-archive`.
   **Leave versioning and object lock off in both**: with either on, a deleted
   copy stays. `rclone backend versioning hetzner:halaqaty-backups` must print
   `Unversioned`; check the other bucket too.
4. Set the journal limits (7.5).
5. In the monitoring service, make a heartbeat check that alerts when no call
   arrives for 26 hours, and put its address in `BACKUP_PING_URL` (section 6).
6. Link the script, run it once, and read its last line. It must be
   `backup complete`:
   ```bash
   ln -s src/docs/engineering/deployment/backup.sh /app/backup.sh
   /app/backup.sh
   ```
7. Add the cron job:
   ```bash
   echo '0 2 * * * root PATH=/usr/local/bin:/usr/bin:/bin systemd-cat -t halaqaty-backup /app/backup.sh' \
     > /etc/cron.d/halaqaty-backup
   ```
   The server's clock must be in UTC (`timedatectl set-timezone UTC`).
   Keep it synchronized too (`timedatectl set-ntp true`): signing out of all devices
   compares it with Firebase's clock. A slow clock would let recent sign-ins through, and
   a fast one would refuse new ones for a while.

**A failed night is never silent.** The script calls the heartbeat address only
when every step worked, so a failed copy, a stopped cron and a dead server all
end in the same alert. The reason is in `journalctl -t halaqaty-backup`. A failed
step also deletes no old copies. **Repair it within a week:** after that, erased
data stays in the copies longer than the 5 weeks people are told.

**Hourly copy by the erasure worker (OQ-071, SP-002, SP-003, F-001 T148).**
Besides the daily copy above, the hourly erasure worker writes the same list,
in the same columns, at the end of a run, only when it changed since its last
write; most runs write nothing, and no new scheduled job is added. The first
run after a start always writes. Each write is a new object,
`hetzner:halaqaty-backups/erased-hourly/halaqaty_erased_<UTC time>.csv`, so a
write never replaces an earlier one; `backup.sh` deletes them after 35 days.
The bucket is the one that holds the off-server dumps, so the list survives
losing the server. A change reaches it within about an hour. The settings are
`ERASED_LIST_EXPORT_*` (section 6). Give the API its own key, not the one
`backup.sh` uses: the API faces the internet, and the backup key can read and
delete every dump. Limit the API's key with a bucket policy to writing objects
under `erased-hourly/` (no read, list or delete); keep it in the server's
`.env`. Restore step 4 trusts what is in `erased-hourly/`, so this limit is
also what stops anyone else from adding accounts to the list. The list holds account IDs, dates and
`keep_name` only. If review rejects the worker design, the fallback is a fixed
interval longer than an hour (for example every 6 hours), and the data-loss
window grows to that interval.

**Phase 2+:** Use PostgreSQL continuous archiving (WAL shipping) for point-in-time recovery.

### File Storage Backups (RustFS)

**Phase 1:** RustFS keeps the files on the server's disk. The `chat_files` step
copies them every night, straight to object storage and not to `/backups`:

| Place in `hetzner:halaqaty-backups` | What it holds |
|---|---|
| `chat-files/` | The chat bucket as it was last night. The file of a deleted message is there too, as `<key>-v<time>`, because it stays hidden on the server until the account is erased (7.8) |
| `chat-files-removed/<date>/` | Files that left the bucket, or were hidden, since the night before. Deleted after 28 days, like the oldest weekly dump, so every kept dump still finds its files |

**Erasure stays true.** When an account is erased, its files leave the chat
bucket. The next run moves them out of `chat-files/`, and 28 days later they are
deleted. So they are gone about 4 weeks after erasure, inside the 5 weeks people
are told (OQ-071). The same holds for a file that was uploaded and never sent.

The step after it checks that the copy has every file the database uses. When it
names a missing one, look for its key in `chat-files-removed/` before the 28 days
end, and copy it back to the bucket. If the name of the copy ends in `-v<time>`,
leave that part out of the second name:

```bash
. /app/src/docs/engineering/deployment/backup_common.sh
RCLONE_CONFIG_RUSTFS_VERSIONS=false rclone copyto \
  hetzner:halaqaty-backups/chat-files-removed/<date>/<key> rustfs:halaqaty-chat/<key>
```

If it is in no copy, add its key as a line to `/backups/chat-files-lost.txt`;
otherwise the check fails every night and hides the next problem. An emptied
bucket raises the same alert, and its files wait in `chat-files-removed/`.

**Phase 2+:** RustFS replication between App Server and a dedicated storage server.

### Backup Retention Policy

| Backup Type | Retention | Location |
|------------|-----------|---------|
| PostgreSQL daily dump | 7 days | Server `/backups/daily` and Hetzner Object Storage |
| PostgreSQL weekly dump (Sunday) | 4 weeks | Server `/backups/weekly` and Hetzner Object Storage |
| PostgreSQL monthly dump | None (dropped) | — |
| Server snapshots, if turned on | The newest 3, none older than 4 weeks | The server provider |
| Container logs | 30 days | The server's journal (section 7.5) |
| Archived audit log | 90 days, then deleted | Object storage (section 7.5) |
| Erased and pending lists (daily, next to each dump, and `erased-hourly/`) | 35 days per file; account ID, erasure date and `keep_name` only. A list names people erased in the last 35 days, so an account ID alone can stay up to about 10 weeks after erasure | Server `/backups` and Hetzner Object Storage |
| Chat files | Until the account is erased. The file of a deleted message is hidden until then | RustFS (server volume) |
| Nightly copy of chat files | While the file is on the server, then 28 days | Object storage |

Decided by Karim 2026-12-22 (OQ-071, SP-001). Users are told: erased 30 days
after the request, and gone from backups about 5 weeks later. `backup.sh`
applies these periods, except for snapshots.

**Snapshots are extra.** Nothing in this guide turns them on, and no recovery
step needs them. A snapshot holds everything, erased people too, so if the
provider makes them, set the limit in the table there and check it.

### What can be lost

| What | If only the database is damaged | If the server's disk is lost |
|---|---|---|
| Messages, grades, circles, accounts | Since the last good dump: up to 24 hours | The same |
| Chat files | Those sent since that dump. The restore deletes them, because their messages are gone | Those sent since the last good copy: up to 24 hours |
| Audit log | Nothing | Since the last good copy: up to 24 hours. Staff decisions of those hours cannot be looked up; ask the staff and read the team log |
| Requests to delete an account, and cancelled ones | About the last hour | About the last hour |

Each failed night adds 24 hours. Restoring an older dump loses everything since
that dump.

### Recovery Procedures

**Scenario 1: Server failure (Phase 1)**
1. Prepare a new server with section 6. `.env` is in no backup: take it from the
   password manager
2. Set up `rclone` again (steps 1 to 4 of "The nightly script"). Leave cron off
3. Follow the restore runbook below: the database, then the chat files
4. Update Cloudflare DNS to the new server's address

**Scenario 2: Data corruption**
1. Restore PostgreSQL from the last clean daily backup with the runbook below
2. Point-in-time recovery available from Phase 2+

In both scenarios, every database restore follows the runbook below before
users come back.

### Restore runbook: erase again before opening

A restored database can hold people who were erased after the dump was taken.
They must be erased again, with the same answer about their name, before the
service accepts users (F-001 FR-053). The erasure worker does this, but its
first run starts with the server and does not hold up startup, so the service
stays closed until the run is done.

1. **Keep the service closed.** Turn off the nightly backup
   (`mv /etc/cron.d/halaqaty-backup /root/`), so that it does not copy a half
   restored server. Stop nginx and the API: `docker compose stop nginx api`.
   The API port is bound to `127.0.0.1` (section 6), so nobody outside the
   server can reach it. The other services must be running, because the API
   does not start without them; on a new server, follow "First start" in
   section 6 up to the certificate, then run
   `docker compose up -d postgres rustfs rustfs-init livekit nginx-internal`.
2. **Get the newest erased-account list.** Take the newest `*.erased.csv` in
   `hetzner:halaqaty-backups/daily`, even when you restore an older dump. If the damaged
   database still answers, export the list from it too, and use both files: it
   holds erasures after the newest backup.
   ```bash
   docker exec halaqaty-postgres-1 psql -U halaqaty -d halaqaty -At -F, -v ON_ERROR_STOP=1 \
     -c "SELECT id, erase_after, keep_name FROM users WHERE erase_after IS NOT NULL
           AND (erased_at IS NULL OR erased_at >= NOW() - INTERVAL '35 days') ORDER BY id" \
     > halaqaty_damaged.erased.csv
   ```
   A list without a time only adds people, so a damaged database can
   never make the step reopen anyone. Also take the newest list written by the erasure worker; it is at
   most about an hour old and needs no readable database:
   ```bash
   rclone copy "hetzner:halaqaty-backups/erased-hourly/$(rclone lsf --files-only \
     hetzner:halaqaty-backups/erased-hourly | sort | tail -1)" .
   ```
   Take it before step 5: from then on the restored API writes its own lists.
3. **Restore the dump** into an empty database `halaqaty`:
   ```bash
   docker exec -i halaqaty-postgres-1 pg_restore -U halaqaty --no-owner -d halaqaty \
     < halaqaty_YYYYMMDD.dump
   ```
   If the dump is older than the release you run, apply the migrations now
   (`docker compose run --rm migrate up`), as in the rollout runbook (section 10).
4. **Mark the listed people for erasure again, and archive their circles.**
   The API binary runs this step when its first argument is
   `reapply-erased-list`, then exits; it needs only `DATABASE_URL` (F-001 T148,
   T149):
   ```bash
   cat halaqaty_*.erased.csv halaqaty_erased_*.csv | docker compose run --rm -T --no-deps \
     api reapply-erased-list
   ```
   It prints `listed=… reapplied=… cancelled=… reopened=… archived_circles=…`
   and changes nothing
   unless every line is readable, all in one transaction, so it can be run
   again. For each listed account that the dump shows open or waiting, it sets
   the erasure date from the list, so a person still waiting is erased on the
   day they were told and a person already due is erased in step 6 (SP-003).
   When an ID is in more than one file, the latest date wins: that is the
   newest request. It signs those accounts out and cancels their waiting
   ownership and join requests. Accounts already erased in the dump are left
   alone; IDs missing from the dump were created after it and left nothing.
   It also makes the worker delete again any file that a file-store snapshot
   brought back.

   A circle still owned by a listed person had been transferred or archived
   at closure, and the restore lost that. The step archives it the way closure
   does, with the `circle.archive` audit event and the archive notice to its
   members, and cancels its waiting requests (OQ-071, SP-004). It stays
   archived until one of its teachers or supervisors takes it over (F-001
   T149). From this moment sign-in shows these people the closed-account
   screen.

   **Staff decisions made after the dump are lost too** (7.7). Search the
   audit log after the dump's time. On the same server the journal has it:
   ```bash
   journalctl -q CONTAINER_TAG=halaqaty-api -o cat --since "<dump time> UTC" \
     | grep -E '"action":"(account|report)\.'
   ```
   On a new server read the archive, and look at the `at` time of each line:
   ```bash
   rclone cat hetzner:halaqaty-log-archive | gunzip | sort -u \
     | grep -E '"action":"(account|report)\.'
   ```
   Handle each kind:

   - `account.close_by_staff` with no later `account.action_reverse` for that
     person whose `kind` is `closure` (reversing a warning writes the same
     action with `kind` `warning`): close the account again now, **whatever its state**. A person who
     had paused the account or asked for deletion could otherwise return.
     Take the person's ID and the staff ID from the audit line:
     ```sql
     WITH closed AS (
         UPDATE users SET deleted_at = COALESCE(deleted_at, NOW()), closed_by_staff_at = NOW()
         WHERE id = '<user id>' AND erased_at IS NULL AND closed_by_staff_at IS NULL
         RETURNING id
     ), signed_out AS (
         DELETE FROM user_sessions WHERE user_id IN (SELECT id FROM closed)
     ), archived AS (
         UPDATE circles SET is_archived = TRUE, updated_at = NOW()
         WHERE teacher_id IN (SELECT id FROM closed) AND NOT is_archived
         RETURNING id
     )
     INSERT INTO account_actions (user_id, kind, reason, explanation, decided_by, archived_circle_ids)
     SELECT id, 'closure', 'other', 'قرار سابق لفريق حلقتي / An earlier decision by the Halaqaty team',
            '<staff id>', ARRAY(SELECT id FROM archived)
     FROM closed;
     ```
     It must print `INSERT 0 1`. This is the one time SQL closes an account.
     Members get no notice; their teachers and supervisors see the takeover
     button on the circle.
   - `account.action_reverse` for a decision that is in the dump: reverse it
     again in the app after step 7.
   - `account.warn`: the report is open again after the restore. Decide it
     again in the app.
   - Removed messages, by `report.remove_message` or together with a warning or
     closure, are visible again. Remove them again from their reports, which are
     open again, also when the account is already closed. A report made after
     the dump is lost, so its message stays until someone reports it again.
   - **The app staff mark** comes back as it was in the dump. Compare the staff
     list (last query of the SQL in 7.7) with the team log and correct it, so
     that a removed staff member does not get the mark back.

   Each list written by the worker or `backup.sh` starts with a `# written`
   line and ends with `# end <count>`; a list without its end line, or with a
   wrong count, stops the step, because it may be cut short. A person in an
   older timed list but missing from the newest one cancelled their deletion
   after it: the step opens their account again, as the cancel did, and counts
   them as `cancelled` (Karim, 2026-12-23). Nobody counts as cancelled when
   the newest list is not newer than the others, for example when the worker's
   export was failing, or when the person is also in a list without a time
   (lists written before 2026-12-23, or the damaged database's export); then
   the person stays marked, and if `ExportFailures` was rising, ask Karim
   before step 5.
5. **Match the chat files, then start the API alone.** Files and database are
   now from different times. [`restore_chat_files.sh`](restore_chat_files.sh)
   brings back from the nightly copy every file that a row names and the bucket
   does not have. It then deletes every file that has no row: it was sent after
   the dump, no message shows it, and no erasure would ever find it. Last, it
   hides the files of messages that the database shows as deleted. Files of
   people due for erasure are not brought back. Look first, then do it:
   ```bash
   /app/src/docs/engineering/deployment/restore_chat_files.sh
   /app/src/docs/engineering/deployment/restore_chat_files.sh --apply
   ```
   Stop if the numbers surprise you, and be sure of the dump before `--apply`:
   files sent since the last nightly copy are in no copy, so they are gone for
   good. Older ones stay in the copy for 28 more days. A file that is in no copy is written to
   `/backups/chat-files-lost.txt`; its message stays, but the file does not open.
   Do not go on until it prints `done`. Then run `docker compose up -d --no-deps api`.
   Its first erasure run starts at once. A message deleted after the dump is
   visible again, but its file may open only later, when the API's own check has
   reached it.
6. **Wait until the database and file steps are done.** Repeat this until it
   prints `0|0` (a few seconds for a handful of accounts; each run takes up to
   1,000 files):
   ```bash
   docker exec halaqaty-postgres-1 psql -U halaqaty -d halaqaty -At -c "
     SELECT (SELECT count(*) FROM users WHERE erase_after <= NOW() AND erased_at IS NULL),
            (SELECT count(*) FROM chat_uploads c JOIN users o ON o.id = c.uploader_id
               AND o.erased_at IS NOT NULL WHERE c.purged_at IS NULL)"
   ```
   If a number stops falling, search the log for `account_deletion_cleanup_failed`
   (section 7) and repair that service. Do not open the service meanwhile.
7. **Open the service:** `docker compose up -d nginx`. The Firebase step does
   not hold up opening: these identities are gone or are removed by the same
   run, and an erased account cannot sign in. The UIDs are cleared on a later
   run, at least 10 minutes after Firebase confirms the removal.
8. **Turn the backup on again:** `mv /root/halaqaty-backup /etc/cron.d/` (on a
   new server, step 7 of "The nightly script"), then run `/app/backup.sh` and
   check that it ends with `backup complete`. Delete the dump and the lists you
   downloaded: they hold data of erased people, and nothing else deletes them.

### Rehearsal

[`backup_rehearsal.sh`](backup_rehearsal.sh) runs both scripts on a development
computer, in one throwaway container with its own Docker and journal, the Compose
file of section 6, a second RustFS as the backup storage, and synthetic files. Run
it again after a change to the scripts. It needs a Linux build of the API:

```bash
(cd backend && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o ../api-linux ./cmd/api)
bash docs/engineering/deployment/backup_rehearsal.sh "$PWD/api-linux"
```

Result on 2027-01-01, with RustFS 1.1.0, PostgreSQL 18, rclone 1.76.1: **47 of 47
checks passed.**

| Part | What was seen |
|---|---|
| Copy | Visible and hidden files, the dump and the audit lines reached the storage, and one ping was sent |
| Purge | The files of an erased account left `chat-files/` the next night and were deleted 28 days after that. Then no byte of them was found in the raw storage |
| Failures | File store down, backup storage down, a lost file, no API log and no ping address were each reported, without a ping. The database was still copied while the file store was down |
| Restore, database only | Files newer than the dump were deleted, hidden ones too; the others stayed |
| Restore, disk lost | Files came back with the same content and type, except those of the erased person. The file of a deleted message was hidden again |
| Audit log | Lines of containers that no longer exist were archived. They were kept on day 89 and gone on day 90 |

The 7-day and 4-week pruning of dumps was rehearsed on 2026-12-22 over 70
simulated days. The oldest weekly dump is 28 days old and the newest list reaches
back 35 days, so a restore of any kept dump erases everyone again.

Not covered: a real server, its cron, the final storage provider and alert
service, many or large files, and the API running after the restore. The
rehearsal did the work of the API's erasure worker with SQL.

---

## 9. SSL/TLS and DNS

### DNS Setup (Cloudflare)

```
halaqaty.app         A      → Server IP (Proxied ✅)
www.halaqaty.app     CNAME  → halaqaty.app (Proxied ✅)
api.halaqaty.app     A      → Server IP (Proxied ✅)
lk.halaqaty.app      A      → LiveKit Server IP (DNS only ⚡)
files.halaqaty.app   A      → Server IP (Proxied ✅)
```

Do not add AAAA records for the server: `cloudflare-ips.conf` (section 6) lists IPv4 addresses only.

**Note:** LiveKit must be "DNS only" (not proxied) because WebRTC requires direct UDP connections — Cloudflare's proxy doesn't support UDP.

### SSL/TLS

- **Between phones and Cloudflare (api, files):** Cloudflare manages SSL (free, automatic)
- **On the server (api, files, lk):** one Let's Encrypt certificate from certbot (section 6, "First start"). Cloudflare checks it in mode "Full (strict)", and phones and the API check it on lk
- **Renewal:** run daily from cron in `/app`; it does nothing until the certificate is near its end:
  `docker compose run --rm certbot renew --webroot -w /var/www/certbot && docker compose exec -T nginx nginx -s reload && docker compose exec -T nginx-internal nginx -s reload`
- **"Always Use HTTPS" in Cloudflare:** keep it off. nginx already redirects, and certbot needs port 80
- TLS minimum version: 1.2
- HSTS: Strict-Transport-Security: max-age=31536000; includeSubDomains

### Cloudflare Settings

- **Security:** Bot Fight Mode ON, DDoS protection (automatic)
- **Performance:** Caching for static assets only; API and files are "Bypass" cache, so a deleted file cannot be served from Cloudflare
- **WebSocket:** Enabled (required for our real-time features)
- **Firewall Rules:** Block countries/IPs as needed based on traffic analysis

---

## 10. CI/CD Pipeline

For the implemented test jobs, see [GitHub Actions test workflows](GITHUB_ACTIONS.md).
Flutter functional integration tests run on Linux; the native screenshot suites
run on Android emulators. That guide documents the rationale, artifacts, and
verification limits. The phase descriptions below describe the deployment plan.

### Phase 1: Simple Pipeline (GitHub Actions)

```yaml
# .github/workflows/release-image.yml (example, not in the repository yet)
on:
  push:
    branches: [main]

jobs:
  image:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      # Sign in to the chosen registry here.
      - name: Build and push the API image
        run: |
          docker build -f docker/api.Dockerfile -t halaqaty/api:${{ github.sha }} .
          docker push halaqaty/api:${{ github.sha }}
```

It does not deploy. A push to `main` must not restart the API by itself: the
old backend has to stop before the migrations run, so every release follows the
rollout runbook below. Until this workflow and a registry exist, build the image
on the server.

### Phase 2+: GitOps with ArgoCD

- Git push → GitHub Actions builds and pushes Docker image
- ArgoCD detects new image → applies Kubernetes manifests
- Blue-green or rolling deployment strategy
- Automatic rollback on health check failure
- Neither a rolling update nor an automatic rollback may run an older backend
  after a fix-forward migration such as 000030 (see the rollout runbook below)

### Rollout runbook (Phase 1)

Stop the old backend, migrate, start the new one. There is no rollback: fix
forward with a new release. Every step runs on the server, from the release
commit in `/app/src`. The first real rollout (F-001 account closure, PR 35) brings
migrations 000025–000030; the release-decisions work (F-001 T150) adds
000035 (nullable `profiles.birth_year`, ADR-040). Release the app that sends
`birth_date` with that backend, or new sign-ups fail their first completion
(the server keeps only the year).

Release order: migrations and `make release-check` before the new backend,
then every server runs the new backend, then the app is released. An older
backend must never run after migration 000030. Its worker deletes the Firebase
identity of every closed account, including deactivated people who can still
come back. It starts without any error on the new schema, so nothing stops it
but this runbook.

1. **Check the release data** on a scratch database, never production:
   `DATABASE_URL=<scratch database> make release-check` (from `backend/`). It
   applies the release's migrations in a temporary schema, checks the Quran
   divisions, and drops the schema. It does not read production data.
2. **Check the Firebase project.** A wrong project answers "not found" for
   every identity. The worker then takes the identities of erased people as
   removed and clears their UIDs, while the real identities stay, and every
   sign-in fails. `FIREBASE_PROJECT_ID` wins over the project in the
   credentials file, so the SDK does not notice a mismatch. Before starting:
   - These three must be the same project ID:
     `FIREBASE_PROJECT_ID`; `grep -o '"project_id": *"[^"]*"' /app/firebase-service-account.json`;
     `projectId` in the release app's `mobile/lib/firebase_options.dart`.
   - That project must hold a known identity. Take one UID:
     `SELECT firebase_uid FROM users WHERE deleted_at IS NULL AND firebase_uid IS NOT NULL ORDER BY created_at LIMIT 1`,
     and find it in the Firebase console of that project (Authentication, Users).
     If it is not there, stop.
   - The backend repeats this check itself (OQ-071, SP-005, F-001 T151).
     `ERASURE_KNOWN_FIREBASE_UID` names a dedicated test account in the
     release project: create it once in the Firebase console (Authentication,
     Users, Add user), never sign in or delete it, and do not use a real
     person's account, because that person can delete it. The value is a UID,
     not a secret, but keep it in the server's `.env` with the other settings.
     Before its first erasure run the worker looks the account up; if it is
     missing, erasure stops, `erasure.ProjectCheckFailures` rises and the log
     shows `account_erasure_firebase_project_unconfirmed` (section 7). An empty
     value keeps erasure off. Keep the manual check above too: the backend
     check only protects erasure, not sign-in.
3. **Take a backup** with `/app/backup.sh` (section 8).
4. **Build, then stop the old backend on every server:** check out the release
   commit in `/app/src`, set `API_TAG` in `.env` to it, and run
   `docker compose build api` (or `docker compose pull api` from a registry).
   Then `docker compose stop nginx api`.
5. **Migrate:** `docker compose run --rm migrate up`. Then
   `docker compose run --rm migrate version` must print the newest number in
   `src/backend/migrations` (44 on 2026-12-24). Each file runs in one transaction. If 000030 stops on its 5-second lock timeout,
   the version shows `29 (dirty)`: run `docker compose run --rm migrate force 29` and run `up`
   again. Then check the release data in the real database; it must print
   `240|6236`:
   ```sql
   SELECT count(DISTINCT rub_number),
          (SELECT count(*) FROM quran_divisions d
             CROSS JOIN generate_series(d.from_ayah, d.to_ayah))
   FROM quran_divisions;
   ```
6. **Start the new backend, still closed:** `docker compose up -d --no-deps api`.
   `curl -s localhost:8080/health` must answer 200, the log must show no
   `ERROR`, and `/metrics` must show `erasure.LastMeasuredUnix` above 0. Accounts
   closed under the old rule are erased in this first run (section 7).
7. **Replace every server** before opening. Old and new backends never run
   side by side.
8. **Open:** `docker compose up -d nginx`. Sign in with your own account in
   the release app. If sign-in is refused for everyone, suspect the Firebase
   project and stop the API at once (step 2).
9. **Release the app** to the stores.

**Fix forward only.** The down migration of 000030 refuses once any account was
closed or a transfer exists. The refusal leaves the version at `29 (dirty)`
with nothing changed: run `docker compose run --rm migrate force 30`. Do not restore the dump of
step 3 to go back: it would undo closures and erasures made since. Fix the
fault in a new release and roll it out with this runbook.

### Deployment Checklist (Per Release)

- [ ] All tests passing in CI
- [ ] Database migrations tested on staging
- [ ] Backup taken before migration
- [ ] Release notes prepared
- [ ] App release: build number raised in `pubspec.yaml` and `app_update.dart`, `STORE_URL` set
- [ ] LiveKit configuration unchanged (or explicitly tested)
- [ ] Firebase Auth rules reviewed (if changed)
- [ ] Monitoring dashboards checked post-deploy

---

## Cost Summary

| Phase | Users | Monthly Cost | Key Change |
|-------|-------|-------------|-----------|
| Phase 1 (Months 1–5) | 10–50 | ~€14 | Single Hetzner CX23 |
| Phase 2 (Months 6–9) | 100–500 | ~€25 | Separate LiveKit server |
| Phase 3 (Months 10–18) | 500–5,000 | $100–200 | Kubernetes cluster |
| Phase 4 (Month 18+) | 5,000+ | $500–2,000+ | AWS/GCP multi-region |

**Funding:** Halaqaty is non-profit and has no paid tiers. Donations may cover these costs if it grows ([ADR-036](../architecture/adr/ADR-036-non-profit-funding.md)).

---

*See [ARCHITECTURE.md](../architecture/ARCHITECTURE.md) for the technical system design.*

# Mini-Redis Cloud Project

Cloud-native deployment of a custom Redis-compatible key-value database (**mini-redis**) and its Spring Boot HTTP gateway (**gateway**) with a browser Web UI, provisioned on Microsoft Azure with **OpenTofu (IaC)** and continuously tested, containerized, deployed, and verified with **GitHub Actions (CI/CD)**.

- **Live Application:** https://redis.suleman.app
- **Health Endpoint:** https://redis.suleman.app/health
- **IaC Provisioning Evidence:** [`docs/iac-provisioning-evidence.txt`](docs/iac-provisioning-evidence.txt)

---

## 1. Application Overview

This repository combines two existing Java 21 projects into a single cloud-native deployment repository so their original repositories remain untouched:

- **[`mini-redis/`](mini-redis/)** (based on [`suleman-muhammad/mini-redis`](https://github.com/suleman-muhammad/mini-redis)): From-scratch RESP2 TCP in-memory key-value engine in Java 21 using Virtual Threads, TTL expiration, and durable append-only file (AOF) persistence stored at `/app/data/logs.txt` and replayed automatically on startup.
- **[`gateway/`](gateway/)** (based on [`suleman-muhammad/mini-redis-api-gateway`](https://github.com/suleman-muhammad/mini-redis-api-gateway)): Spring Boot REST API bridging HTTP requests to `mini-redis` over Jedis/RESP (`GET/POST/DELETE /api/keys`, `/incr`, `/incrby`, `/ttl`, `/persist`, `/health`).

### Modifications Made for This Project
- Added a lightweight browser Web UI at [`gateway/src/main/resources/static/index.html`](gateway/src/main/resources/static/index.html) supporting live `/health` status, key/note writes with optional TTL, reads, atomic increments, deletes, and a persisted `notes:index` key stored in `mini-redis` so notes reload automatically after refreshes and redeployments.
- Updated [`HealthController.java`](gateway/src/main/java/com/miniredis/gateway/controller/HealthController.java) to stop mapping `"/"` so Spring Boot serves `static/index.html` at the root URL while `/health`, `/api/health`, and `/api` continue returning JSON `{"status":"Up","redis":"PONG"}`.
- Added root [`compose.yaml`](compose.yaml), OpenTofu IaC ([`infra/`](infra/)), and GitHub Actions CI/CD ([`.github/workflows/deploy.yml`](.github/workflows/deploy.yml)).

### Repository Structure

```text
mini-redis-cloud-project/
├── .github/
│   └── workflows/
│       └── deploy.yml              # CI/CD: test -> build/push GHCR -> OIDC deploy -> verify
├── mini-redis/                     # Java 21 RESP database engine + Dockerfile + JUnit tests
├── gateway/                        # Spring Boot API + static/index.html Web UI + Dockerfile + tests
├── infra/                          # OpenTofu (Terraform-compatible) Azure IaC
│   ├── main.tf                     # RG, VNet, Subnet, NSG (80/443), Static IP, NIC, Ubuntu VM
│   ├── variables.tf
│   ├── outputs.tf
│   ├── terraform.tfvars.example    # Shareable template (local terraform.tfvars is gitignored)
│   └── cloud-init.yaml             # VM bootstrap: 2 GB swap, Docker Engine & Compose v2, /opt/miniredis
├── compose.yaml                    # Unified runtime stack (Caddy + Gateway + private mini-redis + volume)
├── docs/
│   └── iac-provisioning-evidence.txt
└── README.md
```

---

## 2. Architecture

```mermaid
flowchart LR
    Dev["Developer Push to main"] --> GHA["GitHub Actions\n1. Gradle JUnit Tests (26)\n2. Build & Push Images\n3. OIDC Deploy + Smoke Test"]
    GHA -->|Push sha + latest| GHCR["GitHub Container Registry\nghcr.io/suleman-muhammad/\nmini-redis-cloud-project/*"]
    GHA -->|Azure OIDC +\naz vm run-command| VM

    IaC["OpenTofu (infra/)\nOne-Command Provision"] -->|Provisions RG, VNet, Subnet,\nNSG, Static IP, VM + cloud-init| VM

    User["Browser / HTTPS Client\nhttps://redis.suleman.app"] -->|TCP 80 / 443\nNSG Allowed| Caddy

    subgraph Azure["Azure Resource Group: rg-miniredis-cloud (swedencentral)"]
        subgraph VM["Ubuntu 24.04 VM (Standard_B2ts_v2) — No Public SSH 22, No Public 6380"]
            Caddy["Caddy Reverse Proxy\nAuto HTTPS (80/443)"] -->|HTTP 8080\nDocker app_net| Gateway["Spring Boot Gateway +\nWeb UI (index.html)"]
            Gateway -->|RESP TCP 6380\nDocker app_net| DB["mini-redis\n(Private, No Host Port)"]
            DB --- Vol[("Docker Named Volume\nredis_data:/app/data\n(AOF logs.txt)")]
        end
    end

    GHCR -.->|docker compose pull| VM
```

### Design Decisions
- **Why Azure VM + Docker Compose instead of PaaS or Kubernetes?**
  - `mini-redis` is a custom raw-TCP RESP database engine with AOF file persistence rather than a standard managed SQL database. Running both services in Docker Compose on a single `Standard_B2ts_v2` Linux VM gives direct control over private container networking and persistent volumes while keeping monthly costs low (~$14/month on Azure for Students) and avoiding Kubernetes over-engineering.
- **Database Isolation & Security**
  - `mini-redis` publishes **no host ports** in [`compose.yaml`](compose.yaml) and Azure's NSG only allows inbound TCP `80` and `443`. Port `6380` is unreachable from the internet; only `gateway` reaches it over the internal `app_net` bridge network.
  - SSH port `22` is not exposed in the NSG and password authentication is disabled. Deployments execute over Azure's authenticated control plane using **GitHub OIDC** and `az vm run-command invoke` with `Virtual Machine Contributor` scoped strictly to `rg-miniredis-cloud`.
  - No passwords, SSH keys, or tokens are stored in Git.
- **Persistence Across Restarts & Redeployments**
  - `mini-redis` writes mutations to `/app/data/logs.txt` inside the Docker named volume `redis_data`. During CD, `docker compose pull && docker compose up -d --remove-orphans` replaces containers without removing `redis_data`. On startup, `AofWriter.replay()` restores all persisted keys into memory.
- **Infrastructure vs. Application Separation**
  - OpenTofu + `cloud-init.yaml` strictly provision the Azure VM, networking, swapfile, and Docker runtime. Application images are built, deployed, and updated exclusively by GitHub Actions.

### Shared Responsibility Breakdown

| Layer | Managed By |
|---|---|
| Physical datacenter, hardware, power, hypervisor, virtual network fabric, storage hardware | **Microsoft Azure** |
| Guest OS (Ubuntu 24.04), swap configuration, Docker Engine & Compose runtime, Caddy reverse proxy/TLS, application code, AOF volume lifecycle | **Me (Application Owner)** |

---

## 3. Infrastructure Provisioning (IaC)

### One-Time Prerequisites
1. Install [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) (`az`) and [OpenTofu](https://opentofu.org/docs/intro/install/) (`tofu >= 1.8.0`).
2. Ensure an SSH public key exists locally (`~/.ssh/id_ed25519.pub`, required by Azure VM creation even though port `22` stays closed):
   ```bash
   ls ~/.ssh/id_ed25519.pub || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
   ```
3. Log in to Azure and export your subscription ID (required by `hashicorp/azurerm ~> 4.0`):
   ```bash
   az login
   export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
   ```
4. Create your local variables file from the template (gitignored) and initialize OpenTofu:
   ```bash
   cd infra
   cp terraform.tfvars.example terraform.tfvars
   tofu init
   tofu fmt -check
   tofu validate
   ```

### Single Provisioning Command
```bash
tofu apply
```
*(Or review a saved plan first: `tofu plan -out=miniredis.tfplan && tofu apply miniredis.tfplan`.)*

This provisions all 8 Azure resources (`rg-miniredis-cloud`, VNet, Subnet, NSG, NSG Association, Standard Static Public IP, NIC, and Ubuntu 24.04 VM with `cloud-init.yaml`).

### Post-Provisioning DNS & Evidence
- Point an `A` record for `redis.suleman.app` to `public_ip_address` from `tofu output` (or a `CNAME` to `azure_fqdn`).
- Verify VM bootstrap completed:
  ```bash
  az vm run-command invoke -g rg-miniredis-cloud -n vm-miniredis-cloud \
    --command-id RunShellScript \
    --scripts "cloud-init status --wait; docker --version; docker compose version; swapon --show" \
    --query "value[0].message" -o tsv
  ```
- Recorded output of the provisioning run and Azure resource table is saved in [`docs/iac-provisioning-evidence.txt`](docs/iac-provisioning-evidence.txt).

---

## 4. Automated CI/CD Pipeline

The workflow in [`.github/workflows/deploy.yml`](.github/workflows/deploy.yml) runs automatically on every push or pull request to `main`:

**Flow:** `Push to main → Build & Test → Build & Push GHCR Images → Deploy via Azure OIDC → Live Verification`

1. **`test` (Build & Automated Checks):** Sets up JDK 21 with Gradle caching, runs all JUnit tests in `mini-redis/` (12 tests) and `gateway/` (14 tests), and uploads JUnit HTML test reports as workflow artifacts.
2. **`build-images` (Package & Push):** Builds both multi-stage Docker images (`mini-redis` and `gateway`) with Docker Buildx + GHA layer caching. On `pull_request` it validates builds without pushing; on `push` to `main` it pushes immutable `sha-<commit>` and `latest` tags to `ghcr.io` using automatic `GITHUB_TOKEN`.
3. **`deploy` (Deploy & Post-Deploy Verification on `main`):**
   - Runs inside the `production` GitHub environment (restricted to `main`) with `concurrency` preventing overlapping deployments.
   - Authenticates to Azure using passwordless **OIDC (`azure/login@v3`)**.
   - Runs `az vm run-command invoke` to fetch `compose.yaml` at the exact commit SHA, write `IMAGE_TAG` and `APP_DOMAIN` to `/opt/miniredis/.env`, and run `docker compose pull && docker compose up -d --remove-orphans`.
   - Verifies `https://redis.suleman.app/health` returns `{"status":"Up","redis":"PONG"}`, confirms the Web UI loads at `/`, executes a live `POST /api/keys` → `GET /api/keys/ci-smoke-test` → `DELETE /api/keys/ci-smoke-test` smoke test, and writes a summary to `$GITHUB_STEP_SUMMARY`.

### One-Time CI/CD Setup (No Stored Secrets)

1. Create the Azure OIDC App Registration, Federated Credential scoped to `environment:production`, and least-privilege RBAC on `rg-miniredis-cloud`:
   ```bash
   GH_REPO="suleman-muhammad/mini-redis-cloud-project"
   SUB_PREFIX=$(curl -fsSL "https://api.github.com/repos/$GH_REPO/actions/oidc/customization/sub" | python3 -c "import sys,json; print(json.load(sys.stdin)['sub_claim_prefix'])")

   APP_ID=$(az ad app create --display-name "mini-redis-cloud-oidc" --query appId -o tsv)
   SP_ID=$(az ad sp create --id "$APP_ID" --query id -o tsv)

   az ad app federated-credential create --id "$APP_ID" --parameters "{
     \"name\": \"github-production\",
     \"issuer\": \"https://token.actions.githubusercontent.com\",
     \"subject\": \"$SUB_PREFIX:environment:production\",
     \"audiences\": [\"api://AzureADTokenExchange\"]
   }"

   az role assignment create \
     --assignee-object-id "$SP_ID" \
     --assignee-principal-type ServicePrincipal \
     --role "Virtual Machine Contributor" \
     --scope "$(az group show --name rg-miniredis-cloud --query id -o tsv)"
   ```
2. In GitHub (**Settings → Secrets and variables → Actions → Variables**), add these non-secret repository variables:

   | Variable | Description |
   |---|---|
   | `AZURE_CLIENT_ID` | App Registration `appId` from step 1 |
   | `AZURE_TENANT_ID` | Azure Entra tenant ID (`az account show --query tenantId -o tsv`) |
   | `AZURE_SUBSCRIPTION_ID` | Azure subscription ID (`az account show --query id -o tsv`) |
   | `AZURE_RG` | `rg-miniredis-cloud` |
   | `AZURE_VM_NAME` | `vm-miniredis-cloud` |
   | `APP_DOMAIN` | `redis.suleman.app` |

3. In GitHub (**Settings → Environments**), create the **`production`** environment and restrict **Deployment branches and tags** to `main`.

---

## 5. Verification

### Live Application & Persistence Check
1. Check health:
   ```bash
   curl -fsS https://redis.suleman.app/health
   ```
   Expected response: `{"status":"Up","redis":"PONG"}`
2. Open https://redis.suleman.app in a browser and save a key/note (for example, key `demo:note`, value `Persisted before redeploy`).
3. Refresh the browser and confirm the note appears under **Saved Notes & Keys**.
4. Trigger a CI/CD deployment (e.g., edit the `<h1>` heading in `gateway/src/main/resources/static/index.html` and push to `main`).
5. Once the GitHub Actions workflow completes, refresh https://redis.suleman.app and confirm both the updated heading **and** `demo:note` are present.

### Local Unit Tests
```bash
cd mini-redis && ./gradlew test
cd ../gateway && ./gradlew test
```

---

## 6. Cost Considerations & Resource Cleanup

### Approximate Monthly Cost (`swedencentral`)

| Resource | SKU / Configuration | Est. Monthly Cost (USD) |
|---|---|---|
| Azure Linux VM | `Standard_B2ts_v2` (2 vCPU, 1 GB RAM) | ~$8.76 |
| Public IP | Standard, Static | ~$3.65 |
| Managed OS Disk | 30 GB `Standard_LRS` | ~$1.50 |
| **Total** | | **~$14 / month** |

### Stop VM to Pause Compute Charges
```bash
az vm deallocate -g rg-miniredis-cloud -n vm-miniredis-cloud
```
*(Start it again later with `az vm start -g rg-miniredis-cloud -n vm-miniredis-cloud`.)*

### Permanently Remove All Azure Resources
```bash
cd infra
export ARM_SUBSCRIPTION_ID="$(az account show --query id -o tsv)"
tofu destroy
```
Optionally remove the CI/CD OIDC app registration when finished with the project:
```bash
az ad app delete --id "<AZURE_CLIENT_ID>"
```

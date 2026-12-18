# Cloud Notes — VM + Docker Compose + OpenTofu + GitHub Actions on Azure

A small notes web application (Flask + PostgreSQL) deployed to one Azure VM.
The infrastructure is created with **OpenTofu**, and every push to `main` is
built, checked, deployed and verified by **GitHub Actions**, with no stored
cloud secret (OIDC) and no open SSH port (Azure Run command).

Semester project of *Cloud-Native Architectures* (ELTE, autumn 2026),
following **Example A — Scripted Deployment on One VM**. The application
started from the `lab 09/starter` project of the course; see
[What was changed from the starter](#what-was-changed-from-the-starter).

**Live:** <http://cloud-notes-kz3zrz.belgiumcentral.cloudapp.azure.com>
(`/healthz` checks the database, `/version` shows the deployed commit).
The VM is deallocated between demos to save credit.

### At a glance

```mermaid
flowchart LR
  me(["Developer laptop"]) -- "tofu apply<br/>(once)" --> azure
  me -- "git push main" --> gha["GitHub Actions<br/>test → image → deploy → verify"]
  gha -- "OIDC login +<br/>Run command<br/>(every push)" --> azure
  user(["Browser"]) -- "HTTP :80" --> azure
  subgraph azure["Azure VM (belgiumcentral), firewall: port 80 only"]
    web["web container<br/>Flask + gunicorn"] --> db[("db container<br/>PostgreSQL, no public port")]
    db --- vol[("volume pgdata<br/>survives redeploys")]
  end
```

1. **Provision** — OpenTofu creates the resource group, network, firewall,
   public IP and VM; cloud-init installs Docker and writes the database password.
2. **Deploy** — `deploy.sh` runs `docker compose up` on the VM; only the web
   container is replaced, the database volume stays.
3. **Automate** — every push to `main` is tested, packaged as an image tagged
   with the commit SHA, deployed, and verified from the internet. If any step
   fails, the site keeps the previous version.

The detailed diagram is in [Architecture](#architecture).

## Contents

- [Architecture](#architecture)
- [The application](#the-application)
- [Design decisions](#design-decisions)
- [Repository layout](#repository-layout)
- [One-time prerequisites](#one-time-prerequisites)
- [Provision the infrastructure (the IaC command)](#provision-the-infrastructure)
- [The CI/CD pipeline](#the-cicd-pipeline)
- [Verify the running application](#verify-the-running-application)
- [Configuration and secrets](#configuration-and-secrets)
- [Operations: logs, rollback, troubleshooting](#operations)
- [Costs, stopping and deleting](#costs-stopping-and-deleting)
- [Evidence](#evidence)

## Architecture

(Also as an image: [docs/architecture.png](docs/architecture.png).)

```mermaid
flowchart LR
  dev(["Developer"]) -- "git push main" --> gh[("GitHub repo")]
  subgraph GHA["GitHub Actions"]
    t["test<br/>pytest + PostgreSQL service"] --> i["image<br/>build, smoke test, push"]
    iac["iac<br/>tofu fmt + validate"] --> i
    i --> d["deploy<br/>OIDC login, Run command"]
    d --> v["verify<br/>/version, /healthz, /"]
  end
  gh --> t
  gh --> iac
  i -- "sha-tagged image" --> ghcr[("GHCR<br/>ghcr.io/lemon5227/cloud-notes")]
  d -- "az vm run-command invoke<br/>deploy.sh + compose.yaml" --> web
  tofu(["OpenTofu: tofu apply"]) -. "provisions once" .-> nsg
  subgraph rg["Azure resource group cloud-notes-rg"]
    nsg{{"NSG: allow TCP 80 only"}} --> pip["Public IP + DNS name"]
    subgraph vm["Ubuntu 24.04 VM with Docker Compose"]
      web["web: gunicorn + Flask<br/>VM :80 to container :8000"] -- "compose network" --> db[("db: postgres:17<br/>no published port")]
      db --- vol[("named volume<br/>cloud-notes_pgdata")]
    end
    pip --> web
  end
  user(["Browser"]) -- "HTTP :80" --> nsg
  web -. "docker pull" .-> ghcr
  v -- "HTTP checks" --> pip
```

| Layer | Who manages it |
| --- | --- |
| Physical hosts, hypervisor, network fabric, public IP, disks, Run command service | **Azure** (IaaS) |
| Resource group, VNet, subnet, NSG, public IP, NIC, VM, role assignment | **Me, declared in OpenTofu** (`infra/`) |
| Ubuntu OS, Docker, Compose, swap, `db.env` | **Me, via cloud-init** (first boot) |
| Application containers, PostgreSQL container, data volume, upgrades | **Me, via the pipeline** (`deploy/deploy.sh`) |

With a VM I am responsible for the OS and runtime (patches, Docker, disk
space, backups); with PaaS (Example B) Azure would take over most of that.

## The application

| Path | What it does |
| --- | --- |
| `GET /` | Page with a form and the saved notes, newest first; shows the running version |
| `POST /notes` | Saves a note (1–500 characters) with an `INSERT`, then redirects to `/` |
| `POST /notes/<id>/delete` | Deletes a note |
| `GET /healthz` | `ok` (200) if the app **and the database** answer (`SELECT 1`), else 503 |
| `GET /version` | The Git commit SHA baked into the image (`APP_VERSION` build argument) |

Components and communication:

- **web**: Python 3.13, Flask, gunicorn (2 workers), psycopg 3. Reads its
  database settings from environment variables (`POSTGRES_HOST`,
  `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`). At start-up it runs
  `CREATE TABLE IF NOT EXISTS notes (...)`, so a redeployment keeps the data.
- **db**: the official `postgres:17-alpine` image. The web container reaches
  it by its Compose service name `db` on port 5432, over the private Compose
  network. It publishes no port on the VM.
- **pgdata**: a Docker named volume mounted at `/var/lib/postgresql/data`;
  it outlives every container.

Run it locally (Docker needed):

```bash
docker build -t cloud-notes:dev .
deploy/smoke-test.sh cloud-notes:dev dev   # starts the whole stack, tests it, removes it
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt && .venv/bin/python -m pytest
```

### What was changed from the starter

`lab 09/starter` was a stdlib `http.server` page with `/`, `/healthz` and
`/version`. I kept its Dockerfile structure (`APP_VERSION` as the last layer,
`USER nobody`), the `/healthz` and `/version` contract and the unit-test
style, and changed: Flask + Jinja template instead of `http.server`;
a PostgreSQL store (`app/store.py`) with hand-written SQL; `/healthz` now
checks the database; gunicorn as the server; integration tests against a real
PostgreSQL; Compose stack, deploy script and smoke test.

## Design decisions

- **VM + Docker Compose (Example A) instead of PaaS.** Cheapest option on
  Azure for Students (one B-series VM, no managed database fee), uses what the
  labs taught (cloud-init, Compose, Run command), and makes the
  responsibilities visible. Trade-offs: one VM is a single point of failure;
  OS patching and database backups are my job.
- **PostgreSQL in a container with a named volume instead of Azure Database
  for PostgreSQL.** Free, private by construction (no public endpoint at
  all), persistent across container restarts and redeployments. A managed
  database would add backups and HA but costs more and needs network rules.
- **OpenTofu** (as in lab 08) with the `azurerm` provider; local state.
- **Deployment through Azure Run command, not SSH.** Port 22 stays closed;
  the pipeline needs only an Azure role, and every call is in the Azure
  activity log.
- **OIDC federated credential instead of a client secret.** GitHub stores only
  three IDs; Azure accepts the token only from the `production` environment of
  this repository, which accepts only `main`. The identity has
  `Virtual Machine Contributor` on this one resource group only.
- **Images tagged with the commit SHA** (build once, deploy the same image;
  rollback = run an older tag).
- **Infrastructure and application are separate:** OpenTofu/cloud-init
  prepare an empty Docker host; only the pipeline puts application versions
  on it. A deployment never recreates the VM.

## Repository layout

```text
app/                      Flask application
  __init__.py             routes: /, /notes, /healthz, /version
  store.py                SQL (PostgresNoteStore) + in-memory fake for tests
  templates/index.html    the page
tests/
  test_app.py             unit tests (routes, validation, escaping, health)
  test_postgres.py        integration tests against a real PostgreSQL
Dockerfile                image of the web service
compose.yaml              web + db + named volume; same file in CI and on the VM
deploy/
  deploy.sh               runs ON THE VM via Run command: compose up --wait, auto-restore on failure
  smoke-test.sh           end-to-end test of an image with compose + PostgreSQL (CI and local)
infra/                    OpenTofu: everything in Azure
  providers.tf            azurerm, random, tls providers
  variables.tf            inputs (region, names, sizes, deployer identity)
  main.tf                 resource group, tags
  network.tf              VNet, subnet, NSG (only port 80), public IP, NIC
  vm.tf                   Ubuntu VM, generated DB password, cloud-init
  identity.tf             role assignment for the pipeline identity
  cloud-init.yaml.tftpl   first boot: Docker, Compose, swap, db.env
  outputs.tf              URL, IP, names
  terraform.tfvars.example
.github/workflows/
  pipeline.yml            push/PR: test, iac, image → deploy (main only)
  deploy.yml              reusable: deploy via Run command + verify over HTTP
  rollback.yml            manual: redeploy an earlier image by commit SHA
evidence/                 provisioning output and screenshots
docs/                     study notes (Chinese): start with presentation-zh.md
```

## One-time prerequisites

Done once by hand (the assignment allows bootstrap identities to be manual).
Tools: Azure CLI, OpenTofu ≥ 1.8, Git, a GitHub account.

1. **Azure login and subscription**

   ```bash
   az login
   az account list -o table
   az account set --subscription "<Azure for Students subscription id>"
   ```

2. **Allowed region** (command from the course README):

   ```bash
   az rest --url '/subscriptions/{subscriptionId}/providers/Microsoft.Authorization/policyAssignments?api-version=2023-04-01&$filter=atScope()' --query "join(', ', value[].properties.parameters.listOfAllowedLocations.value[]) || 'No region policy found: every region is allowed'" -o tsv
   ```

   Pick one and check the VM size is offered there (empty *Restrictions*):
   `az vm list-skus -l belgiumcentral --size Standard_D2as_v4 -o table`.

   This deployment now runs in **`belgiumcentral`** with **`Standard_D2as_v4`**.
   It first ran in swedencentral on `Standard_B2ts_v2` (2026-12-07). On
   2026-12-18 the stopped VM could not start again: swedencentral had no
   capacity for any B-series size (`AllocationFailed`), and in the other four
   allowed regions every B-series size is `NotAvailableForSubscription`. The
   whole environment was moved by changing `location` and `vm_size` in
   `terraform.tfvars`, `tofu destroy` and `tofu apply`, then redeployed by the
   pipeline — no code change. Old evidence files carry a `-swedencentral` suffix.

3. **Pipeline identity** (Entra app registration + federated credential for
   the `production` environment of this repository):

   ```bash
   GH_REPO="lemon5227/cloud-notes"
   SUB_PREFIX=$(curl -s "https://api.github.com/repos/$GH_REPO/actions/oidc/customization/sub" | jq -r .sub_claim_prefix)
   APP_ID=$(az ad app create --display-name "cloud-notes-github" --query appId -o tsv)
   SP_OBJECT_ID=$(az ad sp create --id "$APP_ID" --query id -o tsv)
   az ad app federated-credential create --id "$APP_ID" --parameters "{
     \"name\": \"github-production\",
     \"issuer\": \"https://token.actions.githubusercontent.com\",
     \"subject\": \"${SUB_PREFIX}:environment:production\",
     \"audiences\": [\"api://AzureADTokenExchange\"]
   }"
   echo "AZURE_CLIENT_ID=$APP_ID"
   echo "AZURE_TENANT_ID=$(az account show --query tenantId -o tsv)"
   echo "AZURE_SUBSCRIPTION_ID=$(az account show --query id -o tsv)"
   echo "deployer_object_id=$SP_OBJECT_ID"
   ```

   Write `${SUB_PREFIX}` with braces: in zsh (the macOS default shell)
   `$SUB_PREFIX:e...` is read as the `:e` modifier and silently produces the
   subject `nvironment:production`. Check the result with
   `az ad app federated-credential list --id "$APP_ID" --query "[].subject"`.

   The role assignment is **not** done here: OpenTofu creates it
   (`infra/identity.tf`) from `deployer_object_id`.

4. **GitHub settings** of the repository:
   - *Settings → Secrets and variables → Actions → Variables*: create
     `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`
     (identifiers, not secrets). No repository secret is needed.
   - *Settings → Environments → New environment* `production` →
     *Deployment branches and tags* → *Selected branches and tags* → `main`.
     No required reviewers: a push to `main` deploys automatically.

## Provision the infrastructure

```bash
cd infra
cp terraform.tfvars.example terraform.tfvars   # fill in subscription_id, location, deployer_object_id
tofu init
tofu apply                                     # ← the one provisioning command
```

`tofu apply` shows the plan of 10–11 resources (resource group, VNet, subnet,
NSG + association, public IP, NIC, VM, random password, SSH key, role
assignment) and creates them after `yes` (about 2 minutes). It prints
`app_url`. cloud-init then needs about 3–5 more minutes to install Docker;
check it, through the same Run command the pipeline uses:

```bash
az vm run-command invoke -g cloud-notes-rg -n cloud-notes-vm --command-id RunShellScript \
  --scripts 'cloud-init status --wait; docker compose version; ls -l /opt/cloud-notes' \
  --query 'value[0].message' -o tsv
```

Running `tofu apply` again changes nothing (idempotent); `tofu plan` shows
drift between the code and Azure. The state (`infra/terraform.tfstate`) stays
on the machine that ran the apply and is git-ignored because it contains the
generated database password.

## The CI/CD pipeline

`push` to `main` (or merging a pull request) starts **Pipeline**
([pipeline.yml](.github/workflows/pipeline.yml)):

| Job | What it does | Fails when |
| --- | --- | --- |
| `test` | `pytest`: 13 unit tests + 6 integration tests on a PostgreSQL service container (`REQUIRE_DB=1`) | a route, SQL query or validation is broken |
| `iac` | `tofu fmt -check`, `tofu init -backend=false`, `tofu validate` | infra code is malformed |
| `image` | builds the image (`APP_VERSION` = commit SHA), runs `deploy/smoke-test.sh` (real Compose stack: health, version, write a note, read it, recreate containers, read it again), then pushes `ghcr.io/lemon5227/cloud-notes:sha-<SHA>` | the image does not start, the DB is unreachable, data is lost |
| `deploy` → `deploy` | OIDC login; `az vm run-command invoke` runs `deploy/deploy.sh` on the VM with the image and `compose.yaml` as parameters; checks the `DEPLOY_OK` marker | the new containers do not become healthy (the script restores the previous version) |
| `deploy` → `verify` | from outside: `/version` == commit SHA (retries 60 s), `/healthz` == `ok`, `/` renders; writes the URL into the run summary | the new version is not what answers on the internet |

Pull requests run `test`, `iac` and `image` (build + smoke test, no push);
`deploy` is skipped.

**Trigger it:** change something visible, e.g. the heading in
`app/__init__.py` (`HEADING = "My Notes"` → `"Cloud Notes"`) and the expected
value in `tests/test_app.py::test_heading_is_my_notes`, then

```bash
git commit -am "Rename the heading to Cloud Notes"
git push origin main
```

Watch it in the **Actions** tab (or `gh run watch`). The run summary shows
the deployed SHA and URL; *Deployments → production* lists every release.

**Rollback:** *Actions → Roll back → Run workflow* with a full commit SHA of
`main` (`git log --first-parent --format='%H %s' -n 5`). It checks that the
image exists in GHCR, then runs the same `deploy.yml` with that image and that
commit's `compose.yaml`. No rebuild.

## Verify the running application

```bash
URL=$(cd infra && tofu output -raw app_url)
curl $URL/healthz     # ok  → web and database answer
curl $URL/version     # commit SHA of the running image
```

In the browser: open the URL, add a note, refresh — the note is still there
(it was read back from PostgreSQL). Push a change; after the pipeline the page
shows the new version and the old notes.

That the database is **not** reachable from the internet:

```bash
nc -vz -w 5 $(cd infra && tofu output -raw public_ip) 5432   # times out (NSG + no published port)
nc -vz -w 5 $(cd infra && tofu output -raw public_ip) 22     # times out (no SSH rule)
```

Look at the data directly on the VM (Run command, no SSH):

```bash
az vm run-command invoke -g cloud-notes-rg -n cloud-notes-vm --command-id RunShellScript \
  --scripts 'cd /opt/cloud-notes && docker compose ps && docker compose exec -T db psql -U notes -d notes -c "SELECT id, body, created_at FROM notes ORDER BY id"' \
  --query 'value[0].message' -o tsv
```

## Configuration and secrets

| Setting | Where it lives | In Git? |
| --- | --- | --- |
| Region, subscription, deployer object ID | `infra/terraform.tfvars` (local) | no (`.example` only) |
| Database password | generated by `random_password` in OpenTofu → cloud-init writes `/opt/cloud-notes/db.env` (mode 600, root) on the VM; also in the local tofu state | **no** |
| `POSTGRES_HOST=db`, port mapping, volume, healthchecks | `compose.yaml` | yes (not secret) |
| Image to run | `/opt/cloud-notes/.env` (`APP_IMAGE=...`), written by `deploy.sh` | no |
| `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | GitHub repository variables | no (identifiers, not secrets) |
| GHCR push credential | `GITHUB_TOKEN`, created per job, expires after it | no |
| Azure credential of the pipeline | none stored: short-lived OIDC token exchanged per job | no |

The password never passes through GitHub. Rotating it requires changing it
in PostgreSQL too (the image only reads `POSTGRES_PASSWORD` when the volume is
empty), so it is a manual operation.

## Operations

### Azure CLI cheat sheet

All commands run from a laptop after `az login`; none needs SSH. Commands on
the VM go through Run command, the same mechanism the pipeline uses.

```bash
# Sign in (student subscription in the ELTE tenant)
az login --tenant ikelte.onmicrosoft.com --use-device-code
az account show -o table

# State of the VM, start / stop
az vm get-instance-view -g cloud-notes-rg -n cloud-notes-vm \
  --query "instanceView.statuses[1].displayStatus" -o tsv
az vm start      -g cloud-notes-rg -n cloud-notes-vm
az vm deallocate -g cloud-notes-rg -n cloud-notes-vm

# What exists: size, region, IP and DNS name; all resources of the project
az vm show -d -g cloud-notes-rg -n cloud-notes-vm \
  --query "{size:hardwareProfile.vmSize, location:location, ip:publicIps, fqdn:fqdns}" -o table
az resource list -g cloud-notes-rg -o table

# Security: the only inbound rule (port 80) and the pipeline's role
az network nsg rule list -g cloud-notes-rg --nsg-name cloud-notes-nsg -o table
az role assignment list -g cloud-notes-rg \
  --query "[].{who:principalName, role:roleDefinitionName}" -o table

# On the VM: containers, running image, last log lines
az vm run-command invoke -g cloud-notes-rg -n cloud-notes-vm --command-id RunShellScript \
  --scripts "cd /opt/cloud-notes && docker compose ps && cat .env && docker compose logs --tail 20 web" \
  --query "value[0].message" -o tsv

# On the VM: the notes table
az vm run-command invoke -g cloud-notes-rg -n cloud-notes-vm --command-id RunShellScript \
  --scripts "cd /opt/cloud-notes && docker compose exec -T db psql -U notes -d notes -c 'SELECT id, body, created_at FROM notes ORDER BY id DESC LIMIT 5;'" \
  --query "value[0].message" -o tsv

# On the VM: first-boot result, the data volume, file permissions
az vm run-command invoke -g cloud-notes-rg -n cloud-notes-vm --command-id RunShellScript \
  --scripts "cloud-init status; docker volume ls; ls -la /opt/cloud-notes" \
  --query "value[0].message" -o tsv

# Capacity / quota checks when a region or size fails (AllocationFailed)
az vm list-skus -l belgiumcentral --size Standard_D2as_v4 -o table
az vm list-usage -l belgiumcentral -o table
```

- **Logs:** `docker compose logs web` / `db` through Run command (as above);
  gunicorn writes an access log line per request. Pipeline logs and summaries
  are in the Actions tab; Run command calls appear in the resource group's
  *Activity log*. Boot diagnostics (serial log, cloud-init) in the portal.
- **Failed deployment:** `deploy.sh` waits up to 120 s for both containers to
  be healthy; if not, it prints the web log, restores the previous image and
  `compose.yaml`, and the job fails — the site keeps running the old version.
- **Manual rollback:** the *Roll back* workflow above.
- **Restart safety:** containers have `restart: unless-stopped`; Docker is
  enabled at boot, so the app comes back after a VM restart.
- **Backup (manual):** `docker compose exec -T db pg_dump -U notes notes > backup.sql`.
- **Known limits:** one VM (no HA); HTTP only (no TLS); the data lives on
  the VM's OS disk, so **replacing the VM** (e.g. editing `cloud-init.yaml.tftpl`,
  which forces a new VM) **erases the notes** — take a backup first.

## Costs, stopping and deleting

Approximate pay-as-you-go prices (Dec 2026, check the
[Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/)
for your region). Everything is paid from the Azure for Students credit
($100, no credit card; remaining balance at
<https://www.microsoftazuresponsorships.com/Balance>):

| Resource | ≈ per month |
| --- | --- |
| VM `Standard_D2as_v4` (2 vCPU, 8 GiB) in belgiumcentral, if running 24/7 (≈ $0.10/hour; it is deallocated between demos, so the real cost is a few dollars) | ≈ $70 |
| OS disk, Standard SSD 30 GiB | $2–3 |
| Standard static public IP | $3.7 |
| VNet, NSG, NIC, role assignment, GHCR (public), GitHub Actions (public repo) | free |
| **Total** | **≈ $76 / month if never stopped; ≈ $6 / month (disk + IP) while deallocated** |

Pause between demos (stops the VM compute charge; disk and IP still charged,
data kept):

```bash
az vm deallocate -g cloud-notes-rg -n cloud-notes-vm
az vm start      -g cloud-notes-rg -n cloud-notes-vm
```

Delete everything (all notes are lost):

```bash
cd infra && tofu destroy
az ad app delete --id "<AZURE_CLIENT_ID>"     # the pipeline identity (manual bootstrap)
az group list -o table                         # cloud-notes-rg must be gone
```

Then disable the workflow (*Actions → Pipeline → ⋯ → Disable workflow*),
otherwise the next push tries to deploy to a deleted VM.

## Evidence

See [evidence/](evidence/): the output of the provisioning run
(`tofu apply`), `tofu state list`, the resource list in Azure, and links to
successful pipeline runs.

# Cloud Notes 讲解与答辩准备（中文）

这份文档是给自己准备演示和答辩用的。README 是交给老师看的英文版，这里逐个解释每个文件、每个云资源的作用，并整理可能被问到的问题。

![架构图](architecture.png)

## 1. 一句话讲清楚整个项目

> 我用 OpenTofu 在 Azure 上创建了一台 Ubuntu 虚拟机及其网络，cloud-init 在虚拟机首次启动时装好 Docker。应用是 Flask 加 PostgreSQL，用 Docker Compose 跑在这台虚拟机上，数据放在命名卷里。每次推送到 main，GitHub Actions 会依次测试、构建镜像并推到 GHCR，再用 OIDC 免密钥登录 Azure，通过 Run command 在虚拟机上执行部署脚本，最后从公网检查 `/version` 是否等于这次提交的 SHA。

三个阶段对应作业的 **Provision → Deploy → Automate**：

| 阶段 | 由谁完成 | 多久做一次 |
| --- | --- | --- |
| Provision：创建云资源 | `tofu apply`（我手动运行一次） | 一次 |
| 准备运行环境：Docker、swap、db.env | cloud-init（虚拟机首次启动时自动执行） | 一次 |
| Deploy：发布应用版本 | 流水线里的 `deploy/deploy.sh` | 每次推送 |

**为什么基础设施和应用要分开？** 基础设施很少变，应用每次提交都会变。部署时从不重建虚拟机，所以数据不受影响。这就是 lab 09 Part 1 那个问题的答案。

## 2. 每个文件的作用

### 应用 `app/`

| 文件 | 作用 | 答辩时可能要你改的地方 |
| --- | --- | --- |
| `app/__init__.py` | Flask 路由：`/` 显示页面，`POST /notes` 保存笔记，`POST /notes/<id>/delete` 删除笔记，`/healthz` 健康检查，`/version` 返回版本号。`HEADING = "My Notes"` 是页面标题 | 改标题；改笔记长度上限 `MAX_LENGTH`（定义在 store.py） |
| `app/store.py` | 所有 SQL 都在这里：`CREATE TABLE IF NOT EXISTS`、`SELECT ... ORDER BY created_at DESC`、`INSERT ... RETURNING`、`DELETE`。另有一个 `MemoryNoteStore`，是单元测试用的假数据库 | 改查询，比如改成按 id 升序、限制只显示 10 条（`limit`） |
| `app/templates/index.html` | Jinja 模板。`{{ note.body }}` 会自动做 HTML 转义，所以能防 XSS | 改页面样式或文字 |

**几个要点：**
- `%s` 占位符：psycopg 会把参数和 SQL 分开发送，所以不会发生 SQL 注入（`test_sql_injection_is_stored_as_text` 测的就是这一点）。
- `CREATE TABLE IF NOT EXISTS`：每次启动都会执行，但表已经存在时什么也不做，所以重新部署不会丢数据。
- Post/Redirect/Get：提交表单后返回 303 跳转回 `/`，刷新页面时不会重复提交。
- `/healthz` 会执行一次 `SELECT 1`，数据库连不上时返回 503。所以它检查的是“应用 + 数据库”，不只是进程还活着。
- `/version` 返回构建镜像时传入的 `APP_VERSION`，也就是提交 SHA。

### 测试 `tests/`

| 文件 | 类型 | 内容 |
| --- | --- | --- |
| `test_app.py` | 单元测试（测试金字塔最底层），13 个 | 用 Flask test client 加内存假数据库测试路由、输入校验、HTML 转义、健康检查、404 |
| `test_postgres.py` | 集成测试，6 个 | 连真实的 PostgreSQL 测 SQL：增删查、重新连接并初始化后数据还在、CHECK 约束、SQL 注入、ping |

在 CI 里 `REQUIRE_DB=1`：如果没配数据库，测试会直接失败，而不是悄悄跳过。

### 容器 `Dockerfile`、`compose.yaml`

- **Dockerfile**：先 COPY `requirements.txt` 并安装依赖，再 COPY 代码，这样只改代码时依赖层可以命中缓存。`APP_VERSION` 放在最后，因为它每次提交都变。`USER nobody` 让容器不以 root 运行。CMD 用 gunicorn 启动 2 个 worker。
- **compose.yaml**：
  - `web`：镜像来自 `${APP_IMAGE}`（由部署脚本写入 `.env`），`80:8000` 是唯一对外映射的端口，`env_file: db.env` 读取数据库密码，`POSTGRES_HOST: db` 用服务名访问数据库，`depends_on: condition: service_healthy` 等数据库就绪后才启动，healthcheck 定期请求 `/healthz`。
  - `db`：`postgres:17-alpine`，**没有 `ports:`**，所以只有同一个 Compose 网络里的容器能访问它（就是 lab 03 Part 4 里“为什么只发布 frontend”的那个问题）。
  - `volumes: pgdata`：**命名卷**，生命周期独立于容器（lab 03 Part 2）。只有 `docker compose down -v` 才会删除它。
  - `restart: unless-stopped`：虚拟机重启后容器会自动恢复。
  - `name: cloud-notes`：固定项目名，所以卷名固定为 `cloud-notes_pgdata`。

### 部署 `deploy/`

- **deploy.sh**：在虚拟机上以 root 运行，由 Run command 调用。步骤：
  1. 等待 cloud-init 完成；
  2. 记下当前正在运行的镜像（失败时用来恢复）；
  3. 把这次提交的 compose.yaml 写到 `/opt/cloud-notes/`，并把 `APP_IMAGE=` 写入 `.env`；
  4. 执行 `docker compose up -d --pull missing --wait`：拉取新镜像、替换 web 容器、等待两个容器都通过健康检查；
  5. 成功时打印 `DEPLOY_OK`；失败时打印日志，切回旧版本，打印 `DEPLOY_FAILED` 并以非零状态退出。
  - 它**不会**动 `db.env`，也不会删除卷。
- **smoke-test.sh**：CI 在推送镜像之前，用**同一个** deploy.sh 和 compose.yaml 在 runner 上启动整套服务，然后检查健康和版本、写一条笔记再读出来、重建容器后确认笔记还在。这是一个端到端测试，也证明了数据能持久化。

### IaC `infra/`

| 文件 | 内容 |
| --- | --- |
| `providers.tf` | 用到的 provider：azurerm 4.x（Azure）、random（生成密码和随机后缀）、tls（生成 SSH 密钥）。认证用 `az login` 的会话 |
| `variables.tf` | 输入变量：订阅、区域、名称、虚拟机规格、网段、谁能访问 80 端口、部署身份的 object ID |
| `main.tf` | 资源组和统一标签，DNS 名用的随机后缀 |
| `network.tf` | VNet、子网、NSG（只允许 80 端口入站）、NSG 和子网的关联、静态公网 IP（带 DNS 名）、网卡 |
| `vm.tf` | 数据库随机密码、SSH 密钥（Azure 要求有，但 22 端口不开，所以用不上）、Ubuntu 24.04 虚拟机、cloud-init、boot diagnostics |
| `identity.tf` | 给流水线身份分配 `Virtual Machine Contributor` 角色，**只作用于这一个资源组**（最小权限） |
| `cloud-init.yaml.tftpl` | 首次启动时安装 docker.io 和 docker-compose-v2，写入 `/opt/cloud-notes/db.env`（权限 600），加 2G swap |
| `outputs.tf` | 打印 URL、IP 和资源名称 |
| `.terraform.lock.hcl` | 锁定 provider 的具体版本和哈希，要提交到 Git |
| `terraform.tfvars.example` | 变量值模板；真正的 `terraform.tfvars` 不进 Git |

### 流水线 `.github/workflows/`

- **pipeline.yml**：触发条件是 push 到 main 和针对 main 的 PR。
  - `test`：通过 `services: postgres` 起一个临时数据库，运行 pytest。
  - `iac`：运行 `tofu fmt -check` 和 `tofu validate`，不登录 Azure。
  - `image`（`needs: [test, iac]`）：先构建镜像并加载到本地做冒烟测试，测试通过后才推送到 GHCR（只在 push 时推送）。镜像标签是 `sha-<SHA>`。
  - `deploy`：调用可复用工作流 deploy.yml（只在 push 时运行）。
- **deploy.yml**（`on: workflow_call`）：
  - `deploy` 作业：`environment: production`，`azure/login` 用 OIDC 登录，`az vm run-command invoke --scripts @deploy/deploy.sh --parameters IMAGE=镜像 COMPOSE_B64=compose的base64`（具名参数在 VM 上会变成环境变量），然后检查输出中有没有 `DEPLOY_OK`（因为即使脚本失败，Run command 本身也会报告成功）。
  - `verify` 作业：从公网检查 `/version` 是否等于提交 SHA（重试 12 次，每次间隔 5 秒）、`/healthz` 是否返回 ok、首页能否打开，并把结果写进运行摘要。
  - `concurrency: deploy-production`：同一时间只允许一个部署。
- **rollback.yml**：手动触发，输入一个完整的 SHA。先用正则校验格式，再确认 GHCR 里有这个镜像，然后调用同一个 deploy.yml（checkout 的是那个提交的 compose.yaml）。回滚不需要重新构建。

**为什么拆出 deploy.yml？** lab 09 Optional C 最后问的就是这个：部署步骤在 pipeline 和 rollback 里各写了一遍，可以用可复用工作流（reusable workflow）合并成一份。

## 3. 每个 Azure 资源的作用

| 资源 | Azure 类型 | 作用 | 费用 |
| --- | --- | --- | --- |
| `cloud-notes-rg` | Resource group | 装下所有资源的“文件夹”，删除它就删掉全部 | 免费 |
| `cloud-notes-vnet` | Virtual network 10.10.0.0/16 | 私有网络 | 免费 |
| `app-subnet` | Subnet 10.10.1.0/24 | 虚拟机所在的子网，NSG 绑定在这里 | 免费 |
| `cloud-notes-nsg` | Network security group | 防火墙：只允许 TCP 80 入站。22 和 5432 没有允许规则，会被内置的 DenyAllInBound（优先级 65500）拒绝 | 免费 |
| `cloud-notes-ip` | Public IP，Standard SKU，Static | 固定公网地址，外加 DNS 名 `cloud-notes-xxxxxx.<region>.cloudapp.azure.com` | 约 $3.7/月 |
| `cloud-notes-nic` | Network interface | 虚拟机的网卡，连接子网私有 IP 和公网 IP | 免费 |
| `cloud-notes-vm` | Linux VM，Standard_D2as_v4（belgiumcentral） | 2 vCPU、8 GiB 内存，跑 Docker（12 月 18 日从瑞典的 B2ts_v2 迁移过来，见第 6 节第 5 条） | 约 $0.10/小时，不用时停机 |
| `cloud-notes-osdisk` | Managed disk，Standard SSD | 系统盘，Docker 卷（也就是数据库数据）也在上面 | 约 $2–3/月 |
| role assignment | RBAC | 流水线身份只能管理这个资源组里的虚拟机 | 免费 |
| （手动创建）Entra app `cloud-notes-github` | App registration + federated credential | GitHub Actions 的身份，只信任 `production` 环境签发的令牌 | 免费 |

另外两个**不是 Azure 资源**，但也在 state 里：`random_password.db`（数据库密码）、`tls_private_key.admin`（没用上的 SSH 密钥）、`random_string.suffix`。

## 4. 演示流程（10 分钟左右）

1. **打开网站**：显示 `My Notes`，新增一条笔记，刷新后笔记还在。指一下页脚的版本号，并访问 `/version`、`/healthz`。
2. **IaC**：打开 `infra/network.tf` 讲 NSG；打开 `vm.tf` 讲 cloud-init 和密码；展示 `evidence/tofu-apply.log` 和门户里的资源组（或运行 `tofu state list`）。
3. **CI/CD**：现场把 `HEADING` 改成 `"Cloud Notes"`，同时改测试 `test_heading_is_my_notes`，然后 commit 并 push。在 Actions 里依次看 test/iac → image → deploy → verify 跑完（大约 3–5 分钟）。可以趁等待时讲 OIDC。
4. **结果**：刷新页面，标题变了，版本号变成新的 SHA，**之前的笔记还在**。
5. （可选）回滚：在 Roll back 中输入上一个 SHA。

> 如果只改代码、忘了改测试，`test` 作业会变红，后面的作业都会被跳过，网站继续运行旧版本。这一点本身也值得演示一下。

## 5. 答辩可能被问的问题

**为什么选虚拟机，不选 PaaS？**
成本最低（不用为托管数据库付费），而且 lab 里都练过，操作系统和运行时的责任也一目了然。代价是：单点故障，补丁、备份和磁盘空间都要我自己负责。PaaS（App Service + Azure Database for PostgreSQL）会把这些交给 Azure，但更贵，网络配置也更复杂。

**哪些归我管，哪些归 Azure 管？**
Azure 负责物理机、虚拟化、网络底层、磁盘持久性、Run command 服务；我负责操作系统、Docker、容器、数据库进程、数据备份和应用。这就是 IaaS 的分界线。

**数据为什么不会丢？**
数据在 Docker 命名卷 `cloud-notes_pgdata` 里，卷在虚拟机磁盘上，和容器的生命周期无关。部署时只替换 web 容器，db 容器和卷都不动。另外应用启动时用的是 `CREATE TABLE IF NOT EXISTS`。冒烟测试也验证了“重建容器后数据还在”。**什么时候会丢？** 删除或重建虚拟机（比如修改 cloud-init 会触发重建），或者执行了 `docker compose down -v`。

**数据库为什么不会暴露到公网？** 有两层保护：(1) compose 里 db 没有 `ports:`，所以宿主机上根本没有监听 5432；(2) 就算有，NSG 也只放行 80 端口。

**密钥放在哪里？**
数据库密码由 OpenTofu 的 `random_password` 生成，通过 cloud-init 写入虚拟机上的 `db.env`（root 权限、600），只存在于本机的 tofu state 和虚拟机上，不经过 Git，也不经过 GitHub。流水线没有任何 Azure 密钥：OIDC 每次运行都换一个短期令牌。GHCR 用的是每个作业自动生成的 `GITHUB_TOKEN`。

**OIDC 是怎么工作的？** 作业向 GitHub 申请一个签名的 JWT，其中 `sub` = `repo:lemon5227/cloud-notes:environment:production`（新仓库还会带上数字 ID）。Entra ID 收到后检查 issuer、audience，以及 subject 是否和联邦凭据一致，一致才发放 Azure 访问令牌（大约 1 小时过期）。别的分支或别的仓库的作业拿不到这个 subject，因为 production 环境只允许 main 分支。

**有人拿到 GitHub 里保存的所有东西会怎样？** 只拿到三个 ID，没有用处；离开这个仓库的 production 环境就拿不到令牌。

**为什么用 Run command 而不是 SSH？** 不用开 22 端口，也不用保存私钥；权限由 Azure RBAC 控制，每次调用都会记录在 Activity log 里。缺点是比较慢（每次约 30–60 秒），输出只保留最后 4KB，而且即使脚本失败，命令本身也会报成功，所以我检查了 `DEPLOY_OK` 标记。

**为什么用 SHA 而不是 latest 作为标签？** `latest` 会被每次推送改掉，看不出当前运行的是哪个版本；SHA 唯一对应一个提交，可以通过 `/version` 验证，也能回滚到任意旧版本。“Build once, deploy everywhere”：测试过的就是部署出去的那个镜像。

**`tofu apply` 再执行一次会怎样？** 什么都不会改（幂等）。OpenTofu 会把代码、state 和 Azure 上的实际资源三者做对比，只改有差异的部分。`tofu plan` 可以看出漂移（drift）。

**state 文件是什么？为什么不进 Git？** 它记录 OpenTofu 管理的资源 ID 和属性，也就是代码和真实资源之间的映射。里面有明文密码，所以不能进 Git。团队协作时应该放到远程后端（比如 Azure Storage，带锁）。我这里是一个人用，所以放在本地。

**流水线中途失败会怎样？** test 失败时，image 和 deploy 都不会运行，网站保持旧版本。部署后健康检查失败时，deploy.sh 会自动切回旧版本，作业变红。verify 失败时会在运行摘要里显示错误。

**PR 和 push 有什么区别？** PR 只跑 test、iac 和 image（构建加冒烟测试，不推送），deploy 被跳过；push 到 main 才会推送镜像并部署。

**怎么扩展？** 横向扩展需要多台虚拟机加负载均衡，数据库要换成托管的或者单独部署，这时更适合用 PaaS 或 Kubernetes。现在是单机，可以纵向扩容（换成更大的规格，修改 `vm_size` 后 apply）。

**HTTPS 呢？** 现在只有 HTTP。可以在前面加 Caddy 容器自动申请 Let's Encrypt 证书，同时在 NSG 里开 443 端口。

## 6. 实际部署时踩过的坑（答辩时可以讲，体现排错能力）

1. **区域和规格限制**：学生订阅只允许 5 个区域（polandcentral、switzerlandnorth、austriaeast、swedencentral、belgiumcentral）。`Standard_B2ats_v2` 在 polandcentral 和 austriaeast 显示 `NotAvailableForSubscription`，所以选了 swedencentral。
2. **容量不足**：第一次 `tofu apply` 在 swedencentral 报 `AllocationFailed`（当时这个区域没有 B2ats_v2 的空闲容量），其余 11 个资源都已创建。按 Azure 的建议改成 `Standard_B2ts_v2`（只改了 tfvars 里的 `vm_size`）。重新 apply 时又报“资源已存在”，原因是 Azure 留下了一个创建失败的虚拟机对象，但它不在 state 里。删掉这个对象后再 apply 就成功了，这次只新增了 1 个资源，因为另外 11 个已经在 state 里。这正好说明了 state 的作用：OpenTofu 只认 state 里记录的资源。
3. **zsh 的 `:e` 修饰符**：创建联邦凭据时写的是 `"$SUB_PREFIX:environment:production"`，zsh 把 `$SUB_PREFIX:e` 当成“取扩展名”的修饰符，结果 subject 变成了 `nvironment:production`，OIDC 登录必然会失败。改成 `${SUB_PREFIX}` 就好了。教训是：创建完要用 `federated-credential list` 核对一遍。
4. **Run command 的参数**：lab 09 用 `$1` 接收一个参数。我传了两个没有名字的参数，结果在 VM 上 Run command 生成了 `export <值>` 语句，`$2` 取不到值，deploy.sh 失败。流水线检查 `DEPLOY_OK` 标记，把这个错误拦了下来；如果不检查，Run command 本身会显示成功。改成 `IMAGE=...`、`COMPOSE_B64=...` 这样的具名参数后，Run command 会把它们导出成环境变量。
5. **停机后开不了机，整套环境换区域**（12 月 18 日）：停机（deallocated）后的虚拟机再启动时，Azure 要重新分配物理机，结果瑞典报 `AllocationFailed`，所有 B 系列规格都没有容量；另外 4 个允许的区域里，B 系列对学生订阅全部是 `NotAvailableForSubscription`。用 `az vm list-skus` 和 `az vm list-usage` 查到比利时的 `Standard_D2as_v4` 既可用、又有配额，于是只改了 `terraform.tfvars` 里的 `location` 和 `vm_size` 两行，执行 `tofu destroy` 再 `tofu apply` 重建，然后推送一次代码，由流水线把应用部署到新机器上。中途 apply 报了两次 “Provider produced inconsistent result”：资源其实已经建好了，只是 Azure 的查询接口还没同步，没记进 state。用 `tofu import` 把公网 IP 和子网导入 state，再 apply 就成功了。**这件事正好证明了 IaC 的价值：整套环境换一个区域，代码一行都不用改。** 代价是：网址变了，旧数据库里的数据没有迁移（只有测试数据）。

## 7. 课程其他内容快速复习（答辩可能问到）

- **Lab 1–2 虚拟机自动化**：custom data / cloud-init 只在首次启动时执行；systemd 服务实现开机自启。
- **Lab 3 Docker**：镜像和容器的区别；容器的可写层在容器删除后就没了；bind mount 和命名卷的区别；Compose 提供服务名 DNS 和内部网络。
- **Lab 4–5 Kubernetes**：Pod 是最小调度单元；ReplicaSet 维持副本数；Deployment 负责滚动更新和回滚（`kubectl rollout undo`）；Service 提供稳定的虚拟 IP 和 DNS，以及 ClusterIP、NodePort、LoadBalancer 几种类型。（本项目没用 k8s，因为 Compose 加 Run command 在单机上就够了，而且作业明确说 k8s 不加分。）
- **Lab 6 存储**：Blob 默认是私有的；访问方式有 SAS、访问密钥、Entra 角色；Cosmos DB 的分区键和 RU。
- **Lab 7 可观测性**：三大支柱是 traces、metrics、logs；OpenTelemetry Collector；Jaeger 看链路追踪；Prometheus 拉取指标；Application Insights 和 KQL 告警。（本项目对应的是 /healthz、gunicorn 访问日志和流水线日志。）
- **Lab 8 OpenTofu**：声明式；init → plan → apply → destroy；state；provider；变量和 tfvars。
- **Lab 9 GitHub Actions**：workflow、事件、job、step、action；`needs`；`permissions`；GHCR；OIDC；environment；concurrency；矩阵；固定 action 的 SHA。

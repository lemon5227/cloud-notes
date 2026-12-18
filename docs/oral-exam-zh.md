# 口试准备：老师会考什么

来源：课程仓库里只有三份材料——作业 PDF `Cloud_Native_Semester_Project.pdf`、介绍课件 `ppt/introduction.pdf`（94 页，列出了整门课的大纲）和 lab 1–9。**没有单独的口试说明**，口试就是项目答辩的一部分，规则写在作业 PDF 第 5–7 节。下面是整理结果。

---

## 一、口试的形式和规则（作业 PDF 第 6、7 节）

- **时间**：第 14 周的课上，或者考试周里至少两场补充场次，在共享的 Excel 表里报名。
- **评分**：演示和理解占 25%。但还有两条**硬性上限**：
  - 演示没能证明你本人理解自己的项目 → **最高 2 分**，不管代码和文档多好。
  - 讲不清、或者操作不了项目的关键部分 → **可能直接 1 分（不及格）**。
- 用 AI 写代码**不扣分**，看的是你能不能讲清楚、能不能操作。

老师会让你做的 **4 类事**（原文意思）：

| 类型 | 原文 | 在我们项目里最可能是 |
| --- | --- | --- |
| 1. 做一个小改动或解释它 | make or explain a small change | 改标题、改 SQL 排序、改字数上限 |
| 2. 看流水线的某一步 | examine a pipeline step | 打开 Actions，讲某个 job 在做什么 |
| 3. 找出某个云资源 | identify a cloud resource | 在 Azure 门户里指出 NSG、公网 IP、虚拟机 |
| 4. 排查一个简单问题 | troubleshoot a simple issue | 网站打不开、测试变红了，怎么查 |

另外还有一条：**可以问整门课讲过的任何内容，即使和你的项目无关**，但只考基本概念和原理，不考具体工具的细节命令。

（PDF 里还提到 “PySpark”“data quality rule”，这显然是从别的课复制过来的，我们项目里没有，不用管。）

---

## 二、项目相关：现场操作题的准备

### 1. 小改动（每个都要会，改完记得同时改测试）

| 老师说 | 改哪里 | 测试要改哪里 |
| --- | --- | --- |
| 把标题改成 X | `app/__init__.py` 第 18 行 `HEADING` | `tests/test_app.py` 第 29 行 |
| 改成最旧的笔记在前 | `app/store.py` 的 `list_notes`：`DESC` → `ASC`（两处） | `tests/test_postgres.py` 的 `test_add_and_list`，把期望结果反过来 |
| 字数上限改成 200 | `app/store.py` 第 26 行 `MAX_LENGTH = 500` | `tests/test_app.py` 第 46 行的 `"x" * 501` 改成 `201` |
| 只显示最近 5 条 | `app/store.py` 第 64 行 `list_notes(self, limit=100)` 改成 5 | 一般不用改 |

改完以后，**先在本地跑一下测试**再推送：

```bash
.venv/bin/python -m pytest -q
```

注意：数据库里的 `CHECK (length(body) BETWEEN 1 AND 500)` 是建表时就定下的。因为用的是 `CREATE TABLE IF NOT EXISTS`，表已经存在时这句不会重新执行，所以**改 Python 里的上限，不会改掉数据库里已有的约束**。如果老师追问，就这样回答。上限往小改没问题；往大改，数据库会拒绝超过 500 字的笔记。

### 2. 看流水线某一步

打开 Actions，点进最近一次运行，按模块 7 讲：test → iac → image（含冒烟测试）→ deploy → verify。最好记住三个能直接指给老师看的地方：
- test 日志里的 19 个 PASSED
- deploy 日志里的 `Deploying ... (previous: ...)` 和 `DEPLOY_OK`
- verify 日志里的 `Version ... is live`

### 3. 找出云资源

打开 Azure 门户 → 资源组 `cloud-notes-rg`，里面有 6 个资源。tofu state 里一共有 12 项，另外 6 项是资源组本身、子网、防火墙和子网的绑定、角色授权、随机密码和 SSH 密钥：

| 门户里的名字 | 是什么 | 对应代码 |
| --- | --- | --- |
| cloud-notes-vm | 虚拟机 | `infra/vm.tf` |
| cloud-notes-osdisk | 系统盘，数据卷就在上面 | `infra/vm.tf` 的 `os_disk` |
| cloud-notes-nic | 网卡 | `infra/network.tf` |
| cloud-notes-ip | 公网 IP 和域名 | `infra/network.tf` |
| cloud-notes-nsg | 防火墙，点进去 → Inbound rules，能看到只有 Allow-HTTP 80 | `infra/network.tf` |
| cloud-notes-vnet | 虚拟网络（子网在里面） | `infra/network.tf` |

资源组 → **Access control (IAM)** → Role assignments，能看到 `cloud-notes-github` 有 Virtual Machine Contributor 角色（对应 `infra/identity.tf`）。

### 4. 排查问题（没有 SSH 也能查）

**网站打不开**，按这个顺序查：

```bash
# ① 虚拟机开着吗？
az vm get-instance-view -g cloud-notes-rg -n cloud-notes-vm --query "instanceView.statuses[1].displayStatus" -o tsv

# ② 网站和数据库健康吗？
curl http://cloud-notes-kz3zrz.belgiumcentral.cloudapp.azure.com/healthz

# ③ 看虚拟机上容器的状态和日志（用 Run command，和流水线部署用的是同一个机制）
az vm run-command invoke -g cloud-notes-rg -n cloud-notes-vm --command-id RunShellScript \
  --scripts "cd /opt/cloud-notes && docker compose ps && docker compose logs --tail 20 web" \
  --query "value[0].message" -o tsv
```

| 现象 | 说明什么 |
| --- | --- |
| ① 显示 `VM deallocated` | 机器停了，`az vm start` 启动 |
| ② 返回 `database unavailable`（503） | 网站活着，但数据库连不上 → 看 ③ 里 db 容器的状态 |
| ② 连接超时 | 机器、防火墙或 web 容器有问题 → 看 ③ |

**流水线变红了**：点开红色的 job，看最后几行报错。
- test 红：一般是改了代码没改测试。
- deploy 红：看日志里有没有 `DEPLOY_FAILED`，前面会打印 web 容器的日志；这种情况下网站已经自动退回旧版本。
- verify 红：说明部署后从外网访问不对，`/version` 不是新的 SHA，或者 `/healthz` 不是 ok。

---

## 三、整门课的概念题（课件大纲加 lab 1–9）

每个知识点：**一句话答案**，再加上**和你项目的联系**。能联系到自己的项目，老师就知道你真的懂。

### 1. 云计算基础（课件开头）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| 什么是云计算？（NIST 定义的 5 个特征） | 按需自助、通过网络访问、资源池化、快速弹性伸缩、按用量计费 | 我用一条命令就建出机器，停机后不收计算费 |
| IaaS / PaaS / SaaS 的区别 | IaaS 租的是虚拟机，系统自己管；PaaS 只交代码，平台负责运行；SaaS 直接用成品软件（如 Office 365）。FaaS/Serverless 是只写函数、按调用次数计费 | 我的项目是 **IaaS**（作业的 Example A）；Example B 就是 PaaS |
| 责任共担模型（provider responsibilities） | 云厂商负责机房、硬件、网络、虚拟化；IaaS 下，用户负责操作系统、补丁、应用、数据 | Azure 管硬件和网络；**我管 Ubuntu、Docker、应用和数据库备份** |
| Region 和 Availability Zone | Region 是一个地理区域；AZ 是同一个区域里相互独立的机房，用来做高可用 | 我用的是 belgiumcentral 一个区域、一台机器（12 月 18 日瑞典没有容量，用 IaC 换到了比利时），**没有做高可用**，机器挂了网站就停 |
| 云的好处 | 工程上：快、可自动化、弹性；商业上：不用预先买硬件，按用量付费 | 换区域只改了 tfvars 一行，然后 tofu apply 重建；用完可以 tofu destroy 一键删除 |

### 2. 计算（Compute）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| Pet 和 Cattle | Pet 是精心照料、坏了要修的服务器；Cattle 是一模一样、坏了直接换掉的服务器 | 我的 web 容器是 cattle，每次部署都直接替换；虚拟机本身更像 pet（数据在上面） |
| 不可变基础设施（Immutable infrastructure） | 不在原有机器上打补丁，而是构建一个新的去替换旧的（Netflix：“永远构建新镜像，从不打补丁”） | 每个版本都是一个新镜像（按 SHA 打标签），部署就是替换容器，不在容器里改东西 |
| 虚拟机和容器的区别 | 虚拟机虚拟化的是硬件，每台都有自己的操作系统内核，比较重；容器共享宿主机内核，只隔离进程，轻、启动快 | 我是在一台虚拟机里跑两个容器 |
| 12-factor 原则（挑几条讲） | 配置放在环境变量里；后端服务（如数据库）当作可挂载的外部资源；依赖要显式声明；日志输出到 stdout；进程可以随时被丢弃；开发环境和生产环境保持一致 | 数据库地址和密码来自环境变量（`db.env`）；依赖写在 `requirements.txt`；gunicorn 的日志输出到 stdout；同一个镜像先在 CI 里测试，再部署到线上 |
| 容器编排（orchestration） | 在多台机器上自动调度、扩缩容、自愈，代表是 Kubernetes | 我用 Compose 就够了，详见 [k8s-zh.md](k8s-zh.md) |
| Serverless / Functions | 只写函数，平台按事件触发、按调用计费，不用管服务器 | 没用；适合事件驱动、访问量不稳定的场景 |

### 3. Docker（lab 3）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| 镜像、容器、层（layer） | 镜像是只读的模板，由多层组成；容器是镜像跑起来的实例；层可以被缓存和复用 | Dockerfile 先装依赖、后复制代码，就是为了利用层缓存 |
| Registry | 存放镜像的仓库，比如 Docker Hub、GHCR、ACR | 我的镜像在 GHCR |
| 数据卷（volume） | 数据存在容器之外，容器删了数据还在 | `pgdata` |
| 端口映射 | `宿主机端口:容器端口` | `80:8000`；db 没有映射端口 |

### 4. Kubernetes（lab 4、5）

见 [k8s-zh.md](k8s-zh.md)：Pod、ReplicaSet、Deployment、Service（ClusterIP / NodePort / LoadBalancer）、标签和 selector、自愈、滚动更新和回滚、emptyDir 和 hostPath。

### 5. 存储和数据库（课件 Storage 部分、lab 6）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| 块存储、文件存储、对象存储 | **块存储**：像一块硬盘，挂到一台虚拟机上（Azure Managed Disk）；**文件存储**：共享文件夹，多台机器可以同时挂载（Azure Files）；**对象存储**：通过 HTTP API 存取文件，容量几乎无限，适合图片、备份等（Azure Blob，即 S3 那一类） | 我的数据存在**块存储**上，就是虚拟机的系统盘 |
| Blob 访问层（tier） | Hot / Cool / Cold / Archive：越冷，存储越便宜，但读取越贵越慢；Archive 要先“解冻”才能读 | 备份文件适合放到 Cool 或 Archive |
| 冗余（redundancy） | LRS：同一个机房存 3 份；ZRS：分布在同一区域的 3 个 AZ；GRS：再复制一份到另一个区域 | 我的磁盘是 StandardSSD_**LRS**，便宜，但机房级故障时会丢数据 |
| SQL 和 NoSQL | SQL：固定的表结构、支持事务和 JOIN、强一致；NoSQL：结构灵活、容易横向扩展（键值、文档、列族、图数据库） | 笔记有固定结构，所以用 PostgreSQL；lab 6 里的 Cosmos DB 是 NoSQL |
| CAP 定理 | 分布式系统出现网络分区（P）时，一致性（C）和可用性（A）只能二选一 | 我只有一个数据库节点，不存在分区问题 |
| 一致性 | 强一致：写完马上就能读到；最终一致：过一会儿才能读到，但可用性更高。Cosmos DB 有 5 个一致性级别，从 Strong 到 Eventual | PostgreSQL 单节点就是强一致 |
| Polyglot persistence | 不同类型的数据用不同的数据库，常见于微服务 | 我只有一种数据，用一个数据库就够了 |
| 托管数据库（DBaaS）的好处 | 备份、补丁、高可用都由云厂商负责 | 这是 Example B 的做法；我选择自己在容器里跑数据库，**代价是备份要我自己负责** |

### 6. 网络（课件 Networking 部分）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| VNet 和子网 | 云上的私有网络，划分成多个子网 | 10.10.0.0/16，子网 10.10.1.0/24 |
| NSG / Security group | 按端口、协议、来源 IP 放行或拒绝流量，默认拒绝所有入站 | 只开放 80 端口 |
| L4 和 L7 负载均衡 | L4 按 IP 和端口转发（Azure Load Balancer）；L7 能识别 HTTP，可以按路径转发、卸载 TLS（Application Gateway） | 我只有一台机器，没用负载均衡；要扩容就在前面加一个 |
| DNS | 把域名解析成 IP | Azure 给公网 IP 分配了 `cloud-notes-kz3zrz.belgiumcentral.cloudapp.azure.com` |
| VNet peering | 把两个 VNet 连起来，走内网互通 | 没用 |
| 公网 IP 和私网 IP | 公网 IP 能从互联网访问；私网 IP 只在 VNet 内部可达 | 虚拟机有一个私网 IP，再挂了一个固定的公网 IP |

### 7. 可观测性（Observability，lab 7）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| 三大支柱 | **Logs**：发生了什么事件；**Metrics**：随时间变化的数值（CPU、请求数、延迟）；**Traces**：一个请求经过了哪些服务、每一段花了多长时间 | 我有日志（gunicorn 访问日志，用 `docker compose logs` 查看）和健康检查；没有 metrics 和 traces |
| OpenTelemetry | 一个厂商中立的标准和 SDK，用来采集 logs、metrics、traces，再发送给任意后端 | 我要加的话，就在 Flask 里接入 OTel |
| Jaeger / Prometheus / Application Insights | Jaeger 查看 traces；Prometheus 定期**拉取**（pull）metrics 并存储；Application Insights 是 Azure 的托管 APM，三种数据都能收 | 没用 |
| 健康检查的作用 | 判断服务是否正常，让编排工具或负载均衡知道该不该把流量发过来、要不要重启 | `/healthz` 会真的去查数据库 |
| 混沌工程（Chaos engineering） | 主动注入故障（关机、断网），检验系统能不能扛住，从而找出薄弱点 | 我在本地故意部署了一个坏镜像，验证了自动退回旧版本 |

### 8. 安全（课件 Security 部分）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| IAM / RBAC | 谁（身份）对什么（范围）能做什么（角色） | GitHub 身份 → 只在 `cloud-notes-rg` 这个资源组 → 只有 Virtual Machine Contributor 角色 |
| 最小权限原则 | 只给完成任务所需的最小权限 | 同上；GITHUB_TOKEN 默认也只有 `contents: read` |
| Key Vault | 托管存放密码、证书、密钥的服务，带访问控制和审计 | 我没用：密码由 OpenTofu 生成，写到虚拟机上只有 root 能读的文件里。更好的做法是放进 Key Vault |
| MFA | 除了密码，再加一种验证方式 | 登录 Azure 时用了 |
| SAML 和 SSO | SSO 是登录一次就能访问多个系统；SAML 是一种基于 XML 的、偏企业级的 SSO 协议 | ELTE 学校账号登录就是一种 SSO |
| OAuth 2.0 和 OIDC 的区别 | **OAuth 2.0 管授权**：让应用在不知道你密码的情况下，代表你访问资源（拿到 access token）；**OIDC 管认证**：在 OAuth 2.0 之上增加了“你是谁”（ID token，是一个 JWT） | **我的 GitHub → Azure 登录就是 OIDC**：GitHub 签发 JWT，里面写着仓库名和环境，Azure 验证后换给它一个短期令牌 |
| JWT | 一个带签名的 JSON 令牌，分为三段：header.payload.signature；收到的一方用公钥验证签名，就知道内容没被篡改 | GitHub 发的 OIDC token 就是 JWT |

### 9. IaC 和 OpenTofu/Terraform（lab 8）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| 什么是 IaC，好处是什么 | 用代码描述基础设施：可重复、可以做版本管理、可以审查、不容易出人为错误 | `infra/` 文件夹 |
| 声明式和命令式 | 声明式只写“最终要什么”，由工具去算出步骤；命令式要写清楚每一步怎么做 | OpenTofu 是声明式；`deploy.sh` 是命令式 |
| state 是什么 | 记录工具建了哪些资源、对应关系是什么，用来对比代码和现实 | `terraform.tfstate`，里面有密码，所以不进 Git；团队协作时应该放到远程 backend，比如 Azure Storage，并加锁 |
| plan / apply / destroy | 预览改动 / 执行改动 / 删除全部资源 | 证据：`evidence/tofu-apply.log` 和 `tofu-plan-no-changes.txt` |
| 幂等（idempotent） | 执行多少次，结果都一样 | 再 apply 一次显示 No changes |
| Drift（漂移） | 有人在门户里手动改了资源，导致实际情况和代码不一致；下次 `plan` 时就会发现 | 所以不在门户里手动改资源 |
| provider | 让 OpenTofu 能管理某个平台的插件 | azurerm、random、tls |

### 10. CI/CD（lab 9）

| 问题 | 答案 | 和项目的联系 |
| --- | --- | --- |
| CI 和 CD | CI（持续集成）：每次提交都自动构建和测试；CD 有两个意思：Continuous **Delivery** 是随时可以发布，但需要人点一下；Continuous **Deployment** 是全自动发布到线上 | 我的项目是 **Continuous Deployment**：push 到 main 就自动上线 |
| runner | 执行流水线的机器 | GitHub 托管的 ubuntu-latest，每个 job 一台新机器 |
| secrets 和 variables | secrets 是加密存储的，日志里会被打码；variables 是明文的普通配置 | 我只用了 variables，存 3 个 ID；没有用 secret，因为用了 OIDC |
| 为什么要先测试再部署 | 把问题挡在上线之前 | test 失败 → 后面都不执行 |
| 为什么镜像按 SHA 打标签，而不是用 `latest` | 每个版本有唯一的名字，可以追溯，也可以回滚；`latest` 会被覆盖，说不清楚线上跑的到底是哪个版本 | `sha-<commit>`，`/version` 可以核对 |
| 部署策略 | Recreate：先停旧的再起新的，有短暂中断；Rolling：逐个替换；Blue-green：两套环境，一次切换；Canary：先给一小部分用户用新版本 | 我的是 **recreate**，会中断几秒；k8s 的滚动更新或者蓝绿部署可以做到零停机 |

### 11. 云原生和 CNCF（课件结尾）

CNCF（Cloud Native Computing Foundation）是 Linux 基金会旗下的组织，托管 Kubernetes、Prometheus、OpenTelemetry、Jaeger 等项目。“云原生”指的是：用容器、微服务、声明式 API、自动化，构建出能弹性伸缩、具备弹性恢复能力、可以频繁发布的应用。

---

## 四、你的项目的弱点（老师很可能问“还能怎么改进”）

主动讲出弱点，会显得你真的懂。每一条都给出改进方向：

| 弱点 | 改进方向 |
| --- | --- |
| 只有一台虚拟机，挂了网站就停（单点故障） | 多台机器加负载均衡，或者用 PaaS / AKS |
| 数据库没有自动备份 | 定时运行 `pg_dump`，把备份上传到 Blob；或者改用 Azure Database for PostgreSQL |
| 部署时有几秒中断 | 蓝绿部署或者滚动更新 |
| 只有 HTTP，没有 HTTPS | 加一个反向代理（Caddy 或 nginx），用 Let's Encrypt 证书 |
| 数据库密码在 tfstate 里，而且 state 只存在本机 | 远程 backend 并加锁，密码放进 Key Vault |
| 没有 metrics 和告警 | 接入 Application Insights 或 Prometheus |

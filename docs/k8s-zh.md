# Kubernetes 答辩准备（对应课程 lab 4、lab 5）

作业 PDF 第 6 节写明：老师**可以问课程里讲过的任何内容**，即使你的项目没用到；问题会偏重基本概念，不会抠具体命令。本项目没用 k8s，所以最可能的问题有两类：**“为什么不用 k8s”**，以及 **“如果要用，怎么改”**。这两题放在最前面。

---

## 一、最可能被问的两题

### 1. 为什么你的项目不用 Kubernetes？

> "The assignment says Kubernetes is not required and gives no extra credit. My app is two containers on one machine, so Docker Compose is enough. Kubernetes would add a control plane, more YAML and more cost — on Azure an AKS cluster — without solving a problem I have. I would choose it when I need several machines, automatic scaling, or zero-downtime rolling updates."

中文要点：作业明确说 k8s 不需要、也不加分；我的应用就是一台机器上的两个容器，Compose 足够；k8s 会多出控制平面、更多配置和更高费用，却解决不了我眼下的问题。等到需要多台机器、自动扩缩容或零停机滚动更新时，才值得用它。

### 2. 如果把你的项目搬到 Kubernetes，各部分对应什么？

| 现在（Compose 跑在虚拟机上） | 换成 Kubernetes |
| --- | --- |
| 一台 Azure 虚拟机 | 一个集群，比如 AKS，里面有多个 **node** |
| `compose.yaml` 里的 `web` 服务 | 一个 **Deployment**（比如 2 个副本），它通过 ReplicaSet 维持 Pod 数量 |
| web 对外开放 80 端口 | 一个 **Service**，类型用 `LoadBalancer`（在 AKS 上，Azure 会自动分配公网 IP） |
| `db` 服务 | 一个 **StatefulSet**，加上 ClusterIP 类型的 Service（只在集群内部可访问） |
| 数据卷 `pgdata` | **PersistentVolumeClaim**（PVC），在 Azure 上背后是一块托管磁盘 |
| `db.env` 里的密码 | 一个 **Secret** |
| `POSTGRES_HOST: db`（Compose 的 DNS） | Service 名称，经集群 DNS 解析，比如 `db` 或 `db.<namespace>.svc.cluster.local` |
| compose 的 `healthcheck` | **readinessProbe** 和 **livenessProbe**，都指向 `/healthz` |
| `deploy.sh` 换新镜像 | `kubectl set image` 或 `kubectl apply`，触发 Deployment 的**滚动更新**（rolling update） |
| Roll back 工作流 | `kubectl rollout undo deployment/web` |
| `restart: unless-stopped` | 控制器自动重建 Pod（**自愈**，self-healing） |

> "In Kubernetes the web part would be a Deployment with a LoadBalancer Service, the database a StatefulSet with a PersistentVolumeClaim, the password a Secret, and `/healthz` a readiness probe. A new version would be a rolling update, and rollback would be `kubectl rollout undo`."

---

## 二、核心概念：每个一句话（lab 4、lab 5）

| 概念 | 一句话 |
| --- | --- |
| **集群 / node** | node 是真正跑工作负载的机器（在 lab 里，kind 用一个 Docker 容器来模拟一个 node）。 |
| **控制平面 / API server** | 集群的“大脑”。`kubectl` 把 YAML 发给 API server，由控制器去执行。 |
| **namespace** | 集群里的逻辑分组，相当于“文件夹”。它**不是**另一台机器。 |
| **kubeconfig / context** | `kubectl` 从 `~/.kube/config`（或 `KUBECONFIG` 环境变量）读取当前 context，从而知道 API server 的地址。 |
| **期望状态（desired state）** | YAML 写的是“我想要什么”；Kubernetes 不断把实际状态往期望状态上拉。`status` 和 events 是它观察到的现状，不写进 YAML。 |
| **Pod** | 最小的调度单位，里面有一个或多个容器，这些容器共享网络和存储卷。 |
| **ReplicaSet** | 保证有 N 个带指定标签的 Pod。删掉一个，它会**新建**一个，名字不同（自愈）。 |
| **Deployment** | 管理 ReplicaSet。每次改 Pod 模板（比如换镜像），它会新建一个 ReplicaSet，产生一个新 **revision**，并做滚动更新；可以 `rollout undo`。 |
| **labels / selector** | 对象之间靠标签关联：ReplicaSet 和 Service 都是用 `selector` 去匹配 **Pod 模板上的标签**。 |
| **Service** | 给一组 Pod 提供稳定的虚拟 IP 和 DNS 名称，因为 Pod 的 IP 会变。 |
| **ClusterIP** | 默认类型，只能在集群内部访问。 |
| **NodePort** | 在每个 node 上开一个端口（30000–32767），转发到 Pod。 |
| **LoadBalancer** | 请云厂商分配一个外部负载均衡器。kind 里会一直显示 `<pending>`，因为没有云厂商来满足这个请求；AKS 上会拿到真实的公网 IP。 |
| **port-forward** | 在本机临时开一条隧道到 Pod 或 Service，只用于调试，它**不是** Service。 |
| **emptyDir** | Pod 级别的临时存储卷。容器重启后数据还在，**Pod 删除后数据就没了**。可以让同一个 Pod 里的多个容器共享文件。 |
| **hostPath** | 把 node 上的一个目录挂进 Pod。Pod 删除后数据还在，但数据绑定在那一台 node 上，换 node 就看不到了，而且有安全风险。生产环境应该用 PersistentVolume。 |
| **scale 与 apply** | `kubectl scale` 只改线上对象的副本数，不改 YAML 文件；再 `apply` 一次 YAML，副本数会回到文件里写的值（字段是 `spec.replicas`）。 |

---

## 三、课上 lab 的自测题和答案

**lab 4 Part 1：`kubectl` 从哪里知道 API server 的地址？node 和 namespace 有什么区别？**
从 kubeconfig 里当前选中的 context 读取。node 是一台机器；namespace 只是集群里的逻辑分组。

**lab 4 Part 2：YAML 里的期望状态，和线上 Pod 报告的 status、events 有什么区别？**
YAML 描述的是“想要什么”（镜像、名称等）；status 是 Kubernetes 观察到的现状（阶段、Pod IP、容器状态）；events 是带时间戳的过程记录（调度、拉镜像、重启等）。

**lab 4 Part 3：scale 到 2 之后再 apply，为什么又变回 3？**
`scale` 只改了线上对象，YAML 文件里仍然写着 `spec.replicas: 3`，apply 时会把这个值重新提交给 API server，ReplicaSet 控制器就会把 Pod 数量补回 3。

**lab 4 Part 4：nginx 怎么读到另一个容器写的文件？emptyDir 在容器重启和 Pod 删除时分别会怎样？**
两个容器挂载的是同一个 emptyDir，只是挂载路径不同，所以不需要复制。单个容器重启时数据还在；Pod 删除后 emptyDir 连同数据一起被删。两个容器在 `kubectl get pods` 里显示为一个 Pod，READY 列会显示 `2/2`。

**lab 5 Part 2：rollback 会删除 Deployment 吗？如果再 apply 那个改过镜像的文件，会怎样？**
不会删除。`rollout undo` 是把 Deployment 的 Pod 模板改回上一个 revision，旧的 ReplicaSet 重新扩容、新的缩容到 0，Deployment 对象一直都在。再 apply 那个文件，又会请求新镜像，于是再次滚动更新到新版本。所以线上真正生效的版本，取决于最后一次提交的期望状态。

**lab 5 Part 3：Service 靠什么连到 Pod？为什么只改 Deployment 自己的 `metadata.labels` 不一定影响 Service？**
Service 靠 `selector` 去匹配 **Pod 模板**（`spec.template.metadata.labels`）上的标签，它并不知道 Deployment 叫什么名字。Deployment 自身的 `metadata.labels` 只是贴在 Deployment 这个对象上的标签，Pod 不会继承它，所以 Service 选中的 Pod 不会因此改变。

---

## 四、Compose 和 Kubernetes 对比（被要求比较时用）

| | Docker Compose（本项目） | Kubernetes |
| --- | --- | --- |
| 范围 | 一台机器 | 多台机器组成的集群 |
| 挂了怎么办 | `restart: unless-stopped` 重启容器；整台机器挂了就停了 | 控制器把 Pod 调度到其他 node 上重建 |
| 扩容 | 手动 | 改 `replicas`，或者用 HPA 自动扩缩 |
| 更新 | 替换容器，会有几秒中断 | 滚动更新，配合 readiness probe 可以做到零停机 |
| 复杂度和费用 | 低 | 高（控制平面，AKS 本身也要花钱） |

> "Compose is a good fit for one machine; Kubernetes is for many machines and for self-healing and rolling updates across them. The concepts map one to one — services become Deployments and Services, volumes become PersistentVolumeClaims — so moving later would be straightforward."

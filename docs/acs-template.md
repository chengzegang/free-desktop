# ACS free-desktop-ubuntu 模板

2026-09-08 已在现有 ACS Agent Sandbox 服务中创建 `free-desktop-ubuntu`。
集群 `sandbox-manager-d6d6` 位于北京，ID 为
`ccb819db22409474093464b59a12858ee`，命名空间为 `default`。

配置文件：[free-desktop-ubuntu.yaml](../deploy/acs/free-desktop-ubuntu.yaml)。
首次创建记录：[template-registration.json](validation/2026-09-08/template-registration.json)。
模板 UID 为 `a5b37cc8-e9ce-4441-8220-aef8c47f909c`，首次创建时 generation 为 1。

## 运行配置

| 项目 | 配置 |
| --- | --- |
| 镜像 | 北京 ACR VPC 地址，固定 manifest digest |
| digest | `sha256:fefe9543bfe05037a5fe0e2f9cf6ed9256c1e94b45ffed96cfff4340a93e2670` |
| 系统与用户 | Ubuntu 24.04 / amd64，root（UID/GID 0） |
| CPU / 内存 | 4 核 / 8 GiB |
| 临时存储申请 | 256 GiB（`ephemeral-storage: 256Gi`） |
| `/dev/shm` | 2 GiB 内存卷，占用计入内存额度 |
| Runtime | 现有 `agent-runtime` 注入 |
| 预热副本 | 0，通过 SDK 按需冷启动 |
| 缓存使用时机 | `update-with-image-cache: "false"`，初次扩容使用缓存，后续原地换镜像不使用 |
| 桌面 | 保留镜像 ENTRYPOINT/CMD，启动 XFCE/noVNC |

启动和就绪探针同时检查桌面健康与 envd 49983 端口。模板引用现有的
`acr-credential-secret-aggregation`，没有在仓库中保存凭据，也未新建公网 Service。
不要给 `/root` 挂载空目录，否则会遮蔽镜像内的桌面配置。

2026-09-11 排查镜像解包失败期间，按用户要求将临时存储申请从 `60Gi` 调为
`256Gi`。该值按 Kubernetes 的 GiB 单位设置；镜像、缓存注解、CPU 和内存保持
原配置。该次控制台回读确认 generation / observedGeneration 为 2，revision 为
`free-desktop-ubuntu-9d8d85d55`。

新实例 `free-desktop-ubuntu-knnt8` 已实际记录 `256Gi`，但 2026-09-11
20:21:33 CST 仍在 containerd 解压 Zotero `libxul.so` 时报告 `no space left on device`，
`ContainerHasSufficientDisk=False / ContainerHavePressure`。因此本次扩容未解决
镜像解包问题。原两次失败和本次探针均为同一 digest、同一层/路径；本次错误发生在
取消请求之前。平台内部 image store 的实际容量、inode 和配额尚未直接测量。
该次容量复测未改变缓存配置或重建镜像。变更回执见
[template-expansion.json](validation/2026-09-11/template-expansion.json)，
复测证据见 [probe-pod-readback.json](validation/2026-09-11/probe-pod-readback.json)。
已独立确认本次测试 Sandbox/Pod 删除、探针进程退出和路由关闭，
[cleanup.json](validation/2026-09-11/cleanup.json) 保留清理结果。

随后只将 `ops.alibabacloud.com/update-with-image-cache` 从 `"true"` 改为
`"false"`，保留同一 digest、256Gi、CPU/内存、Runtime、启动命令和探针。
当前控制台回读 generation / observedGeneration 为 3，resourceVersion 为
`14839783`，revision 为 `free-desktop-ubuntu-6877b5d7c4`。
按官方定义，`true` 用于原地更新镜像时使用缓存，初次扩容不使用；`false` 则在
初次扩容时使用缓存。当前模板直接启动完整桌面镜像，因此采用 `false`。

此模式下的单次对照实例 `default--free-desktop-ubuntu-29pzb` 于 2026-09-11
20:45:37 CST 分配成功，创建 API 返回 201，耗时 39.458 秒。实际 Pod 的
`Ready`、`ContainersReady` 和 `ContainerHasSufficientDisk` 均为 True，
imageID 与上述发布 digest 一致，临时存储注解为 256Gi，重启次数为 0。
SDK 实测 UID/GID 0、桌面健康检查退出码 0，并完成 DELETE 204 / 后续 GET 404。
12:48–12:49 UTC 已通过控制台独立确认精确 Sandbox 和该模板全部 Pod 均不存在，
探针进程退出、路由关闭；模板仍为 generation 3、256Gi、预热副本 0。
最终汇总见 [cache-mode-validation.json](validation/2026-09-11/cache-mode-validation.json)，
[原始运行报告](validation/2026-09-11/cache-mode-runtime-report.json) 保留脚本阶段状态；
其中待集群回读字段由最终汇总补齐。

这是一例缓存时机配置改变后成功分配的运行证据，不是多次可靠性验收。Pod 回读中
没有 `image.alibabacloud.com/matched-image-caches` 字段，不能据此声称命中了某个
镜像缓存，也不能声称 ACS 内部 ENOSPC 根因已查明。容器内可见根文件系统的
可用空间和 inode 仅描述容器文件系统，不代表先前 containerd 解包路径的容量。

## 2026-09-14 创建失败复发

**256Gi 与缓存时机 `false` 尚未消除镜像解包失败。** 当日控制台回读确认模板仍为
generation 3、resourceVersion `14839783`、原 digest，未发生配置漂移。
12:28:05 CST，`free-desktop-ubuntu-9vr5b` 再次在解包层
`sha256:cf8d41822f50dc525382df47544f41130e4c37140089a48493c614b25c0392a6` 的
Zotero `libxul.so` 时报告 `no space left on device`。见
[原始错误与时间线](validation/2026-09-14/recurrence-event.json)和
[当前模板回读](validation/2026-09-14/template-readback.json)。

同时间段三次消费者申请约 243 秒后超时，未获得 Sandbox ID。上述 ENOSPC 事件
发生在 Sandbox 从 Pending 进入终止状态之后，不能据此断言它触发了更早的超时。
失败 Pod 已删除，尚未取得每个业务任务到 Pod 的完整所有权映射，也未直接测得
失败时 containerd 解包路径的容量、inode 或配额。

本次独立实例 `default--free-desktop-ubuntu-n8kjs` 16.422 秒分配成功；实际 Pod
imageID、256Gi、root、Ready 和健康检查通过。该快速成功不构成故障修复或
延长超时的有效性验收。SDK 释放后，12:47–12:49 CST 已通过集群控制台独立确认
精确 Pod / Sandbox 均不存在，进程退出、路由关闭。见
[成功 Pod 回读](validation/2026-09-14/diagnostic-pod-readback.json)和
[最终清理回执](validation/2026-09-14/cleanup.json)；前者保留释放前记录，
其中待清理字段由后者补齐。其他业务实例未改动。

消费者当前使用的 E2B 2.46.0 超出 ACS 官方文档给出的 `<2.25.0` 支持范围，
其传输层 read/write 预算与约 240 秒中止吻合。这是独立的兼容性与等待配置问题，
不能解释平台侧 ENOSPC。消费者适配尚未执行，模板及镜像也未改变。
进一步定位需要平台侧关联上述失败实例与成功实例的存储挂载和缓存准备路径。

## SDK 调用要点

沿用已配置的 ACS E2B API 地址、CA、认证及网络路由，将 template 参数设为
`free-desktop-ubuntu`。本次实测使用项目独立环境中的 `e2b==2.24.0`。
零预热配置需要在创建请求 metadata 中显式设置：

```python
metadata = {
    "e2b.agents.kruise.io/create-on-no-stock": "true",
    "e2b.agents.kruise.io/skip-init-runtime": "false",
    "e2b.agents.kruise.io/claim-timeout-seconds": "900",
    "e2b.agents.kruise.io/wait-ready-timeout-seconds": "900",
    "e2b.agents.kruise.io/reserve-failed-sandbox": "false",
}
```

镜像压缩约 12.2 GB，首次分配可能需要较长拉取时间。为单次请求设置有界等待和
沙箱存活时间，并在 `finally` 中释放取得的确切实例。

SDK `commands.run` 的环境与镜像主进程环境是不同的作用域。创建请求通过 `envs`
传入公开的桌面环境，至少包括 `HOME=/root`、`USER=root`、`DISPLAY=:0`、
`XDG_RUNTIME_DIR=/run/user/0`、
`DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/0/bus`、
`PULSE_SERVER=unix:/run/user/0/pulse/native`、`XDG_CURRENT_DESKTOP=XFCE`，以及包含
`/opt/cargo/bin`、`/usr/local/bin`、`/usr/bin` 的 `PATH`。
执行命令时使用 `user="root"`。`envs` 不会重启或重新配置容器主进程；若要改动
主进程的软件源或服务开关，应修改模板的容器环境。
可直接将仓库中的 [runtime-env.json](../deploy/acs/runtime-env.json) 读入 `envs`；
该文件仅含公开的运行环境，不含认证信息。

## 验证边界

以下详细软件工作流验收为 2026-09-08 的原始 `60Gi` 配置记录；2026-09-11 的
`256Gi` / 缓存时机调整仅完成上文的一次启动、身份与健康检查对照，没有重新执行
以下全部软件工作流。历史 JSON 证据保持原样。

YAML 解析、现有 CRD 和 runtime 配置审阅、创建 API 校验及创建后回读已通过。
本次环境没有已配置上下文的 kubectl，未执行独立的 `--dry-run=server`。

最终实例 `default--free-desktop-ubuntu-bz5ns` 于 2026-09-08 20:33–20:35 CST
完成 SDK 验证，创建请求 17.314 秒返回。实际 Pod imageID 与发布 digest 相同，
root、4 核/8 GiB、2 GiB shm、环境变量及 6 个镜像内发布文件摘要均符合预期。
这个时间描述本次按需分配，不代表所有镜像层均从网络重新下载。

通过的工作流包括同实例文件上传/下载及 SHA256 校验、桌面/noVNC 健康检查、
LibreOffice 文本→ODT→文本往返及真实窗口、Chrome 本地 HTML 渲染，以及 Spyder
编辑器、Qt 事件循环和实际 IPython 内核返回 42。两张截图已独立查看：
[LibreOffice](validation/2026-09-08/desktop.png)、
[Spyder](validation/2026-09-08/spyder.png)。

已释放精确的测试实例：SDK DELETE 204、后续 GET 404，并在容器终止后通过控制台
确认关联 Sandbox/Pod 与所有权标签 Pod 查询均为空。当时模板为 generation 1、
预热副本 0。

最终汇总见 [acceptance.json](validation/2026-09-08/acceptance.json)。
[runtime-report.json](validation/2026-09-08/runtime-report.json) 保留脚本阶段原始结果，
其中待人工回读字段的最终结论已由汇总文件补齐。前两次尝试也计入记录：第一次
创建响应解析失败且原因未确定；第二次因验收脚本未兼容旧 SDK 的 `bytearray`
截图返回值而中断，修复后重新创建独立实例完成最终验收。所有临时实例均已清理。

这不是全软件 GUI 验收，也没有运行 benchmark 或部署 consumer MCP 服务。

## 官方参考

- [阿里云：增加临时存储空间大小](https://help.aliyun.com/zh/cs/user-guide/increase-temporary-storage-size)

- [阿里云：创建 Agent Sandbox](https://help.aliyun.com/zh/cs/user-guide/create-an-agent-sandbox)
- [阿里云：使用镜像缓存加速 ACS Pod 启动](https://help.aliyun.com/zh/cs/user-guide/accelerate-acs-pod-startup-using-image-caching)
- [阿里云：Agent Sandbox 自动注入](https://help.aliyun.com/zh/cs/user-guide/configure-automatic-sidecar-injection-for-agent-sandbox)
- [OpenKruise：Claim 环境变量](https://openkruise.io/kruiseagents/user-manuals/sandbox-claim#environment-variables)
- [阿里云：修改 Pod 的共享内存大小](https://help.aliyun.com/zh/cs/user-guide/mount-an-emptydir-volume-to-modify-the-shm-size-of-a-pod)

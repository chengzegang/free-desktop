# ACS free-desktop-ubuntu 模板

2026-09-08 已在现有 ACS Agent Sandbox 服务中创建 `free-desktop-ubuntu`。
集群 `sandbox-manager-d6d6` 位于北京，ID 为
`ccb819db22409474093464b59a12858ee`，命名空间为 `default`。

配置文件：[free-desktop-ubuntu.yaml](../deploy/acs/free-desktop-ubuntu.yaml)。
首次创建记录：[template-registration.json](validation/2026-09-08/template-registration.json)。
模板 UID 为 `a5b37cc8-e9ce-4441-8220-aef8c47f909c`，generation 为 1。

## 运行配置

| 项目 | 配置 |
| --- | --- |
| 镜像 | 北京 ACR VPC 地址，固定 manifest digest |
| digest | `sha256:fefe9543bfe05037a5fe0e2f9cf6ed9256c1e94b45ffed96cfff4340a93e2670` |
| 系统与用户 | Ubuntu 24.04 / amd64，root（UID/GID 0） |
| CPU / 内存 | 4 核 / 8 GiB |
| 临时存储申请 | 60 GiB |
| `/dev/shm` | 2 GiB 内存卷，占用计入内存额度 |
| Runtime | 现有 `agent-runtime` 注入 |
| 预热副本 | 0，通过 SDK 按需冷启动 |
| 桌面 | 保留镜像 ENTRYPOINT/CMD，启动 XFCE/noVNC |

启动和就绪探针同时检查桌面健康与 envd 49983 端口。模板引用现有的
`acr-credential-secret-aggregation`，没有在仓库中保存凭据，也未新建公网 Service。
不要给 `/root` 挂载空目录，否则会遮蔽镜像内的桌面配置。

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
确认关联 Sandbox/Pod 与所有权标签 Pod 查询均为空。模板仍为 generation 1、
预热副本 0。

最终汇总见 [acceptance.json](validation/2026-09-08/acceptance.json)。
[runtime-report.json](validation/2026-09-08/runtime-report.json) 保留脚本阶段原始结果，
其中待人工回读字段的最终结论已由汇总文件补齐。前两次尝试也计入记录：第一次
创建响应解析失败且原因未确定；第二次因验收脚本未兼容旧 SDK 的 `bytearray`
截图返回值而中断，修复后重新创建独立实例完成最终验收。所有临时实例均已清理。

这不是全软件 GUI 验收，也没有运行 benchmark 或部署 consumer MCP 服务。

## 官方参考

- [阿里云：创建 Agent Sandbox](https://help.aliyun.com/zh/cs/user-guide/create-an-agent-sandbox)
- [阿里云：Agent Sandbox 自动注入](https://help.aliyun.com/zh/cs/user-guide/configure-automatic-sidecar-injection-for-agent-sandbox)
- [OpenKruise：Claim 环境变量](https://openkruise.io/kruiseagents/user-manuals/sandbox-claim#environment-variables)
- [阿里云：修改 Pod 的共享内存大小](https://help.aliyun.com/zh/cs/user-guide/mount-an-emptydir-volume-to-modify-the-shm-size-of-a-pod)

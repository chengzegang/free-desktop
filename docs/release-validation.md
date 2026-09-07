# 2026-09-07 发布记录

DSW 原生运行验收、乌兰察布发布与北京单次同步均已完成；两地 manifest digest 一致。

## 镜像

| 项目 | 实际值 |
| --- | --- |
| 平台 | Ubuntu 24.04 / linux/amd64 |
| 默认用户 | root，UID/GID 0:0 |
| 源码 | `7cb72c9a78609b0a24874753fc800105e95a6d08` |
| 版本 | `ubuntu24.04-amd64-20260907-7cb72c9-dsw-native-r5` |
| Image config ID | `sha256:dd818c8a524decfef1346a4ecacdaa98345818e9beab487e99dde68fe0af5011` |
| WLCB manifest digest | `sha256:fefe9543bfe05037a5fe0e2f9cf6ed9256c1e94b45ffed96cfff4340a93e2670` |
| 北京 manifest digest | `sha256:fefe9543bfe05037a5fe0e2f9cf6ed9256c1e94b45ffed96cfff4340a93e2670` |
| 同步结果 | SUCCESS；任务 `rst-x0offqv45pga07js`，21:09:43–21:16:32（北京时间） |

乌兰察布公网仓库：

```text
pai-wl-acr-registry.cn-wulanchabu.cr.aliyuncs.com/computer-use-agent/free-desktop
```

北京公网仓库：

```text
agent-rl-acr-registry.cn-beijing.cr.aliyuncs.com/computer-use-agent/free-desktop
```

上述仓库均为私有，标签不可变。DSW 验证使用已在控制台确认的乌兰察布 VPC 地址
`pai-wl-acr-registry-vpc.cn-wulanchabu.cr.aliyuncs.com/computer-use-agent/free-desktop`。
北京 VPC 地址为 `agent-rl-acr-registry-vpc.cn-beijing.cr.aliyuncs.com/computer-use-agent/free-desktop`。
两地公开地址已回读，实际网络访问仍由部署位置决定。

## 原生运行验证

在 `innovator-cpu-only` 的原生 amd64 Docker Engine 上，以固定 config ID 创建验收容器。
2026-09-07 20:51:29–20:51:45（北京时间）完成 12 项检查；桌面容器限制为 4 CPU、8 GiB 内存、2 GiB共享内存。

| 检查 | 结果 |
| --- | --- |
| 安装清单和浏览器命令版本 | PASS；安装清单、Chrome／Firefox／Edge 版本查询退出 0 |
| root、HOME、APT/npm/pip 默认源 | PASS；UID 0、HOME=/root，默认清华/华为配置 |
| 桌面健康及本机 noVNC HTTP | PASS；启动、主机 loopback HTTP 与运行后健康检查通过 |
| LibreOffice 文本→ODT→文本往返及 Writer GUI | PASS；正文往返一致，Writer GUI 截图已查看 |
| Chrome root 启动入口加载本地 HTML | PASS；生产启动入口读取本地 HTML，DOM 标记匹配，退出 0 |
| Spyder 编辑器、IPython 内核执行并返回 42 | PASS；编辑器文本一致、Qt 事件循环工作、内核回复 ok 并返回 42，4.969 秒 |
| 测试容器与临时端口清理 | PASS；清单和桌面验收容器均已删除；桌面停止退出 143、无 OOM |
| WLCB 按 digest 拉取并匹配已验收 config ID | PASS；真实按 digest pull，config ID 与 RootFS 完全一致，复用了已有本地层 |

身份链为：发布 manifest → config ID → 本次运行容器的 `.Image`。WLCB 的 tag 与 digest 查询一致，按 digest 拉取后的 config、24 层 RootFS、源码版本、平台及用户与验收镜像一致。该拉取复用了本地层。北京同步任务、制品及全部 24 层均显示成功；北京版本页回读相同 digest，层信息确认源码、版本、root 用户与源配置一致。未从 DSW 直接拉取北京镜像。

可审计结果：[原生运行 JSON](validation/2026-09-07/native-runtime.json)、[发布身份 JSON](validation/2026-09-07/published-image.json)、[跨区同步 JSON](validation/2026-09-07/acr-replication.json)。原始截图：[LibreOffice](validation/2026-09-07/desktop-smoke.png)、[Spyder](validation/2026-09-07/spyder.png)。

截图显示 LibreOffice 的首次启动提示；Spyder 有非致命 pipe-buffer 限制警告，内核执行与返回结果通过。

安装清单覆盖用户要求的公开可安装软件；这些检查不代表每个应用的完整 GUI 工作流均已验收。
Unity Hub 和 Editor 已安装，未登录 Unity 账号，未预置已激活的 Unity 授权；激活和项目工作流需在运行时完成。
Vue、React、drawDB、Stirling PDF 为按需启动的本地 Web 工具。它们此前已做独立组件运行验证；
本次成品完成前端构建、JAR/JRE/ImageMagick 校验和 Python 依赖检查，未在成品中重复所有 Web 功能测试。UE5、n8n、Dify 不在镜像流程中。

## 构建输入

- canonical Dockerfile 与上述源码一致。DSW 使用 Engine 内置 frontend，仅在任务副本删除首行 syntax 指令。
- Ubuntu 基础镜像固定为 `public.ecr.aws/docker/library/ubuntu:24.04@sha256:33ceb71981b602c1a7443a53469e4dba065f7503eab3078a2d7a57a2ab987517`。
- 运行时默认清华 APT（security 为 Ubuntu 官方）、华为 npm/pip，构建和运行时均可配置。
- rustup 安装器走华为、Rust 工具链走 USTC HTTPS；保留官方摘要校验。
- 部分大型公开安装包经校验后预填 DSW BuildKit 缓存；未替换版本或跳过摘要验证。
- `VERIFY_NATIVE_RUNTIME=1`。构建阶段 Spyder 原生检查及成品运行检查分别记录。

北京的 base/desktop 阶段标签是构建检查点，不是这里的完整桌面发布版本。
源码的后续发布文档提交可能晚于镜像构建；以本页记录的 SOURCE_REVISION 为准。

## 参考资料

- [Unity Hub Linux 安装](https://docs.unity.com/en-us/hub/install-hub-linux)
- [DSW 使用 Docker](https://help.aliyun.com/zh/pai/using-docker-in-dsw)
- [ACR 同账号实例间同步](https://help.aliyun.com/zh/acr/user-guide/replicate-images-between-instances-in-the-same-account)
- [逐软件来源与摘要](desktop-install-notes.md#official-references)

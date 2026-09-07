# ACR 三阶段构建

三个独立构建入口从仓库根目录的 `Dockerfile` 机械生成，用于分次发布中间镜像，减少单次下载量和失败重做成本。原 `Dockerfile` 与默认 Compose 构建入口保持不变。

截至 2026-09-07，此路径已通过生成一致性、RUN shell 语法及格式检查的正负控，**尚未完成三阶段镜像构建、父镜像拉取或成品运行验收**。没有官方证据可将此前约一小时后发生的 BuildKit EOF 定性为“60 分钟上限”；拆分也不保证每段在固定时长内完成。

## 构建边界

| Dockerfile（相对仓库根） | 安装范围 | 父镜像参数 | `io.free-desktop.build.stage` |
| --- | --- | --- | --- |
| `docker/acr/Dockerfile.base` | Ubuntu/APT 桌面依赖、可选原生 Spyder 检查、Node/Rust | 原有 `UBUNTU_IMAGE` | `base` |
| `docker/acr/Dockerfile.desktop` | 原 vendor-apps 和 desktop-apps 安装段 | 必填 `BASE_IMAGE` | `desktop` |
| `docker/acr/Dockerfile.full` | 原 Unity、Web 和最终桌面配置段 | 必填 `DESKTOP_IMAGE` | `full` |

base 和 desktop 是中间产物，尚未执行最终的 root wrapper、桌面入口、软件源恢复和健康检查配置。只有 full 用作完整桌面镜像。三个版本可以发布到同一现有私有仓库；父参数必须使用已发布并回读的完整 `registry/namespace/repository@sha256:...` 引用，文档不预填未发布的 digest。

## 生成与检查

在仓库根目录使用项目 Python 环境；脚本仅依赖标准库和 Bash：

```sh
# 已有项目环境时直接使用，无须重新创建。
python3 -m venv .venv
.venv/bin/python scripts/generate-acr-staged.py \
  --source-dockerfile Dockerfile --output-dir docker/acr
.venv/bin/python scripts/generate-acr-staged.py \
  --source-dockerfile Dockerfile --output-dir docker/acr --check
```

生成器保持原 11 个 RUN、10 个 COPY 的顺序和内容，额外增加两个父引用格式检查；文件摘要记录在 `docker/acr/acr-staged-manifest.json`。`--check` 会拒绝生成文件漂移。修改原 Dockerfile 后，应重新审查和生成，避免手改派生文件。现有检查覆盖 13 个 RUN 的 shell 语法、故意改坏 COPY 路径的负控，以及两个父引用检查对有效 digest、tag-only、空值的纯 shell 控制；未执行 Docker build。

## 继承与参数

Docker 镜像保留 ENV、SHELL、USER、WORKDIR 和 PATH，原先的 ARG 不跨镜像继承。因此两个父引用 ARG 都在 FROM 前后声明；每个产物也独立声明 SOURCE_REVISION/IMAGE_VERSION，并设置 OCI revision/version。desktop 与 full 各自覆盖 `io.free-desktop.build.stage` 和 `io.free-desktop.build.parent`，记录直接父镜像。

后续所需的 APT/npm/pip、Rust、HOME/DISPLAY/XDG、PATH 已存于父镜像 ENV；Bash 严格模式、root 和 `/workspace` 也会继承。phase2 保留 `DESKTOP_ASSET_BASE_URL`，phase3 保留 `BUILD_NPM_REGISTRY`／`BUILD_PIP_INDEX_URL`。无需额外补 `DEBIAN_FRONTEND`：desktop/Unity 的 APT 安装已经显式设置 noninteractive，Web/final 没有 APT 安装。

运行时源的默认值在 base 的 ENV 中确定；`BUILD_APT_MIRROR` 等构建参数写出的源文件由后续阶段继续使用，full 最终恢复运行时默认源。只需更换 Web 构建下载源时，在 full 设置 `BUILD_NPM_REGISTRY`／`BUILD_PIP_INDEX_URL`。

父引用检查**只验证字符串格式**，不核对仓库归属、源码 SHA、平台或 labels。没有父参数会导致 FROM 解析失败；tag-only 输入可能先被解析／拉取，再在 RUN 检查处失败。发布时还必须核对父镜像的指定仓库、真实 revision、预期 stage/parent 标签、linux/amd64、root、Bash SHELL 及所需环境。格式通过不是来源验证。

## 按 base → desktop → full 发布

1. 固定真实发布 commit，三段均显式传入对应 `SOURCE_REVISION` 和唯一 `IMAGE_VERSION`；默认 `unknown`／`dev` 不能当作发布身份。构建 context 必须为仓库根，等价于 `docker buildx build -f docker/acr/Dockerfile.base .`。配置 ACR 的 Dockerfile 目录／文件名时保持这个关系；子目录不能自动成为 context。该控制台参数组合尚待实际核验。
2. 构建 base：选择 `Dockerfile.base`，沿用已核验的 Ubuntu 输入及 APT 设置；原生 amd64 builder 设置 `VERIFY_NATIVE_RUNTIME=1`。等待成功发布，再回读该版本的 registry digest、平台和镜像配置，确认 revision 与 `stage=base`。
3. 构建 desktop：将回读的 base 完整 digest 引用填入 `BASE_IMAGE`，传本段 SOURCE_REVISION/IMAGE_VERSION；`DESKTOP_ASSET_BASE_URL` 默认留空。成功发布后核对仓库、revision、`stage=desktop`、base parent digest 及平台配置。
4. 构建 full：将已回读 desktop 完整 digest 引用填入 `DESKTOP_IMAGE`，传本段 SOURCE_REVISION/IMAGE_VERSION，按需设置 Web 构建 npm/pip 源。完成后确认 `stage=full` 及正确的 desktop parent。
5. 按 full 发布 digest 拉取并进行原生运行验收，记录实际 config ID、测试范围和清理结果。构建成功不代表所有 GUI 工作流通过；[Unity 激活与 Editor 验收边界](unity.md#root激活与运行边界)继续保留。

每段保存 build ID／终态、tag、registry manifest/index digest、平台 manifest、config ID、真实源码 SHA 和直接父 digest。不同类型摘要不能直接比较，也不能用 config ID 代填 registry digest。若父子来自不同提交，保留完整来源链，不把 full 的 revision 当作全部镜像层的唯一来源。

中间镜像以成功发布为准，不假设失败构建缓存必然可复用。新增的镜像边界、标签和格式检查会改变 history/digest；三阶段成品与单次构建产物仍需分别核对。本流程不要求修改 daemon/IAM、创建新 endpoint、公开仓库或借用其它 registry 的凭证。

## 官方参考

- [ACR 企业版源码构建](https://help.aliyun.com/zh/acr/user-guide/build-images-on-container-registry-enterprise-edition-instances)
- [Docker ARG 作用域与继承](https://docs.docker.com/build/building/variables/#scoping)
- [Dockerfile 指令参考](https://docs.docker.com/reference/dockerfile/)

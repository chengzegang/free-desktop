# free-desktop

基于 **Ubuntu 24.04 / linux/amd64** 的软件开发与生产力桌面镜像，默认以
**root（UID 0）** 运行。桌面使用 XFCE，通过 noVNC 在浏览器中访问。
APT 默认使用清华源，Ubuntu security 默认直连官方源；npm、pip 默认使用
华为源，构建与运行时均可配置。

镜像按用户软件清单组织：普通桌面软件、科学工具、Vue/React 本地开发示例、
drawDB、Stirling PDF，以及公开下载的 Unity Hub 和 Editor。
完整范围与各项验收边界见 [软件清单](docs/software-inventory.md)。
需要分次构建和发布大型镜像时，参见 [ACR 三阶段构建](docs/acr-staged-build.md)。

## 构建与启动

```bash
cp .env.example .env
docker compose build
docker compose up -d
```

打开 [noVNC 桌面](http://127.0.0.1:6080/vnc.html?autoconnect=true&resize=remote)。
默认仅发布宿主机 `127.0.0.1:6080`，没有启用桌面访问密码。Compose 配置了
`linux/amd64`、`user: 0:0` 和 2 GiB `/dev/shm`；不需要 `--privileged`。
Apple Silicon 上使用 amd64 仿真，安装和大型编辑器启动可能较慢。
原生 amd64 构建器可传入 `--build-arg VERIFY_NATIVE_RUNTIME=1`，在安装桌面
依赖后执行有时限的 ZeroMQ 子进程及 Spyder 编辑器/IPython 实际执行检查。
该检查输出 `SPYDER_SMOKE` 结果，并将报告与截图保存在镜像的
`/usr/local/share/free-desktop/native-spyder/`。

```bash
docker compose exec desktop bash
docker compose logs --tail=100 desktop
docker compose down
```

`root-home` 和 `workspace` 两个命名卷分别保存 `/root` 设置及 `/workspace`
项目。普通 `down` 保留数据；`down -v` 会删除这两个卷。新建 root 卷会复制
镜像中的默认配置，已有卷不会自动覆盖用户设置。需要编辑宿主机项目时，可以
在自己的 Compose override 中将该项目绑定挂载到 `/workspace/<项目名>`。

也可以直接使用已发布的私有 ACR 镜像。在 `.env` 设置以下地址，在本机完成对应 registry 登录后运行：

```dotenv
FREE_DESKTOP_IMAGE=pai-wl-acr-registry.cn-wulanchabu.cr.aliyuncs.com/computer-use-agent/free-desktop@sha256:fefe9543bfe05037a5fe0e2f9cf6ed9256c1e94b45ffed96cfff4340a93e2670
```

```bash
docker compose pull
docker compose up -d --no-build
```

两地仓库地址、标签、digest 和验收结果见 [发布记录](docs/release-validation.md)。
在 `innovator-cpu-only` 上使用现有 Docker 的命令见 [DSW 使用说明](docs/dsw-validation.md)。
已注册的 `free-desktop-ubuntu` 模板及 SDK 调用配置见 [ACS 使用说明](docs/acs-template.md)。

## 软件源

编辑 `.env` 中的以下变量；Compose 同时将它们传入构建参数和容器环境：

| 变量 | 默认值 |
| --- | --- |
| `APT_MIRROR` | `https://mirrors.tuna.tsinghua.edu.cn/ubuntu/` |
| `APT_SECURITY_MIRROR` | `https://security.ubuntu.com/ubuntu/` |
| `NPM_REGISTRY` | `https://mirrors.huaweicloud.com/repository/npm/` |
| `PIP_INDEX_URL` | `https://repo.huaweicloud.com/repository/pypi/simple/` |

仅调整容器后续安装使用的源时，修改 `.env` 后运行
`docker compose up -d --force-recreate`。启动脚本会重写 APT、npm、pip
配置；安装系统包前仍需执行 `apt-get update`。若要改变构建时使用的源，
重新执行 `docker compose build`。

云端构建器访问某个镜像站受限时，可以只为构建传入
`BUILD_APT_MIRROR`、`BUILD_APT_SECURITY_MIRROR`、`BUILD_NPM_REGISTRY`、
`BUILD_PIP_INDEX_URL`。它们不会改变成品镜像的运行时默认源。例如
`--build-arg BUILD_APT_MIRROR=https://archive.ubuntu.com/ubuntu/`。

不使用 Compose 时也可传入参数，例如：

```bash
docker build --platform linux/amd64 \
  --build-arg APT_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/ubuntu/ \
  --build-arg NPM_REGISTRY=https://mirrors.huaweicloud.com/repository/npm/ \
  --build-arg PIP_INDEX_URL=https://repo.huaweicloud.com/repository/pypi/simple/ \
  -t free-desktop:ubuntu24.04 .
```

Node/Rust 二进制下载源与 npm/pip 包源相互独立。官网下载的软件另有固定版本
与摘要清单；`DESKTOP_ASSET_BASE_URL` 可以指向保存相同文件的下载镜像，
不会跳过 SHA 校验。详见 [桌面安装说明](docs/desktop-install-notes.md)。

## 按需启动 Web 工具

这些服务在构建时安装，默认不会随桌面全部启动。可以在桌面菜单中点击入口，
或在容器终端运行：

```bash
free-desktop-web open drawdb
free-desktop-web open stirling
free-desktop-web open vue
free-desktop-web open react
free-desktop-web status all
free-desktop-web stop all
```

| 工具 | 容器桌面浏览器中的地址 |
| --- | --- |
| drawDB | [http://127.0.0.1:3000/editor](http://127.0.0.1:3000/editor) |
| Stirling PDF | [http://127.0.0.1:8080](http://127.0.0.1:8080) |
| Vue 示例 | [http://127.0.0.1:5173](http://127.0.0.1:5173) |
| React 示例 | [http://127.0.0.1:5174](http://127.0.0.1:5174) |

这些地址属于容器内部，Compose 默认只发布 noVNC 端口。服务日志位于
`/var/log/free-desktop-web/`。Vue/React 是可修改并构建的示例项目，目录为
`/opt/free-desktop/web-apps/{vue,react}-demo`；需要持久保存修改时，先复制到
`/workspace` 再开发。Stirling 的 JVM 与 Python 环境位于 `/opt/stirling-pdf`。

## Python 项目环境

保留 Ubuntu 的 `/usr/bin/python3`，供 Spyder、QGIS 等系统软件使用。自己的
项目在项目目录创建虚拟环境，不用 pip 替换系统 Python 包：

```bash
mkdir -p /workspace/my-project
cd /workspace/my-project
python3 -m venv .venv
source .venv/bin/activate
python -m pip install pandas
```

pip 会继承选定的源。虚拟环境只在当前项目或终端中激活；不把它全局加入
镜像 PATH，也不使用 `--break-system-packages`。

## Unity

Unity Hub 和 Linux Editor 默认安装，命令为 `unityhub`、`unity-editor`。
未登录 Unity 账号，未预置已激活的 Unity 授权；Unity Personal 等授权由用户在运行时通过官方流程完成。默认未安装额外平台构建模块。

安装位置和激活说明见 [Unity 安装说明](docs/unity.md)。

## 验证范围

安装脚本会检查下载摘要、解压结果、软件包安装及相应构建步骤；失败中止镜像
构建。安装成功、命令存在与完整 GUI 工作流成功是不同证据。

运行中的镜像可执行桌面 smoke test：

```bash
docker compose exec desktop /usr/local/bin/desktop-smoke.sh /workspace/desktop-smoke.png
```

该测试检查 root、软件源配置、桌面服务、LibreOffice 保存/重新打开文档、真实
GUI 窗口和截图。它不代表清单中每个应用都已完成逐项操作验收，也不代表
Unity 已激活。实际通过项、日志与发布状态以本次构建产生的验收
记录为准。

## 参考资料

- [Ubuntu 容器镜像](https://hub.docker.com/_/ubuntu)
- [清华 Ubuntu 镜像说明](https://mirrors.tuna.tsinghua.edu.cn/help/ubuntu/)
- [华为 npm 镜像说明](https://www.huaweicloud.com/special/npm-jingxiang.html)
- [华为 PyPI 源](https://repo.huaweicloud.com/repository/pypi/simple/)
- [Python venv](https://docs.python.org/3/library/venv.html)
- [noVNC](https://novnc.com/info.html)
- [逐软件官方来源与下载校验](docs/desktop-install-notes.md#official-references)
- [Unity 官方来源与运行边界](docs/unity.md#参考资料)

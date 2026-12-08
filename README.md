# company-scoop

[![CI](https://github.com/KUAZIJINE/company-scoop/actions/workflows/ci.yml/badge.svg)](https://github.com/KUAZIJINE/company-scoop/actions/workflows/ci.yml)

公司研发内部使用的 Scoop 私有软件源（bucket）与配套脚本。

目标：让"分享一个软件"从「翻聊天记录找安装包」变成「一条命令装好、一个 PR 更新」。

> 当前阶段：**用个人 GitHub 做实验**（`KUAZIJINE/company-scoop`），
> 示例软件是 7-Zip、Git、LocalSend 三个上游官方包。
> 验证通过后再迁到公司 Gitea，只需换 `-Provider gitea`。

## 结构

```text
company-scoop/
├─ bucket/                     # manifest：一个软件一个 json
│  ├─ 7zip.json                # msi + extract_dir
│  ├─ git.json                 # 7z.exe 自解压 #/dl.7z
│  └─ localsend.json           # zip + bin + persist
├─ scripts/
│  ├─ bootstrap.ps1            # 新机器一键初始化（GitHub / Gitea 双模式）
│  ├─ publish.ps1              # 发布软件（可自动上传 Release）
│  ├─ validate-manifests.ps1   # 静态校验（支持 architecture 结构）
│  ├─ smoke.ps1                # 冒烟：不需要网络，验证 bucket 能被 Scoop 识别
│  ├─ test-bucket-fallback.ps1 # 复现 url_proxy=none 的坑，验证 clone 兜底
│  ├─ test-local.ps1           # 端到端：本地起 HTTP，装一个真包再卸载
│  ├─ company-scoop.psm1       # 轻量 CLI 封装
│  └─ _serve.ps1               # test-local 用的本地 HTTP 服务
├─ bin/                        # 官方模板同款薄封装，转发给 $SCOOP_HOME/bin/*
│  ├─ test.ps1                 # 跑 Pester（CI 用这个）
│  ├─ checkver.ps1             # 查新版本
│  ├─ checkhashes.ps1          # 校验 hash
│  ├─ checkurls.ps1            # 校验 url 可达
│  ├─ formatjson.ps1           # 格式化 manifest
│  └─ missing-checkver.ps1     # 找出没有 checkver 的 manifest
├─ docs/software-catalog.md    # 软件目录（周会/新人看这个）
├─ skill/company-scoop/SKILL.md
├─ Scoop-Bucket.Tests.ps1      # 入口：dot-source 官方 bucket 测试套件
├─ .gitattributes              # 强制 CRLF（官方 CI 会查）
├─ .editorconfig
└─ .github/workflows/ci.yml    # static（自写校验）+ test（官方 Pester）
```

## 三个示例包

| 包名 | 版本 | 打包形态 | 验证到的点 |
|---|---|---|---|
| `7zip` | 26.06 | `.msi` + `extract_dir` | msi 解包、shortcuts、persist |
| `git` | 2.56.1.2 | `.7z.exe#/dl.7z` | 自解压改后缀、env_set、多 bin |
| `localsend` | 1.19.0 | `.zip` | 纯绿色包、双 bin 别名、persist |

manifest 的 `url` 和 `hash` 都取自上游官方 Release，**不是占位值**，能真装。

## 一、先验证这套东西能不能跑

不需要任何仓库、不需要改你现有的 Scoop。

### 第 1 步：冒烟（10 秒，不联网、不安装）

```powershell
cd company-scoop
.\scripts\smoke.ps1
```

实测输出：

```text
[OK]   7zip.json 26.06 (2 arch)
[OK]   git.json 2.56.1.2 (2 arch)
[OK]   localsend.json 1.19.0 (2 arch)

All 3 manifest(s) passed
    ok: copied 3 manifest(s)
    ok: scoop bucket list shows company-local
    ok: resolved 7zip
    ok: resolved git
    ok: resolved localsend
==> All smoke checks passed
```

它做三件事，全部在临时 SCOOP 目录里，不碰 `D:\Scoop`：

1. 静态校验所有 manifest；
2. 把 `bucket/*.json` 复制成临时 bucket 并 `git init`；
3. 用 `scoop bucket list`、`scoop info` 验证 Scoop 真能读出这些包。

### 第 2 步：端到端（装一个真的包，再卸掉）

```powershell
.\scripts\test-local.ps1
```

它会：生成一个 `hello` 包 → 用本地 HTTP 服务提供下载 → 安装 → 执行 shim → 卸载。
同样使用临时 SCOOP 目录，**不会影响你已装的软件**。

> **这台机器的 Scoop 是中文镜像 fork，不是官方版。**
> `scoop_repo` 指向 `gitee.com/scoop-installer/Scoop`，`master` 分支在
> `lib/core.ps1` 里加了一个 `Url_Proxy`：非中国 IP 的下载 URL 会被改写成
> `https://scoop.201704.xyz/<原url>`。所以 `http://127.0.0.1` 的下载会失败、
> 报 `URL ... is not valid`。
>
> 脚本会自动检测这个补丁：检测到就改为**预热 Scoop 缓存**，继续验证
> hash 校验、解压、链接这几步。输出会提示 "Partial pass"。
>
> 想彻底去掉这个代理，见下一节「去掉镜像 fork 的 Url_Proxy」。

想单独复现这个坑、确认兜底真的有效：

```powershell
.\scripts\test-bucket-fallback.ps1
```

它先用当前 `url_proxy` 跑一次 `scoop bucket add`（预期失败），再用 `git clone` 兜底，
最后确认 `scoop bucket list` 认得出、`company/7zip` 能解析。同样不联网、不碰你的 `D:\Scoop`。

## 去掉镜像 fork 的 Url_Proxy

### 这个代理是哪来的

不是官方 Scoop 自带的。官方 Scoop（`github.com/ScoopInstaller/Scoop`）**完全没有**
`Url_Proxy` 这个函数，下载就是直连 manifest 里的 `url`。

你这台机器装的是中文镜像 fork：`gitee.com/scoop-installer/Scoop`（README 里 `iwr scoop.201704.xyz | iex` 那条安装命令就是它的入口）。
这个 fork 只做一件事——把 GitHub 上的资源改道到国内可访问的地址：

| 分支 | 内容 |
|---|---|
| `master` | 代理分流，按 IP 判断走不走 `scoop.201704.xyz` |
| `develop` | 同上 |
| `archive` | **原版，无任何修改**（就是官方 Scoop 的拷贝） |

具体改动只有 5 个文件（`git diff master origin/archive` 可查）：

- `lib/core.ps1`：新增 `Url_Proxy` / `uProxy`（`none` 被当前缀的坑就在这里）
- `lib/buckets.ps1:149`：`$repo = Url_Proxy($repo)`，所以 `bucket add` 也被改写
- `lib/download.ps1:91`、`:405`：下载 URL 被改写
- `libexec/scoop-update.ps1`：默认 repo 改指 gitee
- `bin/install.ps1`：安装入口改指 `scoop.201704.xyz`

### 三种去掉的办法

**A. 只切到 `archive` 分支（推荐，最省事，可随时切回）**

`archive` 是 fork 仓库里的原版分支，切过去等于用官方代码，但不用改 `scoop_repo`：

```powershell
scoop config scoop_branch archive
scoop update

# 验证：应该没有任何输出（说明 Url_Proxy 已经不存在了）
Select-String -Path "$env:SCOOP\apps\scoop\current\lib\core.ps1" -Pattern "function Url_Proxy"
```

切回镜像版：`scoop config scoop_branch master; scoop update`。

注意 `archive` 的 HEAD 是 `d91d3e71`（v0.6.0，2026-10-01），`master` 是 `5a65335e`（2026-11-29）。
代码差异只有上面那 5 个文件的代理部分，功能上等价。

**B. 完全换回官方源**

```powershell
scoop config rm SCOOP_REPO
scoop config rm scoop_branch
scoop update
```

`scoop-update.ps1:43-47` 在 `SCOOP_REPO` 为空时会回落到 gitee 默认值，所以必须**两个都删**，
删完再 `scoop update` 会重新 clone 官方 `github.com/ScoopInstaller/Scoop`。
国内直连 GitHub 不稳时这一步可能失败，失败就退回方案 A。

**C. 保留 fork，只把 url_proxy 设成可用值**

```powershell
scoop config url_proxy https://gh-proxy.com
```

代理还在，只是换了个能用的前缀。**不要把 `url_proxy` 设成 `none`**——
这个 fork 里 `none` 不是开关，是前缀，会拼出 `none/https://...`。

### 切完之后注意

- 已装的 app 不受影响，只是后续下载不再走代理；国内拉 GitHub 可能变慢或失败。
- `bootstrap.ps1 -ScoopBranch archive` 会自动做方案 A；不传就只检测并提示。
- 你机器上还装了 `abgox.scoop-install`，它靠 `abgox-scoop-install-url-replace-*`
  两个 config 做 URL 替换，和 Scoop 本身的 `Url_Proxy` 是两套独立机制，互不影响。

### 第 3 步：真装一个包（需要能上 GitHub）

**先看一个坑**：`7zip`、`git`、`localsend` 这三个包在官方 `main`/`extras`
bucket 里都有同名 manifest。只要同名包**已经装过**，`scoop install company/xxx`
只会提示 `already installed`，`scoop update company/xxx` 也会沿用当初安装时的
bucket（存在 `apps/<app>/<ver>/scoop-install.json` 的 `bucket` 字段里），
于是实际装的还是 `main` 的 manifest，测不到我们这套东西。

所以分两种验证方式：

**A. 只验下载 + hash（零副作用，推荐先跑）**

```powershell
scoop download company/7zip
```

这条会明确打出 `Downloading '7zip' [64bit] from company bucket`，
证明用的是我们 bucket 的 manifest，并校验 sha256。已装的软件不受影响。

**B. 真装一次（需要先卸掉同名包）**

```powershell
scoop uninstall 7zip
scoop install company/7zip
scoop info company/7zip     # Source 应为 company
```

装完 `apps/7zip/<ver>/scoop-install.json` 里会是 `"bucket": "company"`。

三个包都是公网 GitHub Release，能上网就能装。

## 二、推到你的 GitHub

### 1. 建仓库

在 https://github.com/KUAZIJINE 新建一个仓库 `company-scoop`，**不要**勾选初始化 README。

### 2. 初始化并推送

```powershell
cd E:\WorkWork\ecpa\company-scoop
git init
git add .
git commit -m "feat: initial company scoop bucket"
git branch -M main
git remote add origin https://github.com/KUAZIJINE/company-scoop.git
git push -u origin main
```

### 3. 在任意机器上装

```powershell
.\scripts\bootstrap.ps1 -Owner KUAZIJINE -Repo company-scoop
```

它等价于：

```powershell
scoop bucket add company https://github.com/KUAZIJINE/company-scoop.git
scoop install company/7zip
```

> `scoop bucket add` 是**匿名 git clone**，仓库必须是 **public**，否则每台机器都要配
> GitHub 凭据。私有仓库只能改用 `git clone` 手动放到 `$SCOOP\buckets\company`。
>
> 另外如果这台机器已经装过同名包（如 `main` 的 7zip），`scoop install company/7zip`
> 只会提示 `already installed`，详见「第 3 步」里的说明。

也可以手动只加 bucket，不装基础软件：

```powershell
.\scripts\bootstrap.ps1 -Owner KUAZIJINE -Repo company-scoop -SkipBaseApps
```

`bootstrap.ps1` 在这台机器上会做三件事，任一环节出问题都能兜住：

1. 检测 Scoop 是不是镜像 fork（看 `lib/core.ps1` 里有没有 `function Url_Proxy`）；
2. 如果是 fork，且 `url_proxy` 是 `none`，自动改成 `-UrlProxy`（默认 `https://gh-proxy.com`）；
3. `scoop bucket add` 失败时退化成 `git clone` 到 `$SCOOP\buckets\company`。

想直接绕开 fork 的代理，加 `-ScoopBranch archive`（见上一节方案 A）。

手工处理的话，二选一：

```powershell
# 方式一：绕过 scoop，直接 clone（Scoop 会把它当成本地 bucket）
git clone https://github.com/KUAZIJINE/company-scoop.git "$env:SCOOP\buckets\company"
scoop bucket list    # 应能看到 company

# 方式二：先把 Scoop 切到 archive 分支，再用 scoop bucket add
scoop config scoop_branch archive
scoop update
scoop bucket add company https://github.com/KUAZIJINE/company-scoop.git
```

## 三、publish.ps1 是上传还是只要 URL

**两种模式都支持。**

### 模式 A：安装包已在某处托管（默认）

```powershell
.\scripts\publish.ps1 `
  -Path .\tool-1.2.3.zip `
  -Name tool `
  -Version 1.2.3 `
  -Bin tool.exe `
  -ArtifactUrl https://github.com/KUAZIJINE/artifacts/releases/download/v1.2.3/tool-1.2.3.zip
```

只做：算 SHA256 → 写 `bucket/tool.json` → 建分支 → 提交 → 推送。
**不上传任何文件**，`-Path` 只用来算 hash。

### 模式 B：脚本帮你上传到 Release

```powershell
$env:GH_TOKEN = "ghp_xxx"
.\scripts\publish.ps1 `
  -Path .\tool-1.2.3.zip `
  -Name tool `
  -Version 1.2.3 `
  -Bin tool.exe `
  -Upload `
  -Owner KUAZIJINE `
  -ArtifactRepo artifacts
```

它会建 `v1.2.3` release → 上传 asset → 取 `browser_download_url` → 算 hash → 写 manifest → 提交推送。

Gitea 同理，换 `-Provider gitea -GiteaBase https://gitea.example.local`，token 用 `GITEA_TOKEN`。

### 区别

| | 模式 A | 模式 B |
|---|---|---|
| 谁上传文件 | 你自己 | 脚本 |
| 需要 token | 只需 git 推送权限 | 需要 Release API token |
| 适合 | 已有制品库 | 临时分享、包少 |
| 大文件 | 制品库更合适 | Release 有单文件上限 |

## 四、日常使用

```powershell
scoop search company/
scoop install company/localsend
scoop update company/localsend
scoop uninstall localsend
```

或用封装：

```powershell
Import-Module .\scripts\company-scoop.psm1
Get-CompanyScoopApp
Get-CompanyScoopApp -Keyword send
Install-CompanyScoopApp localsend
Get-CompanyScoopStatus
```

## 五、从 GitHub 迁到公司 Gitea

只改三个地方：

| 位置 | GitHub | Gitea |
|---|---|---|
| bucket 地址 | `https://github.com/KUAZIJINE/company-scoop.git` | `https://gitea.example.local/company/test.git` |
| bootstrap | `-Owner KUAZIJINE -Repo company-scoop` | `-Provider gitea -GiteaBase https://gitea.example.local -Owner company -Repo test` |
| publish | `-Owner ... -ArtifactRepo ...` + `GH_TOKEN` | 加 `-Provider gitea -GiteaBase ...` + `GITEA_TOKEN` |

manifest 本身**不用改**，除非安装包也从 GitHub 换到内网直链。

## 约定

| 项 | 约定 |
|---|---|
| manifest 位置 | `bucket/<name>.json`，文件名即包名 |
| 包名 | 小写、短横线，如 `company-tool` |
| hash | 必须 `sha256:<64位十六进制>` |
| url | 必须 http(s)，不能是本地路径 |
| 安装包 | 不进 Git（`.gitignore` 已排除） |
| 行尾 | 除 `*.yml`/`*.yaml` 外一律 CRLF（`.gitattributes` 强制，官方 CI 会查） |
| 缩进 | 4 空格，不用 Tab；文件末尾留一个换行；不留行尾空格 |
| 编码 | UTF-8 **无 BOM** |
| 修改方式 | 一律走 PR，不直接 push main |

> 为什么 url 必须是 http(s)：Scoop 的下载器不认 `file://`，实测报
> `URL ... is not valid`。本地文件也必须通过 HTTP 提供。

## 内网与公网

- `bootstrap.ps1` 默认从 `https://get.scoop.sh` 安装官方 Scoop。
- 研发电脑**不能上公网**时，用 `-ScoopInstallUrl` 指向内网镜像：
  ```powershell
  .\scripts\bootstrap.ps1 -ScoopInstallUrl https://gitea.example.local/company/mirror/raw/branch/main/scoop-install.ps1
  ```
- 私有 bucket 通过 git 拉取；研发账号需要对该仓库有**只读**权限。

## 安全

- manifest 可以执行 `pre_install`/`post_install` 脚本，等同代码，必须 Review。
- 所有包必须有 hash，禁止 `hash: skip`。
- 不要把 token 写进 manifest、脚本或 README。
- 商业软件内部分发前确认许可证。
- 不要用本 bucket 分发驱动、EDR、系统级组件。

## 已踩过的坑

| 现象 | 原因 | 处理 |
|---|---|---|
| `is not a valid Git URL` | `scoop bucket add` 只接受 git URL 或已存在的目录 | 测试时直接把目录放到 `$SCOOP\buckets\<name>\` |
| `URL file:///... is not valid` | Scoop 下载器不支持 file 协议 | 本地测试也要起 HTTP 服务 |
| `URL http://127.0.0.1/... is not valid` | 中文镜像版 Scoop 的 `Url_Proxy` 补丁改写非公网 URL | 按 `test-local.ps1` 的方式预热缓存 |
| `protocol 'none/https' is not supported` | 镜像 fork 的 `url_proxy` 被设成 `none`，`none` 是前缀不是开关 | `scoop config url_proxy https://gh-proxy.com`，或切 `archive` 分支彻底去掉 |
| `Failed to query 'https://scoop.201704.xyz/'` | `url_proxy` 已删，fork 回落到内置默认代理并弹浏览器认证 | 切 `archive` 分支，或设成 `https://gh-proxy.com` |
| `Invalid username or token` on `gh-proxy.com/https://...` | 代理域名不是 git 服务，`bucket add` 不该走它 | 用 `git clone` 直接加 bucket，不要 `scoop bucket add` |
| `OpenSubKey ... registry access is not allowed` | 受限 shell 不能写 HKCU，Scoop 加 PATH 时失败 | 普通 PowerShell 里跑；不影响包本身 |
| `No credentials are available in the security package` | 系统代理/WPAD 拦截了 localhost | 设 `$env:NO_PROXY="127.0.0.1,localhost"` |
| 脚本中文变乱码、语法报错 | PowerShell 5.1 读无 BOM UTF-8 | 脚本只写 ASCII 注释 |
| manifest 首字节是 BOM | `Set-Content -Encoding UTF8` 会加 BOM | 用 `UTF8Encoding($false)` |
| 校验器报 `missing fields: url, hash` | manifest 用了 `architecture` 结构 | 已修：校验器同时支持扁平与 architecture 两种写法 |
| `scoop install company/7zip` 只提示 `already installed` | 同名包已从 `main` 装过，install 看到已装就直接退出 | 先 `scoop uninstall 7zip`，或只用 `scoop download company/7zip` 验下载 |
| `scoop update company/7zip` 打出 `from 'main' bucket` | update 沿用 `scoop-install.json` 里记录的 `bucket`，不认命令行的 `company/` 前缀 | 同上：卸掉重装才会记成 `company` |
| CI 里 `Invoke-Expression (Invoke-RestMethod -Uri "https://get.scoop.sh")` 秒失败 | GitHub Actions 以管理员身份运行，Scoop 官方安装脚本默认拒绝在管理员下安装 | 不要装 Scoop：直接 `actions/checkout` 拉 `ScoopInstaller/Scoop` 当 `SCOOP_HOME` |
| 官方 CI 报 `file newlines are CRLF` | 仓库里文件是 LF | 加 `.gitattributes` 后 `git add --renormalize .` |

## 待补

- [x] 把仓库推到 `KUAZIJINE/company-scoop` 并跑一次 CI
- [x] 仓库设为 public（`scoop bucket add` 走匿名 clone）
- [x] 三个示例包 `scoop download company/<name>` 通过（url + sha256）
- [ ] 迁到公司 Gitea 时填真实地址
- [ ] 首批公司内部软件清单与负责人
- [ ] 确认研发电脑能否访问公网（决定是否需要 Scoop 镜像）

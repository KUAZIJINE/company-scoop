# company-scoop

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
├─ docs/software-catalog.md    # 软件目录（周会/新人看这个）
├─ skill/company-scoop/SKILL.md
└─ .github/workflows/validate.yml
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

> **这台机器的 Scoop 装了 Url_Proxy 补丁。**
> `core.ps1` 里的 `Url_Proxy` 会把所有非公网 URL 改写成
> `https://scoop.201704.xyz/<原url>`，所以 `http://127.0.0.1` 的下载会被改写、
> 报 `URL ... is not valid`。
>
> 脚本会自动检测这个补丁：检测到就改为**预热 Scoop 缓存**，继续验证
> hash 校验、解压、链接这几步。输出会提示 "Partial pass"。
>
> **不要把 `url_proxy` 设成 `none`。** 这个 fork 里 `none` 不是"关闭"开关，
> 它会被当成代理前缀拼到 URL 前面，变成 `none/https://...`，
> 结果是**所有下载和 `bucket add` 全部失败**（`protocol 'none/https' is not supported`）。
>
> 正确做法二选一：
> ```powershell
> scoop config url_proxy https://gh-proxy.com   # 用一个真实可用的代理前缀
> scoop config rm url_proxy                      # 删掉，回落到内置默认值
> ```

想单独复现这个坑、确认兜底真的有效：

```powershell
.\scripts\test-bucket-fallback.ps1
```

它先用当前 `url_proxy` 跑一次 `scoop bucket add`（预期失败），再用 `git clone` 兜底，
最后确认 `scoop bucket list` 认得出、`company/7zip` 能解析。同样不联网、不碰你的 `D:\Scoop`。

### 第 3 步：真装一个包（需要能上 GitHub）

```powershell
scoop install company/7zip
```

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

也可以手动只加 bucket，不装基础软件：

```powershell
.\scripts\bootstrap.ps1 -Owner KUAZIJINE -Repo company-scoop -SkipBaseApps
```

**如果 `scoop bucket add` 报 `protocol 'none/https' is not supported`：**
`bootstrap.ps1` 会先把 `url_proxy` 从 `none` 改成 `-UrlProxy` 指定的值
（默认 `https://gh-proxy.com`）；仍然失败时会自动退化成手动 `git clone`
到 `$SCOOP\buckets\company`，效果等价。

手工处理的话，二选一：

```powershell
# 方式一：把 url_proxy 改成真实可用的前缀
scoop config url_proxy https://gh-proxy.com
scoop bucket add company https://github.com/KUAZIJINE/company-scoop.git

# 方式二：绕过 scoop，直接 clone（Scoop 会把它当成本地 bucket）
git clone https://github.com/KUAZIJINE/company-scoop.git "$env:SCOOP\buckets\company"
scoop bucket list    # 应能看到 company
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
| `protocol 'none/https' is not supported` | `url_proxy` 被设成了 `none`，`none` 不是关闭开关而是前缀 | `scoop config url_proxy https://gh-proxy.com` 或 `scoop config rm url_proxy` |
| `OpenSubKey ... registry access is not allowed` | 受限 shell 不能写 HKCU，Scoop 加 PATH 时失败 | 普通 PowerShell 里跑；不影响包本身 |
| `No credentials are available in the security package` | 系统代理/WPAD 拦截了 localhost | 设 `$env:NO_PROXY="127.0.0.1,localhost"` |
| 脚本中文变乱码、语法报错 | PowerShell 5.1 读无 BOM UTF-8 | 脚本只写 ASCII 注释 |
| manifest 首字节是 BOM | `Set-Content -Encoding UTF8` 会加 BOM | 用 `UTF8Encoding($false)` |
| 校验器报 `missing fields: url, hash` | manifest 用了 `architecture` 结构 | 已修：校验器同时支持扁平与 architecture 两种写法 |

## 待补

- [ ] 把仓库推到 `KUAZIJINE/company-scoop` 并跑一次 CI
- [ ] 迁到公司 Gitea 时填真实地址
- [ ] 首批公司内部软件清单与负责人
- [ ] 确认研发电脑能否访问公网（决定是否需要 Scoop 镜像）

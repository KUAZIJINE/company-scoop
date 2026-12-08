---
name: company-scoop
description: 公司内部 Scoop bucket（company）的查询、安装、更新与发布。当用户要装公司软件、查公司软件清单、更新公司软件、或把新软件发布到公司 bucket 时使用。
---

# company-scoop

公司研发内部 Scoop 软件源的使用与维护。

## 基本事实

- Scoop 使用**官方版本**，不 fork、不改内核。
- 判断当前 Scoop 是不是镜像 fork：`Select-String -Path "$env:SCOOP\apps\scoop\current\lib\core.ps1" -Pattern "function Url_Proxy"`，有命中就是 fork。
- 中文镜像 fork（`gitee.com/scoop-installer/Scoop`）的 `master` 分支会把下载 URL 改写成 `https://scoop.201704.xyz/<原url>`；它的 `archive` 分支是**官方原版拷贝**，切过去就没有这个代理。
- 公司软件放在私有 bucket，别名 `company`。
- 安装包不放 Git，放 Release 或内网制品库。
- 当前实验仓库：`https://github.com/KUAZIJINE/company-scoop`（迁公司时换成 Gitea）。

## 查询

```powershell
scoop search company/
```

或读本地 bucket：

```powershell
Get-ChildItem "$env:SCOOP\buckets\company\bucket" -Filter *.json
```

## 安装

```powershell
scoop install company/<包名>
```

装之前先确认：

1. 包名在 bucket 中存在；
2. 安装包 URL 是 http(s)；
3. manifest 有 sha256，不是 `skip`。

## 更新

```powershell
scoop update company/<包名>
scoop update *        # 全部更新
```

## 发布新软件

1. 安装包上传到 Release 或内网制品库，拿到 http(s) 直链；
2. 在 company-scoop 仓库执行：

```powershell
.\scripts\publish.ps1 -Path .\tool-1.2.3.zip -Name tool -Version 1.2.3 -Bin tool.exe -ArtifactUrl <直链>
```

3. 开 PR，Review 后合并。

## 常见问题

| 现象 | 处理 |
|---|---|
| `Couldn't find manifest for 'xxx'` | 包名错或 bucket 未添加，先 `scoop bucket list` |
| `hash check failed` | 安装包被替换或 hash 填错，重新算 SHA256 |
| `403` / `404` 下载失败 | 制品库权限或 URL 过期；私有仓库需只读凭据 |
| `bucket add` 失败 | 需要 git 与仓库只读权限；先 `scoop install git` |
| 公司网络不能上公网 | bootstrap 用 `-ScoopInstallUrl` 指向内网 Scoop 安装脚本 |
| `protocol 'none/https' is not supported` | 镜像 fork 的 `url_proxy=none` 被当前缀；设成 `https://gh-proxy.com` 或切 `archive` 分支 |
| `Failed to query 'https://scoop.201704.xyz/'` | `url_proxy` 已删，fork 回落内置代理并弹浏览器认证；切 `archive` 分支 |
| `URL http://127.0.0.1/... is not valid` | fork 的 `Url_Proxy` 改写了本地 URL；用 `test-local.ps1` 的缓存预热，或切 `archive` |
| 校验报 `missing fields: url, hash` | manifest 用了 `architecture` 结构，校验器已支持 |

## 禁止

- 不使用 `hash: skip`。
- 不把 token、密码写进 manifest 或脚本。
- 不直接 push main，一律 PR。
- 不通过本 bucket 分发驱动、EDR、系统级组件。
- 不 clone 或修改 Scoop 本体。

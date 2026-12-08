# 公司软件目录

> 周会/新人看这张表。新增软件请走 `publish.ps1` 并更新本文件。

## 使用方式

```powershell
scoop search company/
scoop install company/<包名>
```

## 清单

| 软件 | 包名 | 用途 | 版本 | 来源 |
|---|---|---|---|---|
| 7-Zip | 7zip | 压缩解压，多格式 | 26.06 | 官方 GitHub Release |
| Git for Windows | git | 版本控制，含 Git Bash | 2.56.1.2 | 官方 GitHub Release |
| LocalSend | localsend | 局域网传文件，跨平台 | 1.19.0 | 官方 GitHub Release |

三个包都来自上游官方 Release，hash 取自上游 manifest，可直接安装：

```powershell
scoop install company/7zip
scoop install company/git
scoop install company/localsend
```

## 为什么先用这三个做实验

- 都是免安装/绿色包，Scoop 处理方式简单，能覆盖 msi、7z.exe 自解压、zip 三种形态；
- 都是公网 GitHub Release，先验证"取包 → 校验 → 解压 → 链接"整条链路；
- 换成公司内网软件时，只需把 `url` 换成内网直链、`hash` 重算。

## 新增软件检查项

- [ ] 安装包已放制品库，URL 可直接下载（或凭只读账号）
- [ ] manifest 已填真实 `sha256`
- [ ] 包名小写短横线，与文件名一致
- [ ] 已在干净机器上 `scoop install` 验证一次
- [ ] 已在本表登记

## 验证这套流程

```powershell
.\scripts\smoke.ps1        # 不联网，验证 bucket 能被 Scoop 识别
.\scripts\test-local.ps1   # 端到端装一个测试包再卸载
```

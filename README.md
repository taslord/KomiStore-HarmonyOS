# Komi Store 鸿蒙版（Komi Store for HarmonyOS）

基于开源项目 [Komi Store](https://github.com/komi-store/komi-store)（Apache-2.0）移植的 **HarmonyOS 7（API 26）** 原生应用，使用 ArkTS + ArkUI 编写，**无任何第三方依赖**。

原版 Komi Store 面向 Android / 桌面端，负责「发现 + 安装 + 更新」。HarmonyOS 不允许第三方应用静默安装其他应用，因此鸿蒙版聚焦于「搜索 + 下载 + 导出」：在手机上浏览 GitHub 上的开源软件仓库与 Release 资源，借助多条镜像加速线路把安装包稳定下载到本地，并可导出到「文件」交由系统安装或分享。

## 功能特性

- **搜索**：关键词搜索 GitHub 仓库，支持最佳匹配 / 最多星标 / 最近更新 / 最新发布排序，支持翻页与搜索历史
- **仓库详情**：仓库信息、Star / Fork 数、语言、协议、Release 列表、每个可下载资源的大小与 SHA-256 摘要，以及支持**自动中文翻译**的 README 页面（基于 MyMemory 免费翻译接口，可一键切回原文）
- **下载管理**：实时进度、速度、当前使用线路；支持取消 / 继续 / 重试 / 删除（同时真实删除沙箱内已下载文件）/ 导出到「文件」；下载记录持久化保存，重启应用后任务与进度仍在，完成后自动校验 SHA-256
- **下载镜像加速**：
  - 内置多条 GitHub 加速线路（gh-proxy.com、gh-proxy.org、ghproxy.net、ghfast.top、github.moeyy.xyz、ghps.cc、kkgithub.com、bgithub.xyz 等）以及「直连 GitHub」
  - **启动自动测速**：应用启动时在后台对全部线路做连通性与延迟/速度测试，按「可用优先、延迟从低到高」排序，测速结果直接用于下载选线面板
  - **点击下载时选线**：点击下载后弹出选线面板，展示每条线路的延迟（沿用启动测速结果）、可用状态与实测速度；可直接指定本次下载使用的线路，也可在面板里点击「重新测速」后再选
  - **下载中「测速换线」**：下载过程中可随时打开同一面板重新测速并切换线路，确认后立即中止旧线路请求并从已下载的断点继续，**严格使用你选择的线路**
  - **自动选线模式与手动选线联动**：在选线面板手动点选某条具体线路后，设置里的「自动选线模式」自动关闭并把该线路设为指定线路；选「自动选择线路」则重新开启自动选线模式
  - **自动模式**：按测速排名依次尝试，某条线路失败（超时无响应、错误码、空文件、SHA-256 不匹配）才自动换下一条；**指定线路模式**严格只使用所选线路，失败即停止并保留进度，不会偷换线路
  - **自定义代理**：每行一条，支持 `{url}`（完整下载地址）与 `{ghpath}`（去掉 `https://github.com/` 的路径）占位符
  - 下载完成后用系统 SHA-256 对 Release 资产摘要做端到端校验
- **新下载引擎**：多线程分段下载（Range 请求，最多 3 个连接并行）+ **断点续传**（分片保存在沙箱 `.parts` 目录，切换线路 / 失败重试 / 重启应用后都从已下载字节继续）+ 分片合并与 SHA-256 校验
- **设置**：自动选线模式开关、启停镜像加速、线路测速与管理、自定义代理、缓存与沙箱下载文件占用查看及一键清理

## 界面结构

底部三个标签页：**搜索 / 下载 / 设置**，另有仓库详情页、README 标签页与下载选线面板。应用全面适配 HarmonyOS 7 真机状态栏与安全区，底部标签栏不会被手势条或屏幕圆角遮挡。

## 目录结构

```
KomiStore-HarmonyOS/
├── AppScope/                        应用级配置与图标
├── entry/src/main/ets/
│   ├── entryability/EntryAbility.ets
│   ├── pages/Index.ets              页面容器与状态管理
│   ├── model/Models.ets             数据模型与格式化工具
│   ├── service/
│   │   ├── Http.ets                 系统 Network Kit 封装
│   │   ├── Api.ets                  开源后端接口
│   │   ├── Mirrors.ets              镜像线路定义、测速、改写与排序
│   │   ├── Translator.ets           README 自动中文翻译（MyMemory）
│   │   ├── SettingsStore.ets        设置持久化
│   │   └── DownloadManager.ets      下载队列、分段续传、线路切换、SHA-256 校验
│   └── view/                        搜索 / 详情 / README / 下载 / 设置 / 选线面板 视图
├── build-profile.json5              compileSdkVersion 26.0.1，targetSdkVersion 26.0.1
└── hvigor/hvigor-config.json5       modelVersion 26.0.0
```

## 环境要求

- DevEco Studio 26.0.0 及以上（内置 HarmonyOS 7 / API 26 SDK）
- 设备：HarmonyOS 7.0 手机 / 平板，或 API 26 模拟器

## 构建

1. 用 DevEco Studio 打开本目录
2. 在 `File > Project Structure > Signing Configs` 中勾选 `Automatically generate signature`（仓库不包含任何签名证书或口令，需要在本机生成自己的调试签名）
3. Sync 完成后运行 `entry` 模块，或 `Build > Build Hap(s)/APP(s) > Build Hap(s)`

## 说明

- 应用数据来自 Komi 开源后端的公开只读接口 `https://api.github-store.org/v1`，无需登录。
- README 翻译使用 MyMemory 公开接口，需要联网；翻译失败时可随时切回英文原文。
- 下载的安装包仅保存到本应用沙箱，需要安装时请通过「导出」保存到系统「文件」再由系统安装。本应用不会也无法静默安装其他应用。
- 本工程为社区移植，与 Komi Store 原作者无关；原项目版权与许可见 `LICENSE` 与 `NOTICE`。

## 许可

[Apache License 2.0](LICENSE)

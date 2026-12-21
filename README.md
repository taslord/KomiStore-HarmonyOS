# Komi 下载（Komi Store 鸿蒙版）

基于开源项目 [Komi Store](https://github.com/komi-store/komi-store)（Apache-2.0）移植的 **HarmonyOS 7（API 26）** 原生应用，使用 ArkTS + ArkUI 编写，**无任何第三方依赖**。

原版 Komi Store 面向 Android / 桌面端，负责「发现 + 安装 + 更新」。HarmonyOS 不允许第三方应用静默安装其他应用，因此鸿蒙版定位为 **GitHub 资源搜索与文件下载工具**，聚焦「搜索 + 下载 + 导出」：在手机上浏览 GitHub 上的开源软件仓库与 Release 资源，借助多条镜像加速线路把文件稳定下载到本地，并可导出到「文件」交由用户自行处理。**本应用不提供应用市场、应用分发或静默安装服务。**

## 功能特性

- **搜索**：优先使用 **GitHub 官方 Search API** 搜索仓库（结果远多于第三方索引，页面直接显示「GitHub 共找到 N 个仓库」），支持最佳匹配 / 最多星标 / 最近更新 / 最新发布排序，支持滚动加载更多与翻页；搜索框内置「✕」清除按钮，点击后立即清空关键词并自动聚焦弹出键盘；点击「搜索」按钮或键盘搜索键开始搜索时会自动收起手机键盘；官方接口限流或异常时自动回退到 Komi 开源后端
- **仓库详情**：仓库信息、Star / Fork 数量、语言、协议、Release 列表、每个可下载资源的大小与 SHA-256 摘要，以及**还原 GitHub 排版的 README 页面**（保留标题层级、表格、可点击链接、图片与徽章、代码块、引用、折叠块、任务列表等格式；使用内置 `markdown-it` + `DOMPurify` 本地渲染并用 GitHub 暗色样式展示，README 里的普通链接会**在软件内网页中打开**，安装包 / 压缩包 / Release 资源等下载链接会**直接弹出下载选线面板走代理线路下载**，只有「系统浏览器」按钮才交给系统浏览器；同时支持**自动中文翻译**，完全本地离线：内置 ECDICT 精简英汉词库与常用 README 短语表，不联网、无频率与额度限制，翻译时保留 Markdown 链接/图片/HTML 标签，可一键切回原文）
- **Star / Fork / Watch 订阅（需登录 GitHub）**：
  - 仓库详情页提供 `☆ Star`、`⑂ Fork`、`◉ Watch` 三个按钮，实时显示当前账号是否已 Star / 已 Fork / 已订阅
  - Star：点一下 Star，再点取消 Star
  - Watch：订阅（Watching）仓库动态，再点取消订阅
  - Fork：把仓库 Fork 到自己的 GitHub 账号，并显示 Fork 后的仓库名
  - 未登录时点任意按钮会直接弹出 GitHub 网页登录面板，登录成功后自动继续执行刚才的操作
- **GitHub 网页登录**：底栏「我的」页面或设置页均可发起登录。采用 GitHub 官方 OAuth Device Flow：页面显示一次性验证码并自动复制，点按钮打开 `https://github.com/login/device`，粘贴验证码授权后应用自动轮询完成登录；不需要手动创建或粘贴 Token。登录令牌仅保存在本机应用沙箱，可随时退出登录清除；登录后搜索接口限额也会提高
- **「我的」页面**：底栏新增「我的」标签页。未登录时提供 GitHub 网页登录入口；登录后显示头像与账号名，并可切换查看自己 **Star 的仓库**（支持加载更多）与 **Fork 的仓库**，每个仓库卡片都能直接进入详情页；在详情页 Star / Fork 后回到「我的」会自动刷新
- **下载管理**：实时进度、速度、当前使用线路；支持取消 / 继续 / 重试 / 删除（同时真实删除沙箱内已下载文件）/ 导出到「文件」；下载记录持久化保存，重启应用后任务与进度仍在，完成后自动校验 SHA-256
- **网络连接优化**：API 域名优先使用公共 DNS（223.5.5.5 / 119.29.29.29）解析，避免本地 DNS 把 GitHub 解析到不可达节点；失败时自动回退系统 DNS。搜索时同时并发请求 GitHub 官方接口与 Komi 后端，官方 2.2 秒内返回就用官方完整结果，否则立即用后端兜底（不再干等 25 秒）；仓库详情页的 Release 列表与 README 并行加载；启动测速延后到首屏渲染后 1.2 秒再执行，避免和第一次搜索抢带宽
- **下载镜像加速**：
  - 内置 4 条实测可正常下载 GitHub Release 资源的加速线路（github-proxy.lixxing.top、gitproxy.127731.xyz、gh.dpik.top、gh.monlor.com）以及「直连 GitHub」
  - **启动自动测速**：应用启动时在后台对全部线路做连通性与延迟/速度测试（读取真实 Release 文件开头 32 KB，仅内存不落盘），按「可用优先、延迟从低到高」排序，测速结果直接用于下载选线面板
  - **点击下载时选线（每条线路独立下载按钮）**：点击任意资源的「下载」后弹出选线面板，线路按延时从低到高排序、不可用线路排在底部；每条线路右侧都有自己的「下载」按钮；点击某条线路的按钮时会**用本次要下载的真实文件地址对这条线路现场测速**（带 Range 读取文件开头 32 KB，能识别返回 HTML 错误页的假代理），测速通过才真正开始下载，不可用则提示无法下载并让你换一条线路。「自动选择线路」保持原有自动模式逻辑不变；开始下载后自动跳转到下载页看实时速度，侧滑/返回键可回到刚才的仓库详情页
  - **下载中「测速换线」**：下载过程中可随时打开同一面板重新测速并切换线路，每条线路的按钮变为「换用」；测速通过后立即中止旧线路请求并从已下载的断点继续，**严格使用你选择的线路**
  - **稳定的真实下载引擎**：先按本次真实文件地址测速通过才开始下载；下载时每次只请求 1MB 的 Range 小块，收到数据立即写入分片文件并实时刷新进度与速度，代理中途断线会自动从已写入的字节处续传重试（最多 8 次），不再出现「测速有速度、下载页却一直 0% 后报 2300028 超时」的问题；直连 GitHub 支持 3 段并发，第三方代理默认单连接更稳；下载完成后用 SHA-256 校验并自动合并、清理临时分片
  - **在线线路订阅**：软件会定期（或手动在设置页点「从网络更新线路」）从 GitHub 仓库里的 `mirrors.json` 拉取最新可用线路并合并进线路列表，线路失效时只需更新 `mirrors.json` 即可，无需重装软件；离线时使用上次缓存与内置线路
  - **自动选线模式与手动选线联动**：在选线面板手动点选某条具体线路后，设置里的「自动选线模式」自动关闭并把该线路设为指定线路；选「自动选择线路」则重新开启自动选线模式
  - **自动模式**：按测速排名依次尝试，某条线路失败（超时无响应、错误码、空文件、SHA-256 不匹配）才自动换下一条；**指定线路模式**严格只使用所选线路，失败即停止并保留进度，不会偷换线路
  - **自定义代理**：每行一条，支持 `{url}`（完整下载地址）与 `{ghpath}`（去掉 `https://github.com/` 的路径）占位符
  - 下载完成后用系统 SHA-256 对 Release 资产摘要做端到端校验
- **新下载引擎**：多线程分段下载（Range 请求，最多 3 个连接并行）+ **断点续传**（分片保存在沙箱 `.parts` 目录，切换线路 / 失败重试 / 重启应用后都从已下载字节继续）+ 分片合并与 SHA-256 校验
- **设置**：GitHub 账号登录/退出、自动选线模式开关、启停镜像加速、线路测速与管理、自定义代理、隐私政策与开源许可查看、清除本机全部数据、撤回隐私同意
- **隐私与合规**：首次启动先展示隐私与权限说明，用户点击「同意并继续」前不初始化任何联网、登录、下载或翻译服务；「设置 → 隐私与合规」可随时查看隐私政策与开源许可、清除本机全部数据或撤回同意；完整政策见 [PRIVACY.md](PRIVACY.md) 与 `docs/privacy.html`

## 界面结构

底部四个标签页：**搜索 / 下载 / 设置 / 我的**，另有仓库详情页、README 标签页、应用内网页浏览页（打开 README 里的普通链接）、下载选线面板、GitHub 网页登录面板、首次启动隐私弹窗，以及本地隐私政策 / 开源许可查看页。应用全面适配 HarmonyOS 7 真机状态栏与安全区，底部标签栏不会被手势条或屏幕圆角遮挡。

## 目录结构

```
KomiStore-HarmonyOS/
├── AppScope/                        应用级配置与图标
├── entry/src/main/ets/
│   ├── entryability/EntryAbility.ets
│   ├── pages/Index.ets              页面容器与状态管理
│   ├── model/Models.ets             数据模型与格式化工具
│   ├── service/
│   │   ├── Http.ets                 系统 Network Kit 封装（支持自定义方法/请求头/请求体）
│   │   ├── Api.ets                  搜索（GitHub 官方优先 + Komi 后端兜底）、Release、README
│   │   ├── GitHub.ets               GitHub REST API：搜索、Star/Fork/Watch、用户信息、我的 Star/Fork、OAuth 设备码
│   │   ├── GitHubAuth.ets           GitHub 网页登录状态与令牌本机持久化
│   │   ├── Mirrors.ets              镜像线路定义、在线/自定义线路合并、测速与排序
│   │   ├── MirrorFeed.ets           在线线路订阅（从仓库 mirrors.json 拉取并缓存）
│   │   ├── Translator.ets           README 本地离线中文翻译（内置词库 + 短语表，不联网）
│   │   ├── SettingsStore.ets        设置持久化
│   │   ├── PrivacyStore.ets         隐私政策同意状态本机持久化
│   │   └── DownloadManager.ets      下载队列、分段续传、线路切换、SHA-256 校验、一键清除
│   ├── view/                        搜索 / 详情 / README / 下载 / 设置 / 我的 / 选线面板 / GitHub 登录面板 / 隐私弹窗 / 本地文档页
│   └── resources/rawfile/           dict_en_zh.txt 离线词库；readme.html + markdown-it.min.js + purify.min.js 本地 README 渲染；privacy.html、licenses.html 离线隐私政策与开源许可
├── docs/                            privacy.html、licenses.html（用于 GitHub Pages 提供隐私政策网址）
├── PRIVACY.md                       隐私政策（Markdown 版本）
├── THIRD_PARTY_LICENSES.md          第三方开源组件许可说明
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
4. **应用市场上架**：请在 AppGallery Connect 创建应用（包名 `app.komistore.harmony`），申请发布证书与发布 Profile，在 DevEco Studio 配置发布签名后构建 `Build > Build APP(s)/Hap(s) > Build APP(s)` 生成发布签名的 `.app` 包再上传；调试签名 HAP 仅用于真机自测，不能提交审核。

## GitHub 登录说明

1. 打开底栏「我的」页面点「GitHub 网页登录」（或在「设置 → GitHub 账号」、仓库详情页点 Star / Fork / Watch）
2. 面板会显示一次性验证码（如 `AB12-CD34`）并自动复制到剪贴板
3. 点「复制验证码并打开 GitHub 登录页」，在打开的 GitHub 网页里粘贴验证码并点 Authorize 授权
4. 回到应用，面板会自动检测到授权完成并登录账号，无需手动填写 Token

> 登录使用 GitHub 官方 OAuth Device Flow（Komi Store 自己的 OAuth App，启用 Device Flow，无 client secret），权限范围为 `repo` 与 `read:user`。登录令牌仅保存在本机应用沙箱的 Preferences 中，不会上传到任何第三方服务器；退出登录即清除。

## 说明

- 搜索与 Star / Fork / Watch 使用 GitHub 官方 REST API `https://api.github.com`；Release 资源列表与 README 来自 Komi 开源后端 `https://api.github-store.org/v1`（公开只读接口，无需登录）。
- README 排版由内置的本地 `markdown-it` 与 `DOMPurify` 渲染，不加载任何远程脚本和在线样式；GitHub 仓库里的相对路径图片会依次尝试 `gh-proxy.org`、`gh.monlor.com` 加速，失败后回退直连，其它域名图片保持原地址。
- README（以及应用内网页里）的普通链接会打开在软件内的网页浏览页（顶部有「关闭」「系统浏览器」按钮）；识别为安装包、压缩包、Release 资源、raw 文件等下载地址的链接不会在网页里跳转，而是直接弹出下载选线面板，选好线路后用代理线路下载到本机。
- README 翻译完全在本地离线完成：应用内置约 1.7 万条精简英汉词库（来源于 [skywind3000/ECDICT](https://github.com/skywind3000/ECDICT)，MIT 协议）与常用 README 短语表，不发起网络请求，可随时切回英文原文；未收录的技术名词会保留英文原文。
- 下载的安装包仅保存到本应用沙箱，需要安装时请通过「导出」保存到系统「文件」再由系统安装。本应用不会也无法静默安装其他应用。
- 本工程为社区移植，与 Komi Store 原作者无关；原项目版权与许可见 `LICENSE` 与 `NOTICE`。

## 隐私与合规

- 首次启动会先展示「隐私与权限说明」，用户点击「同意并继续」之前，应用不会初始化网络、GitHub 登录、下载、线路测速或 README 翻译服务；点击「不同意并退出」会直接退出应用。
- 应用仅申请 `ohos.permission.INTERNET`（访问网络）与 `ohos.permission.GET_NETWORK_INFO`（读取网络状态）两项系统权限，不申请通讯录、位置、相机、麦克风、存储等权限，不集成广告或统计 SDK。
- 隐私政策网页地址：`https://taslord.github.io/KomiStore-HarmonyOS/privacy.html`（备用：`https://github.com/taslord/KomiStore-HarmonyOS/blob/main/PRIVACY.md`）；应用内可在首次启动弹窗或「设置 → 隐私与合规」离线查看。
- 用户可在「设置 → 隐私与合规」查看隐私政策与开源许可、清除本机全部数据（下载文件与记录、GitHub 登录状态、设置、线路缓存）或撤回隐私同意并退出。
- 第三方开源组件许可说明见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)，应用内「设置 → 隐私与合规 → 查看开源许可」也可离线查看。

## 许可

[Apache License 2.0](LICENSE)
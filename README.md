<div align="center">

# 校园日程 · Campus Hub

**面向中南民族大学（SCUEC）的纯本地、无后台、无广告校园日常聚合工具**

集离线校园课表、中南民大校园一卡通、快递取件码中心与自定义通透外观于一体，所有个人数据仅加密保存在本机。

[![CI](https://github.com/LinQi-QAQ/campus_hub/actions/workflows/ci.yml/badge.svg)](https://github.com/LinQi-QAQ/campus_hub/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/LinQi-QAQ/campus_hub?color=1F7A5A)](https://github.com/LinQi-QAQ/campus_hub/releases)
[![School](https://img.shields.io/badge/SCUEC-中南民族大学-1F7A5A)](#项目简介)
[![Flutter](https://img.shields.io/badge/Flutter-3.50+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.14+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS%20(Beta)-34D399)](#自行构建指南)
[![License: MIT](https://img.shields.io/badge/License-MIT-0F766E.svg)](./LICENSE)

[核心特性](#核心特性) · [界面预览](#界面预览) · [下载安装](#下载安装) · [自行构建指南](#自行构建指南) · [隐私与免责声明](#隐私与免责声明) · [路线图](#路线图)

</div>

---

## 项目简介

**校园日程（Campus Hub）** 是一款围绕**中南民族大学（SCUEC）**同学日常高频场景打造的开源效率应用，基于 Flutter 与 Material 3 构建（当前优先打磨 Android 体验，同时保留 iOS 工程）。

与常见依赖第三方服务器、内嵌开屏广告或频繁外跳小程序的校园工具不同，本项目坚持 **Offline-First（离线优先）与零外跳应用内闭环**：课表查看、一卡通同步与南/北区各驿站快递取件码核销均在应用内直接完成，不经过任何第三方中转服务器。

> **通用性说明**：虽然默认服务地址针对中南民族大学预置，但离线课表（正方教务 / WakeUp / ICS / CSV / JSON 导入）、快递取件码中心与可自定义 URL 的一卡通模块在其他高校同样可直接使用。

---

## 界面预览

> 以下均为 Android 真机实拍截图。

| 今日首页与一卡通 | 周课表视图 | 软件内动态身份码 |
| :---: | :---: | :---: |
| ![今日首页与一卡通](./docs/images/real-home.jpg) | ![周课表视图](./docs/images/real-week.jpg) | ![软件内动态身份码](./docs/images/real-identity.jpg) |

---

## 核心特性

### 1. 离线校园课表与多源导入
- **自由学期配置**：支持选择**任意日期**作为开学日（自动推算自然周与开学前倒计时）、自定义总周数、每日节次作息与周末显示开关。
- **高效周课表交互**：顶部悬浮周次胶囊支持上一周 / 下一周 / 回到本周与整学期快速跳周；支持左右滑屏切周、今日列高亮、当前时间线指示与课程增删改。
- **今日时间轴首页**：基于设备本地时间展示当日课程、正在上课 / 下节倒计时及校园服务卡片。
- **通用课表导入与班级分享**：
  - 支持导入**正方教务导出、WakeUp 课程表、ICS（`.ics`）、CSV、JSON / NDJSON** 等格式，并提供可视化字段映射；
  - ICS 导入按中国标准时间（UTC+8）映射教学周与节次，支持单双周重复、按天重复、例外日期与改期事件；
  - 支持生成**班级课表口令**一键分享给同班同学，以及导出/恢复**完整备份（JSON）**。

### 2. 中南民大校园一卡通（应用内闭环）
- 默认预置中南民族大学校园一卡通地址（`https://ykt.scuec.edu.cn`，亦可在设置中自定义网址）；
- 首页直显 `卡余额`、`过渡余额` 与 `合计` 金额及低额提醒（按总余额判断），支持手动编辑；
- 支持开启应用启动与切回前台静默自动刷新（可在设置中关闭），也可点击进入内置 WebView 直连学校一卡通页面同步，无需跳转外部浏览器。

### 3. 快递取件码中心与菜鸟动态身份码（纯本地解析）
- **三种录入方式**：手动添加、主动点击粘贴剪贴板识别、或授权 Android 通知监听（`NotificationListenerService`）自动提取取件通知（支持短信及菜鸟/淘宝/拼多多/京东/顺丰/丰巢等白名单应用）。
- **软件内原生展示菜鸟动态身份码**：点击首页或快递中心 **「显示身份码」**，可在软件内直接以纯白高对比度扫码卡片实时展示动态身份码（自动提亮屏幕、同屏一键核销待取件及撤销）；未登录或需授权时自动切至内置交互网页，完成后自动切回原生卡片；动态码与条码图片仅在内存中实时同步，绝不落盘。
- **动态驿站聚合与核销**：不硬编码固定站点，自动识别校内外各快递驿站/快递柜名称，支持关键词搜索、驿站别名合并、大字号取件核销与误触撤销。
- **严格白名单过滤**：Android 通知监听仅处理常见短信与快递应用白名单，自动忽略验证码、银行与社交聊天通知，并在保存前剔除链接与 11 位以上手机号等敏感片段。

### 4. 清新通透视觉与自定义外观
- **6 套内置主题色**：森系松绿、澎湃晴蓝、青瓷湖蓝、暖阳琥珀、绯红珊瑚、极简墨黑，均独立适配浅色 / 深色 / 跟随系统模式。
- **5 套内置背景预设 + 相册自定义壁纸**：内置「纯净 / 南湖晨雾 / 林荫暖阳 / 深海静夜 / 春樱微光」，支持通过系统图片选择器设置本机壁纸（PNG / JPEG / WebP），并实时调节背景模糊、明暗遮罩、卡片透明度与课程块透明度。
- **流畅性能设计**：仅在最底层背景执行单次模糊合成，滚动列表与课表网格零逐块 `BackdropFilter`，兼顾通透观感与高帧率顺滑度。

### 5. Android 原生桌面小组件（零新增权限）
- **双尺寸桌面小组件**：支持 **4×2「下节课与快递」** 与 **4×3「今日课表」**（5 行静态稳健布局，不新增任何后台权限或闹钟权限），自动适配系统浅色 / 深色模式与用户主题色。
- **14 天离线滚动快照**：应用启动、编辑或切回前台时自动写入未来 14 天纯展示课表快照与待取件数量，跨午夜不打开应用也可自动切至次日课表与「明日第一节」。
- **桌面直达与隐私控制**：小组件支持一键直达快递中心、菜鸟身份码及原生手动刷新；应用内提供 **「设置 → 桌面小组件」** 实时预览、一键添加到桌面与「显示待取快递数」隐私开关，严禁在桌面存储中写入取件码、身份码或一卡通隐私信息。

### 6. 考试日程与重要倒计时（支持中南民大教务按需同步）
- **首页卡片与独立开关**：首页今日课表下方展示近期未结束考试与倒计时，清晰呈现剩余天数、考试时间段、考场与座位号，可在 **「设置 → 软件基本设置」** 中独立开关显示。
- **四合一录入与智能去重合并**：
  - **内置教务网页按需同步**：默认预置中南民大教务系统（`ssfw.scuec.edu.cn`）与信息门户（`my.scuec.edu.cn`），复用本机统一身份认证登录态，登录页严格禁跑抓取脚本，识别到考场表格后弹出勾选预览框再去重合并导入（不做后台轮询，更省电）；
  - **多源导入与手动快选**：支持粘贴微信/QQ 通知文本自动识别、`.ics` 日历导入，以及手动添加「考试 / 倒计时」（支持直接从已有课表快选科目或套用四六级/放寒假等常用倒计时预设）。

---

## 隐私与免责声明

- **非官方开源项目**：本项目为学生个人发起的开源工具，与中南民族大学官方及各信息化部门无隶属或授权关系。
- **零后端 · 零中转 · 零广告**：项目不含任何自建后端、统计上报 SDK 或广告模块；内置一卡通 WebView 仅在你的手机本地直接访问学校官方站点，账号凭据从不离开本机。
- **本地强加密存储**：课表、作息、外观偏好、一卡通快照与快递记录均使用 **AES-256-GCM** 加密存储于应用私有目录，加密密钥由系统安全存储（`flutter_secure_storage`）保管。
- **最小权限原则**：Android 清单仅声明 `INTERNET` 权限并关闭系统云备份（`android:allowBackup="false"`），**不申请**相机、读取短信（`READ_SMS`）、相册全局读写或读取已安装应用列表等高敏权限。

---

## 下载安装

前往 [GitHub Releases](https://github.com/LinQi-QAQ/campus_hub/releases/latest) 直接下载精简后的正式签名安装包：

| 安装包 | 适用设备 | 说明 |
| :--- | :--- | :--- |
| **`campus_hub-v1.2.1-arm64-v8a.apk`** | **绝大多数现代 Android 手机（64 位 ARM）** | **推荐首选**：开启 R8 压缩与按架构拆包，体积最精简 |
| `campus_hub-v1.2.1-armeabi-v7a.apk` | 老款 32 位 ARM Android 手机 | 仅当 64 位包提示无法安装时使用 |
| `SHA256SUMS.txt` | 所有用户 | 安装前可用以核对 APK 完整 SHA-256 校验值 |

> **升级提示**：已安装 `v1.0.0` 及以上正式版的用户可直接下载新版安装包覆盖升级（保留全部本地数据）。若手机上安装的是源码自编译的 Debug 测试版，请先在应用内「设置 → 备份与恢复」导出备份、卸载调试版后再安装正式版。

---

## 自行构建指南

除直接下载 [GitHub Releases](https://github.com/LinQi-QAQ/campus_hub/releases) 的精简正式包外，也支持从源码本地编译安装，全程无需额外配置私有密钥或后端环境变量。

### 环境要求

| 工具 | 推荐版本 | 说明 |
| :--- | :--- | :--- |
| **Flutter SDK** | `>= 3.50.1`（Dart `^3.14.0`） | 与 `pubspec.yaml` 环境约束一致 |
| **JDK** | OpenJDK 17 或 21 | Android Gradle 编译目标为 Java 17 |
| **Android SDK** | 最新 Platform-Tools & Build-Tools | Android 编译打包必需 |
| **Xcode** | 最新稳定版（仅 macOS） | 仅编译 iOS 时需要 |

### 1. 克隆仓库并拉取依赖

```bash
git clone https://github.com/LinQi-QAQ/campus_hub.git
cd campus_hub
flutter pub get
```

### 2. 静态检查与自动化测试（可选）

```bash
flutter analyze
flutter test --concurrency=1
```

> 提示：在 Windows 或虚拟内存偏紧的设备上，建议加上 `--concurrency=1` 顺序执行测试，避免多进程并发占满内存。

### 3. 构建 Android 安装包（APK）

**方式 A：构建按架构拆分的 Release 包（推荐日常真机安装，体积更小、运行更流畅）**

```bash
flutter build apk --release --split-per-abi
```

主流 64 位 Android 手机请安装以下产物：
`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`

**方式 B：构建 Debug 包（开发调试 / 快速验证）**

```bash
flutter build apk --debug
```

产物路径：`build/app/outputs/flutter-apk/app-debug.apk`

> **关于签名**：为方便同学直接从源码自行构建，当前 [`android/app/build.gradle.kts`](./android/app/build.gradle.kts) 的 `release` 构建默认复用本地调试签名。如需对外发布正式签名包，请自行创建签名密钥并在本地配置 `key.properties`（已在 `.gitignore` 忽略，请勿提交密钥文件）。

### 4. 安装到 Android 手机

打开手机「开发者选项 → USB 调试」并连接电脑后执行：

```bash
# 使用 adb 覆盖安装 Release ARM64 包
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk

# 或直接连接真机运行
flutter run
```

### 5. 运行 iOS（macOS）

```bash
flutter run -d ios
```

---

## 项目结构

```text
campus_hub/
├── lib/
│   ├── main.dart                  # 应用入口、主题注入与底部三栏框架
│   ├── core/                      # AES-GCM 存储、外观偏好、通用视觉组件、壁纸管理与开源元数据
│   └── features/
│       ├── home/                  # 今日首页、上下课倒计时与今日时间轴
│       ├── schedule/              # 周课表视图、多源导入、ICS 解析、班级分享与备份
│       ├── exams/                 # 考试日程、重要倒计时、教务网页按需同步与文本/ICS 导入
│       ├── campus_card/           # 校园一卡通首页卡片与内置 WebView 同步
│       ├── parcels/               # 快递取件码解析、Android 通知桥接与驿站核销中心
│       └── settings/              # 学期作息、外观主题、导入备份与关于页
├── android/                       # Android 工程与本地通知监听服务（Kotlin）
├── ios/                           # iOS 工程
├── test/                          # 单元测试与 Widget 组件测试
├── DESIGN.md                      # 视觉设计规范与 Design Tokens
└── LICENSE                        # MIT 开源协议
```

---

## 路线图

- [x] 离线校园课表（任意开学日、悬浮周次快选、今日时间轴）
- [x] 多源课表导入（正方 / WakeUp / ICS / CSV / JSON / 字段映射）与班级口令分享
- [x] 中南民大校园一卡通内置 WebView 同步（卡余额 / 过渡余额 / 自动刷新）与离线卡面展示
- [x] 快递取件码本地中心（通知白名单解析 / 剪贴板识别 / 菜鸟动态身份码软件内原生展示 / 驿站核销）
- [x] 新版通透 UI、6 套主题色、「南湖晨雾」等背景预设与自定义相册壁纸
- [x] Android 原生桌面小组件（下节课 4×2 / 今日课表 4×3 / 快递与身份码快捷直达，`v1.1.0`）
- [x] 考试日程与重要倒计时（中南民大教务内置网页按需抓取 / 粘贴文本 / ICS 导入 / 手动快选，`v1.2.0`）
- [x] GitHub Actions 自动化测试与 Release APK 瘦身构建发布
- [ ] 校园常用倒计时工具（洗烘取衣本地提醒、校历考试/放假倒计时）
- [ ] 中南民大统一身份认证（`id.scuec.edu.cn`）与校外 WebVPN（`webvpn.scuec.edu.cn`）直连套件（一键导课表、查考场、查成绩绩点、查空教室）
- [ ] iOS 真机适配与体验优化

---

## 反馈与贡献

欢迎各位民大同学与开发者通过 [GitHub Issues](https://github.com/LinQi-QAQ/campus_hub/issues) 反馈 Bug、补充导出样例或提出新功能想法，也欢迎提交 Pull Request 共建。参与开发或报告安全问题前，请参阅 [`CONTRIBUTING.md`](./CONTRIBUTING.md) 与 [`SECURITY.md`](./SECURITY.md)。

---

## 开源协议

本项目基于 [MIT License](./LICENSE) 开源。

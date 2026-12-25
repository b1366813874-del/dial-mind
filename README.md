<div align="center">

<img src="assets/banner.png" alt="DialMind Banner" width="100%" />

# DialMind · 腕智

**Apple Watch 独立端 + iPhone 配套端的 AI API 语音对话客户端（零第三方依赖 · 原生 SwiftUI）**

**简体中文** | [English](README_EN.md)

[![CI](https://img.shields.io/github/actions/workflow/status/b1366813874-del/dial-mind/ci.yml?style=flat-square&label=CI)](https://github.com/b1366813874-del/dial-mind/actions/workflows/ci.yml)
![watchOS 10+](https://img.shields.io/badge/watchOS-10%2B-0ea5e9?style=flat-square)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-6366f1?style=flat-square)
![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-f97316?style=flat-square)
![Zero Third-Party Deps](https://img.shields.io/badge/Dependencies-Zero-10b981?style=flat-square)
[![License: MIT](https://img.shields.io/badge/License-MIT-f59e0b?style=flat-square)](LICENSE)

[核心特性](#核心特性) · [支持接口](#支持的-api-服务商) · [真机安装教程](#构建与真机安装指南) · [常见问题](#常见问题-faq)

</div>

---

**DialMind（腕智）** 是一款专为 **Apple Watch** 打造的原生 AI API 语音对话助手，采用 **iPhone 配套配置端 + Apple Watch 独立运行端** 的双端架构。你只需在 iPhone 上粘贴一次 API Key，即可通过 `WatchConnectivity` 加密同步至手表；手表端随后可通过 Wi-Fi 或蜂窝网络 **脱离手机直连 API**，支持语音听写提问、SSE 字节级防乱码流式回复、DeepSeek-R1 思考过程折叠展示以及语音朗读。

## 核心特性

- **零第三方依赖，纯原生 SwiftUI**：仅使用 Apple 系统框架（SwiftUI、Observation、Security、WatchConnectivity、AVFoundation、WatchKit），代码干净透明、无任何广告或第三方遥测。
- **字节级 SSE 流式解析**：自研 `SSEParser` 先按 `0x0A` 拆分字节流再进行 UTF-8 解码，彻底避免中文多字节字符跨网络分包时出现乱码，并原生支持 DeepSeek-R1 `reasoning_content` 折叠展示。
- **多协议与自定义端点**：同时内置 **OpenAI 兼容协议** 与 **Google Gemini 原生协议**；支持局域网 Ollama / LM Studio（自动放行本地地址无 API Key 请求）。
- **iPhone 轻松配置，手表自动同步**：iPhone 端支持 `SecureField` 粘贴 Key、一键模板、模型快捷切换、实时连通性延迟测试（ms）；通过 `WatchConnectivity` 同时走 `updateApplicationContext` + `sendMessage` 即时同步至手表。
- **手表端独立可用**：配置 `WKRunsIndependentlyOfCompanionApp = true`；即使未带手机，手表也可通过 Wi-Fi / 蜂窝网络直连 API，并提供手表端独立手动添加配置入口。
- **腕上交互优化**：原生 `TextFieldLink` 语音听写/手写/iPhone 联动输入、触觉反馈（`WKInterfaceDevice`）、快捷提示词开场白。
- **按句流式语音朗读（低延迟 TTS）**：开启自动朗读后，通过 `SentenceStreamSplitter` 在流式回复期间实时断句、清洗 Markdown，并由 `AVSpeechSynthesizer` 队列连续播报（`zh-CN` / `en-US` 自动识别，播完自动释放音频会话恢复后台音乐）。
- **watchOS 表盘复杂功能（WidgetKit）与 Deep Link**：新增零 App Groups 的静态 `DialMindWatchWidget` 扩展（支持圆形、边角、矩形、单行 4 种常用表盘尺寸），轻点表盘组件通过 `dialmind://ask` 一键回到对话并高亮语音提问按钮。
- **Siri、快捷指令与操作按钮（AppIntents）**：内置 `AskDialMindIntent`（直接由 Siri/快捷指令读取当前 API 配置并语音播报/返回回答）和 `OpenDialMindIntent`（一键打开并开启新对话，适合绑定 Apple Watch Ultra 操作按钮）。
- **本地钥匙串安全存储**：API Key 仅保存在设备 `Keychain`（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`），非敏感元数据与会话记录保存于沙盒 JSON。

---

## 系统架构

```mermaid
flowchart LR
    subgraph Core["Packages/DialMindCore（纯 Foundation，跨平台可测）"]
        M["Models & Templates"]
        E["EndpointBuilder"]
        S["SSEParser & Decoder"]
        SP["SentenceStreamSplitter"]
        C["SyncCodec & Helper"]
    end

    subgraph Shared["Shared（iOS / watchOS 共享）"]
        K["KeychainStore"]
        A["APIClient (URLSession)"]
        W["WatchSyncManager"]
        T["SpeechSpeaker (Queued TTS)"]
        I["DialMindIntents & Bridge"]
        ST["AppState (@Observable)"]
    end

    IOS["DialMind (iOS 配套端)<br/>粘贴 Key · 测试延迟 · 编辑预设"]
    WATCH["DialMindWatch (watchOS 独立端)<br/>语音提问 · 流式回复 · 朗读 · 触觉"]
    WIDGET["DialMindWatchWidget (WidgetKit)<br/>4 种表盘复杂功能 · dialmind://ask"]
    API["OpenAI / DeepSeek / Gemini / Ollama"]

    Core --> Shared
    Shared --> IOS
    Shared --> WATCH
    WIDGET -. "dialmind://ask" .-> WATCH
    IOS <-- "WatchConnectivity" --> WATCH
    IOS --> API
    WATCH --> API
```

---

## 支持的 API 服务商

| 服务商模板 | 协议类型 | 默认 Base URL | 推荐模型 |
| --- | --- | --- | --- |
| **OpenAI** | OpenAI 兼容 | `https://api.openai.com/v1` | `gpt-4o-mini` / `gpt-4o` / `o3-mini` |
| **DeepSeek** | OpenAI 兼容 | `https://api.deepseek.com` | `deepseek-chat` / `deepseek-reasoner` |
| **Google Gemini** | Gemini 原生 | `https://generativelanguage.googleapis.com` | `gemini-2.5-flash` / `gemini-2.5-pro` |
| **硅基流动 SiliconFlow** | OpenAI 兼容 | `https://api.siliconflow.cn/v1` | `Qwen/Qwen2.5-7B-Instruct` / `DeepSeek-V3` / `R1` |
| **OpenRouter** | OpenAI 兼容 | `https://openrouter.ai/api/v1` | `openai/gpt-4o-mini` / `claude-sonnet-4` |
| **自定义 / OneAPI / Ollama** | OpenAI 兼容 | `http://192.168.1.10:11434/v1` | 任意兼容模型（本地/局域网可留空 Key） |

> **URL 自动规范化**：OpenAI 兼容模式下直接填写 `https://api.deepseek.com`、`https://api.openai.com/v1` 或完整的 `.../v1/chat/completions` 均可自动识别；Gemini 原生模式自动拼接 `/v1beta/models/<model>:streamGenerateContent?alt=sse`。

---

## 构建与真机安装指南

### 环境要求

- macOS 电脑 + **Xcode 16+**（iOS 17+ / watchOS 10+ SDK）
- **XcodeGen**（用于从 `project.yml` 一键生成 `.xcodeproj`，避免 `.pbxproj` 冲突）
- **免费个人 Apple ID** 即可签名安装到自己的 iPhone 和 Apple Watch（项目不依赖 App Groups 等付费受限 Entitlements；免费签名有效期 7 天，到期重新点一次 Run 即可）

### 操作步骤

```bash
# 1. 克隆仓库
git clone https://github.com/b1366813874-del/dial-mind.git
cd dial-mind

# 2. 安装 XcodeGen（如未安装）
brew install xcodegen

# 3. 一键生成 Xcode 工程
./scripts/generate_project.sh
open DialMind.xcodeproj
```

4. 在 Xcode 中打开左侧工程根节点 **DialMind** → 分别选中 **`DialMind`**、**`DialMindWatch`** 与 **`DialMindWatchWidget`** 三个 Target：
   - 进入 **Signing & Capabilities**
   - 勾选 **Automatically manage signing**，选择你的 **Team**（个人 Apple ID）
   - 若提示 Bundle Identifier 已被占用，将 **Build Settings** 中的 `APP_ID_PREFIX` 改为你自己的唯一前缀（例如 `com.yourname.dialmind`），三个 Target 的 Bundle ID 会自动联动更新
5. 连接 iPhone 并配对好 Apple Watch：
   - 顶部目标设备选择你的 **iPhone**，点击 **Run (⌘R)** 安装配套端（会自动把 `DialMindWatch` 及其 `DialMindWatchWidget` 一并嵌入安装到手表）
   - 若手表未自动出现图标，打开 iPhone 上的 **Watch** App → 下滑找到 **DialMind** 点击「安装」
6. 在 iPhone 上打开 **DialMind** → 切换到「**API 配置**」→ 填入 API Key → 点击「**测试 API 连接**」→ 点击「**保存并同步**」，手表即可立即使用！

### 表盘复杂功能与操作按钮配置

- **添加表盘复杂功能**：长按 Apple Watch 表盘 → 点击「编辑」→ 滑到复杂功能页 → 点击任意圆形/边角/矩形/顶部单行槽位 → 搜索并选择 **「腕智 · 语音提问」**。轻点即可一键跳转回聊天并高亮语音提问按钮。
- **绑定 Apple Watch Ultra 操作按钮 / Siri**：
  - 安装后系统「快捷指令」App 会自动出现 **「问一下腕智」** 与 **「打开腕智」**。
  - 在手表 **设置 → 操作按钮 → 操作** 中选择 **快捷指令 → 打开腕智**，即可按下实体键一键开聊。
  - 对 Siri 说“**问一下 DialMind**”、“**用 DialMind 提问**”或“**打开 DialMind**”也可直接唤起。

### 运行核心单元测试（支持 Linux / macOS）

```bash
swift test --package-path Packages/DialMindCore
```

---

## 目录结构

```text
dial-mind/
├── project.yml                      # XcodeGen 工程声明（含 DialMindWatchWidget 与 dialmind://）
├── scripts/generate_project.sh      # 一键生成 DialMind.xcodeproj
├── Packages/DialMindCore/           # 纯 Foundation 跨平台核心库 + 单元测试
│   ├── Sources/DialMindCore/        # Models / EndpointBuilder / SSEParser / SentenceStreamSplitter / SyncCodec
│   └── Tests/DialMindCoreTests/     # XCTest 单元测试套件
├── Shared/                          # iOS 与 watchOS 共享层（Keychain / APIClient / WatchSync / TTS / AppIntents / AppState）
├── DialMindIOS/                     # iPhone 配套端 SwiftUI 视图与图标资源
├── DialMindWatch/                   # Apple Watch 独立端 SwiftUI 视图与图标资源
├── DialMindWatchWidget/             # watchOS WidgetKit 表盘复杂功能扩展（零 App Groups）
└── .github/workflows/ci.yml         # Linux Swift 测试 + macOS iOS/watchOS Simulator 编译 CI
```

---

## 常见问题 (FAQ)

- **Apple Watch 提示“无法连接到局域网 Ollama”？**
  请确认手机/手表与电脑在同一 Wi-Fi，Ollama 启动时监听 `0.0.0.0:11434`（环境变量 `OLLAMA_HOST=0.0.0.0`），并且防火墙放行 `11434` 端口。
- **iPhone 修改了配置，手表还没更新？**
  打开手表端 DialMind App 并确保两台设备蓝牙/Wi-Fi 正常；也可在 iPhone 的「**手表同步**」页手动点击「立即全量同步到 Apple Watch」。
- **手表离开 iPhone 后还能用吗？**
  可以。`WKRunsIndependentlyOfCompanionApp` 已开启，只要手表连上 Wi-Fi 或蜂窝网络即可直接请求公网 API。
- **API Key 安全吗？**
  本应用无任何自建后端，所有 API 请求由你的 iPhone / Apple Watch 直接发往你配置的接口地址；API Key 仅保存在设备 `Keychain` 中。

---

## 开源许可

本项目采用 [MIT License](LICENSE) 开源发布。

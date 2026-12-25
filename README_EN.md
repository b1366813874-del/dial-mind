<div align="center">

<img src="assets/banner.png" alt="DialMind Banner" width="100%" />

# DialMind · 腕智

**Standalone Apple Watch + iPhone AI API client built with pure native SwiftUI (zero third-party dependencies)**

[简体中文](README.md) | **English**

[![CI](https://img.shields.io/github/actions/workflow/status/b1366813874-del/dial-mind/ci.yml?style=flat-square&label=CI)](https://github.com/b1366813874-del/dial-mind/actions/workflows/ci.yml)
![watchOS 10+](https://img.shields.io/badge/watchOS-10%2B-0ea5e9?style=flat-square)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-6366f1?style=flat-square)
![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-f97316?style=flat-square)
![Zero Third-Party Deps](https://img.shields.io/badge/Dependencies-Zero-10b981?style=flat-square)
[![License: MIT](https://img.shields.io/badge/License-MIT-f59e0b?style=flat-square)](LICENSE)

[Highlights](#highlights) · [Supported Providers](#supported-providers) · [Build & Install](#build--install-guide) · [FAQ](#faq)

</div>

---

**DialMind** is a native SwiftUI AI voice assistant for **Apple Watch** paired with a convenient **iPhone companion app**. Paste your API key once on iPhone, test latency live, and sync seamlessly over `WatchConnectivity` — your Apple Watch then connects directly to your chosen LLM endpoint over Wi-Fi or cellular with real-time SSE streaming, voice dictation, DeepSeek-R1 reasoning folding, haptics, and optional TTS playback.

## Highlights

- **Zero third-party dependencies**: built exclusively on Apple system frameworks (`SwiftUI`, `Observation`, `Security`, `WatchConnectivity`, `AVFoundation`, `WatchKit`).
- **Byte-safe SSE streaming**: splits raw bytes on `0x0A` before UTF-8 decoding to prevent corrupted multi-byte CJK chunks across packet boundaries, with collapsible DeepSeek-R1 `reasoning_content` support.
- **OpenAI-compatible & Gemini native protocols**: works with OpenAI, DeepSeek, Google Gemini, SiliconFlow, OpenRouter, OneAPI/NewAPI, and local Ollama / LM Studio (local/LAN hosts automatically allow empty API keys).
- **Effortless iPhone setup + automatic Watch sync**: Keychain-backed key storage, live latency testing, custom prompt presets, and dual `updateApplicationContext` + `sendMessage` sync.
- **Standalone Apple Watch mode**: `WKRunsIndependentlyOfCompanionApp = true`, plus an on-watch manual configuration screen.
- **Wrist-first UX**: native `TextFieldLink` dictation/scribble/iPhone continuity keyboard, `WKInterfaceDevice` haptics, and starter prompt chips.
- **Sentence-by-sentence streaming TTS**: `SentenceStreamSplitter` splits streaming replies on natural CJK/English boundaries, strips Markdown, and queues utterances on `AVSpeechSynthesizer` (`zh-CN` / `en-US`) while cleanly deactivating `AVAudioSession` afterward.
- **Watch face complications (WidgetKit) & deep links**: static zero-App-Group `DialMindWatchWidget` extension supporting circular, corner, rectangular, and inline slots; tapping any complication opens `dialmind://ask` and highlights the voice prompt button.
- **AppIntents (Siri, Shortcuts & Action Button)**: `AskDialMindIntent` answers directly via Siri/Shortcuts without forcing the app open, and `OpenDialMindIntent` starts a fresh chat (ideal for the Apple Watch Ultra Action Button).

## Supported Providers

| Template | Protocol | Default Base URL | Suggested Models |
| --- | --- | --- | --- |
| **OpenAI** | OpenAI-compatible | `https://api.openai.com/v1` | `gpt-4o-mini`, `gpt-4o`, `o3-mini` |
| **DeepSeek** | OpenAI-compatible | `https://api.deepseek.com` | `deepseek-chat`, `deepseek-reasoner` |
| **Google Gemini** | Gemini native | `https://generativelanguage.googleapis.com` | `gemini-2.5-flash`, `gemini-2.5-pro` |
| **SiliconFlow** | OpenAI-compatible | `https://api.siliconflow.cn/v1` | `Qwen/Qwen2.5-7B-Instruct`, `DeepSeek-V3`, `R1` |
| **OpenRouter** | OpenAI-compatible | `https://openrouter.ai/api/v1` | `openai/gpt-4o-mini`, `claude-sonnet-4` |
| **Custom / OneAPI / Ollama** | OpenAI-compatible | `http://192.168.1.10:11434/v1` | Any compatible model (key optional on LAN) |

## Build & Install Guide

### Requirements

- macOS with **Xcode 16+** (iOS 17+ & watchOS 10+ SDKs)
- **XcodeGen** (`brew install xcodegen`)
- A **free Apple ID** works for personal sideloading — no App Groups or paid entitlements are required (7-day provisioning, re-run in Xcode to refresh)

```bash
git clone https://github.com/b1366813874-del/dial-mind.git
cd dial-mind
brew install xcodegen
./scripts/generate_project.sh
open DialMind.xcodeproj
```

1. Select **`DialMind`**, **`DialMindWatch`**, and **`DialMindWatchWidget`** targets in Xcode → **Signing & Capabilities** → enable **Automatically manage signing** and pick your **Team**.
2. If the bundle identifier is taken, change `APP_ID_PREFIX` in **Build Settings** (e.g., `com.yourname.dialmind`) — all three targets update automatically.
3. Run the **`DialMind`** scheme on your paired iPhone (it embeds and installs `DialMindWatch` and `DialMindWatchWidget` onto your Apple Watch).
4. Paste your API key under **API 配置**, run **测试 API 连接**, and tap **保存并同步**.

### Watch Face Complications & Action Button

- **Add a complication**: long-press your Apple Watch face → **Edit** → pick any circular, corner, rectangular, or inline slot → choose **DialMind (腕智 · 语音提问)**.
- **Action Button / Siri**: Shortcuts automatically exposes **问一下腕智** and **打开腕智**. On Apple Watch Ultra, go to **Settings → Action Button → Action → Shortcut → 打开腕智** for one-press access.

### Run Unit Tests (`DialMindCore`)

```bash
swift test --package-path Packages/DialMindCore
```

## FAQ

- **Can I use it on Apple Watch without my iPhone nearby?** Yes — `WKRunsIndependentlyOfCompanionApp` is enabled; any Wi-Fi or cellular connection works directly.
- **How are API keys stored?** Only in the device Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`). Requests go straight from your device to your chosen API endpoint with zero intermediary servers.
- **Connecting to local Ollama fails?** Bind Ollama to `0.0.0.0:11434` (`OLLAMA_HOST=0.0.0.0`), ensure both devices are on the same Wi-Fi, and allow port `11434` in your firewall.

## License

Released under the [MIT License](LICENSE).

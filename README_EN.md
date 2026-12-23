<div align="center">
  <img src="web/icons/Icon-512.png" width="96" height="96" alt="Manxia Icon" />

  <h1>Manxia · 漫匣</h1>

  <p>
    <strong>An open-source 120Hz pure-white gallery manga reader with hardcover 3D book spines, 1:1 vertical AI bubble translation, on-device GPU super-resolution, offline Guided Panel View, and Wi-Fi / OPDS private library support.</strong>
  </p>

  <p>
    <a href="https://github.com/LexianLix/manxia/releases/latest"><img src="https://img.shields.io/github/v/release/LexianLix/manxia?style=flat-square&color=E5483F&label=Release" alt="Latest Release" /></a>
    <a href="https://github.com/LexianLix/manxia/releases"><img src="https://img.shields.io/github/downloads/LexianLix/manxia/total?style=flat-square&color=161618&label=Downloads" alt="GitHub Downloads" /></a>
    <img src="https://img.shields.io/badge/Android-7.0%2B%20·%20120Hz-161618?style=flat-square&logo=android&logoColor=white" alt="Android 7.0+ 120Hz" />
    <img src="https://img.shields.io/badge/Flutter-Impeller%20%2B%20GLSL-1A636E?style=flat-square&logo=flutter&logoColor=white" alt="Flutter Impeller" />
    <a href="https://github.com/LexianLix/manxia/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/LexianLix/manxia/ci.yml?branch=main&style=flat-square&label=CI" alt="CI Status" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-52525B?style=flat-square" alt="MIT License" /></a>
  </p>

  <p>
    <a href="README.md">简体中文</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#highlights">Highlights</a> ·
    <a href="https://github.com/LexianLix/manxia/releases/latest"><strong>Download Android APK</strong></a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="docs/PLUGINS.md">Plugin SDK</a> ·
    <a href="CHANGELOG.md">Changelog</a>
  </p>
</div>

---

## Screenshots

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/images/v090-bookroom.png" alt="Pure-White Gallery Bookroom & Fresh Releases" /><br /><sub><b>Gallery Bookroom &amp; Fresh Strip</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-3d-spines.png" alt="Hardcover Cloth & Gilded Foil 3D Spines" /><br /><sub><b>Hardcover 3D Cloth Spines</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-discovery.png" alt="Editorial Light Discovery Feed" /><br /><sub><b>Editorial Light Discovery</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-detail.png" alt="Volume Detail & Horizontal Chapters" /><br /><sub><b>Detail &amp; Chapter Grid</b></sub></td>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/images/v090-ai-translate.png" alt="1:1 Vertical CJK AI Manga Bubble Translation" /><br /><sub><b>1:1 Vertical AI Translation</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-highlights.png" alt="Highlight Clips Gallery & Art Share Card" /><br /><sub><b>Highlights &amp; Art Share Card</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-wifi-opds.png" alt="Wi-Fi Drop LAN Transfer & OPDS 1.2 Client" /><br /><sub><b>Wi-Fi Drop &amp; OPDS 1.2</b></sub></td>
    <td align="center" width="25%"><img src="docs/images/v090-me-hub.png" alt="AI Hub & Local Library Controls" /><br /><sub><b>AI Hub &amp; Library Settings</b></sub></td>
  </tr>
</table>

---

## Highlights

- **Native 120Hz / 144Hz Pure-White Gallery**: Automatic high-refresh display negotiation on Android, fully virtualized `SliverGrid` scrolling, crisp editorial light default (optional dark mode), and tactile 3D hardcover cloth & gilded-foil spines with book-opening transitions.
- **AI Manga Translation 2.0 (BYOK)**: Anchored directly to each `PagePicture`'s exact image bounds so webtoon strip bubbles never drift while scrolling. Features vertical CJK typesetting, sampled bubble paper-color blending (auto white text on dark boxes), **per-series character & term glossaries** injected into the prompt, **cancellable whole-chapter batch pre-translation**, **inline bubble translation editing**, and persistent disk LRU caching.
- **Text-Safe GPU Super-Resolution**: Physical-pixel `ui.ImageFilter.shader` Contrast-Adaptive Sharpening (CAS) pipeline that restores crisp ink lines and screentones on low-res scans without blurring typography.
- **Offline Guided Panel View & Tankobon Double-Page Spread**: On-device gutter detector (`ComicPanelDetector`) for smooth panel-by-panel RTL/LTR zooming on phones, plus physical **cover-page shift** (`[0], [1,2], [3,4]...`), subtle **center book spine gutter shadow**, and automatic solo-slot protection for wide double-page spreads (`width > height × 1.12`).
- **Highlight Clips Gallery & Archival Art Share Cards**: Capture favorite manga panels in one tap, revisit exact pages from your 2-column gallery, and export 3x PNG framed art cards in 3 curated themes.
- **Wi-Fi Drop LAN Transfer & Komga / Kavita / OPDS 1.2**: Built-in local HTTP drag-and-drop uploader for `.cbz` / `.zip` / `.pdf` plus native OPDS 1.2 private library browsing and direct import.
- **Seamless In-Reader Source Switching & Extensible Plugins**: Switch alternate linked sources mid-chapter without losing your reading position, extend with API 1 JSON & API 2 JS plugins, and back up locally or via WebDAV.

---

## Download & Install

Requires **Android 7.0+**. Download the matching APK from [GitHub Releases](https://github.com/LexianLix/manxia/releases/latest):

| Package | Target Devices |
| :--- | :--- |
| `Manxia-*-arm64-v8a.apk` | Most modern Android phones & tablets **(Recommended)** |
| `Manxia-*-armeabi-v7a.apk` | Older 32-bit ARM devices |
| `Manxia-*-x86_64.apk` | x86_64 tablets & emulators |

Upgrades with the same ABI install seamlessly in-place, preserving your library. Built-in update checker available under **Me → About & Updates**.

---

## Architecture

```mermaid
flowchart LR
    UI["Pure-White Gallery UI (Flutter Impeller · 120Hz)\nBookroom · 3D Spines · Discovery · Highlights"] --> Reader["Flagship Reader Engine\nPaged / Strip / Spread-Safe · Guided Panels"]
    Reader --> GPU["GLSL GPU Upscaler\nImageFilter.shader (CAS)"]
    Reader --> AI["AI Bubble Translator\n1:1 Anchored · Vertical CJK · Disk LRU"]
    UI --> Sources["Content Sources\nBuilt-in · JS Plugins · Wi-Fi Drop · OPDS 1.2"]
    Sources --> Store["Local-First Persistence\nLibrary / Progress / Offline / WebDAV"]
```

---

## Build from Source

Requires **Flutter 3.47+**, **JDK 17**, **Android SDK** (for Android builds), and **Node.js 22+** (for Web preview).

```bash
git clone https://github.com/LexianLix/manxia.git
cd manxia
flutter pub get
```

<details>
<summary><strong>Android Release Build &amp; Web WASM Preview Commands</strong></summary>

- **Windows Android Release APK**:
  ```powershell
  .\tools\Create-Signing.ps1
  .\tools\Build-Android.ps1 -Release
  ```
- **Local Web Preview**: `.\启动预览.ps1 -Rebuild` → open `http://127.0.0.1:4173`

See [docs/RELEASE.md](docs/RELEASE.md) and [CONTRIBUTING.md](CONTRIBUTING.md) for signing, testing, and contribution details.

</details>

---

## License & Credits

Released under the [MIT License](LICENSE). Third-party attributions are listed in [NOTICE](NOTICE).

---

<p align="center">
  <strong>More Independent Projects by <a href="https://myhexu.xyz/">Lexian</a></strong><br/>
  <sub>Desktop Workbenches &amp; Open Textbooks:</sub>
  <a href="https://github.com/LexianLix/Codara">Codara</a> ·
  <a href="https://github.com/LexianLix/foliora">Foliora</a> ·
  <a href="https://github.com/LexianLix/neiora">Neiora</a> ·
  <a href="https://github.com/LexianLix/OpenCS-Textbooks">OpenCS-Textbooks</a> ·
  <a href="https://github.com/LexianLix/asteria">Asteria</a><br/>
  <sub>Mobile Apps &amp; Acoustic Tools:</sub>
  <a href="https://github.com/LexianLix/ondune">Ondune</a> ·
  <a href="https://github.com/LexianLix/manxia">Manxia</a> ·
  <a href="https://github.com/LexianLix/echora">Echora</a> ·
  <a href="https://myhexu.xyz/hexu/">Hexu</a><br/>
  <sub>AI Engineering Systems:</sub>
  <a href="https://github.com/LexianLix/PromptMesh">PromptMesh</a> ·
  <a href="https://github.com/LexianLix/CodeVoyager">CodeVoyager</a>
</p>

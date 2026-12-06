<p align="center">
  <img src="web/icons/Icon-512.png" width="96" alt="Manxia Icon" />
</p>

<h1 align="center">Manxia · 漫匣</h1>

<p align="center">
  <strong>An open-source Flutter manga reader built around tactile physical-volume craft, a draggable 3D spine bookshelf, and local-first ownership.</strong>
</p>

<p align="center">
  <a href="https://github.com/LexianLix/manxia/releases/latest"><img src="https://img.shields.io/github/v/release/LexianLix/manxia?style=flat-square&amp;color=4b515c" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Android-7.0%2B-4b515c?style=flat-square" alt="Android 7.0+" />
  <a href="https://github.com/LexianLix/manxia/actions/workflows/ci.yml"><img src="https://github.com/LexianLix/manxia/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI Status" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-4b515c?style=flat-square" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="https://github.com/LexianLix/manxia/releases/latest"><strong>Download Android APK</strong></a> ·
  <a href="docs/USER_GUIDE.md">User Guide</a> ·
  <a href="docs/PLUGINS.md">Plugin SDK</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="https://myhexu.xyz/">Author's Site</a>
</p>

<p align="center">
  <img src="docs/images/home.png" width="224" alt="Home screen with Continue Reading and Updates" />
  &nbsp;
  <img src="docs/images/shelf.png" width="224" alt="Draggable 3D Spine Bookshelf" />
  &nbsp;
  <img src="docs/images/book-motion.gif" width="224" alt="Tactile 3D Shelf & Volume Transition Motion" />
</p>

---

## ✨ Highlights

- **3D Spine Bookshelf & Tactile Motion**: Scroll seamlessly through physical-volume spines, long-press to reorder your shelf, or switch between 3D cover-flip and clean grid views. Includes continuous cover-to-detail transitions and frosted glass toolbars.
- **Reading Queue & Instant Resume**: Queue upcoming volumes, resume exact chapter/page/webtoon positions, jump via thumbnails/bookmarks, and launch your latest read directly from the Android home-screen widget.
- **Flexible Reading Modes**: Horizontal or vertical pagination, continuous webtoon strip, and wide-screen double-page spread — with per-title reading direction, tap zones, image filters, and reusable presets.
- **Personal Reading Journal**: Track reading time, pages read, ratings, and personal short reviews stored locally on your device.
- **Multi-Source Discovery & Offline Imports**: Cross-source search, independent progress per source, chapter downloads with pause/retry, plus local imports for images, folders, `ZIP`, `CBZ`, and `PDF`.
- **Extensible Plugin Ecosystem**: Install themes, reader presets, navigation layouts, and custom sources via **Settings → Plugin Store** (API 1 JSON manifests & API 2 Android JS sources).
- **Local-First Backup & WebDAV Sync**: Export lightweight JSON metadata or complete offline library ZIP archives, or configure optional WebDAV sync.

---

## 🚀 Download & Build

Download the matching Android 7.0+ APK (`arm64-v8a.apk` for most modern phones) from [GitHub Releases](https://github.com/LexianLix/manxia/releases/latest).

```bash
git clone https://github.com/LexianLix/manxia.git
cd manxia
flutter pub get
```

- **Windows Android Release Build**: `.\tools\Build-Android.ps1 -Release`
- **Local Web Preview**: `.\启动预览.ps1 -Rebuild` → open `http://127.0.0.1:4173`

See [docs/RELEASE.md](docs/RELEASE.md) and [CONTRIBUTING.md](CONTRIBUTING.md) for full build, signing, and contribution guides.

---

## 📄 License & More Projects

Released under the [MIT License](LICENSE). Third-party attributions are documented in [NOTICE](NOTICE).

**More indie projects by [Lexian](https://myhexu.xyz/)**:
[Ondune 音潋](https://github.com/LexianLix/ondune) · [Manxia 漫匣](https://github.com/LexianLix/manxia) · [Asteria](https://github.com/LexianLix/asteria) · [Echora 聆汐](https://github.com/LexianLix/echora)

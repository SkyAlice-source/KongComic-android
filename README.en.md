# KongComic 🎨

> An AI-assisted rework of [Venera](https://github.com/venera-app/venera) | UI overhaul · Bug fixes · Performance

<p align="center">
  <b>English</b> | <a href="README.md">中文</a>
</p>

<p align="center">
  <a href="https://github.com/SkyAlice-source/KongComic-android/releases">
    <img src="https://img.shields.io/github/v/release/SkyAlice-source/KongComic-android" alt="Release">
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/SkyAlice-source/KongComic-android" alt="License">
  </a>
  <a href="https://github.com/SkyAlice-source/KongComic-android/releases">
    <img src="https://img.shields.io/github/downloads/SkyAlice-source/KongComic-android/total" alt="Downloads">
  </a>
</p>

<!-- Screenshots hidden for now
<p align="center">
  <img src="doc/Screenshot_20260625_030823.png" width="200" />
  <img src="doc/Screenshot_20260625_030912.png" width="200" />
</p>
-->

---

## 🚀 Quick Install

Download APK from [Releases](https://github.com/SkyAlice-source/KongComic-android/releases).

## ✨ Features

- **Multi-source search** — Aggregate search across comic sources in one tap
- **Online comics** — Read network comics via Venera JavaScript sources
- **Local comics** — Read comics stored on your device
- **Source management** — Install / customize JS comic sources; repo update, reinstall & uninstall
- **Favorites & clippings** — Gallery bookshelf with visual folder stacks, custom covers & single-page image favorites
- **Offline download & export** — Offline chapter picker; export whole comics or selected chapters to CBZ, PDF & EPUB
- **Reader** — Multiple page modes, auto-scroll, built-in AVIF software decoding & multi-page image sharing
- **Themes & sharing** — Light / Dark / monochrome AMOLED themes, plus postage-stamp ticket share cards
- **Comments & tags** — View comments, tags, etc. when the source supports it
- **Account login** — Login to comment, rate, etc. when the source supports it
- **Backup & restore** — Settings, favorites & covers in one click, with WebDAV sync
- **Crash reporting** — Sentry monitoring for trackable issues

## 🔧 Build from source

Requirements:
- Flutter 3.44+ (Dart 3.8+)
- JDK 17
- Rust toolchain (`rustup`) & Android NDK (for building `super_native_extensions`)

```bash
flutter pub get
flutter build apk --release --split-per-abi
```

> Pushing a `v*` tag triggers GitHub Actions to build and publish a signed Release APK automatically.

## 📄 License

[GPL-3.0](LICENSE)

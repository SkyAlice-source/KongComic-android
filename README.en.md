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
- Flutter 3.50.3 (bundles Dart 3.14.3; pinned in `pubspec.yaml`)
- JDK 21 (AGP 9.3 release lint requires JDK 21; CI uses Temurin 21)
- Android SDK: Platform 37, Build-Tools, NDK 28.2.13676358, CMake 4.1.2 (install via Android Studio SDK Manager)
- Git

```bash
flutter pub get
flutter build apk --release --split-per-abi
```

To build a universal APK only:

```bash
flutter build apk --release
```

Outputs are written to `build/app/outputs/flutter-apk/`. `--split-per-abi` produces `arm64-v8a` / `armeabi-v7a` / `x86_64` APKs (the current Gradle config also emits a universal APK).

Release signing: place the keystore under `android/` and create `android/key.properties`:

```properties
storePassword=...
keyPassword=...
keyAlias=...
storeFile=../kongcomic-release.jks
```

`key.properties` and `*.jks` are gitignored and never committed. Without them, release output is unsigned.

Run the same checks as CI before pushing:

```bash
for s in tools/check_*.py; do python3 "$s"; done
flutter analyze --no-pub lib test
flutter test --no-pub
```

> Pushing a `v*` tag triggers GitHub Actions to run the checks, build split + universal APKs, and publish a signed Release.

## 📄 License

[GPL-3.0](LICENSE)

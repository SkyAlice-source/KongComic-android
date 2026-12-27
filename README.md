# KongComic 🎨

> 基于 [Venera](https://github.com/venera-app/venera) 的 AI 辅助二次开发 | UI 翻新 · Bug 修复 · 性能优化

<p align="center">
  <a href="README.en.md">English</a> | <b>中文</b>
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

## 🚀 快速安装

从 [Releases](https://github.com/SkyAlice-source/KongComic-android/releases) 下载 APK 安装即可。

## ✨ 功能

- **多源聚合搜索** — 跨多个漫画源一键搜索，结果集中呈现
- **在线漫画** — 基于 Venera JavaScript 漫画源，阅读来自网络的漫画
- **本地漫画** — 直接阅读设备内的本地漫画
- **漫画源管理** — 用 JavaScript 自定义 / 安装漫画源，支持仓库更新、重装与卸载
- **收藏与剪藏** — 藏书阁视觉书夹、多级分类、自定义封面与单页图片收藏
- **离线下载与导出** — 支持离线选话阅读，按集 / 整本导出 CBZ、PDF、EPUB
- **阅读器** — 多种翻页模式 + 自动滚动，内置 AVIF 软件解码与多图选页分享
- **外观与分享** — 浅色 / 深色 / 纯黑 AMOLED 主题，支持藏书邮票风格分享卡
- **评论与标签** — 源支持时查看漫画评论、标签等信息
- **账号登录** — 源支持时登录以评论、评分等
- **备份恢复** — 设置、收藏、封面一键打包导出 / 导入，支持 WebDAV 同步
- **崩溃上报** — Sentry 实时监控，线上问题可追踪

## 🔧 自行构建

环境要求：
- Flutter 3.50.3（自带 Dart 3.14.3，版本锁定见 `pubspec.yaml`）
- JDK 21（AGP 9.3 的 release lint 需要 JDK 21；CI 使用 Temurin 21）
- Android SDK：Platform 37、Build-Tools、NDK 28.2.13676358、CMake 4.1.2（可在 Android Studio 的 SDK Manager 中安装）
- Git

```bash
flutter pub get
flutter build apk --release --split-per-abi
```

如需单独构建 universal 包：

```bash
flutter build apk --release
```

产物位于 `build/app/outputs/flutter-apk/`。`--split-per-abi` 会生成 `arm64-v8a` / `armeabi-v7a` / `x86_64` 分架构包（当前 Gradle 配置同时产出 universal 包）。

发布签名：把 keystore 放到 `android/` 下，并在 `android/key.properties` 写入：

```properties
storePassword=...
keyPassword=...
keyAlias=...
storeFile=../kongcomic-release.jks
```

`key.properties` 与 `*.jks` 已加入 `.gitignore`，不会入库；未配置时 release 产物不签名。

提交前可本地复跑与 CI 一致的检查：

```bash
for s in tools/check_*.py; do python "$s"; done
flutter analyze --no-pub lib test
flutter test --no-pub
```

> 推送 `v*` 标签后，GitHub Actions 会自动执行检查、构建分架构 + universal APK，并发布带签名的 Release。

## 📄 许可

[GPL-3.0](LICENSE)


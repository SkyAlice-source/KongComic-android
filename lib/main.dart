import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flex_seed_scheme/flex_seed_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:kong_comic/foundation/log.dart';
import 'package:kong_comic/pages/auth_page.dart';
import 'package:kong_comic/pages/main_page.dart';
import 'package:kong_comic/utils/io.dart';
import 'package:window_manager/window_manager.dart';
import 'package:workmanager/workmanager.dart';
import 'package:kong_comic/utils/translations.dart';
import 'components/components.dart';
import 'components/window_frame.dart';
import 'foundation/app.dart';
import 'foundation/appdata.dart';
import 'foundation/favorites.dart';
import 'headless.dart';
import 'init.dart';
import 'pages/follow_updates_page.dart';
import 'package:kong_comic/utils/auto_backup.dart';
import 'package:kong_comic/foundation/local.dart';

/// 全局滚动行为：把 Android 越界辉光颜色从强调色改为中性灰，
/// 避免选了绿/蓝等强调色时列表四边泛绿。iOS 橡皮筋回弹手感保持不变。
class _NeutralOverscrollScrollBehavior extends MaterialScrollBehavior {
  const _NeutralOverscrollScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (Theme.of(context).platform == TargetPlatform.android) {
      // 注意：不能用 colorScheme.outlineVariant —— SeedColorScheme.fromSeeds
      // 整套配色都从主色种子派生，选绿/蓝等强调色时 outlineVariant 也带色相，
      // 越界辉光会泛绿。这里用无色相的纯灰，暗色/亮色下都是中性辉光。
      return GlowingOverscrollIndicator(
        axisDirection: details.direction,
        color: Colors.grey,
        child: child,
      );
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}

/// 初始化 Sentry 崩溃上报。
///
/// DSN 通过 `--dart-define=SENTRY_DSN=xxx` 在构建时传入，未配置时静默跳过
/// （本地开发/无 DSN 的构建不受影响）。发版 CI 需在 build 命令加该 define。
Future<void> _initSentry() async {
  const dsn = String.fromEnvironment('SENTRY_DSN');
  if (dsn.isEmpty) return;
  await SentryFlutter.init((options) {
    options.dsn = dsn;
    options.tracesSampleRate = 1.0;
    options.release = 'kong_comic@${App.appVersion}';
    options.attachThreads = true;
  });
}

void main(List<String> args) {
  if (args.contains('--headless')) {
    runHeadlessMode(args);
    return;
  }
  if (runWebViewTitleBarWidget(args)) return;
  overrideIO(() {
    runZonedGuarded(
      () async {
        WidgetsFlutterBinding.ensureInitialized();
        // 必须在 ensureInitialized 之后、任何动效构造之前读取系统「移除动画」，
        // 否则 AppAnimations.duration() 的静态量恒为 false，20+ 处动效不响应
        // 无障碍设置（见 foundation/app.dart）。
        AppAnimations.init();
        await Workmanager().initialize(appBackgroundDispatcher);
        await _initSentry();
        await init();
        runApp(const MyApp());
        if (App.isDesktop) {
          await windowManager.ensureInitialized();
          windowManager.waitUntilReadyToShow().then((_) async {
            await windowManager.setTitleBarStyle(
              TitleBarStyle.hidden,
              windowButtonVisibility: App.isMacOS,
            );
            if (App.isLinux) {
              await windowManager.setBackgroundColor(Colors.transparent);
            }
            await windowManager.setMinimumSize(const Size(500, 600));
            var placement = await WindowPlacement.loadFromFile();
            if (App.isLinux) {
              await windowManager.show();
              await placement.applyToWindow();
            } else {
              await placement.applyToWindow();
              await windowManager.show();
            }

            WindowPlacement.loop();
          });
        }
      },
      (error, stack) {
        Log.error("Unhandled Exception", error, stack);
        Sentry.captureException(error, stackTrace: stack);
      },
    );
  });
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    App.registerForceRebuild(forceRebuild);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // runApp 前系统设置可能已变化（例如从后台被系统重启），再同步一次。
    AppAnimations.sync();
    WidgetsBinding.instance.addObserver(this);
    checkUpdates();
    super.initState();
  }

  @override
  void didChangeAccessibilityFeatures() {
    // 用户在系统设置里开关「移除动画」时即时生效：
    // AppAnimations.duration() 是静态读取，必须 rebuild 才会重新取值。
    // MediaQuery.disableAnimations 那一路（kcReduceMotion）由框架自动刷新。
    if (AppAnimations.sync()) {
      setState(() {});
    }
    super.didChangeAccessibilityFeatures();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FollowUpdatesService.disposeChecker();
    WindowPlacement.dispose();
    cancelHeartbeatTimer();
    super.dispose();
  }

  bool isAuthPageActive = false;

  OverlayEntry? hideContentOverlay;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 后台 WorkManager 检查跑在另一个 isolate 里，它改的是磁盘上的收藏库；
      // 回到前台必须重新读一次计数并广播，否则首页追更数字、追更页列表
      // 还停在后台检查之前的状态。
      LocalFavoritesManager().initCounts();
      updateFollowUpdatesUI();
      // 设备从休眠/后台唤醒后，自动续传未在跑、又非用户主动暂停的下载
      // （休眠时网络被 OS 挂起会导致在途请求报错中断）。
      LocalManager().kickDownloadQueue();
    }
    if (!App.isMobile || !appdata.settings['authorizationRequired']) {
      return;
    }
    if (state == AppLifecycleState.inactive && hideContentOverlay == null) {
      hideContentOverlay = OverlayEntry(
        builder: (context) {
          return Positioned.fill(
            child: Container(
              width: double.infinity,
              height: double.infinity,
              color: App.rootContext.colorScheme.surface,
            ),
          );
        },
      );
      Overlay.of(App.rootContext).insert(hideContentOverlay!);
    } else if (hideContentOverlay != null &&
        state == AppLifecycleState.resumed) {
      hideContentOverlay!.remove();
      hideContentOverlay = null;
    }
    if (state == AppLifecycleState.hidden &&
        !isAuthPageActive &&
        !IO.isSelectingFiles) {
      isAuthPageActive = true;
      App.rootContext.to(
        () => AuthPage(
          onSuccessfulAuth: () {
            App.rootContext.pop();
            isAuthPageActive = false;
          },
        ),
      );
    }
    super.didChangeAppLifecycleState(state);
  }

  @override
  void didChangePlatformBrightness() {
    // theme_mode='system' 时跟随系统明暗切换，OS 主题变化即时生效（无需重启）。
    setState(() {});
  }

  bool _precachedLoadingAsset = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precachedLoadingAsset) return;
    _precachedLoadingAsset = true;
    // 加载动画的素材几乎每个页面都会用到。不预热的话，第一次进详情页 /
    // 评论页时那一小块是空的，等解码完才「突然出现」；预热一次之后，
    // 后续所有加载态都从图片缓存同步取到，首帧就有画面。
    precacheImage(const AssetImage('assets/loading/chibi_crawl.webp'), context);
  }

  void forceRebuild() {
    setState(() {});
  }

  /// 强调色主题的 (primary, secondary) 种子色对。
  ///
  /// 只认两个主题：墨黑（默认）与朱砂（原「品牌红」）。墨黑主题的具体明暗值在 getTheme 的
  /// ink 分支按亮/暗另行落到近黑 / 近白，这里给一对中性种子占位即可。
  /// 旧的 8 色 `settings['color']` 色盘（[kcThemePalettes]）本期不参与主题生成。
  (Color, Color) translateColorSetting() {
    if (kcAccentTheme() == KcAccentTheme.ink) {
      return (kcInkLightAccent, kcInkLightSecondary);
    }
    return (kcBrandColor, kcBrandColorOnDark);
  }

  ThemeData getTheme(
    Color primary,
    Color? secondary,
    Color? tertiary,
    Brightness brightness, {
    bool amoled = false,
  }) {
    String? font;
    List<String>? fallback;
    if (App.isLinux || App.isWindows) {
      font = 'Noto Sans SC';
      fallback = [
        'Segoe UI',
        'Noto Sans SC',
        'Noto Sans TC',
        'Noto Sans',
        'Microsoft YaHei',
        'PingFang SC',
        'Arial',
        'sans-serif',
      ];
    } else {
      // 移动端也提供 CJK 字体回退栈，保证跨设备字形一致
      fallback = [
        'PingFang SC',
        'Noto Sans SC',
        'Noto Sans TC',
        'Microsoft YaHei',
        'sans-serif',
      ];
    }
    final bool isDark = brightness == Brightness.dark;
    // 强调色主题：品牌红 / 墨黑。AMOLED（grayscale）优先级最高，与主题无关。
    final bool ink = kcAccentTheme() == KcAccentTheme.ink;
    // 三套外观，互不串味：
    // · 浅色：品牌红（强调色 = #D4381B）的鲜艳配色；
    // · 深色（含「跟随系统」落到暗色）：品牌红 + 暖近黑底；
    // · 墨黑主题：中性冷灰底 + 强调色 = onSurface（浅色近黑 / 深色近白），零彩色；
    // · AMOLED：纯黑 + 纯灰阶，全站零彩色。
    final bool grayscale = isDark && amoled;
    final Color bg = isDark
        ? (amoled
              ? kcAmoledBackground
              : (ink ? kcInkDarkBackground : kcDarkBackground))
        : const Color(0xFFF3F5F8);

    final ColorScheme scheme;
    if (ink && !grayscale) {
      // 墨黑主题：全站中性灰阶（不复用深色那套带红调的暖黑表面）。
      // 浅色强调色取近黑 #1B1B1D；深色强调色取近白 #F2F2F2（= onSurface，
      // kcAccentColor 在 ink 下直接读 onSurface，两处保持一致）。
      if (!isDark) {
        scheme =
            SeedColorScheme.fromSeeds(
              primaryKey: kcInkLightAccent,
              secondaryKey: kcInkLightSecondary,
              tertiaryKey: kcInkLightTertiary,
              brightness: brightness,
              tones: FlexTones.vivid(Brightness.light),
            ).copyWith(
              surfaceTint: Colors.transparent,
              primary: kcInkLightAccent,
              onPrimary: Colors.white,
              onSurface: kcInkLightAccent,
              onSurfaceVariant: kcInkLightOnSurfaceVariant,
              error: kcInkLightError,
              onError: Colors.white,
              surface: kcLightCanvas,
              surfaceContainerLowest: Colors.white,
              surfaceContainerLow: Colors.white,
              surfaceContainer: kcLightContainer,
              surfaceContainerHigh: kcLightContainerHigh,
              surfaceContainerHighest: kcLightContainerHighest,
              secondaryContainer: kcLightContainerHigh,
              outline: kcLightOutline,
              outlineVariant: kcLightOutlineVariant,
            );
      } else {
        scheme =
            SeedColorScheme.fromSeeds(
              primaryKey: Colors.white,
              secondaryKey: kcInkDarkSecondary,
              tertiaryKey: kcInkDarkTertiary,
              brightness: brightness,
              tones: FlexTones.soft(brightness),
            ).copyWith(
              surfaceTint: Colors.transparent,
              primary: kcInkDarkAccent,
              onPrimary: Colors.black,
              secondary: kcInkDarkSecondary,
              onSecondary: Colors.black,
              tertiary: kcInkDarkTertiary,
              onTertiary: Colors.white,
              surface: kcInkDarkBackground,
              surfaceContainerLowest: kcInkDarkSurfaceLowest,
              surfaceContainerLow: kcInkDarkSurfaceLow,
              surfaceContainer: kcInkDarkSurfaceContainer,
              surfaceContainerHigh: kcInkDarkSurfaceHigh,
              surfaceContainerHighest: kcInkDarkSurfaceHighest,
              onSurface: kcInkDarkAccent,
              onSurfaceVariant: kcInkDarkOnSurfaceVariant,
              outline: kcInkDarkOutline,
              outlineVariant: kcInkDarkSurfaceHighest,
              primaryContainer: kcInkDarkSurfaceHighest,
              onPrimaryContainer: Colors.white,
              secondaryContainer: kcInkDarkSurfaceHigh,
              onSecondaryContainer: kcInkDarkAccent,
              tertiaryContainer: kcInkDarkSurfaceHigh,
              onTertiaryContainer: kcInkDarkAccent,
              error: kcInkDarkError,
              onError: kcInkDarkOnError,
              errorContainer: kcInkDarkSurfaceHigh,
              onErrorContainer: kcInkDarkAccent,
              inverseSurface: kcInkDarkInverseSurface,
              inversePrimary: kcInkLightAccent,
            );
      }
    } else if (grayscale) {
      // 灰度深色：所有表面/容器/容器高都中性化，选中态、开关、CTA 等由组件层用
      // cs.surfaceContainerHigh 等灰阶表达，绝不冒出主题色。
      final surface = amoled
          ? const Color(0xFF0F0F0F)
          : const Color(0xFF171717);
      final low = amoled ? const Color(0xFF141414) : const Color(0xFF1C1C1C);
      final container = amoled
          ? const Color(0xFF191919)
          : const Color(0xFF242424);
      final high = amoled ? const Color(0xFF212121) : const Color(0xFF2E2E2E);
      final highest = amoled
          ? const Color(0xFF2A2A2A)
          : const Color(0xFF383838);
      scheme =
          SeedColorScheme.fromSeeds(
            primaryKey: Colors.white,
            secondaryKey: const Color(0xFFB0B0B0),
            tertiaryKey: const Color(0xFF808080),
            brightness: brightness,
            tones: FlexTones.soft(brightness),
          ).copyWith(
            surfaceTint: Colors.transparent,
            // primary 取柔和浅灰，减少纯黑底上的刺眼感；暗色零彩色，任何 primary
            // 用法（Tab 文字、图标、计数徽标）都呈中性灰。
            primary: const Color(0xFFE0E0E0),
            onPrimary: Colors.black,
            secondary: const Color(0xFFB0B0B0),
            onSecondary: Colors.black,
            tertiary: const Color(0xFF808080),
            onTertiary: Colors.white,
            surface: surface,
            surfaceContainerLowest: amoled
                ? const Color(0xFF050505)
                : const Color(0xFF0E0E0E),
            // 层高阶梯：AMOLED 的 Low(#141414) 与底(#0A0A0A) 原只差 5，卡片贴成一片；
            // 拉开后 surfaceContainerLow 面才真正浮起。普通深灰(#121212) 同步等比抬高。
            surfaceContainerLow: low,
            surfaceContainer: container,
            surfaceContainerHigh: high,
            surfaceContainerHighest: highest,
            // AMOLED 纯黑下反色主胶囊与正文用柔和纯灰白 #DCDCDC（原 #EDEAEB
            // 在关灯纯黑底上略刺眼且带暖红调），对比度仍达 14:1 以上，护眼且零偏色。
            onSurface: const Color(0xFFDCDCDC),
            onSurfaceVariant: const Color(0xFF9E9E9E),
            outline: const Color(0xFF3A3A3A),
            outlineVariant: const Color(0xFF2A2A2A),
            // 派生容器色一并压成中性灰，确保任何使用 primaryContainer/
            // secondaryContainer/surfaceVariant 的组件（如主页计数徽标）在
            // 纯黑外观下都不会泄漏主题色。
            primaryContainer: highest,
            onPrimaryContainer: Colors.white,
            secondaryContainer: highest,
            onSecondaryContainer: Colors.white,
            tertiaryContainer: highest,
            onTertiaryContainer: Colors.white,
            // errorContainer 也必须压成灰：AppBadge 的 warning 类型（「需登录」
            // 「新版本」）正是用它做底，不覆盖就会在纯黑界面上冒出一块红。
            // 只收容器色，`error` 本身仍是红——删除类按钮按约定保留语义红。
            errorContainer: high,
            onErrorContainer: const Color(0xFFEDEAEB),
            // 灰度外观里 error 是唯一保留的彩色（报错 / 删除必须一眼可辨），
            // 取 M3 深色错误色保证纯黑底上的对比度。
            error: const Color(0xFFFFB4AB),
            onError: const Color(0xFF690005),
            inverseSurface: const Color(0xFFE0E0E0),
            inversePrimary: const Color(0xFFB0B0B0),
          );
    } else if (isDark) {
      // 深色（品牌红）：暖近黑底 + 红色强调。大面积仍是中性深灰，红只出现在
      // 主 CTA、开关 ON、当前章节、选中胶囊这些「落点」上，避免整屏泛红。
      scheme =
          SeedColorScheme.fromSeeds(
            primaryKey: kcBrandColor,
            secondaryKey: kcBrandColorOnDark,
            tertiaryKey: const Color(0xFFFF9F0A),
            brightness: brightness,
            tones: FlexTones.soft(brightness),
          ).copyWith(
            surfaceTint: Colors.transparent,
            // primary 用提亮一档的红（#E4553A）：它会落在图标、小字号文字上，
            // 在暖近黑底上的对比度才够；面与线由 kcAccentColor 取深一档的
            // #D4381B，配白字更稳。
            primary: kcBrandColorOnDark,
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFF4A1810),
            onPrimaryContainer: const Color(0xFFFFDAD2),
            secondary: const Color(0xFFE8A38F),
            onSecondary: Colors.black,
            tertiary: const Color(0xFFFFB86B),
            onTertiary: Colors.black,
            // 暖近黑：比纯黑多一点红调，和品牌红同源，卡片浮起时不会发蓝发灰。
            surface: const Color(0xFF100D0F),
            surfaceContainerLowest: const Color(0xFF0A0809),
            surfaceContainerLow: const Color(0xFF181415),
            surfaceContainer: const Color(0xFF1F1A1C),
            surfaceContainerHigh: const Color(0xFF272123),
            surfaceContainerHighest: const Color(0xFF302A2C),
            onSurface: const Color(0xFFEDEAEB),
            onSurfaceVariant: const Color(0xFFA9A6A7),
            outline: const Color(0xFF4A4244),
            outlineVariant: const Color(0xFF352E30),
            secondaryContainer: const Color(0xFF2A2022),
            onSecondaryContainer: const Color(0xFFF0E7E8),
            tertiaryContainer: const Color(0xFF2A2022),
            onTertiaryContainer: const Color(0xFFF0E7E8),
            inverseSurface: const Color(0xFFE0E0E0),
            inversePrimary: kcBrandColor,
            // 深色下显式钉住 M3 深色错误色 #FFB4AB（soft 种子派生出来的本来
            // 也是这个值，钉住是为了不随种子/色调策略变化漂移）。不能用浅色
            // 那支 #8C1D18：深红在暖近黑底上只有 2:1，错误提示会看不清。
            error: const Color(0xFFFFB4AB),
            onError: const Color(0xFF690005),
          );
    } else {
      // 浅色：品牌红（或用户显式选的颜色）作为 primary。容器色仍交给
      // FlexTones 派生，但 primary 取种子原色，避免 vivid 把它推到更亮的
      // tone 后与 kcAccentColor 的红对不上，出现「两种红」。
      final base = SeedColorScheme.fromSeeds(
        primaryKey: primary,
        secondaryKey: secondary,
        tertiaryKey: tertiary,
        brightness: Brightness.light,
        tones: FlexTones.vivid(Brightness.light),
      );
      scheme = base.copyWith(
        surfaceTint: Colors.transparent,
        primary: primary,
        onPrimary: Colors.white,
        // 错误色钉成「深层砖红」#8C1D18。vivid 种子派生出的 error 是 #BA1A1A
        // （M3 默认），与品牌红 #D4381B 只差一档明度，同屏出现仍像同一个红。
        // 再压深一档后：白底对比度 9.2:1（远超 4.5:1 要求），色相也偏冷，
        // 「出错了」在视觉上明确退到「强调 / 已收藏」之后，不会被当成强调色。
        error: const Color(0xFF8C1D18),
        onError: Colors.white,
        // 表面层全部「去粉化」为 Clash 同款纯正中性冷灰阶：
        // 画布 #F3F5F8 + 卡片 #FFFFFF，顶栏与页面底色拉通，胶囊/容器走冷灰阶，
        // 品牌红只做强调，不再把任何中性容器染成暖粉。
        surface: kcLightCanvas,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: kcLightContainer,
        surfaceContainerHigh: kcLightContainerHigh,
        surfaceContainerHighest: kcLightContainerHighest,
        secondaryContainer: kcLightContainerHigh,
        outline: kcLightOutline,
        outlineVariant: kcLightOutlineVariant,
      );
    }

    final theme = ThemeData(
      colorScheme: scheme,
      // Material 默认底色统一为页面背景色，避免各页顶栏/tab栏出现白条
      canvasColor: bg,
      scaffoldBackgroundColor: bg,
      fontFamily: font,
      fontFamilyFallback: fallback,
      // 中文行高：默认 1.0 偏挤，全局抬到舒适区间，长阅读不累
      textTheme: (isDark ? ThemeData.dark() : ThemeData.light()).textTheme
          .copyWith(
            displayLarge: const TextStyle(height: 1.3),
            displayMedium: const TextStyle(height: 1.3),
            displaySmall: const TextStyle(
              height: 1.35,
              fontWeight: FontWeight.w700,
            ),
            headlineLarge: const TextStyle(
              height: 1.3,
              fontWeight: FontWeight.w600,
            ),
            headlineMedium: const TextStyle(
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
            headlineSmall: const TextStyle(
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
            titleLarge: const TextStyle(
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
            titleMedium: const TextStyle(
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
            titleSmall: const TextStyle(
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
            bodyLarge: const TextStyle(height: 1.5),
            bodyMedium: const TextStyle(height: 1.45),
            bodySmall: const TextStyle(height: 1.4),
            labelLarge: const TextStyle(height: 1.4),
            labelMedium: const TextStyle(height: 1.4),
            labelSmall: const TextStyle(height: 1.4),
          ),
      // AppBar 标题统一跟随 kcAppbarTitle（20），与 Appbar/SliverAppbar 自绘标题
      // 同尺寸，并与根页主标题（kcTitleMain 20）齐平；只作用于原生 AppBar。
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: kcAppbarTitle,
          height: 1.35,
          fontWeight: FontWeight.w600,
          // ⚠️ 必须显式给 color：AppBarTheme.titleTextStyle 一旦定义，
          // 就会整体接管 AppBar 标题样式；color 为 null 时标题颜色会丢，
          // 在浅色背景上渲染成近乎白色（分享图片选择页因此看不清）。
          color: scheme.onSurface,
        ),
      ),
      // 弹窗菜单（右上角 ⋮ / 设置页下拉）统一语汇：
      // 默认 M2 菜单是 4dp 直角 + 重投影，和全站 16dp 圆角、发丝描边的扁平
      // 卡片完全不像一套东西。这里改成「白/深灰面 + 0.8 描边 + 16 圆角 +
      // 轻投影」，既有浮起的层级感，又不会像一块厚重的塑料片。
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? scheme.surfaceContainerHigh : Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.55 : 0.14),
        menuPadding: const EdgeInsets.symmetric(vertical: kcSpace6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kcRadius16),
          side: BorderSide(
            color: kcHairlineColorFromScheme(scheme),
            width: kcHairline,
          ),
        ),
        textStyle: TextStyle(
          fontSize: kcBody,
          height: 1.35,
          color: scheme.onSurface,
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: kcBody,
            height: 1.35,
            color: states.contains(WidgetState.disabled)
                ? scheme.onSurface.withValues(alpha: 0.38)
                : scheme.onSurface,
          ),
        ),
      ),
      // 对话框统一语汇：ContentDialog 是绝大多数弹窗的基座，但仍有少数地方
      // 直接构造原生 Dialog（删除章节、加载中）。这里把 Dialog 的默认表面也锁到
      // 与 ContentDialog 同一套「surfaceContainerHigh + 24 圆角 + 发丝描边 +
      // 轻投影」，避免它们退回 M2 默认的浅色方角 + 重阴影，与源仓库卡片的扁平
      // 语言（surfaceContainerLow + outlineVariant 描边）脱节。
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.5 : 0.14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kcSurfaceRadius),
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
            width: 0.5,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(kcSurfaceRadius),
          ),
        ),
      ),
      // 滚动条滑块用中性灰，避免跟随强调色（如选"绿"时右边缘出现绿条）
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(
          isDark
              ? Colors.white.withValues(alpha: 0.3)
              : Colors.black.withValues(alpha: 0.2),
        ),
        thickness: const WidgetStatePropertyAll(4.0),
        radius: const Radius.circular(kcRadius3),
        interactive: true,
      ),
      // 输入框全站统一：圆角取自 kcFieldRadius，具体四态边框由
      // kcInputDecoration 显式给出（设置页、漫画源、源仓库、各类输入弹窗）。
      //
      // 这里**只给 `border` 一项**，刻意不给 enabledBorder / focusedBorder：
      // 行内输入（搜索框、评论区、代理 Host/Port、DNS 覆盖…）靠显式写
      // `border: InputBorder.none` 表达「不要边框」，而 InputDecorator 在
      // enabledBorder 为空时会回落到 theme 的 enabledBorder —— 一旦全局给了，
      // 这些输入框会平白多出一圈圆角描边、聚焦时还冒出强调色边。
      // 同样不能在这里开 `filled`：它们会在行里冒出一块灰色实心块。
      inputDecorationTheme: kcInputDefaultBorder(
        scheme: scheme,
        isDark: isDark,
      ),
    );

    // AMOLED 纯黑：去掉彩色按钮，改为黑灰底 + 白字 + 细描边，
    // 在纯黑背景上呈现「黑灰高对比」的精髓。
    if (grayscale) {
      const buttonBg = Color(0xFF242424);
      const buttonBorder = Color(0xFF3D3D3D);
      final overlay = WidgetStatePropertyAll(
        Colors.white.withValues(alpha: 0.08),
      );
      final shape = WidgetStatePropertyAll<OutlinedBorder>(
        const StadiumBorder(),
      );
      return theme.copyWith(
        // 勾选/单选在纯黑外观下也必须零彩色：用浅灰填充 + 深色勾，
        // 比深灰块更清楚，也不会比开关更抢眼。
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? scheme.primary : null,
          ),
          checkColor: const WidgetStatePropertyAll(Colors.black),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kcRadius6),
          ),
        ),
        radioTheme: RadioThemeData(
          fillColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? scheme.primary : null,
          ),
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: scheme.primary,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: ButtonStyle(
            backgroundColor: const WidgetStatePropertyAll(buttonBg),
            foregroundColor: const WidgetStatePropertyAll(Colors.white),
            side: const WidgetStatePropertyAll(
              BorderSide(color: buttonBorder, width: 1),
            ),
            overlayColor: overlay,
            shape: shape,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ButtonStyle(
            backgroundColor: const WidgetStatePropertyAll(buttonBg),
            foregroundColor: const WidgetStatePropertyAll(Colors.white),
            shadowColor: const WidgetStatePropertyAll(Colors.transparent),
            elevation: const WidgetStatePropertyAll(0),
            side: const WidgetStatePropertyAll(
              BorderSide(color: buttonBorder, width: 1),
            ),
            overlayColor: overlay,
            shape: shape,
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: ButtonStyle(
            foregroundColor: const WidgetStatePropertyAll(Colors.white),
            side: const WidgetStatePropertyAll(
              BorderSide(color: buttonBorder, width: 1),
            ),
            overlayColor: overlay,
            shape: shape,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: ButtonStyle(
            foregroundColor: const WidgetStatePropertyAll(Colors.white),
            overlayColor: overlay,
            shape: shape,
          ),
        ),
      );
    }
    // 浅色 / 深色（含墨黑主题）：主按钮恒为强调色 + 反色前景，次级按钮（取消、
    // 跳转说明等）走中性灰文字。强调色随主题：品牌红 → kcBrandColor；墨黑 →
    // scheme.onSurface（浅色近黑 / 深色近白），前景反色（深色墨黑用表面色）。
    final Color accent = ink ? scheme.onSurface : kcBrandColor;
    final Color onAccent = ink && isDark ? scheme.surface : Colors.white;
    final Color disabledBg = scheme.onSurface.withValues(alpha: 0.08);
    final Color disabledFg = scheme.onSurface.withValues(alpha: 0.38);
    return theme.copyWith(
      // 勾选 / 单选 / 进度条统一走当前强调色：它们是最常出现「选中」语义的
      // 原生控件，不能各自跑偏。
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : null,
        ),
        checkColor: WidgetStatePropertyAll(onAccent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kcRadius6),
        ),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : null,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: accent),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? disabledBg
                : accent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? disabledFg
                : onAccent,
          ),
          overlayColor: WidgetStatePropertyAll(
            Colors.white.withValues(alpha: 0.10),
          ),
          elevation: const WidgetStatePropertyAll(0),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(scheme.onSurfaceVariant),
          overlayColor: WidgetStatePropertyAll(
            scheme.onSurfaceVariant.withValues(alpha: 0.08),
          ),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(StadiumBorder()),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (appdata.settings['authorizationRequired']) {
      home = AuthPage(
        onSuccessfulAuth: () {
          App.rootContext.toReplacement(() => const MainPage());
        },
      );
    } else {
      home = const MainPage();
    }
    // 不再采用系统壁纸动态色（Android 12+）。动态色会把浅色主题的 primary
    // 染成壁纸的蓝/紫，分页「前进」、弹窗按钮、次级胶囊图标就跟着变蓝，和
    // 品牌红设计直接打架。「主题色」里显式选的颜色仍然生效，默认值落到品牌红。
    return DynamicColorBuilder(
      builder: (_, __) {
        final pair = translateColorSetting();
        final Color primary = pair.$1;
        final Color secondary = pair.$2;
        const Color? tertiary = null;
        return MaterialApp(
          key: ValueKey(appdata.settings['language'] ?? 'system'),
          title: "KongComic".tl,
          home: home,
          scrollBehavior: const _NeutralOverscrollScrollBehavior(),
          debugShowCheckedModeBanner: false,
          theme: getTheme(primary, secondary, tertiary, Brightness.light),
          navigatorKey: App.rootNavigatorKey,
          darkTheme: getTheme(
            primary,
            secondary,
            tertiary,
            Brightness.dark,
            amoled: appdata.isAmoledMode,
          ),
          themeMode: switch (appdata.settings['theme_mode']) {
            'light' => ThemeMode.light,
            'dark' => ThemeMode.dark,
            'amoled' => ThemeMode.dark,
            _ => ThemeMode.system,
          },
          themeAnimationDuration: const Duration(milliseconds: 200),
          themeAnimationCurve: Curves.easeOutCubic,
          color: Colors.transparent,
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          locale: () {
            var lang = appdata.settings['language'];
            if (lang == 'system') {
              return null;
            }
            return switch (lang) {
              'zh-CN' => const Locale('zh', 'CN'),
              'zh-TW' => const Locale('zh', 'TW'),
              'ja-JP' => const Locale('ja', 'JP'),
              'en-US' => const Locale('en'),
              _ => null,
            };
          }(),
          supportedLocales: const [
            Locale('zh', 'CN'),
            Locale('zh', 'TW'),
            Locale('ja', 'JP'),
            Locale('en'),
          ],
          builder: (context, widget) {
            ErrorWidget.builder = (details) {
              Log.error(
                "Unhandled Exception",
                "${details.exception}\n${details.stack}",
              );
              return Material(
                child: Center(child: Text(details.exception.toString())),
              );
            };
            if (widget != null) {
              /// 如果无法检测到状态栏高度设定指定高度
              /// https://github.com/flutter/flutter/issues/161086
              var isPaddingCheckError =
                  MediaQuery.of(context).viewPadding.top <= 0 ||
                  MediaQuery.of(context).viewPadding.top > 200;

              if (isPaddingCheckError && Platform.isAndroid) {
                // 只补状态栏顶部：原先整份 viewPadding/padding 被替换成
                // EdgeInsets.only(top:15,bottom:15)，横屏挖孔区的左右 insets
                // 与底部手势区一起被抹掉，内容会钻进刘海 / 压住导航条。
                final mq = MediaQuery.of(context);
                widget = MediaQuery(
                  data: mq.copyWith(
                    viewPadding: mq.viewPadding.copyWith(top: 15),
                    padding: mq.padding.copyWith(top: 15),
                  ),
                  child: widget,
                );
              }

              widget = OverlayWidget(widget);
              if (App.isDesktop) {
                widget = Shortcuts(
                  shortcuts: {
                    LogicalKeySet(LogicalKeyboardKey.escape):
                        VoidCallbackIntent(App.pop),
                  },
                  child: MouseBackDetector(
                    onTapDown: App.pop,
                    child: WindowFrame(widget),
                  ),
                );
              }
              // 兼容尚未迁移到 material_ui 的第三方依赖（flutter_markdown_plus /
              // photo_view / flutter_reorderable_grid_view / shimmer_animation 等），
              // 将新版 ThemeData 与 Localizations 桥接给旧包子树。
              // ignore: deprecated_member_use
              return MaterialUiCompatibilityBridge(
                child: _SystemUiProvider(
                  Material(
                    color: App.isLinux ? Colors.transparent : null,
                    child: widget,
                  ),
                ),
              );
            }
            throw ('widget is null');
          },
        );
      },
    );
  }
}

class _SystemUiProvider extends StatelessWidget {
  const _SystemUiProvider(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    var brightness = Theme.of(context).brightness;
    SystemUiOverlayStyle systemUiStyle;
    if (brightness == Brightness.light) {
      systemUiStyle = SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemStatusBarContrastEnforced: false,
        // API 29+ 在导航栏透明时默认加一层半透明对比度保护（scrim），
        // 会在手势条区域留下一条灰底，和边到边的全透明设计不一致。
        systemNavigationBarContrastEnforced: false,
      );
    } else {
      systemUiStyle = SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiStyle,
      child: child,
    );
  }
}

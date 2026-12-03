import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';
import 'package:kong_comic/utils/translations.dart';
import 'package:kong_comic/components/components.dart';
import 'package:kong_comic/foundation/context.dart';
import 'package:kong_comic/foundation/log.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.onSuccessfulAuth});

  final void Function()? onSuccessfulAuth;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  @override
  void initState() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (SchedulerBinding.instance.lifecycleState !=
          AppLifecycleState.paused) {
        auth();
      }
    });
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: kcSpaceLg),
              padding: const EdgeInsets.all(kcSpaceLg),
              decoration: BoxDecoration(
                color: kcTonalCard(context),
                borderRadius: BorderRadius.circular(kcSurfaceRadius),
                border: Border.all(
                  color: kcTonalBorder(context),
                  width: kcHairline,
                ),
                boxShadow: kcClashCardShadow(context),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: kcAccentSurface(context, alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: KcIcon(
                      Symbols.lock_rounded,
                      size: 28,
                      color: kcBrandAdaptive(context),
                    ),
                  ),
                  const SizedBox(height: kcSpaceLg),
                  Text(
                    "Authentication Required".tl,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: kcSectionTitle,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: kcSpaceLg),
                  SizedBox(
                    width: double.infinity,
                    child: KcPressScale(
                      pressedScale: 0.96,
                      child: Material(
                        color: kcAccentColor(context),
                        borderRadius: BorderRadius.circular(kcPillRadius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: auth,
                          child: SizedBox(
                            height: kcMinTapTarget,
                            child: Center(
                              child: Text(
                                "Continue".tl,
                                style: const TextStyle(
                                  fontSize: kcBody,
                                  fontWeight: FontWeight.w600,
                                  color: kcOnAccentColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void auth() async {
    var localAuth = LocalAuthentication();
    // 能力查询本身也会抛（没有生物识别硬件、ROM 的 BiometricManager 报错）。
    // 这一步失败时宁可放行：这是 App 内的一道软锁，把用户永久锁在外面比
    // 少一次校验糟糕得多。
    bool canAuthenticate;
    try {
      canAuthenticate =
          await localAuth.canCheckBiometrics ||
          await localAuth.isDeviceSupported();
    } catch (e, s) {
      Log.error("Auth", "Failed to query biometric capability: $e", s);
      widget.onSuccessfulAuth?.call();
      return;
    }
    if (!canAuthenticate) {
      widget.onSuccessfulAuth?.call();
      return;
    }
    // 生物识别不是「调用必然成功」的 API：没有录入指纹、系统临时锁死
    // （连续失败）、厂商 ROM 的 BiometricPrompt 异常都会从这里抛
    // PlatformException。以前完全不接，异常被 runZonedGuarded 吞掉，界面
    // 表现是「点了继续没有任何反应」，用户被留在锁屏页出不去。
    bool isAuthorized;
    try {
      isAuthorized = await localAuth.authenticate(
        localizedReason: "Please authenticate to continue".tl,
        authMessages: [
          AndroidAuthMessages(
            signInTitle: "Sign in".tl,
            signInHint: "Verify your identity".tl,
            cancelButton: "Cancel".tl,
          ),
          IOSAuthMessages(
            cancelButton: "Cancel".tl,
            localizedFallbackTitle: "Use password".tl,
          ),
        ],
      );
    } catch (e, s) {
      Log.error("Auth", "Failed to authenticate: $e", s);
      if (mounted) {
        context.showMessage(
          message: "Authentication failed. Please try again.".tl,
        );
      }
      return;
    }
    if (isAuthorized) {
      widget.onSuccessfulAuth?.call();
    }
  }
}

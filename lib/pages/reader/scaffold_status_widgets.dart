part of 'reader.dart';

class _BatteryWidget extends StatefulWidget {
  @override
  _BatteryWidgetState createState() => _BatteryWidgetState();
}

class _BatteryWidgetState extends State<_BatteryWidget> {
  late Battery _battery;
  late int _batteryLevel = 100;
  Timer? _timer;
  StreamSubscription<BatteryState>? _stateSub;
  bool _hasBattery = false;
  BatteryState state = BatteryState.unknown;

  @override
  void initState() {
    super.initState();
    _battery = Battery();
    _checkBatteryAvailability();
  }

  void _checkBatteryAvailability() async {
    try {
      _batteryLevel = await _battery.batteryLevel;
      if (!mounted) return;
      state = await _battery.batteryState;
      if (!mounted) return;
      if (_batteryLevel >= 0) {
        setState(() {
          _hasBattery = true;
        });
        // 充电状态改用事件流推送，电量改 30 秒轮询，避免每秒两次 MethodChannel 通信。
        _stateSub = _battery.onBatteryStateChanged.listen((s) {
          if (!mounted || state == s) return;
          setState(() => state = s);
        });
        _timer = Timer.periodic(const Duration(seconds: 30), (timer) async {
          try {
            final level = await _battery.batteryLevel;
            if (!mounted) {
              timer.cancel();
              return;
            }
            if (_batteryLevel != level) {
              setState(() => _batteryLevel = level);
            }
          } catch (_) {
            // 读失败跳过本周期。
          }
        });
      }
    } catch (_) {
      // ignore
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasBattery) {
      return const SizedBox.shrink(); //Empty Widget
    }
    return _batteryInfo(_batteryLevel);
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Widget _batteryInfo(int batteryLevel) {
    // 四档就够：满 / 中 / 低 / 空。原来的阈值表是 96/84/72 都画「满」、
    // 60/48 都画「低」、36/24/12 都画「空」、<12 又回到「低」—— 60% 就显示
    // 低电量图标，真正危险的 <12% 反而不标红，和旁边的百分比自相矛盾。
    final color = context.colorScheme;
    final iconColor = batteryLevel >= 20
        ? color.onSurface
        : color.error;
    Widget batteryIcon;
    if (state == BatteryState.charging) {
      batteryIcon = KcIcon(Symbols.battery_charging_full_rounded, size: 16, color: color.onSurface);
    } else if (batteryLevel >= 80) {
      batteryIcon = KcIcon(Symbols.battery_full_rounded, size: 16, color: iconColor);
    } else if (batteryLevel >= 40) {
      batteryIcon = KcIcon(Symbols.battery_4_bar_rounded, size: 16, color: iconColor);
    } else if (batteryLevel >= 20) {
      batteryIcon = KcIcon(Symbols.battery_2_bar_rounded, size: 16, color: iconColor);
    } else {
      batteryIcon = KcIcon(Symbols.battery_0_bar_rounded, size: 16, color: iconColor);
    }

    return Row(
      children: [
        batteryIcon,
        Stack(
          children: [
            Text(
              '$batteryLevel%',
              style: TextStyle(
                fontSize: kcBody,
                foreground: Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.4
                  ..color = Colors.black54,
              ),
            ),
            Text(
              '$batteryLevel%',
              // 与左下角页码同一套「白字 + 深色描边/阴影」：原来第二层没写
              // 颜色，继承 onSurface —— 亮色主题下读深色漫画页直接看不见。
              style: TextStyle(
                fontSize: kcBody,
                color: Colors.white,
                shadows: [Shadow(color: Colors.black54, blurRadius: 3)],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ClockWidget extends StatefulWidget {
  @override
  _ClockWidgetState createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<_ClockWidget> {
  late String _currentTime;
  late Timer _timer;

  @override
  void initState() {
    super.initState();
    _currentTime = _getCurrentTime();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final time = _getCurrentTime();
      if (_currentTime != time) {
        setState(() {
          _currentTime = time;
        });
      }
    });
  }

  String _getCurrentTime() {
    final now = DateTime.now();
    return "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Text(
          _currentTime,
          style: TextStyle(
            fontSize: kcBody,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = context.colorScheme.onInverseSurface,
          ),
        ),
        Text(_currentTime),
      ],
    );
  }
}

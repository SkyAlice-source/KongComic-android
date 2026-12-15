part of 'reader.dart';

class _ReaderGestureDetector extends StatefulWidget {
  const _ReaderGestureDetector({required this.child});

  final Widget child;

  @override
  State<_ReaderGestureDetector> createState() => _ReaderGestureDetectorState();
}

class _ReaderGestureDetectorState
    extends AutomaticGlobalState<_ReaderGestureDetector> {
  late TapGestureRecognizer _tapGestureRecognizer;

  static const _kDoubleTapMaxTime = Duration(milliseconds: 200);

  static const _kLongPressMinTime = Duration(milliseconds: 500);

  static const _kDoubleTapMaxDistanceSquared = 20.0 * 20.0;

  final _dragListeners = <_DragListener>[];

  int fingers = 0;

  /// 已计入 [fingers] 的触点。工具栏区域 / 零坐标事件在 onPointerDown 就提前
  /// return，onPointerUp 却仍会无条件递减，会把另一根还按在内容区的手指算掉。
  final Set<int> _countedPointers = {};

  void _releasePointer(int pointer) {
    if (_countedPointers.remove(pointer)) {
      fingers = _countedPointers.length;
    }
  }

  late _ReaderState reader;

  /// Whether a point falls within the visible toolbar area.
  /// When toolbars are open, taps there should be handled by the toolbar
  /// buttons (IconButton etc.), not by the reader gesture detector.
  bool _isInToolbarArea(Offset position) {
    final scaffold = context.readerScaffold;
    if (!scaffold.isOpen) return false;
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    // Top toolbar area —— 用 state 上的动态高度（顶栏会随系统字号长高），
    // 用常量会把顶栏下方的阅读区误判成工具栏而吞掉翻页点击。
    if (position.dy < scaffold.topBarHeight + topPadding) {
      return true;
    }
    // Bottom toolbar area
    final screenHeight = MediaQuery.of(context).size.height;
    // 横屏底栏是单行（更矮），必须用 state 上的动态高度，不能用常量，
    // 否则横屏下底栏上方的空白会被误判成「工具栏区域」而吞掉翻页点击。
    if (position.dy > screenHeight - scaffold.bottomBarHeight - bottomPadding) {
      return true;
    }
    return false;
  }

  @override
  void initState() {
    _tapGestureRecognizer = TapGestureRecognizer()
      ..onTapUp = onTapUp
      ..onSecondaryTapUp = (details) {};
    super.initState();
    context.readerScaffold._gestureDetectorState = this;
    reader = context.reader;
  }

  @override
  void dispose() {
    _tapGestureRecognizer.dispose();
    _dragListeners.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.position == Offset.zero) {
          _previousEvent = null;
          return;
        }
        if (_isInToolbarArea(event.position)) {
          return;
        }
        _countedPointers.add(event.pointer);
        fingers = _countedPointers.length;
        _lastTapPointer = event.pointer;
        _lastTapMoveDistance = Offset.zero;
        _longPressTriggered = false;
        _tapGestureRecognizer.addPointer(event);
        if (_dragInProgress) {
          for (var dragListener in _dragListeners) {
            dragListener.onStart?.call(event.position);
          }
          _dragInProgress = false;
        }
        Future.delayed(_kLongPressMinTime, () {
          if (!mounted) return;
          if (_lastTapPointer == event.pointer &&
              fingers == 1 &&
              _lastTapMoveDistance != null) {
            if (_lastTapMoveDistance!.distanceSquared >= 20.0 * 20.0) {
              _dragInProgress = true;
              for (var dragListener in _dragListeners) {
                dragListener.onStart?.call(event.position);
                dragListener.onMove?.call(_lastTapMoveDistance!);
              }
            } else if (!reader.isOnChapterCommentsPage &&
                !reader.isLoading &&
                !context.readerScaffold.isOpen) {
              _longPressTriggered = true;
              _previousEvent = null;
              HapticFeedback.mediumImpact();
              context.readerScaffold.openQuickPageMenu(event.position);
            }
          }
        });
      },
      onPointerMove: (event) {
        if (event.pointer == _lastTapPointer) {
          _lastTapMoveDistance = event.delta + _lastTapMoveDistance!;
        }
        if (_dragInProgress) {
          for (var dragListener in _dragListeners) {
            dragListener.onMove?.call(event.delta);
          }
        }
      },
      onPointerUp: (event) {
        _releasePointer(event.pointer);
        if (_dragInProgress) {
          for (var dragListener in _dragListeners) {
            dragListener.onEnd?.call();
          }
          _dragInProgress = false;
        }
        _lastTapPointer = null;
        _lastTapMoveDistance = null;
      },
      onPointerCancel: (event) {
        _releasePointer(event.pointer);
        if (_dragInProgress) {
          for (var dragListener in _dragListeners) {
            dragListener.onEnd?.call();
          }
          _dragInProgress = false;
        }
        _lastTapPointer = null;
        _lastTapMoveDistance = null;
      },
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          onMouseWheel(event.scrollDelta.dy > 0);
        }
      },
      child: widget.child,
    );
  }

  void onMouseWheel(bool forward) {
    if (HardwareKeyboard.instance.isControlPressed) {
      return;
    }
    if (context.reader.mode.key.startsWith('gallery')) {
      if (forward) {
        if (!context.reader.toNextPage() &&
            !context.reader.isLastChapterOfGroup) {
          context.reader.toNextChapter();
        }
      } else {
        if (!context.reader.toPrevPage() &&
            !context.reader.isFirstChapterOfGroup) {
          context.reader.toPrevChapter(toLastPage: true);
        }
      }
    }
  }

  TapUpDetails? _previousEvent;

  int? _lastTapPointer;

  Offset? _lastTapMoveDistance;

  bool _dragInProgress = false;

  bool _longPressTriggered = false;

  bool get _enableDoubleTapToZoom => appdata.settings.getReaderSetting(
    reader.cid,
    reader.type.sourceKey,
    'enableDoubleTapToZoom',
  );

  void onTapUp(TapUpDetails event) {
    if (_longPressTriggered) {
      _longPressTriggered = false;
      _previousEvent = null;
      return;
    }
    if (event.globalPosition == Offset.zero &&
        event.localPosition == Offset.zero) {
      _previousEvent = null;
      return;
    }
    final location = event.globalPosition;
    if (!_enableDoubleTapToZoom) {
      onTap(location);
      return;
    }
    final previousLocation = _previousEvent?.globalPosition;
    if (previousLocation != null) {
      if ((location - previousLocation).distanceSquared <
          _kDoubleTapMaxDistanceSquared) {
        onDoubleTap(location);
        _previousEvent = null;
        return;
      } else {
        onTap(previousLocation);
      }
    }
    _previousEvent = event;
    Future.delayed(_kDoubleTapMaxTime, () {
      if (!mounted) return;
      if (_previousEvent == event) {
        onTap(location);
        _previousEvent = null;
      }
    });
  }

  void onTap(Offset location) {
    // Safety: ignore taps in toolbar area (onPointerDown should already
    // have blocked them, but this prevents any race condition)
    if (_isInToolbarArea(location)) {
      return;
    }
    if (reader._imageViewController?.handleOnTap(location) ?? false) {
      return;
    } else if (context.readerScaffold.isOpen) {
      context.readerScaffold.openOrClose();
    } else {
      if (reader.isOnChapterCommentsPage) {
        return;
      }
      if (appdata.settings.getReaderSetting(
        reader.cid,
        reader.type.sourceKey,
        'enableTapToTurnPages',
      )) {
        final layout = appdata.settings['tapZoneLayout'] ?? 'default';
        final width = context.width;
        final height = context.height;
        final x = location.dx;
        final y = location.dy;

        bool isLeft = false, isRight = false, isTop = false, isBottom = false;

        switch (layout) {
          case 'leftRight':
            isLeft = x < width * 0.3;
            isRight = x > width * 0.7;
          case 'rightOnly':
            isRight = x > width * 0.5;
          case 'leftOnly':
            isLeft = x < width * 0.5;
          case 'edge':
            isLeft = x < width * 0.15;
            isRight = x > width * 0.85;
            isTop = y < height * 0.15;
            isBottom = y > height * 0.7;
          default: // 'default'
            isLeft = x < width * 0.3;
            isRight = x > width * 0.7;
            isTop = y < height * 0.3;
            isBottom = y > height * 0.7;
        }

        bool isCenter = false;
        var prev = () => context.reader.toPrevPage();
        var next = () => context.reader.toNextPage();
        if (appdata.settings.getReaderSetting(
          reader.cid,
          reader.type.sourceKey,
          'reverseTapToTurnPages',
        )) {
          prev = () => context.reader.toNextPage();
          next = () => context.reader.toPrevPage();
        }
        switch (context.reader.mode) {
          case ReaderMode.galleryLeftToRight:
          case ReaderMode.continuousLeftToRight:
            if (isLeft) {
              prev();
            } else if (isRight) {
              next();
            } else {
              isCenter = true;
            }
          case ReaderMode.galleryRightToLeft:
          case ReaderMode.continuousRightToLeft:
            if (isLeft) {
              next();
            } else if (isRight) {
              prev();
            } else {
              isCenter = true;
            }
          case ReaderMode.galleryTopToBottom:
          case ReaderMode.continuousTopToBottom:
            if (isTop) {
              prev();
            } else if (isBottom) {
              next();
            } else {
              isCenter = true;
            }
        }
        if (!isCenter) {
          return;
        }
      }
      context.readerScaffold.openOrClose();
    }
  }

  void onDoubleTap(Offset location) {
    context.reader._imageViewController?.handleDoubleTap(location);
  }

  void addDragListener(_DragListener listener) {
    _dragListeners.add(listener);
  }

  void removeDragListener(_DragListener listener) {
    _dragListeners.remove(listener);
  }

  @override
  Object? get key => "reader_gesture";

  void copyImage(Offset location) async {
    var controller = reader._imageViewController;
    if (controller == null) return;
    var image = await controller.getImageByOffset(location);
    if (!mounted) return;
    if (image != null) {
      writeImageToClipboard(image);
    } else {
      context.showMessage(message: "No Image".tl);
    }
  }

  void saveImage(Offset location) async {
    var controller = reader._imageViewController;
    if (controller == null) return;
    var image = await controller.getImageByOffset(location);
    if (!mounted) return;
    if (image != null) {
      var filetype = detectFileType(image);
      var page = reader.page;
      var ep = reader.chapter;
      var name = reader.widget.name;
      saveFile(filename: "${name}_EP${ep}_P$page$filetype.ext", data: image);
    } else {
      context.showMessage(message: "No Image".tl);
    }
  }
}

class _DragListener {
  void Function(Offset point)? onStart;
  void Function(Offset offset)? onMove;
  void Function()? onEnd;

  _DragListener({this.onMove, this.onEnd});
}

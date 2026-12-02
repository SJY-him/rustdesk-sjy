import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/utils/ios_pointer_lock.dart';

import './gestures.dart';

class RawKeyFocusScope extends StatelessWidget {
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final InputModel inputModel;
  final Widget child;

  RawKeyFocusScope({
    this.focusNode,
    this.onFocusChange,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // https://github.com/flutter/flutter/issues/154053
    final useRawKeyEvents = isLinux && !isWeb;
    // FIXME: On Windows, `AltGr` will generate `Alt` and `Control` key events,
    // while `Alt` and `Control` are separated key events for en-US input method.
    return FocusScope(
        autofocus: true,
        child: Focus(
            autofocus: true,
            canRequestFocus: true,
            focusNode: focusNode,
            onFocusChange: onFocusChange,
            onKey: useRawKeyEvents
                ? (FocusNode data, RawKeyEvent event) =>
                    inputModel.handleRawKeyEvent(event)
                : null,
            onKeyEvent: useRawKeyEvents
                ? null
                : (FocusNode node, KeyEvent event) =>
                    inputModel.handleKeyEvent(event),
            child: child));
  }
}

// For virtual mouse when using the mouse mode on mobile.
// Special hold-drag mode: one finger holds a button (left/right button), another finger pans.
// This flag is to override the scale gesture to a pan gesture.
bool isSpecialHoldDragActive = false;
// Cache the last focal point to calculate deltas in special hold-drag mode.
Offset _lastSpecialHoldDragFocalPoint = Offset.zero;

class RawTouchGestureDetectorRegion extends StatefulWidget {
  final Widget child;
  final FFI ffi;
  final bool isCamera;
  late final InputModel inputModel = ffi.inputModel;
  late final FfiModel ffiModel = ffi.ffiModel;

  RawTouchGestureDetectorRegion({
    required this.child,
    required this.ffi,
    this.isCamera = false,
  });

  @override
  State<RawTouchGestureDetectorRegion> createState() =>
      _RawTouchGestureDetectorRegionState();
}

/// touchMode only:
///   LongPress -> right click
///   OneFingerPan -> start/end -> left down start/end
///   onDoubleTapDown -> move to
///   onLongPressDown => move to
///
/// mouseMode only:
///   DoubleFiner -> right click
///   HoldDrag -> left drag
class _RawTouchGestureDetectorRegionState
    extends State<RawTouchGestureDetectorRegion> {
  Offset _cacheLongPressPosition = Offset(0, 0);
  // Timestamp of the last long press event.
  int _cacheLongPressPositionTs = 0;
  double _mouseScrollIntegral = 0; // mouse scroll speed controller
  double _scale = 1;

  // Workaround tap down event when two fingers are used to scale(mobile)
  TapDownDetails? _lastTapDownDetails;

  PointerDeviceKind? lastDeviceKind;

  // For touch mode, onDoubleTap
  // `onDoubleTap()` does not provide the position of the tap event.
  Offset _lastPosOfDoubleTapDown = Offset.zero;
  bool _touchModePanStarted = false;
  Offset _doubleFinerTapPosition = Offset.zero;

  // For mouse mode, we need to block the events when the cursor is in a blocked area.
  // So we need to cache the last tap down position.
  Offset? _lastTapDownPositionForMouseMode;
  // Cache global position for onTap (which lacks position info).
  Offset? _lastTapDownGlobalPosition;

  FFI get ffi => widget.ffi;
  FfiModel get ffiModel => widget.ffiModel;
  InputModel get inputModel => widget.inputModel;
  bool get handleTouch => (isDesktop || isWebDesktop) || ffiModel.touchMode;
  SessionID get sessionId => ffi.sessionId;
  bool get canvasLocked => isMobile && ffi.canvasModel.locked;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ffiModel,
      builder: (context, _) {
        if (isMobile &&
            ffiModel.touchMode &&
            !ffiModel.isPeerMobile &&
            !widget.isCamera) {
          return _DirectTouchSurface(
            ffi: ffi,
            child: widget.child,
          );
        }
        return RawGestureDetector(
          child: widget.child,
          gestures: makeGestures(context),
        );
      },
    );
  }

  bool isNotTouchBasedDevice() {
    return !kTouchBasedDeviceKinds.contains(lastDeviceKind);
  }

  // Mobile, mouse mode.
  // Check if should block the mouse tap event (`_lastTapDownPositionForMouseMode`).
  bool shouldBlockMouseModeEvent() {
    return _lastTapDownPositionForMouseMode != null &&
        ffi.cursorModel.shouldBlock(_lastTapDownPositionForMouseMode!.dx,
            _lastTapDownPositionForMouseMode!.dy);
  }

  onTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    _lastTapDownGlobalPosition = d.globalPosition;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      // Desktop or mobile "Touch mode"
      _lastTapDownDetails = d;
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onTapUp(TapUpDetails d) async {
    final TapDownDetails? lastTapDownDetails = _lastTapDownDetails;
    _lastTapDownDetails = null;
    if (isNotTouchBasedDevice()) {
      return;
    }
    // Filter duplicate touch tap events on iOS (Magic Mouse issue).
    if (inputModel.shouldIgnoreTouchTap(d.globalPosition)) {
      return;
    }
    if (handleTouch) {
      final isMoved =
          await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
      if (isMoved) {
        // If pan already handled 'down', don't send it again.
        if (lastTapDownDetails != null && !_touchModePanStarted) {
          await inputModel.tapDown(MouseButtons.left);
        }
        await inputModel.tapUp(MouseButtons.left);
      }
    }
  }

  onTap() async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    // Filter duplicate touch tap events on iOS (Magic Mouse issue).
    final lastPos = _lastTapDownGlobalPosition;
    if (lastPos != null && inputModel.shouldIgnoreTouchTap(lastPos)) {
      return;
    }
    if (!handleTouch) {
      // Cannot use `_lastTapDownDetails` because Flutter calls `onTapUp` before `onTap`, clearing the cached details.
      // Using `_lastTapDownPositionForMouseMode` instead.
      if (shouldBlockMouseModeEvent()) {
        return;
      }
      // Mobile, "Mouse mode"
      await inputModel.tap(MouseButtons.left);
    }
  }

  onDoubleTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onDoubleTap() async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (ffiModel.touchMode && ffi.cursorModel.lastIsBlocked) {
      return;
    }
    if (handleTouch &&
        !ffi.cursorModel.isInRemoteRect(_lastPosOfDoubleTapDown)) {
      return;
    }
    // Check if the position is in a blocked area when using the mouse mode.
    if (!handleTouch) {
      if (shouldBlockMouseModeEvent()) {
        return;
      }
    }
    await inputModel.tap(MouseButtons.left);
    await inputModel.tap(MouseButtons.left);
  }

  onLongPressDown(LongPressDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      _lastPosOfDoubleTapDown = d.localPosition;
      _cacheLongPressPosition = d.localPosition;
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }
      _cacheLongPressPositionTs = DateTime.now().millisecondsSinceEpoch;
      if (ffiModel.isPeerMobile) {
        await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
        await inputModel.tapDown(MouseButtons.left);
      }
    } else {
      _lastTapDownPositionForMouseMode = d.localPosition;
    }
  }

  onLongPressUp() async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      await inputModel.tapUp(MouseButtons.left);
    }
  }

  // for mobiles
  onLongPress() async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!ffi.ffiModel.isPeerMobile) {
      if (handleTouch) {
        final isMoved = await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
        if (!isMoved) {
          return;
        }
      } else {
        if (shouldBlockMouseModeEvent()) {
          return;
        }
      }
      await inputModel.tap(MouseButtons.right);
    } else {
      // It's better to send a message to tell the controlled device that the long press event is triggered.
      // We're now using a `TimerTask` in `InputService.kt` to decide whether to trigger the long press event.
      // It's not accurate and it's better to use the same detection logic in the controlling side.
    }
  }

  onLongPressMoveUpdate(LongPressMoveUpdateDetails d) async {
    if (!ffiModel.isPeerMobile || isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    }
  }

  onDoubleFinerTapDown(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    _doubleFinerTapPosition = d.localPosition;
    // ignore for desktop and mobile
  }

  onDoubleFinerTap(TapDownDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }

    // mobile mouse mode or desktop touch screen
    final isMobileMouseMode = isMobile && !ffiModel.touchMode;
    // We can't use `d.localPosition` here because it's always (0, 0) on desktop.
    final isDesktopInRemoteRect = (isDesktop || isWebDesktop) &&
        ffi.cursorModel.isInRemoteRect(_doubleFinerTapPosition);
    if (isMobileMouseMode || isDesktopInRemoteRect) {
      await inputModel.tap(MouseButtons.right);
    }
  }

  onHoldDragStart(DragStartDetails d) async {
    lastDeviceKind = d.kind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      if (isSpecialHoldDragActive) return;
      await inputModel.sendMouse('down', MouseButtons.left);
    }
  }

  onHoldDragUpdate(DragUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      if (isSpecialHoldDragActive) return;
      await ffi.cursorModel.updatePan(d.delta, d.localPosition, handleTouch);
    }
  }

  onHoldDragEnd(DragEndDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (!handleTouch) {
      await inputModel.sendMouse('up', MouseButtons.left);
    }
  }

  onOneFingerPanStart(BuildContext context, DragStartDetails d) async {
    final TapDownDetails? lastTapDownDetails = _lastTapDownDetails;
    _lastTapDownDetails = null;
    lastDeviceKind = d.kind ?? lastDeviceKind;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (handleTouch) {
      if (lastTapDownDetails != null) {
        await ffi.cursorModel.move(lastTapDownDetails.localPosition.dx,
            lastTapDownDetails.localPosition.dy);
      }
      if (ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
        return;
      }
      if (!ffi.cursorModel.isInRemoteRect(d.localPosition)) {
        return;
      }

      _touchModePanStarted = true;
      if (isDesktop || isWebDesktop) {
        ffi.cursorModel.trySetRemoteWindowCoords();
      }

      // Workaround for the issue that the first pan event is sent a long time after the start event.
      // If the time interval between the start event and the first pan event is less than 500ms,
      // we consider to use the long press position as the start position.
      //
      // TODO: We should find a better way to send the first pan event as soon as possible.
      if (DateTime.now().millisecondsSinceEpoch - _cacheLongPressPositionTs <
          500) {
        await ffi.cursorModel
            .move(_cacheLongPressPosition.dx, _cacheLongPressPosition.dy);
      }
      // In relative mouse mode, skip mouse down - only send movement via sendMobileRelativeMouseMove
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('down', MouseButtons.left);
      }
      await ffi.cursorModel.move(d.localPosition.dx, d.localPosition.dy);
    } else {
      final offset = ffi.cursorModel.offset;
      final cursorX = offset.dx;
      final cursorY = offset.dy;
      final visible =
          ffi.cursorModel.getVisibleRect().inflate(1); // extend edges
      final size = MediaQueryData.fromView(View.of(context)).size;
      if (!visible.contains(Offset(cursorX, cursorY))) {
        await ffi.cursorModel.move(size.width / 2, size.height / 2);
      }
    }
  }

  onOneFingerPanUpdate(DragUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (ffi.cursorModel.shouldBlock(d.localPosition.dx, d.localPosition.dy)) {
      return;
    }
    if (handleTouch && !_touchModePanStarted) {
      return;
    }
    // In relative mouse mode, send delta directly without position tracking.
    if (inputModel.relativeMouseMode.value) {
      await inputModel.sendMobileRelativeMouseMove(d.delta.dx, d.delta.dy);
    } else {
      await ffi.cursorModel.updatePan(d.delta, d.localPosition, handleTouch);
    }
  }

  onOneFingerPanEnd(DragEndDetails d) async {
    _touchModePanStarted = false;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (isDesktop || isWebDesktop) {
      ffi.cursorModel.clearRemoteWindowCoords();
    }
    if (handleTouch) {
      // In relative mouse mode, skip mouse up - matches the skipped mouse down in onOneFingerPanStart
      if (!inputModel.relativeMouseMode.value) {
        await inputModel.sendMouse('up', MouseButtons.left);
      }
    }
  }

  // Reset `_touchModePanStarted` if the one-finger pan gesture is cancelled
  // or rejected by the gesture arena. Without this, the flag can remain
  // stuck in the "started" state and cause issues such as the Magic Mouse
  // double-click problem on iPad with magic mouse.
  onOneFingerPanCancel() {
    _touchModePanStarted = false;
  }

  // scale + pan event
  onTwoFingerScaleStart(ScaleStartDetails d) {
    _lastTapDownDetails = null;
    if (isNotTouchBasedDevice()) {
      return;
    }
    if (isSpecialHoldDragActive) {
      // Initialize the last focal point to calculate deltas manually.
      _lastSpecialHoldDragFocalPoint = d.focalPoint;
    }
  }

  onTwoFingerScaleUpdate(ScaleUpdateDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }

    // If in special drag mode, perform a pan instead of a scale.
    if (isSpecialHoldDragActive) {
      // Calculate delta manually to avoid the jumpy behavior.
      final delta = d.focalPoint - _lastSpecialHoldDragFocalPoint;
      _lastSpecialHoldDragFocalPoint = d.focalPoint;
      await ffi.cursorModel.updatePan(delta * 2.0, d.focalPoint, handleTouch);
      return;
    }

    if (canvasLocked) return;

    if ((isDesktop || isWebDesktop)) {
      final scale = ((d.scale - _scale) * 1000).toInt();
      _scale = d.scale;

      if (scale != 0) {
        if (widget.isCamera) return;
        await bind.sessionSendPointer(
            sessionId: sessionId,
            msg: json.encode(
                PointerEventToRust(kPointerEventKindTouch, 'scale', scale)
                    .toJson()));
      }
    } else {
      // mobile
      ffi.canvasModel.updateScale(d.scale / _scale, d.focalPoint);
      _scale = d.scale;
      ffi.canvasModel.panX(d.focalPointDelta.dx);
      ffi.canvasModel.panY(d.focalPointDelta.dy);
    }
  }

  onTwoFingerScaleEnd(ScaleEndDetails d) async {
    if (isNotTouchBasedDevice()) {
      return;
    }
    if ((isDesktop || isWebDesktop)) {
      if (widget.isCamera) return;
      await bind.sessionSendPointer(
          sessionId: sessionId,
          msg: json.encode(
              PointerEventToRust(kPointerEventKindTouch, 'scale', 0).toJson()));
    } else {
      // mobile
      _scale = 1;
      // No idea why we need to set the view style to "" here.
      // bind.sessionSetViewStyle(sessionId: sessionId, value: "");
    }
    if (!isSpecialHoldDragActive) {
      await inputModel.sendMouse('up', MouseButtons.left);
    }
  }

  get onHoldDragCancel => null;
  get onThreeFingerVerticalDragUpdate => ffi.ffiModel.isPeerAndroid
      ? null
      : (d) {
          _mouseScrollIntegral += d.delta.dy / 4;
          if (_mouseScrollIntegral > 1) {
            inputModel.scroll(1);
            _mouseScrollIntegral = 0;
          } else if (_mouseScrollIntegral < -1) {
            inputModel.scroll(-1);
            _mouseScrollIntegral = 0;
          }
        };

  makeGestures(BuildContext context) {
    return <Type, GestureRecognizerFactory>{
      // Official
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(), (instance) {
        instance
          ..onTapDown = onTapDown
          ..onTapUp = onTapUp
          ..onTap = onTap;
      }),
      DoubleTapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
              () => DoubleTapGestureRecognizer(), (instance) {
        instance
          ..onDoubleTapDown = onDoubleTapDown
          ..onDoubleTap = onDoubleTap;
      }),
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(), (instance) {
        instance
          ..onLongPressDown = onLongPressDown
          ..onLongPressUp = onLongPressUp
          ..onLongPress = onLongPress
          ..onLongPressMoveUpdate = onLongPressMoveUpdate;
      }),
      // Customized
      HoldTapMoveGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HoldTapMoveGestureRecognizer>(
              () => HoldTapMoveGestureRecognizer(),
              (instance) => instance
                ..onHoldDragStart = onHoldDragStart
                ..onHoldDragUpdate = onHoldDragUpdate
                ..onHoldDragCancel = onHoldDragCancel
                ..onHoldDragEnd = onHoldDragEnd),
      DoubleFinerTapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<DoubleFinerTapGestureRecognizer>(
              () => DoubleFinerTapGestureRecognizer(), (instance) {
        instance
          ..onDoubleFinerTap = onDoubleFinerTap
          ..onDoubleFinerTapDown = onDoubleFinerTapDown;
      }),
      CustomTouchGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<CustomTouchGestureRecognizer>(
              () => CustomTouchGestureRecognizer(), (instance) {
        instance.onOneFingerPanStart =
            (DragStartDetails d) => onOneFingerPanStart(context, d);
        instance
          ..onOneFingerPanUpdate = onOneFingerPanUpdate
          ..onOneFingerPanEnd = onOneFingerPanEnd
          ..onOneFingerPanCancel = onOneFingerPanCancel
          ..onTwoFingerScaleStart = onTwoFingerScaleStart
          ..onTwoFingerScaleUpdate = onTwoFingerScaleUpdate
          ..onTwoFingerScaleEnd = onTwoFingerScaleEnd
          ..onThreeFingerVerticalDragUpdate = onThreeFingerVerticalDragUpdate;
      }),
    };
  }
}

/// Low-latency direct touch surface for mobile/iPadOS touch mode.
/// Bypasses Flutter's competing gesture arena (no 300ms double-tap delay,
/// no 200ms post-drag debounce) for native touchscreen PC feel:
/// - 1-finger tap / double-tap: instant click (OS handles double-click)
/// - 1-finger drag: immediate left-button drag at full frame rate
/// - 1-finger long press (450ms) or 2-finger tap: right click
/// - 2-finger parallel drag: smooth 2D remote scroll (when fit or canvas locked)
/// - 2-finger pinch (or drag when zoomed): zoom & pan local canvas
class _DirectTouchSurface extends StatefulWidget {
  final FFI ffi;
  final Widget child;

  const _DirectTouchSurface({
    required this.ffi,
    required this.child,
  });

  @override
  State<_DirectTouchSurface> createState() => _DirectTouchSurfaceState();
}

class _DirectTouchSurfaceState extends State<_DirectTouchSurface> {
  static const double _dragSlop = 6.0;
  static const double _longPressSlop = 10.0;
  static const Duration _longPressDuration = Duration(milliseconds: 450);
  static const Duration _twoFingerTapMaxDuration = Duration(milliseconds: 350);

  static const int _maxNativeSlots = 10;
  static const int _multiTouchMagic = 0x40000000;
  static const int _penMagic = 0x60000000;

  final Map<int, Offset> _pointers = {};
  final Map<int, int> _nativeSlots = {};
  final Map<int, Offset> _nativeLastRemotePos = {};
  int? _nativePenPointer;
  Offset _nativePenLastRemotePos = Offset.zero;
  bool _nativePenEraser = false;
  int? _primaryPointer;
  Offset _downPos = Offset.zero;
  bool _dragging = false;
  bool _longPressFired = false;
  Timer? _longPressTimer;

  bool get _useNativeWindowsTouch =>
      ffi.ffiModel.pi.platform == kPeerPlatformWindows &&
      !inputModel.relativeMouseMode.value;

  int? _allocNativeSlot(int pointer) {
    final existing = _nativeSlots[pointer];
    if (existing != null) return existing;
    final used = _nativeSlots.values.toSet();
    for (int s = 0; s < _maxNativeSlots; s++) {
      if (!used.contains(s)) {
        _nativeSlots[pointer] = s;
        return s;
      }
    }
    return null;
  }

  int _encodeTouchX(int slot, int x) {
    return _multiTouchMagic | ((slot & 0x0F) << 24) | (x & 0x00FFFFFF);
  }

  int _encodePenX(int x, {bool eraser = false}) {
    final flags = eraser ? 1 : 0;
    return _penMagic | ((flags & 0x0F) << 24) | (x & 0x00FFFFFF);
  }

  int _encodePenY(int y, int pressure10) {
    return ((pressure10 & 0x3FF) << 20) | (y & 0x000FFFFF);
  }

  int _extractPenPressure(PointerEvent e) {
    if (e.pressureMax > e.pressureMin) {
      final norm =
          ((e.pressure - e.pressureMin) / (e.pressureMax - e.pressureMin))
              .clamp(0.0, 1.0);
      return (norm * 1023).round().clamp(1, 1023);
    }
    return 512;
  }

  bool _isStylusKind(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;

  void _sendNativePen(String type, Offset remotePos, int pressure10,
      {bool eraser = false}) {
    if (ffi.ffiModel.viewOnly || !ffi.ffiModel.keyboard) return;
    _nativePenLastRemotePos = remotePos;
    unawaited(bind.sessionSendPointer(
      sessionId: ffi.sessionId,
      msg: json.encode(
        PointerEventToRust(kPointerEventKindTouch, type, {
          'x': _encodePenX(remotePos.dx.round(), eraser: eraser),
          'y': _encodePenY(remotePos.dy.round(), pressure10),
        }).toJson(),
      ),
    ));
  }

  void _sendNativeTouch(String type, int slot, Offset remotePos) {
    if (ffi.ffiModel.viewOnly || !ffi.ffiModel.keyboard) return;
    _nativeLastRemotePos[slot] = remotePos;
    unawaited(bind.sessionSendPointer(
      sessionId: ffi.sessionId,
      msg: json.encode(
        PointerEventToRust(kPointerEventKindTouch, type, {
          'x': _encodeTouchX(slot, remotePos.dx.round()),
          'y': remotePos.dy.round(),
        }).toJson(),
      ),
    ));
  }

  void _releaseAllNativeTouches() {
    if (_nativePenPointer != null) {
      final lastPos = _nativePenLastRemotePos;
      final eraser = _nativePenEraser;
      _nativePenPointer = null;
      _nativePenEraser = false;
      _sendNativePen('pan_end', lastPos, 0, eraser: eraser);
    }
    if (_nativeSlots.isEmpty) return;
    final entries = _nativeSlots.entries.toList();
    _nativeSlots.clear();
    for (final entry in entries) {
      final slot = entry.value;
      final lastPos = _nativeLastRemotePos.remove(slot) ?? Offset.zero;
      _sendNativeTouch('pan_end', slot, lastPos);
    }
  }

  bool _twoFingerMode = false;
  bool _twoFingerMoved = false;
  bool _twoFingerIsZoom = false;
  bool _twoFingerScrollCursorMoved = false;
  DateTime? _twoFingerStartTime;
  Offset _twoFingerStartMid = Offset.zero;
  Offset _twoFingerPrevMid = Offset.zero;
  double _twoFingerStartDist = 1.0;
  double _twoFingerPrevDist = 1.0;
  double _scrollAccumX = 0.0;
  double _scrollAccumY = 0.0;

  FFI get ffi => widget.ffi;
  InputModel get inputModel => ffi.inputModel;
  bool get canvasLocked => isMobile && ffi.canvasModel.locked;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _releaseAllNativeTouches();
    super.dispose();
  }

  void _cancelLongPress() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }

  void _resetAll({bool releaseLeftIfDragging = false}) {
    _cancelLongPress();
    _releaseAllNativeTouches();
    if (releaseLeftIfDragging &&
        _dragging &&
        !inputModel.relativeMouseMode.value) {
      unawaited(inputModel.sendMouse('up', MouseButtons.left));
    }
    _pointers.clear();
    _primaryPointer = null;
    _dragging = false;
    _longPressFired = false;
    _twoFingerMode = false;
    _twoFingerMoved = false;
    _twoFingerIsZoom = false;
    _twoFingerScrollCursorMoved = false;
    _twoFingerStartTime = null;
    _scrollAccumX = 0.0;
    _scrollAccumY = 0.0;
  }

  void _onPointerDown(PointerDownEvent e) {
    if (!kTouchBasedDeviceKinds.contains(e.kind)) return;
    if (inputModel.shouldIgnoreTouchTap(e.position)) return;
    if (ffi.cursorModel.shouldBlock(e.localPosition.dx, e.localPosition.dy)) {
      return;
    }

    if (isIOS && !IosPointerLock.instance.isUsingTouch.value) {
      IosPointerLock.instance.isUsingTouch.value = true;
    }

    // True native Windows Ink (PT_PEN) for Apple Pencil + 10-finger multi-touch for fingers
    if (_useNativeWindowsTouch) {
      final remotePos = ffi.cursorModel.getRemotePosInRect(e.localPosition);
      if (remotePos == null) return;
      if (_isStylusKind(e.kind)) {
        final eraser = e.kind == PointerDeviceKind.invertedStylus;
        _nativePenPointer = e.pointer;
        _nativePenEraser = eraser;
        _sendNativePen('pan_start', remotePos, _extractPenPressure(e),
            eraser: eraser);
        return;
      }
      final slot = _allocNativeSlot(e.pointer);
      if (slot == null) return;
      _sendNativeTouch('pan_start', slot, remotePos);
      return;
    }

    _pointers[e.pointer] = e.localPosition;

    if (_pointers.length == 1 && !_twoFingerMode) {
      final remotePos = ffi.cursorModel.getRemotePosInRect(e.localPosition);
      if (remotePos == null) {
        _pointers.remove(e.pointer);
        return;
      }
      _primaryPointer = e.pointer;
      _downPos = e.localPosition;
      _dragging = false;
      _longPressFired = false;
      _cancelLongPress();

      _longPressTimer = Timer(_longPressDuration, () async {
        if (!mounted ||
            _pointers.length != 1 ||
            _primaryPointer != e.pointer ||
            _dragging ||
            _twoFingerMode) {
          return;
        }
        _longPressFired = true;
        unawaited(HapticFeedback.mediumImpact());
        final moved = await ffi.cursorModel.move(_downPos.dx, _downPos.dy);
        if (moved) {
          await inputModel.tap(MouseButtons.right);
        }
      });
    } else if (_pointers.length == 2) {
      _cancelLongPress();
      if (_dragging && !inputModel.relativeMouseMode.value) {
        _dragging = false;
        unawaited(inputModel.sendMouse('up', MouseButtons.left));
      }
      final pts = _pointers.values.toList();
      final mid = (pts[0] + pts[1]) / 2.0;
      final dist = max(1.0, (pts[0] - pts[1]).distance);
      _twoFingerMode = true;
      _twoFingerMoved = false;
      _twoFingerIsZoom = false;
      _twoFingerScrollCursorMoved = false;
      _twoFingerStartTime = DateTime.now();
      _twoFingerStartMid = mid;
      _twoFingerPrevMid = mid;
      _twoFingerStartDist = dist;
      _twoFingerPrevDist = dist;
      _scrollAccumX = 0.0;
      _scrollAccumY = 0.0;
    } else if (_pointers.length > 2) {
      _cancelLongPress();
      _twoFingerMoved = true;
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_nativePenPointer == e.pointer) {
      final remotePos = ffi.cursorModel.getRemotePosInRect(e.localPosition);
      if (remotePos != null) {
        _sendNativePen('pan_update', remotePos, _extractPenPressure(e),
            eraser: _nativePenEraser);
      }
      return;
    }
    final nativeSlot = _nativeSlots[e.pointer];
    if (nativeSlot != null) {
      final remotePos = ffi.cursorModel.getRemotePosInRect(e.localPosition);
      if (remotePos != null) {
        final last = _nativeLastRemotePos[nativeSlot];
        if (last == null ||
            last.dx.round() != remotePos.dx.round() ||
            last.dy.round() != remotePos.dy.round()) {
          _sendNativeTouch('pan_update', nativeSlot, remotePos);
        }
      }
      return;
    }
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;

    if (_twoFingerMode) {
      if (_pointers.length < 2) return;
      final pts = _pointers.values.toList();
      final mid = (pts[0] + pts[1]) / 2.0;
      final dist = max(1.0, (pts[0] - pts[1]).distance);
      final midDelta = mid - _twoFingerPrevMid;
      final totalMove = (mid - _twoFingerStartMid).distance;
      final scaleFromStart = dist / _twoFingerStartDist;

      if (totalMove > 8.0 || (scaleFromStart - 1.0).abs() > 0.08) {
        _twoFingerMoved = true;
      }

      if (!canvasLocked &&
          (_twoFingerIsZoom ||
              (scaleFromStart - 1.0).abs() > 0.12 ||
              ffi.canvasModel.scale > 1.05)) {
        _twoFingerIsZoom = true;
        ffi.canvasModel.updateScale(dist / _twoFingerPrevDist, mid);
        ffi.canvasModel.panX(midDelta.dx);
        ffi.canvasModel.panY(midDelta.dy);
      } else if (_twoFingerMoved) {
        if (!_twoFingerScrollCursorMoved) {
          _twoFingerScrollCursorMoved = true;
          unawaited(ffi.cursorModel.move(mid.dx, mid.dy));
        }
        _scrollAccumX += midDelta.dx / 12.0;
        _scrollAccumY += midDelta.dy / 12.0;
        final ix = _scrollAccumX.truncate();
        final iy = _scrollAccumY.truncate();
        _scrollAccumX -= ix;
        _scrollAccumY -= iy;
        if (ix != 0 || iy != 0) {
          unawaited(inputModel.scrollXY(ix, iy));
        }
      }

      _twoFingerPrevMid = mid;
      _twoFingerPrevDist = dist;
      return;
    }

    if (e.pointer != _primaryPointer || _longPressFired) return;
    final movedDist = (e.localPosition - _downPos).distance;
    if (movedDist > _longPressSlop) {
      _cancelLongPress();
    }

    if (!_dragging && movedDist >= _dragSlop) {
      _cancelLongPress();
      _dragging = true;
      if (inputModel.relativeMouseMode.value) {
        unawaited(
            inputModel.sendMobileRelativeMouseMove(e.delta.dx, e.delta.dy));
      } else {
        unawaited(() async {
          final moved = await ffi.cursorModel.move(_downPos.dx, _downPos.dy);
          if (!moved) return;
          await inputModel.sendMouse('down', MouseButtons.left);
          await ffi.cursorModel.move(e.localPosition.dx, e.localPosition.dy);
        }());
      }
      return;
    }

    if (_dragging) {
      if (inputModel.relativeMouseMode.value) {
        unawaited(
            inputModel.sendMobileRelativeMouseMove(e.delta.dx, e.delta.dy));
      } else {
        unawaited(ffi.cursorModel.move(e.localPosition.dx, e.localPosition.dy));
      }
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    if (_nativePenPointer == e.pointer) {
      final remotePos = ffi.cursorModel.getRemotePosInRect(e.localPosition) ??
          _nativePenLastRemotePos;
      final eraser = _nativePenEraser;
      _nativePenPointer = null;
      _nativePenEraser = false;
      _sendNativePen('pan_end', remotePos, 0, eraser: eraser);
      return;
    }
    final nativeSlot = _nativeSlots.remove(e.pointer);
    if (nativeSlot != null) {
      final remotePos = ffi.cursorModel.getRemotePosInRect(e.localPosition) ??
          _nativeLastRemotePos[nativeSlot] ??
          Offset.zero;
      _nativeLastRemotePos.remove(nativeSlot);
      _sendNativeTouch('pan_end', nativeSlot, remotePos);
      return;
    }
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers.remove(e.pointer);

    if (_twoFingerMode) {
      if (_pointers.isEmpty) {
        final startTime = _twoFingerStartTime;
        final isTap = !_twoFingerMoved &&
            startTime != null &&
            DateTime.now().difference(startTime) <= _twoFingerTapMaxDuration;
        final tapPos = _twoFingerStartMid;
        _resetAll();
        if (isTap) {
          unawaited(() async {
            final moved = await ffi.cursorModel.move(tapPos.dx, tapPos.dy);
            if (moved) {
              await inputModel.tap(MouseButtons.right);
            }
          }());
        }
      }
      return;
    }

    if (e.pointer == _primaryPointer) {
      _cancelLongPress();
      final wasDragging = _dragging;
      final wasLongPress = _longPressFired;
      final upPos = e.localPosition;
      _primaryPointer = null;
      _dragging = false;
      _longPressFired = false;

      if (wasLongPress) return;

      if (wasDragging) {
        if (!inputModel.relativeMouseMode.value) {
          unawaited(inputModel.sendMouse('up', MouseButtons.left));
        }
      } else {
        unawaited(() async {
          final moved = await ffi.cursorModel.move(upPos.dx, upPos.dy);
          if (moved) {
            await inputModel.tapDown(MouseButtons.left);
            await inputModel.tapUp(MouseButtons.left);
          }
        }());
      }
    }
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (_nativePenPointer == e.pointer) {
      final lastPos = _nativePenLastRemotePos;
      final eraser = _nativePenEraser;
      _nativePenPointer = null;
      _nativePenEraser = false;
      _sendNativePen('pan_end', lastPos, 0, eraser: eraser);
      return;
    }
    final nativeSlot = _nativeSlots.remove(e.pointer);
    if (nativeSlot != null) {
      final lastPos = _nativeLastRemotePos.remove(nativeSlot) ?? Offset.zero;
      _sendNativeTouch('pan_end', nativeSlot, lastPos);
      return;
    }
    if (!_pointers.containsKey(e.pointer)) return;
    _resetAll(releaseLeftIfDragging: true);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}

class RawPointerMouseRegion extends StatelessWidget {
  final InputModel inputModel;
  final Widget child;
  final MouseCursor? cursor;
  final PointerEnterEventListener? onEnter;
  final PointerExitEventListener? onExit;
  final PointerDownEventListener? onPointerDown;
  final PointerUpEventListener? onPointerUp;

  RawPointerMouseRegion({
    this.onEnter,
    this.onExit,
    this.cursor,
    this.onPointerDown,
    this.onPointerUp,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: inputModel.onPointHoverImage,
      onPointerDown: (evt) {
        onPointerDown?.call(evt);
        inputModel.onPointDownImage(evt);
      },
      onPointerUp: (evt) {
        onPointerUp?.call(evt);
        inputModel.onPointUpImage(evt);
      },
      onPointerMove: inputModel.onPointMoveImage,
      onPointerSignal: inputModel.onPointerSignalImage,
      onPointerPanZoomStart: inputModel.onPointerPanZoomStart,
      onPointerPanZoomUpdate: inputModel.onPointerPanZoomUpdate,
      onPointerPanZoomEnd: inputModel.onPointerPanZoomEnd,
      child: MouseRegion(
        cursor: inputModel.isViewOnly
            ? MouseCursor.defer
            : (cursor ?? MouseCursor.defer),
        onEnter: onEnter,
        onExit: onExit,
        child: child,
      ),
    );
  }
}

class CameraRawPointerMouseRegion extends StatelessWidget {
  final InputModel inputModel;
  final Widget child;
  final PointerEnterEventListener? onEnter;
  final PointerExitEventListener? onExit;
  final PointerDownEventListener? onPointerDown;
  final PointerUpEventListener? onPointerUp;

  CameraRawPointerMouseRegion({
    this.onEnter,
    this.onExit,
    this.onPointerDown,
    this.onPointerUp,
    required this.inputModel,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerHover: (evt) {
        final offset = evt.position;
        double x = offset.dx;
        double y = max(0.0, offset.dy);
        inputModel.handlePointerDevicePos(
            kPointerEventKindMouse, x, y, true, kMouseEventTypeDefault);
      },
      onPointerDown: (evt) {
        onPointerDown?.call(evt);
      },
      onPointerUp: (evt) {
        onPointerUp?.call(evt);
      },
      child: MouseRegion(
        cursor: MouseCursor.defer,
        onEnter: onEnter,
        onExit: onExit,
        child: child,
      ),
    );
  }
}

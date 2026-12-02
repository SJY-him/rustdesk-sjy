import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// Bridges iPadOS native pointer lock (`prefersPointerLocked` + `GCMouse`)
/// to RustDesk's active remote session.
class IosPointerLock {
  IosPointerLock._();
  static final IosPointerLock instance = IosPointerLock._();

  static const MethodChannel _channel =
      MethodChannel('org.rustdesk.rustdesk/ios_pointer');

  static const String _kMouseSpeedKey = 'ios-mouse-speed';
  static const String _kScrollSpeedKey = 'ios-scroll-speed';
  static const double defaultMouseSpeed = 2.2;
  static const double defaultScrollSpeed = 2.5;

  bool _initialized = false;
  bool _speedsLoaded = false;
  FFI? _activeFfi;
  final RxBool isLocked = false.obs;
  final RxBool hasMouse = false.obs;
  final RxBool isUsingTouch = false.obs;
  final RxBool isHardwareKeyboardCaptured = false.obs;
  final RxDouble mouseSpeed = defaultMouseSpeed.obs;
  final RxDouble scrollSpeed = defaultScrollSpeed.obs;

  double _scrollRemX = 0;
  double _scrollRemY = 0;
  int _lastGcScrollMs = 0;

  void _loadSpeeds() {
    if (_speedsLoaded) return;
    _speedsLoaded = true;
    try {
      final m = double.tryParse(bind.mainGetLocalOption(key: _kMouseSpeedKey));
      if (m != null && m >= 0.5 && m <= 5.0) {
        mouseSpeed.value = m;
      }
      final s = double.tryParse(bind.mainGetLocalOption(key: _kScrollSpeedKey));
      if (s != null && s >= 0.5 && s <= 6.0) {
        scrollSpeed.value = s;
      }
    } catch (_) {}
  }

  void setMouseSpeed(double value) {
    final v = double.parse(value.clamp(0.5, 5.0).toStringAsFixed(1));
    mouseSpeed.value = v;
    try {
      unawaited(bind.mainSetLocalOption(
          key: _kMouseSpeedKey, value: v.toStringAsFixed(1)));
    } catch (_) {}
  }

  void setScrollSpeed(double value) {
    final v = double.parse(value.clamp(0.5, 6.0).toStringAsFixed(1));
    scrollSpeed.value = v;
    try {
      unawaited(bind.mainSetLocalOption(
          key: _kScrollSpeedKey, value: v.toStringAsFixed(1)));
    } catch (_) {}
  }

  void resetSpeeds() {
    setMouseSpeed(defaultMouseSpeed);
    setScrollSpeed(defaultScrollSpeed);
  }

  bool shouldSkipFlutterScroll() {
    if (!isIOS || !isLocked.value) return false;
    final dt = DateTime.now().millisecondsSinceEpoch - _lastGcScrollMs;
    return dt >= 0 && dt < 60;
  }

  void _ensureInitialized() {
    _loadSpeeds();
    if (_initialized || !isIOS) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<void> setSoftKeyboardOpen(bool open) async {
    if (!isIOS) return;
    _ensureInitialized();
    try {
      final captured =
          await _channel.invokeMethod<bool>('setSoftKeyboardOpen', open);
      if (captured != null) {
        isHardwareKeyboardCaptured.value = captured;
      }
    } catch (_) {}
  }

  Future<void> attachSession(FFI ffi) async {
    if (!isIOS) return;
    _ensureInitialized();
    _activeFfi = ffi;
    _scrollRemX = 0;
    _scrollRemY = 0;
    try {
      final res = await _channel.invokeMethod<dynamic>('setInRemoteSession', true);
      if (res is Map) {
        final locked = res['locked'] == true;
        isLocked.value = locked;
        hasMouse.value = res['hasMouse'] == true;
        isHardwareKeyboardCaptured.value = res['keyboardCaptured'] == true;
        if (locked) {
          ffi.inputModel.isPhysicalMouse.value = false;
        }
      } else if (res is bool) {
        isLocked.value = res;
        if (res) {
          ffi.inputModel.isPhysicalMouse.value = false;
        }
      }
    } catch (_) {}
  }

  Future<void> detachSession(FFI ffi) async {
    if (!isIOS) return;
    if (_activeFfi == ffi) {
      _activeFfi = null;
    }
    _scrollRemX = 0;
    _scrollRemY = 0;
    isLocked.value = false;
    isHardwareKeyboardCaptured.value = false;
    try {
      await _channel.invokeMethod<dynamic>('setInRemoteSession', false);
    } catch (_) {}
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onPointerLockChanged':
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args != null) {
          final locked = args['locked'] == true;
          isLocked.value = locked;
          hasMouse.value = args['hasMouse'] == true;
          if (args.containsKey('keyboardCaptured')) {
            isHardwareKeyboardCaptured.value = args['keyboardCaptured'] == true;
          }
          if (locked) {
            _activeFfi?.inputModel.isPhysicalMouse.value = false;
          }
        }
        return null;

      case 'onRawKey':
        final ffi = _activeFfi;
        if (ffi == null || ffi.ffiModel.viewOnly || !ffi.ffiModel.keyboard) {
          return null;
        }
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args == null) return null;
        final usbHid = (args['usbHid'] as num?)?.toInt() ?? 0;
        final pressed = args['pressed'] == true;
        if (usbHid > 0) {
          ffi.inputModel.handleIosRawHardwareKey(usbHid, pressed);
        }
        return null;

      case 'onMouseDelta':
        final ffi = _activeFfi;
        if (ffi == null || ffi.ffiModel.viewOnly || !ffi.ffiModel.keyboard) {
          return null;
        }
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args == null) return null;
        final rawDx = (args['dx'] as num?)?.toDouble() ?? 0.0;
        final rawDy = (args['dy'] as num?)?.toDouble() ?? 0.0;
        if (rawDx == 0 && rawDy == 0) return null;
        final scale = mouseSpeed.value;
        final dx = rawDx * scale;
        final dy = rawDy * scale;
        if (isUsingTouch.value) {
          isUsingTouch.value = false;
        }
        if (ffi.inputModel.relativeMouseMode.value &&
            ffi.inputModel.isRelativeMouseModeSupported) {
          unawaited(ffi.inputModel.sendMobileRelativeMouseMove(dx, dy));
        } else {
          unawaited(ffi.cursorModel.moveByLockedDelta(dx, dy));
        }
        return null;

      case 'onMouseButton':
        final ffi = _activeFfi;
        if (ffi == null || ffi.ffiModel.viewOnly || !ffi.ffiModel.keyboard) {
          return null;
        }
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args == null) return null;
        final buttonName = args['button'] as String? ?? '';
        final pressed = args['pressed'] == true;
        final btn = _parseButton(buttonName);
        if (btn != null) {
          unawaited(ffi.inputModel.sendMouse(pressed ? 'down' : 'up', btn));
        }
        return null;

      case 'onMouseScroll':
        final ffi = _activeFfi;
        if (ffi == null || ffi.ffiModel.viewOnly || !ffi.ffiModel.keyboard) {
          return null;
        }
        final args = call.arguments as Map<dynamic, dynamic>?;
        if (args == null) return null;
        final dx = (args['dx'] as num?)?.toDouble() ?? 0.0;
        final dy = (args['dy'] as num?)?.toDouble() ?? 0.0;
        if (dx == 0 && dy == 0) return null;
        _lastGcScrollMs = DateTime.now().millisecondsSinceEpoch;
        final scrollMult = 3.0 * scrollSpeed.value;
        final minStep = scrollSpeed.value.round().clamp(1, 6);
        _scrollRemX += dx * scrollMult;
        _scrollRemY += dy * scrollMult;
        var ix = _scrollRemX.truncate();
        var iy = _scrollRemY.truncate();
        if (ix == 0 && dx.abs() >= 0.05) {
          ix = dx > 0 ? minStep : -minStep;
          _scrollRemX = 0;
        } else {
          _scrollRemX -= ix;
        }
        if (iy == 0 && dy.abs() >= 0.05) {
          iy = dy > 0 ? minStep : -minStep;
          _scrollRemY = 0;
        } else {
          _scrollRemY -= iy;
        }
        if (ix != 0 || iy != 0) {
          unawaited(ffi.inputModel.scrollXY(ix, iy));
        }
        return null;
    }
    return null;
  }

  MouseButtons? _parseButton(String name) {
    switch (name) {
      case 'left':
        return MouseButtons.left;
      case 'right':
        return MouseButtons.right;
      case 'wheel':
        return MouseButtons.wheel;
      case 'back':
        return MouseButtons.back;
      case 'forward':
        return MouseButtons.forward;
      default:
        return null;
    }
  }
}

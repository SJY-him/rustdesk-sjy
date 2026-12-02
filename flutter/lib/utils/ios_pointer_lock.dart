import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:get/get.dart';

/// Bridges iPadOS native pointer lock (`prefersPointerLocked` + `GCMouse`)
/// to RustDesk's active remote session.
class IosPointerLock {
  IosPointerLock._();
  static final IosPointerLock instance = IosPointerLock._();

  static const MethodChannel _channel =
      MethodChannel('org.rustdesk.rustdesk/ios_pointer');

  bool _initialized = false;
  FFI? _activeFfi;
  final RxBool isLocked = false.obs;
  final RxBool hasMouse = false.obs;
  final RxBool isUsingTouch = false.obs;
  final RxBool isHardwareKeyboardCaptured = false.obs;

  double _scrollRemX = 0;
  double _scrollRemY = 0;
  int _lastGcScrollMs = 0;

  bool shouldSkipFlutterScroll() {
    if (!isIOS || !isLocked.value) return false;
    final dt = DateTime.now().millisecondsSinceEpoch - _lastGcScrollMs;
    return dt >= 0 && dt < 60;
  }

  void _ensureInitialized() {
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
        final dx = (args['dx'] as num?)?.toDouble() ?? 0.0;
        final dy = (args['dy'] as num?)?.toDouble() ?? 0.0;
        if (dx == 0 && dy == 0) return null;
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
        _scrollRemX += dx * 3.0;
        _scrollRemY += dy * 3.0;
        var ix = _scrollRemX.truncate();
        var iy = _scrollRemY.truncate();
        if (ix == 0 && dx.abs() >= 0.05) {
          ix = dx > 0 ? 1 : -1;
          _scrollRemX = 0;
        } else {
          _scrollRemX -= ix;
        }
        if (iy == 0 && dy.abs() >= 0.05) {
          iy = dy > 0 ? 1 : -1;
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

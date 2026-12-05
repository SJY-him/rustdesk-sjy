import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// Modifier key categories supported by [NativeKeyboardController].
enum NativeModifierKind {
  ctrl,
  shift,
  alt,
  meta,
}

/// Visual & logical latch state for a modifier key.
enum ModifierLatchState {
  off,
  held,
  oneShot,
  locked,
}

/// Descriptor for a single keycap in the native virtual keyboard.
class NativeKeySpec {
  final String id;
  final String label;
  final String? shiftLabel;
  final int usbHid;
  final double flex;
  final NativeModifierKind? modifier;
  final bool repeatable;
  final bool isCapsLock;

  const NativeKeySpec({
    required this.id,
    required this.label,
    required this.usbHid,
    this.shiftLabel,
    this.flex = 1.0,
    this.modifier,
    this.repeatable = false,
    this.isCapsLock = false,
  });

  bool get isModifier => modifier != null;
}

/// One-tap shortcut combo chip displayed on the keyboard utility strip.
class NativeShortcutCombo {
  final String label;
  final List<int> usbHids;

  const NativeShortcutCombo({
    required this.label,
    required this.usbHids,
  });
}

/// Pure geometric helper that computes the canvas offset required to keep
/// [targetRemoteRect] completely above the bottom native virtual keyboard,
/// while staying anchored to [baseOffset] whenever the target is already clear.
Offset computeNativeKeyboardAvoidanceOffset({
  required Offset baseOffset,
  required double scale,
  required Offset displayOrigin,
  required Size viewportSize,
  required double keyboardHeight,
  required double adjustY,
  required Rect targetRemoteRect,
  double bottomMargin = 28.0,
  double topMargin = 16.0,
  double horizontalMargin = 24.0,
}) {
  if (scale <= 0 || viewportSize.width <= 0 || viewportSize.height <= 0) {
    return baseOffset;
  }

  final keyboardTopY = (viewportSize.height - keyboardHeight).clamp(
    topMargin + 40.0,
    viewportSize.height,
  );
  final allowedMaxBottomY = keyboardTopY - bottomMargin;

  final baseTopScreenY =
      (targetRemoteRect.top - displayOrigin.dy) * scale + baseOffset.dy + adjustY;
  final baseBottomScreenY =
      (targetRemoteRect.bottom - displayOrigin.dy) * scale +
          baseOffset.dy +
          adjustY;

  double nextY = baseOffset.dy;
  if (baseBottomScreenY > allowedMaxBottomY) {
    double shiftY = allowedMaxBottomY - baseBottomScreenY; // negative (pan up)
    // Avoid pushing the top of a normal-height input box off the top edge,
    // unless the box itself is taller than the remaining visible area.
    final shiftedTopY = baseTopScreenY + shiftY;
    if (shiftedTopY < topMargin) {
      final maxUpwardWithoutClippingTop = topMargin - baseTopScreenY;
      // Only cap if the box fits inside the visible band above the keyboard.
      final boxScreenHeight = (targetRemoteRect.height * scale).abs();
      if (boxScreenHeight <= (allowedMaxBottomY - topMargin)) {
        shiftY = maxUpwardWithoutClippingTop < shiftY
            ? shiftY
            : maxUpwardWithoutClippingTop;
      }
    }
    nextY = baseOffset.dy + shiftY;
  }

  double nextX = baseOffset.dx;
  final baseCenterScreenX =
      (targetRemoteRect.center.dx - displayOrigin.dx) * scale + baseOffset.dx;
  if (baseCenterScreenX < horizontalMargin) {
    nextX = baseOffset.dx + (horizontalMargin - baseCenterScreenX);
  } else if (baseCenterScreenX > viewportSize.width - horizontalMargin) {
    nextX = baseOffset.dx -
        (baseCenterScreenX - (viewportSize.width - horizontalMargin));
  }

  return Offset(nextX, nextY);
}

/// Callback signature for dispatching low-level USB HID key down/up events.
typedef RawHidKeyEmitter = void Function(int usbHid, bool down);

class _ModifierRuntime {
  final int defaultUsbHid;
  int activeUsbHid;
  ModifierLatchState state = ModifierLatchState.off;
  bool physicalDown = false;
  bool remoteDown = false;
  bool usedDuringCurrentHold = false;
  ModifierLatchState stateBeforeHold = ModifierLatchState.off;
  DateTime? lastTapAt;

  _ModifierRuntime(this.defaultUsbHid) : activeUsbHid = defaultUsbHid;
}

/// Stateful controller handling real multi-touch modifier holds, sticky one-shot
/// combinations, double-tap modifier locking, one-tap combo macros, and key auto-repeat.
class NativeKeyboardController extends ChangeNotifier {
  final RawHidKeyEmitter _emit;
  final Duration repeatInitialDelay;
  final Duration repeatInterval;
  final Duration doubleTapWindow;

  final Map<NativeModifierKind, _ModifierRuntime> _modifiers = {
    NativeModifierKind.ctrl: _ModifierRuntime(0xE0),
    NativeModifierKind.shift: _ModifierRuntime(0xE1),
    NativeModifierKind.alt: _ModifierRuntime(0xE2),
    NativeModifierKind.meta: _ModifierRuntime(0xE3),
  };

  final Set<int> _pressedRegularHids = <int>{};
  final Map<int, Timer> _repeatTimers = <int, Timer>{};
  bool _capsLockVisual = false;
  bool _disposed = false;

  NativeKeyboardController({
    required RawHidKeyEmitter onEmitKey,
    this.repeatInitialDelay = const Duration(milliseconds: 380),
    this.repeatInterval = const Duration(milliseconds: 55),
    this.doubleTapWindow = const Duration(milliseconds: 360),
  }) : _emit = onEmitKey;

  bool get capsLockVisual => _capsLockVisual;

  bool get isShiftEffective =>
      modifierState(NativeModifierKind.shift) != ModifierLatchState.off;

  bool get isUppercaseVisual => isShiftEffective ^ _capsLockVisual;

  bool get hasActiveModifiers => _modifiers.values
      .any((m) => m.state != ModifierLatchState.off || m.physicalDown);

  ModifierLatchState modifierState(NativeModifierKind kind) =>
      _modifiers[kind]!.state;

  bool isRegularKeyPressed(int usbHid) => _pressedRegularHids.contains(usbHid);

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _setRemoteModifier(NativeModifierKind kind, bool down) {
    final rt = _modifiers[kind]!;
    if (rt.remoteDown == down) return;
    rt.remoteDown = down;
    _emit(rt.activeUsbHid, down);
  }

  void handleKeyDown(NativeKeySpec spec) {
    if (spec.isModifier) {
      _handleModifierDown(spec.modifier!, spec.usbHid);
      return;
    }

    // Before dispatching a regular key, ensure all physically held or one-shot
    // modifiers are pressed on the remote side.
    final oneShotToConsume = <NativeModifierKind>[];
    for (final entry in _modifiers.entries) {
      final kind = entry.key;
      final rt = entry.value;
      if (rt.physicalDown) {
        rt.usedDuringCurrentHold = true;
        _setRemoteModifier(kind, true);
      } else if (rt.state == ModifierLatchState.oneShot) {
        _setRemoteModifier(kind, true);
        oneShotToConsume.add(kind);
      } else if (rt.state == ModifierLatchState.locked) {
        _setRemoteModifier(kind, true);
      }
    }

    if (spec.isCapsLock) {
      _capsLockVisual = !_capsLockVisual;
    }

    if (!_pressedRegularHids.contains(spec.usbHid)) {
      _pressedRegularHids.add(spec.usbHid);
      _emit(spec.usbHid, true);
    }

    if (spec.repeatable) {
      _startRepeatTimer(spec.usbHid);
    }

    // Store one-shot modifiers that should release as soon as this key lifts
    // (or immediately after tap). We mark them via _pendingOneShotRelease.
    _pendingOneShotRelease.addAll(oneShotToConsume);
    _safeNotify();
  }

  final Set<NativeModifierKind> _pendingOneShotRelease = <NativeModifierKind>{};

  void handleKeyUp(NativeKeySpec spec) {
    if (spec.isModifier) {
      _handleModifierUp(spec.modifier!);
      return;
    }

    _cancelRepeatTimer(spec.usbHid);
    if (_pressedRegularHids.remove(spec.usbHid)) {
      _emit(spec.usbHid, false);
    }

    if (_pressedRegularHids.isEmpty && _pendingOneShotRelease.isNotEmpty) {
      final toRelease = _pendingOneShotRelease.toList().reversed;
      _pendingOneShotRelease.clear();
      for (final kind in toRelease) {
        final rt = _modifiers[kind]!;
        if (!rt.physicalDown && rt.state == ModifierLatchState.oneShot) {
          _setRemoteModifier(kind, false);
          rt.state = ModifierLatchState.off;
        }
      }
    }

    _safeNotify();
  }

  void _handleModifierDown(NativeModifierKind kind, int usbHid) {
    final rt = _modifiers[kind]!;
    rt.activeUsbHid = usbHid;
    rt.stateBeforeHold = rt.state;
    rt.physicalDown = true;
    rt.usedDuringCurrentHold = false;

    if (rt.state == ModifierLatchState.off) {
      rt.state = ModifierLatchState.held;
      // Do not emit remote down yet for Meta/Win alone so a single tap arms
      // one-shot without accidentally popping the Start menu; for Ctrl/Shift/Alt
      // we can also defer until a paired key is pressed or locked, which keeps
      // mouse wheel/clicks clean while still sending exact order on combo!
    }
    _safeNotify();
  }

  void _handleModifierUp(NativeModifierKind kind) {
    final rt = _modifiers[kind]!;
    if (!rt.physicalDown) return;
    rt.physicalDown = false;
    final now = DateTime.now();

    if (rt.usedDuringCurrentHold) {
      // Used as a real multi-touch hold combo (e.g. hold Shift + tap A).
      // Release immediately unless it was already locked before the hold.
      if (rt.stateBeforeHold == ModifierLatchState.locked) {
        rt.state = ModifierLatchState.locked;
      } else {
        _setRemoteModifier(kind, false);
        rt.state = ModifierLatchState.off;
      }
      rt.lastTapAt = null;
      _safeNotify();
      return;
    }

    // Pure tap on modifier key:
    // off -> oneShot; oneShot -> locked (if tapped again quickly) or off;
    // locked -> off.
    switch (rt.stateBeforeHold) {
      case ModifierLatchState.off:
      case ModifierLatchState.held:
        rt.state = ModifierLatchState.oneShot;
        rt.lastTapAt = now;
        break;
      case ModifierLatchState.oneShot:
        if (rt.lastTapAt != null &&
            now.difference(rt.lastTapAt!) <= doubleTapWindow) {
          rt.state = ModifierLatchState.locked;
          _setRemoteModifier(kind, true);
        } else {
          // Single tap on an already-armed one-shot modifier cancels it.
          _setRemoteModifier(kind, false);
          rt.state = ModifierLatchState.off;
        }
        rt.lastTapAt = null;
        break;
      case ModifierLatchState.locked:
        _setRemoteModifier(kind, false);
        rt.state = ModifierLatchState.off;
        rt.lastTapAt = null;
        break;
    }
    _safeNotify();
  }

  /// Sends a full atomic combo sequence (e.g., Ctrl+C or Ctrl+Shift+Esc).
  void triggerShortcutCombo(List<int> usbHids) {
    if (usbHids.isEmpty) return;
    // Press down in order, release in reverse order.
    for (final hid in usbHids) {
      _emit(hid, true);
    }
    for (final hid in usbHids.reversed) {
      _emit(hid, false);
    }
    // Clear any lingering one-shot modifiers after an explicit shortcut tap.
    bool changed = false;
    for (final entry in _modifiers.entries) {
      final rt = entry.value;
      if (!rt.physicalDown && rt.state == ModifierLatchState.oneShot) {
        _setRemoteModifier(entry.key, false);
        rt.state = ModifierLatchState.off;
        changed = true;
      }
    }
    if (changed) {
      _safeNotify();
    }
  }

  void _startRepeatTimer(int usbHid) {
    _cancelRepeatTimer(usbHid);
    _repeatTimers[usbHid] = Timer(repeatInitialDelay, () {
      if (_disposed || !_pressedRegularHids.contains(usbHid)) return;
      _repeatTimers[usbHid] = Timer.periodic(repeatInterval, (_) {
        if (_disposed || !_pressedRegularHids.contains(usbHid)) {
          _cancelRepeatTimer(usbHid);
          return;
        }
        _emit(usbHid, false);
        _emit(usbHid, true);
      });
    });
  }

  void _cancelRepeatTimer(int usbHid) {
    _repeatTimers.remove(usbHid)?.cancel();
  }

  /// Releases all pressed regular keys and latched/locked modifiers safely.
  void releaseAll() {
    for (final timer in _repeatTimers.values) {
      timer.cancel();
    }
    _repeatTimers.clear();

    if (_pressedRegularHids.isNotEmpty) {
      final pressed = _pressedRegularHids.toList().reversed;
      _pressedRegularHids.clear();
      for (final hid in pressed) {
        _emit(hid, false);
      }
    }
    _pendingOneShotRelease.clear();

    bool changed = false;
    for (final entry in _modifiers.entries) {
      final rt = entry.value;
      if (rt.remoteDown) {
        _setRemoteModifier(entry.key, false);
        changed = true;
      }
      if (rt.physicalDown || rt.state != ModifierLatchState.off) {
        rt.physicalDown = false;
        rt.usedDuringCurrentHold = false;
        rt.state = ModifierLatchState.off;
        rt.lastTapAt = null;
        changed = true;
      }
    }
    if (changed) {
      _safeNotify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    releaseAll();
    super.dispose();
  }
}

/// Standard PC/Mac full-function virtual keyboard layout definitions.
class NativeKeyboardLayout {
  NativeKeyboardLayout._();

  static const List<NativeKeySpec> functionRow = [
    NativeKeySpec(id: 'esc', label: 'Esc', usbHid: 0x29, flex: 1.15),
    NativeKeySpec(id: 'f1', label: 'F1', usbHid: 0x3A),
    NativeKeySpec(id: 'f2', label: 'F2', usbHid: 0x3B),
    NativeKeySpec(id: 'f3', label: 'F3', usbHid: 0x3C),
    NativeKeySpec(id: 'f4', label: 'F4', usbHid: 0x3D),
    NativeKeySpec(id: 'f5', label: 'F5', usbHid: 0x3E),
    NativeKeySpec(id: 'f6', label: 'F6', usbHid: 0x3F),
    NativeKeySpec(id: 'f7', label: 'F7', usbHid: 0x40),
    NativeKeySpec(id: 'f8', label: 'F8', usbHid: 0x41),
    NativeKeySpec(id: 'f9', label: 'F9', usbHid: 0x42),
    NativeKeySpec(id: 'f10', label: 'F10', usbHid: 0x43),
    NativeKeySpec(id: 'f11', label: 'F11', usbHid: 0x44),
    NativeKeySpec(id: 'f12', label: 'F12', usbHid: 0x45),
    NativeKeySpec(
        id: 'del', label: 'Del', usbHid: 0x4C, flex: 1.15, repeatable: true),
  ];

  static const List<NativeKeySpec> navigationRow = [
    NativeKeySpec(id: 'esc', label: 'Esc', usbHid: 0x29, flex: 1.15),
    NativeKeySpec(id: 'ins', label: 'Ins', usbHid: 0x49),
    NativeKeySpec(id: 'home', label: 'Home', usbHid: 0x4A, repeatable: true),
    NativeKeySpec(id: 'end', label: 'End', usbHid: 0x4D, repeatable: true),
    NativeKeySpec(id: 'pgup', label: 'PgUp', usbHid: 0x4B, repeatable: true),
    NativeKeySpec(id: 'pgdn', label: 'PgDn', usbHid: 0x4E, repeatable: true),
    NativeKeySpec(id: 'prtscr', label: 'PrtScr', usbHid: 0x46, flex: 1.15),
    NativeKeySpec(id: 'scrlk', label: 'ScrLk', usbHid: 0x47, flex: 1.1),
    NativeKeySpec(id: 'pause', label: 'Pause', usbHid: 0x48, flex: 1.1),
    NativeKeySpec(id: 'menu', label: 'Menu', usbHid: 0x65, flex: 1.1),
    NativeKeySpec(
        id: 'del', label: 'Del', usbHid: 0x4C, flex: 1.15, repeatable: true),
  ];

  static const List<NativeKeySpec> numberRow = [
    NativeKeySpec(id: 'grave', label: '`', shiftLabel: '~', usbHid: 0x35),
    NativeKeySpec(id: '1', label: '1', shiftLabel: '!', usbHid: 0x1E, repeatable: true),
    NativeKeySpec(id: '2', label: '2', shiftLabel: '@', usbHid: 0x1F, repeatable: true),
    NativeKeySpec(id: '3', label: '3', shiftLabel: '#', usbHid: 0x20, repeatable: true),
    NativeKeySpec(id: '4', label: '4', shiftLabel: '\$', usbHid: 0x21, repeatable: true),
    NativeKeySpec(id: '5', label: '5', shiftLabel: '%', usbHid: 0x22, repeatable: true),
    NativeKeySpec(id: '6', label: '6', shiftLabel: '^', usbHid: 0x23, repeatable: true),
    NativeKeySpec(id: '7', label: '7', shiftLabel: '&', usbHid: 0x24, repeatable: true),
    NativeKeySpec(id: '8', label: '8', shiftLabel: '*', usbHid: 0x25, repeatable: true),
    NativeKeySpec(id: '9', label: '9', shiftLabel: '(', usbHid: 0x26, repeatable: true),
    NativeKeySpec(id: '0', label: '0', shiftLabel: ')', usbHid: 0x27, repeatable: true),
    NativeKeySpec(id: 'minus', label: '-', shiftLabel: '_', usbHid: 0x2D, repeatable: true),
    NativeKeySpec(id: 'equal', label: '=', shiftLabel: '+', usbHid: 0x2E, repeatable: true),
    NativeKeySpec(
        id: 'backspace', label: 'Back', usbHid: 0x2A, flex: 1.65, repeatable: true),
  ];

  static const List<NativeKeySpec> qwertyRow = [
    NativeKeySpec(id: 'tab', label: 'Tab', usbHid: 0x2B, flex: 1.45, repeatable: true),
    NativeKeySpec(id: 'q', label: 'q', shiftLabel: 'Q', usbHid: 0x14, repeatable: true),
    NativeKeySpec(id: 'w', label: 'w', shiftLabel: 'W', usbHid: 0x1A, repeatable: true),
    NativeKeySpec(id: 'e', label: 'e', shiftLabel: 'E', usbHid: 0x08, repeatable: true),
    NativeKeySpec(id: 'r', label: 'r', shiftLabel: 'R', usbHid: 0x15, repeatable: true),
    NativeKeySpec(id: 't', label: 't', shiftLabel: 'T', usbHid: 0x17, repeatable: true),
    NativeKeySpec(id: 'y', label: 'y', shiftLabel: 'Y', usbHid: 0x1C, repeatable: true),
    NativeKeySpec(id: 'u', label: 'u', shiftLabel: 'U', usbHid: 0x18, repeatable: true),
    NativeKeySpec(id: 'i', label: 'i', shiftLabel: 'I', usbHid: 0x0C, repeatable: true),
    NativeKeySpec(id: 'o', label: 'o', shiftLabel: 'O', usbHid: 0x12, repeatable: true),
    NativeKeySpec(id: 'p', label: 'p', shiftLabel: 'P', usbHid: 0x13, repeatable: true),
    NativeKeySpec(id: 'lbracket', label: '[', shiftLabel: '{', usbHid: 0x2F, repeatable: true),
    NativeKeySpec(id: 'rbracket', label: ']', shiftLabel: '}', usbHid: 0x30, repeatable: true),
    NativeKeySpec(
        id: 'backslash',
        label: '\\',
        shiftLabel: '|',
        usbHid: 0x31,
        flex: 1.2,
        repeatable: true),
  ];

  static const List<NativeKeySpec> asdfRow = [
    NativeKeySpec(
        id: 'caps', label: 'Caps', usbHid: 0x39, flex: 1.75, isCapsLock: true),
    NativeKeySpec(id: 'a', label: 'a', shiftLabel: 'A', usbHid: 0x04, repeatable: true),
    NativeKeySpec(id: 's', label: 's', shiftLabel: 'S', usbHid: 0x16, repeatable: true),
    NativeKeySpec(id: 'd', label: 'd', shiftLabel: 'D', usbHid: 0x07, repeatable: true),
    NativeKeySpec(id: 'f', label: 'f', shiftLabel: 'F', usbHid: 0x09, repeatable: true),
    NativeKeySpec(id: 'g', label: 'g', shiftLabel: 'G', usbHid: 0x0A, repeatable: true),
    NativeKeySpec(id: 'h', label: 'h', shiftLabel: 'H', usbHid: 0x0B, repeatable: true),
    NativeKeySpec(id: 'j', label: 'j', shiftLabel: 'J', usbHid: 0x0D, repeatable: true),
    NativeKeySpec(id: 'k', label: 'k', shiftLabel: 'K', usbHid: 0x0E, repeatable: true),
    NativeKeySpec(id: 'l', label: 'l', shiftLabel: 'L', usbHid: 0x0F, repeatable: true),
    NativeKeySpec(id: 'semicolon', label: ';', shiftLabel: ':', usbHid: 0x33, repeatable: true),
    NativeKeySpec(id: 'quote', label: '\'', shiftLabel: '"', usbHid: 0x34, repeatable: true),
    NativeKeySpec(
        id: 'enter', label: 'Enter', usbHid: 0x28, flex: 1.9, repeatable: true),
  ];

  static const List<NativeKeySpec> zxcvRow = [
    NativeKeySpec(
        id: 'lshift',
        label: 'Shift',
        usbHid: 0xE1,
        flex: 2.05,
        modifier: NativeModifierKind.shift),
    NativeKeySpec(id: 'z', label: 'z', shiftLabel: 'Z', usbHid: 0x1D, repeatable: true),
    NativeKeySpec(id: 'x', label: 'x', shiftLabel: 'X', usbHid: 0x1B, repeatable: true),
    NativeKeySpec(id: 'c', label: 'c', shiftLabel: 'C', usbHid: 0x06, repeatable: true),
    NativeKeySpec(id: 'v', label: 'v', shiftLabel: 'V', usbHid: 0x19, repeatable: true),
    NativeKeySpec(id: 'b', label: 'b', shiftLabel: 'B', usbHid: 0x05, repeatable: true),
    NativeKeySpec(id: 'n', label: 'n', shiftLabel: 'N', usbHid: 0x11, repeatable: true),
    NativeKeySpec(id: 'm', label: 'm', shiftLabel: 'M', usbHid: 0x10, repeatable: true),
    NativeKeySpec(id: 'comma', label: ',', shiftLabel: '<', usbHid: 0x36, repeatable: true),
    NativeKeySpec(id: 'period', label: '.', shiftLabel: '>', usbHid: 0x37, repeatable: true),
    NativeKeySpec(id: 'slash', label: '/', shiftLabel: '?', usbHid: 0x38, repeatable: true),
    NativeKeySpec(id: 'up', label: 'up', usbHid: 0x52, flex: 1.0, repeatable: true),
    NativeKeySpec(
        id: 'rshift',
        label: 'Shift',
        usbHid: 0xE5,
        flex: 1.35,
        modifier: NativeModifierKind.shift),
  ];

  static List<NativeKeySpec> bottomRow({required bool isMac}) => [
        const NativeKeySpec(
            id: 'lctrl',
            label: 'Ctrl',
            usbHid: 0xE0,
            flex: 1.35,
            modifier: NativeModifierKind.ctrl),
        NativeKeySpec(
            id: 'lmeta',
            label: isMac ? 'Cmd' : 'Win',
            usbHid: 0xE3,
            flex: 1.25,
            modifier: NativeModifierKind.meta),
        NativeKeySpec(
            id: 'lalt',
            label: isMac ? 'Opt' : 'Alt',
            usbHid: 0xE2,
            flex: 1.25,
            modifier: NativeModifierKind.alt),
        const NativeKeySpec(
            id: 'space',
            label: 'Space',
            usbHid: 0x2C,
            flex: 4.9,
            repeatable: true),
        NativeKeySpec(
            id: 'ralt',
            label: isMac ? 'Opt' : 'Alt',
            usbHid: 0xE6,
            flex: 1.1,
            modifier: NativeModifierKind.alt),
        const NativeKeySpec(
            id: 'rctrl',
            label: 'Ctrl',
            usbHid: 0xE4,
            flex: 1.1,
            modifier: NativeModifierKind.ctrl),
        const NativeKeySpec(
            id: 'left', label: 'left', usbHid: 0x50, flex: 1.0, repeatable: true),
        const NativeKeySpec(
            id: 'down', label: 'down', usbHid: 0x51, flex: 1.0, repeatable: true),
        const NativeKeySpec(
            id: 'right', label: 'right', usbHid: 0x4F, flex: 1.0, repeatable: true),
      ];

  static List<NativeShortcutCombo> shortcuts({required bool isMac}) {
    if (isMac) {
      return const [
        NativeShortcutCombo(label: 'Cmd+C', usbHids: [0xE3, 0x06]),
        NativeShortcutCombo(label: 'Cmd+V', usbHids: [0xE3, 0x19]),
        NativeShortcutCombo(label: 'Cmd+X', usbHids: [0xE3, 0x1B]),
        NativeShortcutCombo(label: 'Cmd+Z', usbHids: [0xE3, 0x1D]),
        NativeShortcutCombo(label: 'Cmd+A', usbHids: [0xE3, 0x04]),
        NativeShortcutCombo(label: 'Cmd+S', usbHids: [0xE3, 0x16]),
        NativeShortcutCombo(label: 'Cmd+F', usbHids: [0xE3, 0x09]),
        NativeShortcutCombo(label: 'Cmd+Tab', usbHids: [0xE3, 0x2B]),
        NativeShortcutCombo(label: 'Cmd+Space', usbHids: [0xE3, 0x2C]),
        NativeShortcutCombo(label: 'Cmd+Q', usbHids: [0xE3, 0x14]),
      ];
    }
    return const [
      NativeShortcutCombo(label: 'Ctrl+C', usbHids: [0xE0, 0x06]),
      NativeShortcutCombo(label: 'Ctrl+V', usbHids: [0xE0, 0x19]),
      NativeShortcutCombo(label: 'Ctrl+X', usbHids: [0xE0, 0x1B]),
      NativeShortcutCombo(label: 'Ctrl+Z', usbHids: [0xE0, 0x1D]),
      NativeShortcutCombo(label: 'Ctrl+Y', usbHids: [0xE0, 0x1C]),
      NativeShortcutCombo(label: 'Ctrl+A', usbHids: [0xE0, 0x04]),
      NativeShortcutCombo(label: 'Ctrl+S', usbHids: [0xE0, 0x16]),
      NativeShortcutCombo(label: 'Ctrl+F', usbHids: [0xE0, 0x09]),
      NativeShortcutCombo(label: 'Alt+Tab', usbHids: [0xE2, 0x2B]),
      NativeShortcutCombo(label: 'Alt+F4', usbHids: [0xE2, 0x3D]),
      NativeShortcutCombo(label: 'Win', usbHids: [0xE3]),
      NativeShortcutCombo(label: 'Win+D', usbHids: [0xE3, 0x07]),
      NativeShortcutCombo(label: 'Win+V', usbHids: [0xE3, 0x19]),
      NativeShortcutCombo(label: 'Win+.', usbHids: [0xE3, 0x37]),
      NativeShortcutCombo(label: 'Ctrl+Shift+Esc', usbHids: [0xE0, 0xE1, 0x29]),
    ];
  }
}

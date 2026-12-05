import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/native_keyboard_model.dart';

/// Full-featured native virtual keyboard for iPadOS / mobile remote sessions.
/// Dispatches raw USB HID key events directly, supports single-tap sticky
/// modifiers, double-tap modifier locking, real multi-touch modifier holds,
/// one-tap shortcut combos, F1-F12 / navigation switching, and auto-repeat.
class NativeVirtualKeyboard extends StatefulWidget {
  final RawHidKeyEmitter onEmitKey;
  final bool isMacPeer;
  final VoidCallback onClose;
  final VoidCallback? onSwitchToSystemKeyboard;
  final ValueChanged<double>? onHeightChanged;
  final NativeKeyboardController? controller;

  const NativeVirtualKeyboard({
    super.key,
    required this.onEmitKey,
    required this.isMacPeer,
    required this.onClose,
    this.onSwitchToSystemKeyboard,
    this.onHeightChanged,
    this.controller,
  });

  /// Computes deterministic keyboard panel height for the given viewport
  /// and bottom safe-area inset so canvas avoidance can react immediately.
  static double estimateHeight(Size viewportSize, double bottomInset) {
    final isLandscape = viewportSize.width >= viewportSize.height;
    final baseHeight = isLandscape
        ? (viewportSize.height * 0.38).clamp(268.0, 316.0)
        : (viewportSize.height * 0.30).clamp(248.0, 290.0);
    return baseHeight + bottomInset;
  }

  @override
  State<NativeVirtualKeyboard> createState() => _NativeVirtualKeyboardState();
}

class _NativeVirtualKeyboardState extends State<NativeVirtualKeyboard>
    with WidgetsBindingObserver {
  late final NativeKeyboardController _controller;
  late final bool _ownsController;
  bool _showNavRow = false;
  double _lastReportedHeight = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = NativeKeyboardController(onEmitKey: widget.onEmitKey);
      _ownsController = true;
    }
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onControllerChanged);
    if (_ownsController) {
      _controller.dispose();
    } else {
      _controller.releaseAll();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _controller.releaseAll();
    }
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _reportHeightIfNeeded(double height) {
    if ((height - _lastReportedHeight).abs() >= 1.0) {
      _lastReportedHeight = height;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onHeightChanged?.call(height);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottomInset = media.padding.bottom;
    final totalHeight =
        NativeVirtualKeyboard.estimateHeight(media.size, bottomInset);
    _reportHeightIfNeeded(totalHeight);

    final isCompactWidth = media.size.width < 680;
    final hPad = isCompactWidth ? 5.0 : 10.0;
    final gap = isCompactWidth ? 3.5 : 5.0;
    final topBarHeight = 32.0;
    final rowGap = isCompactWidth ? 4.0 : 5.0;

    final rows = <List<NativeKeySpec>>[
      _showNavRow
          ? NativeKeyboardLayout.navigationRow
          : NativeKeyboardLayout.functionRow,
      NativeKeyboardLayout.numberRow,
      NativeKeyboardLayout.qwertyRow,
      NativeKeyboardLayout.asdfRow,
      NativeKeyboardLayout.zxcvRow,
      NativeKeyboardLayout.bottomRow(isMac: widget.isMacPeer),
    ];

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {},
      onPointerMove: (_) {},
      onPointerUp: (_) {},
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            height: totalHeight,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xD8141416),
              border: Border(
                top: BorderSide(
                  color: Colors.white.withOpacity(0.18),
                  width: 0.6,
                ),
              ),
            ),
            padding: EdgeInsets.fromLTRB(hPad, 5, hPad, bottomInset + 6),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.max,
                children: [
                  SizedBox(
                    height: topBarHeight,
                    child: _buildUtilityStrip(),
                  ),
                  SizedBox(height: rowGap),
                  for (var r = 0; r < rows.length; r++) ...[
                    if (r > 0) SizedBox(height: rowGap),
                    Expanded(
                      flex: r == 0 ? 78 : 100,
                      child: _buildKeyRow(
                        rows[r],
                        gap: gap,
                        isFunctionRow: r == 0,
                        isCompact: isCompactWidth,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUtilityStrip() {
    final shortcuts = NativeKeyboardLayout.shortcuts(isMac: widget.isMacPeer);
    return Row(
      children: [
        _StripButton(
          label: _showNavRow ? '导航' : 'F1-12',
          active: _showNavRow,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _showNavRow = !_showNavRow);
          },
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                for (final sc in shortcuts) ...[
                  _StripButton(
                    label: sc.label,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      _controller.triggerShortcutCombo(sc.usbHids);
                    },
                  ),
                  const SizedBox(width: 5),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (widget.onSwitchToSystemKeyboard != null) ...[
          _StripIconButton(
            icon: Icons.keyboard_alt_outlined,
            onTap: () {
              HapticFeedback.selectionClick();
              _controller.releaseAll();
              widget.onSwitchToSystemKeyboard?.call();
            },
          ),
          const SizedBox(width: 4),
        ],
        _StripIconButton(
          icon: Icons.keyboard_hide_outlined,
          onTap: () {
            HapticFeedback.selectionClick();
            _controller.releaseAll();
            widget.onClose();
          },
        ),
      ],
    );
  }

  Widget _buildKeyRow(
    List<NativeKeySpec> specs, {
    required double gap,
    required bool isFunctionRow,
    required bool isCompact,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < specs.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            flex: (specs[i].flex * 100).round(),
            child: _NativeKeyCap(
              spec: specs[i],
              controller: _controller,
              isFunctionRow: isFunctionRow,
              isCompact: isCompact,
            ),
          ),
        ],
      ],
    );
  }
}

class _StripButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _StripButton({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? Colors.white : const Color(0xFF26262A),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withOpacity(active ? 0.9 : 0.14),
            width: 0.6,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : Colors.white.withOpacity(0.92),
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.1,
          ),
        ),
      ),
    );
  }
}

class _StripIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _StripIconButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 34,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF26262A),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Colors.white.withOpacity(0.14),
            width: 0.6,
          ),
        ),
        child: Icon(icon, size: 17, color: Colors.white),
      ),
    );
  }
}

class _NativeKeyCap extends StatefulWidget {
  final NativeKeySpec spec;
  final NativeKeyboardController controller;
  final bool isFunctionRow;
  final bool isCompact;

  const _NativeKeyCap({
    required this.spec,
    required this.controller,
    required this.isFunctionRow,
    required this.isCompact,
  });

  @override
  State<_NativeKeyCap> createState() => _NativeKeyCapState();
}

class _NativeKeyCapState extends State<_NativeKeyCap> {
  int? _activePointer;

  @override
  void dispose() {
    if (_activePointer != null) {
      _activePointer = null;
      widget.controller.handleKeyUp(widget.spec);
    }
    super.dispose();
  }

  void _onDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    HapticFeedback.lightImpact();
    widget.controller.handleKeyDown(widget.spec);
  }

  void _onUpOrCancel(int pointer) {
    if (_activePointer != pointer) return;
    _activePointer = null;
    widget.controller.handleKeyUp(widget.spec);
  }

  bool get _isLetterKey =>
      widget.spec.label.length == 1 &&
      widget.spec.label.codeUnitAt(0) >= 97 &&
      widget.spec.label.codeUnitAt(0) <= 122;

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final ctrl = widget.controller;
    final modState =
        spec.isModifier ? ctrl.modifierState(spec.modifier!) : null;
    final isRegularDown = !spec.isModifier &&
        (_activePointer != null || ctrl.isRegularKeyPressed(spec.usbHid));
    final isLocked = modState == ModifierLatchState.locked;
    final isOneShotOrHeld = modState == ModifierLatchState.oneShot ||
        modState == ModifierLatchState.held;
    final isCapsActive = spec.isCapsLock && ctrl.capsLockVisual;

    final bool isSpecialKey = spec.isModifier ||
        spec.isCapsLock ||
        widget.isFunctionRow ||
        spec.id == 'backspace' ||
        spec.id == 'tab' ||
        spec.id == 'enter' ||
        spec.id == 'up' ||
        spec.id == 'down' ||
        spec.id == 'left' ||
        spec.id == 'right';

    Color bgColor;
    Color fgColor;
    Color borderColor;
    if (isLocked || isRegularDown) {
      bgColor = Colors.white;
      fgColor = Colors.black;
      borderColor = Colors.white;
    } else if (isOneShotOrHeld) {
      bgColor = Colors.white.withOpacity(0.28);
      fgColor = Colors.white;
      borderColor = Colors.white.withOpacity(0.85);
    } else if (isSpecialKey) {
      bgColor = const Color(0xFF232327);
      fgColor = Colors.white.withOpacity(0.92);
      borderColor = Colors.white.withOpacity(0.14);
    } else {
      bgColor = const Color(0xFF323237);
      fgColor = Colors.white;
      borderColor = Colors.white.withOpacity(0.16);
    }

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerUp: (e) => _onUpOrCancel(e.pointer),
      onPointerCancel: (e) => _onUpOrCancel(e.pointer),
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: borderColor,
            width: (isOneShotOrHeld || isLocked) ? 1.0 : 0.6,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            _buildKeyContent(fgColor),
            if (isLocked || isCapsActive)
              Positioned(
                top: 4,
                right: 5,
                child: Container(
                  width: 4.5,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: isLocked ? Colors.black : Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeyContent(Color fgColor) {
    final spec = widget.spec;
    final ctrl = widget.controller;
    final iconSize = widget.isCompact ? 15.0 : 17.0;

    switch (spec.id) {
      case 'backspace':
        return Icon(Icons.backspace_outlined, size: iconSize, color: fgColor);
      case 'enter':
        return Icon(Icons.keyboard_return, size: iconSize, color: fgColor);
      case 'up':
        return Icon(Icons.keyboard_arrow_up, size: iconSize + 2, color: fgColor);
      case 'down':
        return Icon(Icons.keyboard_arrow_down,
            size: iconSize + 2, color: fgColor);
      case 'left':
        return Icon(Icons.keyboard_arrow_left,
            size: iconSize + 2, color: fgColor);
      case 'right':
        return Icon(Icons.keyboard_arrow_right,
            size: iconSize + 2, color: fgColor);
      case 'space':
        return const SizedBox.shrink();
    }

    if (_isLetterKey) {
      final display = ctrl.isUppercaseVisual
          ? (spec.shiftLabel ?? spec.label.toUpperCase())
          : spec.label;
      return Text(
        display,
        style: TextStyle(
          color: fgColor,
          fontSize: widget.isCompact ? 14 : 16,
          fontWeight: FontWeight.w500,
        ),
      );
    }

    if (spec.shiftLabel != null) {
      final shifted = ctrl.isShiftEffective;
      final primary = shifted ? spec.shiftLabel! : spec.label;
      final secondary = shifted ? spec.label : spec.shiftLabel!;
      return Stack(
        alignment: Alignment.center,
        children: [
          if (!widget.isCompact)
            Positioned(
              top: 2.5,
              right: 4.5,
              child: Text(
                secondary,
                style: TextStyle(
                  color: fgColor.withOpacity(0.45),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(top: widget.isCompact ? 0 : 4),
            child: Text(
              primary,
              style: TextStyle(
                color: fgColor,
                fontSize: widget.isCompact ? 13 : 14.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );
    }

    final double fontSize;
    if (widget.isFunctionRow) {
      fontSize = widget.isCompact ? 10.0 : 11.5;
    } else if (spec.label.length >= 4) {
      fontSize = widget.isCompact ? 10.5 : 12.0;
    } else {
      fontSize = widget.isCompact ? 11.5 : 13.0;
    }

    return Text(
      spec.label,
      maxLines: 1,
      overflow: TextOverflow.fade,
      softWrap: false,
      style: TextStyle(
        color: fgColor,
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

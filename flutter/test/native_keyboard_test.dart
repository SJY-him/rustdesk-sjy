import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/native_virtual_keyboard.dart';
import 'package:flutter_hbb/models/native_keyboard_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('computeNativeKeyboardAvoidanceOffset', () {
    test('keeps base offset when text box is already above keyboard', () {
      final offset = computeNativeKeyboardAvoidanceOffset(
        baseOffset: const Offset(0, 40),
        scale: 0.5,
        displayOrigin: Offset.zero,
        viewportSize: const Size(1180, 820),
        keyboardHeight: 300,
        adjustY: 0,
        // Screen bottom = 200 * 0.5 + 40 = 140 <= 820 - 300 - 28 (492)
        targetRemoteRect: const Rect.fromLTRB(200, 160, 600, 200),
      );
      expect(offset, const Offset(0, 40));
    });

    test('shifts canvas upward so bottom text box clears keyboard with margin',
        () {
      final offset = computeNativeKeyboardAvoidanceOffset(
        baseOffset: const Offset(0, 10),
        scale: 0.5,
        displayOrigin: Offset.zero,
        viewportSize: const Size(1180, 820),
        keyboardHeight: 300,
        adjustY: 0,
        // Remote bottom = 1520 -> baseScreenBottom = 760 + 10 = 770
        // Allowed max bottom = 820 - 300 - 28 = 492 -> shiftY = 492 - 770 = -278
        targetRemoteRect: const Rect.fromLTRB(400, 1460, 1200, 1520),
      );
      expect(offset.dx, 0);
      expect(offset.dy, closeTo(-268, 0.01));
      // Verify resulting bottom screen Y == 492
      final resultingBottom = 1520 * 0.5 + offset.dy;
      expect(resultingBottom, closeTo(492, 0.01));
    });

    test('brings horizontally offscreen focused text box into view', () {
      final offset = computeNativeKeyboardAvoidanceOffset(
        baseOffset: const Offset(-1000, 0),
        scale: 1.0,
        displayOrigin: Offset.zero,
        viewportSize: const Size(800, 600),
        keyboardHeight: 240,
        adjustY: 0,
        // Center X = 200 -> screenX = -800 (< 24), needs +824
        targetRemoteRect: const Rect.fromLTRB(100, 100, 300, 140),
      );
      expect(offset.dx, closeTo(-176, 0.01));
      expect(offset.dy, 0);
    });
  });

  group('NativeKeyboardController combo & modifier engine', () {
    const ctrlSpec = NativeKeySpec(
      id: 'lctrl',
      label: 'Ctrl',
      usbHid: 0xE0,
      modifier: NativeModifierKind.ctrl,
    );
    const shiftSpec = NativeKeySpec(
      id: 'lshift',
      label: 'Shift',
      usbHid: 0xE1,
      modifier: NativeModifierKind.shift,
    );
    const altSpec = NativeKeySpec(
      id: 'lalt',
      label: 'Alt',
      usbHid: 0xE2,
      modifier: NativeModifierKind.alt,
    );
    const keyCSpec = NativeKeySpec(
      id: 'c',
      label: 'c',
      shiftLabel: 'C',
      usbHid: 0x06,
      repeatable: true,
    );
    const escSpec = NativeKeySpec(
      id: 'esc',
      label: 'Esc',
      usbHid: 0x29,
    );

    test('one-shot multi-modifier combo Ctrl+Shift+Esc fires and auto-releases',
        () {
      final events = <(int, bool)>[];
      final ctrl = NativeKeyboardController(
        onEmitKey: (hid, down) => events.add((hid, down)),
      );
      addTearDown(ctrl.dispose);

      // Tap Ctrl -> one-shot
      ctrl.handleKeyDown(ctrlSpec);
      ctrl.handleKeyUp(ctrlSpec);
      expect(ctrl.modifierState(NativeModifierKind.ctrl),
          ModifierLatchState.oneShot);
      expect(events, isEmpty);

      // Tap Shift -> one-shot
      ctrl.handleKeyDown(shiftSpec);
      ctrl.handleKeyUp(shiftSpec);
      expect(ctrl.modifierState(NativeModifierKind.shift),
          ModifierLatchState.oneShot);
      expect(events, isEmpty);

      // Tap Esc -> Ctrl down, Shift down, Esc down, Esc up, Shift up, Ctrl up
      ctrl.handleKeyDown(escSpec);
      ctrl.handleKeyUp(escSpec);

      expect(events, const [
        (0xE0, true),
        (0xE1, true),
        (0x29, true),
        (0x29, false),
        (0xE1, false),
        (0xE0, false),
      ]);
      expect(
          ctrl.modifierState(NativeModifierKind.ctrl), ModifierLatchState.off);
      expect(
          ctrl.modifierState(NativeModifierKind.shift), ModifierLatchState.off);
    });

    test('real multi-touch hold Ctrl + tap C releases cleanly on Ctrl up', () {
      final events = <(int, bool)>[];
      final ctrl = NativeKeyboardController(
        onEmitKey: (hid, down) => events.add((hid, down)),
      );
      addTearDown(ctrl.dispose);

      ctrl.handleKeyDown(ctrlSpec);
      ctrl.handleKeyDown(keyCSpec);
      ctrl.handleKeyUp(keyCSpec);
      ctrl.handleKeyUp(ctrlSpec);

      expect(events, const [
        (0xE0, true),
        (0x06, true),
        (0x06, false),
        (0xE0, false),
      ]);
      expect(
          ctrl.modifierState(NativeModifierKind.ctrl), ModifierLatchState.off);
    });

    test('double-tap modifier locks it until tapped again', () {
      final events = <(int, bool)>[];
      final ctrl = NativeKeyboardController(
        onEmitKey: (hid, down) => events.add((hid, down)),
      );
      addTearDown(ctrl.dispose);

      // First tap -> one-shot
      ctrl.handleKeyDown(altSpec);
      ctrl.handleKeyUp(altSpec);
      expect(ctrl.modifierState(NativeModifierKind.alt),
          ModifierLatchState.oneShot);

      // Second quick tap -> locked + emits Alt down
      ctrl.handleKeyDown(altSpec);
      ctrl.handleKeyUp(altSpec);
      expect(ctrl.modifierState(NativeModifierKind.alt),
          ModifierLatchState.locked);
      expect(events, const [(0xE2, true)]);

      // Tap C while locked -> Alt stays held
      ctrl.handleKeyDown(keyCSpec);
      ctrl.handleKeyUp(keyCSpec);
      expect(ctrl.modifierState(NativeModifierKind.alt),
          ModifierLatchState.locked);

      // Third tap -> unlocks and releases Alt
      ctrl.handleKeyDown(altSpec);
      ctrl.handleKeyUp(altSpec);
      expect(
          ctrl.modifierState(NativeModifierKind.alt), ModifierLatchState.off);
      expect(events, const [
        (0xE2, true),
        (0x06, true),
        (0x06, false),
        (0xE2, false),
      ]);
    });

    test('triggerShortcutCombo sends atomic press/release sequence', () {
      final events = <(int, bool)>[];
      final ctrl = NativeKeyboardController(
        onEmitKey: (hid, down) => events.add((hid, down)),
      );
      addTearDown(ctrl.dispose);

      ctrl.triggerShortcutCombo(const [0xE0, 0x19]);
      expect(events, const [
        (0xE0, true),
        (0x19, true),
        (0x19, false),
        (0xE0, false),
      ]);
    });
  });

  testWidgets('NativeVirtualKeyboard switches F1-12/nav row and emits combos',
      (tester) async {
    final events = <(int, bool)>[];
    bool closed = false;
    bool switchedToSystem = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 1024,
              child: NativeVirtualKeyboard(
                isMacPeer: false,
                onEmitKey: (hid, down) => events.add((hid, down)),
                onClose: () => closed = true,
                onSwitchToSystemKeyboard: () => switchedToSystem = true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('F1'), findsOneWidget);
    expect(find.text('Home'), findsNothing);

    // Switch function row to navigation keys
    await tester.tap(find.text('F1-12'));
    await tester.pump();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('PrtScr'), findsOneWidget);

    // One-tap shortcut Ctrl+V
    await tester.tap(find.text('Ctrl+V'));
    await tester.pump();
    expect(events, const [
      (0xE0, true),
      (0x19, true),
      (0x19, false),
      (0xE0, false),
    ]);

    // Switch to system keyboard & close buttons
    await tester.tap(find.byIcon(Icons.keyboard_alt_outlined));
    await tester.pump();
    expect(switchedToSystem, isTrue);

    await tester.tap(find.byIcon(Icons.keyboard_hide_outlined));
    await tester.pump();
    expect(closed, isTrue);
  });
}

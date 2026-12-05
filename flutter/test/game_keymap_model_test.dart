import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/game_keymap_sheets.dart';
import 'package:flutter_hbb/models/game_keymap_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('GameKeyCatalog', () {
    test('has unique ids and valid keyboard USB HID codes', () {
      final seen = <String>{};
      for (final spec in GameKeyCatalog.all) {
        expect(seen.add(spec.id), isTrue, reason: 'Duplicate id: ${spec.id}');
        if (spec.kind == KeymapBindingKind.keyboard) {
          expect(spec.usbHid, greaterThan(0),
              reason: 'Missing usbHid for ${spec.id}');
        }
        if (spec.kind == KeymapBindingKind.mouseButton) {
          expect(spec.mouseButton, isNotNull,
              reason: 'Missing mouseButton for ${spec.id}');
        }
      }
      expect(GameKeyCatalog.byId['w']?.usbHid, 0x1A);
      expect(GameKeyCatalog.byId['a']?.usbHid, 0x04);
      expect(GameKeyCatalog.byId['s']?.usbHid, 0x16);
      expect(GameKeyCatalog.byId['d']?.usbHid, 0x07);
      expect(GameKeyCatalog.byId['space']?.usbHid, 0x2C);
      expect(GameKeyCatalog.byId['shift']?.usbHid, 0xE1);
      expect(GameKeyCatalog.byId['esc']?.usbHid, 0x29);
    });

    test('formats combo labels cleanly', () {
      expect(GameKeyCatalog.formatBindings(['ctrl', 'c']), 'CTRL+C');
      expect(GameKeyCatalog.formatBindings(['mouse_left']), 'LMB');
      expect(GameKeyCatalog.formatBindings([]), '?');
    });
  });

  group('GameKeymapScheme serialization', () {
    test('FPS preset round-trips cleanly through JSON', () {
      final preset = GameKeymapScheme.createFpsPreset();
      expect(preset.controls.length, greaterThanOrEqualTo(10));
      expect(
        preset.controls.any((c) => c.type == KeymapControlType.joystick),
        isTrue,
      );
      expect(
        preset.controls.any((c) => c.type == KeymapControlType.cameraPad),
        isTrue,
      );
      expect(
        preset.controls.any((c) => c.type == KeymapControlType.toggleGroup),
        isTrue,
      );

      final encoded = json.encode(preset.toJson());
      final decoded = GameKeymapScheme.fromJson(
          json.decode(encoded) as Map<String, dynamic>);

      expect(decoded.id, preset.id);
      expect(decoded.name, preset.name);
      expect(decoded.opacity, closeTo(preset.opacity, 0.01));
      expect(decoded.controls.length, preset.controls.length);
      for (var i = 0; i < preset.controls.length; i++) {
        expect(decoded.controls[i].id, preset.controls[i].id);
        expect(decoded.controls[i].type, preset.controls[i].type);
        expect(decoded.controls[i].label, preset.controls[i].label);
        expect(decoded.controls[i].bindings, preset.controls[i].bindings);
        expect(decoded.controls[i].holdToAim, preset.controls[i].holdToAim);
        expect(decoded.controls[i].toggleMode, preset.controls[i].toggleMode);
        expect(decoded.controls[i].targetControlIds,
            preset.controls[i].targetControlIds);
      }
    });
  });

  group('computeJoystickActiveKeys', () {
    const wasd = ['w', 'a', 's', 'd'];

    test('deadzone produces no keys', () {
      expect(
        computeJoystickActiveKeys(
            nx: 0.1, ny: -0.1, bindings: wasd, autoSprint: true),
        isEmpty,
      );
    });

    test('cardinal and diagonal 8-way directions', () {
      expect(
        computeJoystickActiveKeys(
            nx: 0.0, ny: -0.8, bindings: wasd, autoSprint: false),
        {'w'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: 0.0, ny: 0.8, bindings: wasd, autoSprint: false),
        {'s'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: -0.8, ny: 0.0, bindings: wasd, autoSprint: false),
        {'a'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: 0.8, ny: 0.0, bindings: wasd, autoSprint: false),
        {'d'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: 0.7, ny: -0.7, bindings: wasd, autoSprint: false),
        {'w', 'd'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: -0.7, ny: 0.7, bindings: wasd, autoSprint: false),
        {'s', 'a'},
      );
    });

    test('autoSprint adds shift only on forward full push', () {
      expect(
        computeJoystickActiveKeys(
            nx: 0.0, ny: -0.95, bindings: wasd, autoSprint: true),
        {'w', 'shift'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: 0.0, ny: -0.60, bindings: wasd, autoSprint: true),
        {'w'},
      );
      expect(
        computeJoystickActiveKeys(
            nx: 0.0, ny: 0.95, bindings: wasd, autoSprint: true),
        {'s'},
      );
    });
  });

  group('GameKeyPickerPanel widget interactions', () {
    testWidgets('single-key replaces selection and combo mode appends',
        (tester) async {
      List<String>? confirmed;
      bool cancelled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: GameKeyPickerPanel(
                initialBindings: const ['space'],
                onConfirm: (v) => confirmed = v,
                onCancel: () => cancelled = true,
              ),
            ),
          ),
        ),
      );

      // Starts on 常用 group since 'space' is in 常用
      expect(find.text('绑定按键'), findsOneWidget);
      expect(find.text('SPACE'), findsWidgets);

      // Switch to 字母 group and tap Q -> replaces SPACE with Q
      await tester.tap(find.text('字母'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Q'));
      await tester.pumpAndSettle();
      expect(find.text('SPACE'), findsNothing);

      // Enable 组合键 and tap E -> becomes Q+E
      await tester.tap(find.text('组合键'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('E'));
      await tester.pumpAndSettle();
      expect(find.text('Q+E'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(confirmed, ['q', 'e']);
      expect(cancelled, isFalse);
    });
  });

  group('GameToggleTargetsPanel widget interactions', () {
    testWidgets('selects, clears, and confirms managed target controls',
        (tester) async {
      final preset = GameKeymapScheme.createFpsPreset();
      final candidates = preset.controls
          .where((c) => c.type != KeymapControlType.toggleGroup)
          .take(4)
          .toList();
      List<String>? confirmed;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: GameToggleTargetsPanel(
                candidates: candidates,
                initialSelectedIds: [candidates[0].id, candidates[1].id],
                onConfirm: (v) => confirmed = v,
                onCancel: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('控制项 (2/4)'), findsOneWidget);

      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('控制项 (4/4)'), findsOneWidget);

      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();
      expect(find.text('控制项 (0/4)'), findsOneWidget);

      await tester.tap(find.text(candidates[0].label));
      await tester.pumpAndSettle();
      expect(find.text('控制项 (1/4)'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(confirmed, [candidates[0].id]);
    });
  });
}

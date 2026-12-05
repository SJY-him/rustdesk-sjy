import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

enum KeymapControlType {
  joystick,
  keyButton,
  cameraPad,
  toggleGroup,
}

enum KeymapBindingKind {
  keyboard,
  mouseButton,
  mouseWheel,
}

class KeymapBindingSpec {
  final String id;
  final String label;
  final String group;
  final KeymapBindingKind kind;
  final int usbHid;
  final MouseButtons? mouseButton;
  final int wheelDeltaY;

  const KeymapBindingSpec({
    required this.id,
    required this.label,
    required this.group,
    required this.kind,
    this.usbHid = 0,
    this.mouseButton,
    this.wheelDeltaY = 0,
  });
}

class GameKeyCatalog {
  GameKeyCatalog._();

  static const List<KeymapBindingSpec> all = [
    // 鼠标
    KeymapBindingSpec(
      id: 'mouse_left',
      label: 'LMB',
      group: '鼠标',
      kind: KeymapBindingKind.mouseButton,
      mouseButton: MouseButtons.left,
    ),
    KeymapBindingSpec(
      id: 'mouse_right',
      label: 'RMB',
      group: '鼠标',
      kind: KeymapBindingKind.mouseButton,
      mouseButton: MouseButtons.right,
    ),
    KeymapBindingSpec(
      id: 'mouse_middle',
      label: 'MMB',
      group: '鼠标',
      kind: KeymapBindingKind.mouseButton,
      mouseButton: MouseButtons.wheel,
    ),
    KeymapBindingSpec(
      id: 'mouse_back',
      label: 'MB4',
      group: '鼠标',
      kind: KeymapBindingKind.mouseButton,
      mouseButton: MouseButtons.back,
    ),
    KeymapBindingSpec(
      id: 'mouse_forward',
      label: 'MB5',
      group: '鼠标',
      kind: KeymapBindingKind.mouseButton,
      mouseButton: MouseButtons.forward,
    ),
    KeymapBindingSpec(
      id: 'wheel_up',
      label: '滚轮+',
      group: '鼠标',
      kind: KeymapBindingKind.mouseWheel,
      wheelDeltaY: 3,
    ),
    KeymapBindingSpec(
      id: 'wheel_down',
      label: '滚轮-',
      group: '鼠标',
      kind: KeymapBindingKind.mouseWheel,
      wheelDeltaY: -3,
    ),

    // 常用
    KeymapBindingSpec(
      id: 'space',
      label: 'SPACE',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0x2C,
    ),
    KeymapBindingSpec(
      id: 'shift',
      label: 'SHIFT',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0xE1,
    ),
    KeymapBindingSpec(
      id: 'ctrl',
      label: 'CTRL',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0xE0,
    ),
    KeymapBindingSpec(
      id: 'alt',
      label: 'ALT',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0xE2,
    ),
    KeymapBindingSpec(
      id: 'tab',
      label: 'TAB',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0x2B,
    ),
    KeymapBindingSpec(
      id: 'esc',
      label: 'ESC',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0x29,
    ),
    KeymapBindingSpec(
      id: 'enter',
      label: 'ENTER',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0x28,
    ),
    KeymapBindingSpec(
      id: 'backspace',
      label: 'BACK',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0x2A,
    ),
    KeymapBindingSpec(
      id: 'grave',
      label: '`',
      group: '常用',
      kind: KeymapBindingKind.keyboard,
      usbHid: 0x35,
    ),

    // 字母 A-Z (USB HID 0x04..0x1D)
    KeymapBindingSpec(id: 'a', label: 'A', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x04),
    KeymapBindingSpec(id: 'b', label: 'B', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x05),
    KeymapBindingSpec(id: 'c', label: 'C', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x06),
    KeymapBindingSpec(id: 'd', label: 'D', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x07),
    KeymapBindingSpec(id: 'e', label: 'E', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x08),
    KeymapBindingSpec(id: 'f', label: 'F', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x09),
    KeymapBindingSpec(id: 'g', label: 'G', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x0A),
    KeymapBindingSpec(id: 'h', label: 'H', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x0B),
    KeymapBindingSpec(id: 'i', label: 'I', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x0C),
    KeymapBindingSpec(id: 'j', label: 'J', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x0D),
    KeymapBindingSpec(id: 'k', label: 'K', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x0E),
    KeymapBindingSpec(id: 'l', label: 'L', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x0F),
    KeymapBindingSpec(id: 'm', label: 'M', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x10),
    KeymapBindingSpec(id: 'n', label: 'N', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x11),
    KeymapBindingSpec(id: 'o', label: 'O', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x12),
    KeymapBindingSpec(id: 'p', label: 'P', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x13),
    KeymapBindingSpec(id: 'q', label: 'Q', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x14),
    KeymapBindingSpec(id: 'r', label: 'R', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x15),
    KeymapBindingSpec(id: 's', label: 'S', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x16),
    KeymapBindingSpec(id: 't', label: 'T', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x17),
    KeymapBindingSpec(id: 'u', label: 'U', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x18),
    KeymapBindingSpec(id: 'v', label: 'V', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x19),
    KeymapBindingSpec(id: 'w', label: 'W', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x1A),
    KeymapBindingSpec(id: 'x', label: 'X', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x1B),
    KeymapBindingSpec(id: 'y', label: 'Y', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x1C),
    KeymapBindingSpec(id: 'z', label: 'Z', group: '字母', kind: KeymapBindingKind.keyboard, usbHid: 0x1D),

    // 数字 1-9, 0 (USB HID 0x1E..0x27)
    KeymapBindingSpec(id: '1', label: '1', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x1E),
    KeymapBindingSpec(id: '2', label: '2', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x1F),
    KeymapBindingSpec(id: '3', label: '3', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x20),
    KeymapBindingSpec(id: '4', label: '4', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x21),
    KeymapBindingSpec(id: '5', label: '5', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x22),
    KeymapBindingSpec(id: '6', label: '6', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x23),
    KeymapBindingSpec(id: '7', label: '7', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x24),
    KeymapBindingSpec(id: '8', label: '8', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x25),
    KeymapBindingSpec(id: '9', label: '9', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x26),
    KeymapBindingSpec(id: '0', label: '0', group: '数字', kind: KeymapBindingKind.keyboard, usbHid: 0x27),

    // 方向与功能键
    KeymapBindingSpec(id: 'up', label: 'UP', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x52),
    KeymapBindingSpec(id: 'down', label: 'DOWN', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x51),
    KeymapBindingSpec(id: 'left', label: 'LEFT', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x50),
    KeymapBindingSpec(id: 'right', label: 'RIGHT', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x4F),
    KeymapBindingSpec(id: 'f1', label: 'F1', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x3A),
    KeymapBindingSpec(id: 'f2', label: 'F2', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x3B),
    KeymapBindingSpec(id: 'f3', label: 'F3', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x3C),
    KeymapBindingSpec(id: 'f4', label: 'F4', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x3D),
    KeymapBindingSpec(id: 'f5', label: 'F5', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x3E),
    KeymapBindingSpec(id: 'f6', label: 'F6', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x3F),
    KeymapBindingSpec(id: 'f7', label: 'F7', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x40),
    KeymapBindingSpec(id: 'f8', label: 'F8', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x41),
    KeymapBindingSpec(id: 'f9', label: 'F9', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x42),
    KeymapBindingSpec(id: 'f10', label: 'F10', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x43),
    KeymapBindingSpec(id: 'f11', label: 'F11', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x44),
    KeymapBindingSpec(id: 'f12', label: 'F12', group: '功能', kind: KeymapBindingKind.keyboard, usbHid: 0x45),
  ];

  static final Map<String, KeymapBindingSpec> byId = {
    for (final spec in all) spec.id: spec,
  };

  static const List<String> groups = ['鼠标', '常用', '字母', '数字', '功能'];

  static String formatBindings(List<String> ids) {
    if (ids.isEmpty) return '?';
    return ids.map((id) => byId[id]?.label ?? id.toUpperCase()).join('+');
  }
}

class GameKeymapControl {
  final String id;
  final KeymapControlType type;
  final String label;
  final List<String> bindings;
  final double x; // 0..1 normalized center X
  final double y; // 0..1 normalized center Y
  final double size; // diameter for button/joystick
  final double widthRatio; // cameraPad normalized width
  final double heightRatio; // cameraPad normalized height
  final double sensitivity; // cameraPad / holdToAim look sensitivity
  final bool autoSprint; // joystick outer-ring Shift
  final bool holdToAim; // keyButton drag-to-look while held
  final bool toggleMode; // keyButton tap-to-latch
  final List<String> targetControlIds; // toggleGroup managed control ids

  const GameKeymapControl({
    required this.id,
    required this.type,
    required this.label,
    this.bindings = const [],
    required this.x,
    required this.y,
    this.size = 56,
    this.widthRatio = 0.48,
    this.heightRatio = 0.82,
    this.sensitivity = 1.6,
    this.autoSprint = false,
    this.holdToAim = false,
    this.toggleMode = false,
    this.targetControlIds = const [],
  });

  GameKeymapControl copyWith({
    String? id,
    KeymapControlType? type,
    String? label,
    List<String>? bindings,
    double? x,
    double? y,
    double? size,
    double? widthRatio,
    double? heightRatio,
    double? sensitivity,
    bool? autoSprint,
    bool? holdToAim,
    bool? toggleMode,
    List<String>? targetControlIds,
  }) {
    return GameKeymapControl(
      id: id ?? this.id,
      type: type ?? this.type,
      label: label ?? this.label,
      bindings: bindings ?? List<String>.from(this.bindings),
      x: (x ?? this.x).clamp(0.02, 0.98).toDouble(),
      y: (y ?? this.y).clamp(0.04, 0.96).toDouble(),
      size: (size ?? this.size).clamp(36.0, 220.0).toDouble(),
      widthRatio: (widthRatio ?? this.widthRatio).clamp(0.15, 0.95).toDouble(),
      heightRatio: (heightRatio ?? this.heightRatio).clamp(0.15, 0.95).toDouble(),
      sensitivity: (sensitivity ?? this.sensitivity).clamp(0.3, 5.0).toDouble(),
      autoSprint: autoSprint ?? this.autoSprint,
      holdToAim: holdToAim ?? this.holdToAim,
      toggleMode: toggleMode ?? this.toggleMode,
      targetControlIds:
          targetControlIds ?? List<String>.from(this.targetControlIds),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'label': label,
        'bindings': bindings,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(4)),
        'size': double.parse(size.toStringAsFixed(1)),
        'widthRatio': double.parse(widthRatio.toStringAsFixed(4)),
        'heightRatio': double.parse(heightRatio.toStringAsFixed(4)),
        'sensitivity': double.parse(sensitivity.toStringAsFixed(2)),
        'autoSprint': autoSprint,
        'holdToAim': holdToAim,
        'toggleMode': toggleMode,
        if (targetControlIds.isNotEmpty) 'targetControlIds': targetControlIds,
      };

  factory GameKeymapControl.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? 'keyButton';
    final type = KeymapControlType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => KeymapControlType.keyButton,
    );
    final rawBindings = json['bindings'];
    final bindings = rawBindings is List
        ? rawBindings.map((e) => e.toString()).toList()
        : <String>[];
    final rawTargets = json['targetControlIds'];
    final targetControlIds = rawTargets is List
        ? rawTargets.map((e) => e.toString()).toList()
        : <String>[];
    return GameKeymapControl(
      id: (json['id'] as String?)?.isNotEmpty == true
          ? json['id'] as String
          : 'ctrl_${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      label: json['label'] as String? ??
          (type == KeymapControlType.toggleGroup
              ? '显隐'
              : GameKeyCatalog.formatBindings(bindings)),
      bindings: bindings,
      x: ((json['x'] as num?)?.toDouble() ?? 0.5).clamp(0.02, 0.98).toDouble(),
      y: ((json['y'] as num?)?.toDouble() ?? 0.5).clamp(0.04, 0.96).toDouble(),
      size: ((json['size'] as num?)?.toDouble() ??
              (type == KeymapControlType.joystick ? 144.0 : 56.0))
          .clamp(36.0, 220.0)
          .toDouble(),
      widthRatio: ((json['widthRatio'] as num?)?.toDouble() ?? 0.48)
          .clamp(0.15, 0.95)
          .toDouble(),
      heightRatio: ((json['heightRatio'] as num?)?.toDouble() ?? 0.82)
          .clamp(0.15, 0.95)
          .toDouble(),
      sensitivity: ((json['sensitivity'] as num?)?.toDouble() ?? 1.6)
          .clamp(0.3, 5.0)
          .toDouble(),
      autoSprint: json['autoSprint'] == true,
      holdToAim: json['holdToAim'] == true,
      toggleMode: json['toggleMode'] == true,
      targetControlIds: targetControlIds,
    );
  }
}

class GameKeymapScheme {
  final String id;
  final String name;
  final double opacity;
  final List<GameKeymapControl> controls;

  const GameKeymapScheme({
    required this.id,
    required this.name,
    this.opacity = 0.58,
    required this.controls,
  });

  GameKeymapScheme copyWith({
    String? id,
    String? name,
    double? opacity,
    List<GameKeymapControl>? controls,
  }) {
    return GameKeymapScheme(
      id: id ?? this.id,
      name: name ?? this.name,
      opacity: (opacity ?? this.opacity).clamp(0.15, 1.0).toDouble(),
      controls: controls ?? this.controls.map((c) => c.copyWith()).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'opacity': double.parse(opacity.toStringAsFixed(2)),
        'controls': controls.map((c) => c.toJson()).toList(),
      };

  factory GameKeymapScheme.fromJson(Map<String, dynamic> json) {
    final rawControls = json['controls'];
    final controls = rawControls is List
        ? rawControls
            .whereType<Map>()
            .map((e) => GameKeymapControl.fromJson(
                Map<String, dynamic>.from(e)))
            .toList()
        : <GameKeymapControl>[];
    return GameKeymapScheme(
      id: (json['id'] as String?)?.isNotEmpty == true
          ? json['id'] as String
          : 'scheme_${DateTime.now().microsecondsSinceEpoch}',
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : '未命名方案',
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 0.58)
          .clamp(0.15, 1.0)
          .toDouble(),
      controls: controls,
    );
  }

  static GameKeymapScheme createFpsPreset({String id = 'preset_fps_3d'}) {
    return GameKeymapScheme(
      id: id,
      name: 'FPS / 3D 动作',
      opacity: 0.58,
      controls: const [
        GameKeymapControl(
          id: 'cam_right',
          type: KeymapControlType.cameraPad,
          label: '视角',
          x: 0.74,
          y: 0.48,
          widthRatio: 0.48,
          heightRatio: 0.76,
          sensitivity: 1.6,
        ),
        GameKeymapControl(
          id: 'joy_wasd',
          type: KeymapControlType.joystick,
          label: 'WASD',
          bindings: ['w', 'a', 's', 'd'],
          x: 0.14,
          y: 0.72,
          size: 148,
          autoSprint: false,
        ),
        GameKeymapControl(
          id: 'btn_fire',
          type: KeymapControlType.keyButton,
          label: '射击',
          bindings: ['mouse_left'],
          x: 0.83,
          y: 0.70,
          size: 72,
          holdToAim: true,
          sensitivity: 1.5,
        ),
        GameKeymapControl(
          id: 'btn_aim',
          type: KeymapControlType.keyButton,
          label: '瞄准',
          bindings: ['mouse_right'],
          x: 0.92,
          y: 0.52,
          size: 58,
          holdToAim: true,
          sensitivity: 1.2,
        ),
        GameKeymapControl(
          id: 'btn_jump',
          type: KeymapControlType.keyButton,
          label: '跳',
          bindings: ['space'],
          x: 0.92,
          y: 0.76,
          size: 58,
        ),
        GameKeymapControl(
          id: 'btn_reload',
          type: KeymapControlType.keyButton,
          label: 'R',
          bindings: ['r'],
          x: 0.74,
          y: 0.82,
          size: 52,
        ),
        GameKeymapControl(
          id: 'btn_crouch',
          type: KeymapControlType.keyButton,
          label: 'C',
          bindings: ['c'],
          x: 0.83,
          y: 0.88,
          size: 52,
        ),
        GameKeymapControl(
          id: 'btn_interact',
          type: KeymapControlType.keyButton,
          label: 'F',
          bindings: ['f'],
          x: 0.73,
          y: 0.62,
          size: 52,
        ),
        GameKeymapControl(
          id: 'btn_skill_e',
          type: KeymapControlType.keyButton,
          label: 'E',
          bindings: ['e'],
          x: 0.82,
          y: 0.50,
          size: 52,
        ),
        GameKeymapControl(
          id: 'btn_sprint',
          type: KeymapControlType.keyButton,
          label: 'SHIFT',
          bindings: ['shift'],
          x: 0.14,
          y: 0.45,
          size: 52,
          toggleMode: true,
        ),
        GameKeymapControl(
          id: 'btn_tab',
          type: KeymapControlType.keyButton,
          label: 'TAB',
          bindings: ['tab'],
          x: 0.06,
          y: 0.30,
          size: 46,
        ),
        GameKeymapControl(
          id: 'btn_esc',
          type: KeymapControlType.keyButton,
          label: 'ESC',
          bindings: ['esc'],
          x: 0.06,
          y: 0.12,
          size: 44,
        ),
        GameKeymapControl(
          id: 'toggle_combat_ui',
          type: KeymapControlType.toggleGroup,
          label: '显隐',
          x: 0.94,
          y: 0.12,
          size: 46,
          targetControlIds: [
            'cam_right',
            'joy_wasd',
            'btn_fire',
            'btn_aim',
            'btn_jump',
            'btn_reload',
            'btn_crouch',
            'btn_interact',
            'btn_skill_e',
            'btn_sprint',
            'btn_tab',
          ],
        ),
      ],
    );
  }
}

class GameKeymapStore {
  GameKeymapStore._();
  static final GameKeymapStore instance = GameKeymapStore._();

  static const String _kSchemesKey = 'game-keymap-schemes-v1';
  static const String _kActiveIdKey = 'game-keymap-active-id';

  bool _loaded = false;
  int _idSeq = 0;

  final RxBool enabled = false.obs;
  final RxBool editing = false.obs;
  final RxString activeSchemeId = ''.obs;
  final RxList<GameKeymapScheme> schemes = <GameKeymapScheme>[].obs;

  String _nextId(String prefix) {
    _idSeq++;
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_idSeq';
  }

  void ensureLoaded() {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = bind.mainGetLocalOption(key: _kSchemesKey);
      if (raw.isNotEmpty) {
        final decoded = json.decode(raw);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map>()
              .map((e) => GameKeymapScheme.fromJson(
                  Map<String, dynamic>.from(e)))
              .toList();
          if (parsed.isNotEmpty) {
            schemes.assignAll(parsed);
          }
        }
      }
    } catch (_) {}

    if (schemes.isEmpty) {
      schemes.add(GameKeymapScheme.createFpsPreset());
    }

    try {
      final savedActive = bind.mainGetLocalOption(key: _kActiveIdKey);
      if (savedActive.isNotEmpty &&
          schemes.any((s) => s.id == savedActive)) {
        activeSchemeId.value = savedActive;
      } else {
        activeSchemeId.value = schemes.first.id;
      }
    } catch (_) {
      activeSchemeId.value = schemes.first.id;
    }
    // Always start disabled on each remote session; user explicitly enables when gaming.
    enabled.value = false;
    editing.value = false;
  }

  GameKeymapScheme get activeScheme {
    ensureLoaded();
    return schemes.firstWhere(
      (s) => s.id == activeSchemeId.value,
      orElse: () => schemes.first,
    );
  }

  void _saveSchemes() {
    try {
      final encoded = json.encode(schemes.map((s) => s.toJson()).toList());
      unawaited(bind.mainSetLocalOption(key: _kSchemesKey, value: encoded));
    } catch (_) {}
  }

  void setEnabled(bool value) {
    ensureLoaded();
    enabled.value = value;
    if (!value) {
      editing.value = false;
    }
  }

  /// Reset transient overlay state when entering or leaving a remote session.
  void resetSessionState() {
    ensureLoaded();
    editing.value = false;
    enabled.value = false;
  }

  void setEditing(bool value) {
    ensureLoaded();
    if (value && !enabled.value) {
      setEnabled(true);
    }
    editing.value = value;
  }

  void selectScheme(String id) {
    ensureLoaded();
    if (schemes.any((s) => s.id == id)) {
      activeSchemeId.value = id;
      try {
        unawaited(bind.mainSetLocalOption(key: _kActiveIdKey, value: id));
      } catch (_) {}
    }
  }

  GameKeymapScheme createScheme(String name, {bool fromFpsPreset = true}) {
    ensureLoaded();
    final trimmed = name.trim().isEmpty ? '新方案 ${schemes.length + 1}' : name.trim();
    final id = _nextId('scheme');
    final scheme = fromFpsPreset
        ? GameKeymapScheme.createFpsPreset(id: id).copyWith(name: trimmed)
        : GameKeymapScheme(
            id: id,
            name: trimmed,
            opacity: 0.58,
            controls: [
              GameKeymapControl(
                id: _nextId('joy'),
                type: KeymapControlType.joystick,
                label: 'WASD',
                bindings: const ['w', 'a', 's', 'd'],
                x: 0.14,
                y: 0.72,
                size: 148,
              ),
              GameKeymapControl(
                id: _nextId('cam'),
                type: KeymapControlType.cameraPad,
                label: '视角',
                x: 0.74,
                y: 0.50,
                widthRatio: 0.50,
                heightRatio: 0.86,
                sensitivity: 1.6,
              ),
            ],
          );
    schemes.add(scheme);
    selectScheme(scheme.id);
    _saveSchemes();
    return scheme;
  }

  List<GameKeymapControl> _cloneControlsWithNewIds(
      List<GameKeymapControl> source) {
    final idMap = <String, String>{};
    for (final c in source) {
      idMap[c.id] = _nextId('ctrl');
    }
    return source.map((c) {
      final remappedTargets = c.targetControlIds
          .map((tid) => idMap[tid])
          .whereType<String>()
          .toList();
      return c.copyWith(
        id: idMap[c.id]!,
        targetControlIds: remappedTargets,
      );
    }).toList();
  }

  GameKeymapScheme duplicateScheme(String sourceId) {
    ensureLoaded();
    final src = schemes.firstWhere(
      (s) => s.id == sourceId,
      orElse: () => activeScheme,
    );
    final copy = src.copyWith(
      id: _nextId('scheme'),
      name: '${src.name} 副本',
      controls: _cloneControlsWithNewIds(src.controls),
    );
    schemes.add(copy);
    selectScheme(copy.id);
    _saveSchemes();
    return copy;
  }

  void renameScheme(String id, String newName) {
    ensureLoaded();
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final idx = schemes.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    schemes[idx] = schemes[idx].copyWith(name: trimmed);
    _saveSchemes();
  }

  void deleteScheme(String id) {
    ensureLoaded();
    if (schemes.length <= 1) return;
    schemes.removeWhere((s) => s.id == id);
    if (activeSchemeId.value == id) {
      selectScheme(schemes.first.id);
    }
    _saveSchemes();
  }

  void resetActiveToFpsPreset() {
    ensureLoaded();
    final idx = schemes.indexWhere((s) => s.id == activeSchemeId.value);
    if (idx < 0) return;
    final cur = schemes[idx];
    final preset = GameKeymapScheme.createFpsPreset(id: cur.id)
        .copyWith(name: cur.name);
    schemes[idx] = preset;
    _saveSchemes();
  }

  void setActiveOpacity(double opacity) {
    ensureLoaded();
    final idx = schemes.indexWhere((s) => s.id == activeSchemeId.value);
    if (idx < 0) return;
    schemes[idx] = schemes[idx].copyWith(opacity: opacity);
    _saveSchemes();
  }

  GameKeymapControl addControl(
    KeymapControlType type, {
    List<String>? bindings,
    String? label,
    List<String>? targetControlIds,
  }) {
    ensureLoaded();
    final idx = schemes.indexWhere((s) => s.id == activeSchemeId.value);
    final scheme = idx >= 0 ? schemes[idx] : activeScheme;
    final GameKeymapControl ctrl;
    switch (type) {
      case KeymapControlType.joystick:
        ctrl = GameKeymapControl(
          id: _nextId('joy'),
          type: KeymapControlType.joystick,
          label: label ?? 'WASD',
          bindings: bindings ?? const ['w', 'a', 's', 'd'],
          x: 0.22,
          y: 0.65,
          size: 144,
        );
        break;
      case KeymapControlType.cameraPad:
        ctrl = GameKeymapControl(
          id: _nextId('cam'),
          type: KeymapControlType.cameraPad,
          label: label ?? '视角',
          x: 0.74,
          y: 0.48,
          widthRatio: 0.48,
          heightRatio: 0.76,
          sensitivity: 1.6,
        );
        break;
      case KeymapControlType.toggleGroup:
        final defaultTargets = targetControlIds ??
            scheme.controls
                .where((c) => c.type != KeymapControlType.toggleGroup)
                .map((c) => c.id)
                .toList();
        ctrl = GameKeymapControl(
          id: _nextId('toggle'),
          type: KeymapControlType.toggleGroup,
          label: label ?? '显隐',
          x: 0.92,
          y: 0.14,
          size: 48,
          targetControlIds: defaultTargets,
        );
        break;
      case KeymapControlType.keyButton:
        final b = bindings ?? const ['space'];
        ctrl = GameKeymapControl(
          id: _nextId('btn'),
          type: KeymapControlType.keyButton,
          label: label ?? GameKeyCatalog.formatBindings(b),
          bindings: b,
          x: 0.50,
          y: 0.50,
          size: 56,
        );
        break;
    }
    final nextControls = [...scheme.controls, ctrl];
    if (idx >= 0) {
      schemes[idx] = scheme.copyWith(controls: nextControls);
      _saveSchemes();
    }
    return ctrl;
  }

  void updateControl(GameKeymapControl updated) {
    ensureLoaded();
    final idx = schemes.indexWhere((s) => s.id == activeSchemeId.value);
    if (idx < 0) return;
    final scheme = schemes[idx];
    final nextControls = scheme.controls
        .map((c) => c.id == updated.id ? updated : c)
        .toList();
    schemes[idx] = scheme.copyWith(controls: nextControls);
    _saveSchemes();
  }

  GameKeymapControl? duplicateControl(String controlId) {
    ensureLoaded();
    final idx = schemes.indexWhere((s) => s.id == activeSchemeId.value);
    if (idx < 0) return null;
    final scheme = schemes[idx];
    final srcIdx = scheme.controls.indexWhere((c) => c.id == controlId);
    if (srcIdx < 0) return null;
    final src = scheme.controls[srcIdx];
    final copy = src.copyWith(
      id: _nextId('ctrl'),
      x: (src.x + 0.06).clamp(0.05, 0.95).toDouble(),
      y: (src.y + 0.06).clamp(0.08, 0.92).toDouble(),
    );
    schemes[idx] = scheme.copyWith(controls: [...scheme.controls, copy]);
    _saveSchemes();
    return copy;
  }

  void removeControl(String controlId) {
    ensureLoaded();
    final idx = schemes.indexWhere((s) => s.id == activeSchemeId.value);
    if (idx < 0) return;
    final scheme = schemes[idx];
    final nextControls = scheme.controls
        .where((c) => c.id != controlId)
        .map((c) => c.targetControlIds.contains(controlId)
            ? c.copyWith(
                targetControlIds: c.targetControlIds
                    .where((tid) => tid != controlId)
                    .toList())
            : c)
        .toList();
    schemes[idx] = scheme.copyWith(controls: nextControls);
    _saveSchemes();
  }

  String exportActiveJson() {
    return const JsonEncoder.withIndent('  ').convert(activeScheme.toJson());
  }

  GameKeymapScheme? importSchemeJson(String raw) {
    ensureLoaded();
    try {
      final decoded = json.decode(raw.trim());
      if (decoded is! Map) return null;
      final parsed =
          GameKeymapScheme.fromJson(Map<String, dynamic>.from(decoded));
      final imported = parsed.copyWith(
        id: _nextId('scheme'),
        controls: _cloneControlsWithNewIds(parsed.controls),
      );
      schemes.add(imported);
      selectScheme(imported.id);
      _saveSchemes();
      return imported;
    } catch (_) {
      return null;
    }
  }
}

/// Reference-counted input dispatcher for game keymap controls.
/// Prevents stuck keys across multi-touch overlaps, scheme switches,
/// edit mode transitions, app backgrounding, and session teardown.
class GameKeymapInputDispatcher {
  final FFI ffi;
  final Map<String, int> _refCounts = <String, int>{};

  GameKeymapInputDispatcher(this.ffi);

  bool get _canSend =>
      !ffi.ffiModel.viewOnly &&
      ffi.ffiModel.keyboard &&
      !ffi.inputModel.isViewCamera;

  void pressBinding(String bindingId) {
    if (!_canSend) return;
    final spec = GameKeyCatalog.byId[bindingId];
    if (spec == null) return;
    if (spec.kind == KeymapBindingKind.mouseWheel) {
      unawaited(ffi.inputModel.scrollXY(0, spec.wheelDeltaY));
      return;
    }
    final next = (_refCounts[bindingId] ?? 0) + 1;
    _refCounts[bindingId] = next;
    if (next == 1) {
      _emit(spec, true);
    }
  }

  void releaseBinding(String bindingId) {
    final cur = _refCounts[bindingId] ?? 0;
    if (cur <= 0) return;
    final next = cur - 1;
    if (next == 0) {
      _refCounts.remove(bindingId);
      final spec = GameKeyCatalog.byId[bindingId];
      if (spec != null) {
        _emit(spec, false);
      }
    } else {
      _refCounts[bindingId] = next;
    }
  }

  void pressBindings(List<String> bindingIds) {
    for (final id in bindingIds) {
      pressBinding(id);
    }
  }

  void releaseBindings(List<String> bindingIds) {
    for (final id in bindingIds.reversed) {
      releaseBinding(id);
    }
  }

  void sendCameraDelta(double dx, double dy, {double sensitivity = 1.6}) {
    if (!_canSend) return;
    if (dx == 0 && dy == 0) return;
    final scaledDx = dx * sensitivity;
    final scaledDy = dy * sensitivity;
    if (ffi.inputModel.isRelativeMouseModeSupported) {
      unawaited(
          ffi.inputModel.sendLockedRelativeMouseMove(scaledDx, scaledDy));
    } else {
      unawaited(ffi.cursorModel.moveByLockedDelta(scaledDx, scaledDy));
    }
  }

  void releaseAll() {
    if (_refCounts.isEmpty) return;
    final activeIds = List<String>.from(_refCounts.keys);
    _refCounts.clear();
    for (final id in activeIds) {
      final spec = GameKeyCatalog.byId[id];
      if (spec != null) {
        _emit(spec, false);
      }
    }
  }

  void _emit(KeymapBindingSpec spec, bool down) {
    switch (spec.kind) {
      case KeymapBindingKind.keyboard:
        if (spec.usbHid > 0) {
          ffi.inputModel.handleIosRawHardwareKey(spec.usbHid, down);
        }
        break;
      case KeymapBindingKind.mouseButton:
        final btn = spec.mouseButton;
        if (btn != null) {
          unawaited(ffi.inputModel.sendMouse(down ? 'down' : 'up', btn));
        }
        break;
      case KeymapBindingKind.mouseWheel:
        break;
    }
  }
}

/// Computes active WASD (or 4-key) directions + optional Shift sprint
/// from normalized joystick offset in [-1, 1].
Set<String> computeJoystickActiveKeys({
  required double nx,
  required double ny,
  required List<String> bindings,
  required bool autoSprint,
}) {
  final mag = math.sqrt(nx * nx + ny * ny);
  if (mag < 0.22) return const <String>{};

  final upKey = bindings.isNotEmpty ? bindings[0] : 'w';
  final leftKey = bindings.length > 1 ? bindings[1] : 'a';
  final downKey = bindings.length > 2 ? bindings[2] : 's';
  final rightKey = bindings.length > 3 ? bindings[3] : 'd';

  final angle = math.atan2(ny, nx); // -pi..pi, +x right, +y down
  // 8-way sectors (each 45 deg = pi/4, half = pi/8)
  final active = <String>{};
  const pi = math.pi;
  if (angle >= -7 * pi / 8 && angle <= -pi / 8) {
    active.add(upKey);
  }
  if (angle >= pi / 8 && angle <= 7 * pi / 8) {
    active.add(downKey);
  }
  if (angle >= -3 * pi / 8 && angle <= 3 * pi / 8) {
    active.add(rightKey);
  }
  if (angle >= 5 * pi / 8 || angle <= -5 * pi / 8) {
    active.add(leftKey);
  }
  if (autoSprint && mag >= 0.88 && active.contains(upKey)) {
    active.add('shift');
  }
  return active;
}

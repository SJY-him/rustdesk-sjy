import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/mobile/widgets/game_keymap_sheets.dart';
import 'package:flutter_hbb/models/game_keymap_model.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:get/get.dart';

class GameKeymapOverlay extends StatefulWidget {
  final FFI ffi;

  const GameKeymapOverlay({
    super.key,
    required this.ffi,
  });

  @override
  State<GameKeymapOverlay> createState() => _GameKeymapOverlayState();
}

class _GameKeymapOverlayState extends State<GameKeymapOverlay>
    with WidgetsBindingObserver {
  final GameKeymapStore _store = GameKeymapStore.instance;
  late final GameKeymapInputDispatcher _dispatcher;
  final List<Worker> _workers = [];
  String? _selectedControlId;
  final Set<String> _activeHideToggleIds = <String>{};
  bool _keyPickerOpen = false;
  List<String> _keyPickerInitial = const ['space'];
  ValueChanged<List<String>>? _keyPickerOnConfirm;
  bool _targetsPickerOpen = false;
  String? _targetsPickerOwnerId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _store.ensureLoaded();
    _dispatcher = GameKeymapInputDispatcher(widget.ffi);
    _workers.addAll([
      ever(_store.enabled, (_) {
        _dispatcher.releaseAll();
        if (mounted) {
          setState(() {
            _activeHideToggleIds.clear();
            _targetsPickerOpen = false;
            _targetsPickerOwnerId = null;
          });
        }
      }),
      ever(_store.editing, (bool isEditing) {
        _dispatcher.releaseAll();
        if (mounted) {
          setState(() {
            _activeHideToggleIds.clear();
            if (!isEditing) {
              _selectedControlId = null;
              _keyPickerOpen = false;
              _keyPickerOnConfirm = null;
              _targetsPickerOpen = false;
              _targetsPickerOwnerId = null;
            }
          });
        }
      }),
      ever(_store.activeSchemeId, (_) {
        _dispatcher.releaseAll();
        if (mounted) {
          setState(() {
            _activeHideToggleIds.clear();
            _selectedControlId = null;
            _keyPickerOpen = false;
            _keyPickerOnConfirm = null;
            _targetsPickerOpen = false;
            _targetsPickerOwnerId = null;
          });
        }
      }),
    ]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final w in _workers) {
      w.dispose();
    }
    _workers.clear();
    _dispatcher.releaseAll();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _dispatcher.releaseAll();
    }
  }

  void _openInlineKeyPicker({
    required List<String> initialBindings,
    required ValueChanged<List<String>> onConfirm,
  }) {
    setState(() {
      _keyPickerInitial = List<String>.from(initialBindings);
      _keyPickerOnConfirm = onConfirm;
      _keyPickerOpen = true;
    });
  }

  void _closeInlineKeyPicker() {
    setState(() {
      _keyPickerOpen = false;
      _keyPickerOnConfirm = null;
    });
  }

  void _openTargetsPicker(String ownerControlId) {
    setState(() {
      _targetsPickerOwnerId = ownerControlId;
      _targetsPickerOpen = true;
    });
  }

  void _closeTargetsPicker() {
    setState(() {
      _targetsPickerOpen = false;
      _targetsPickerOwnerId = null;
    });
  }

  void _toggleHideGroup(String toggleControlId) {
    setState(() {
      if (_activeHideToggleIds.contains(toggleControlId)) {
        _activeHideToggleIds.remove(toggleControlId);
      } else {
        _dispatcher.releaseAll();
        _activeHideToggleIds.add(toggleControlId);
      }
    });
  }

  Future<void> _promptEditLabel(GameKeymapControl ctrl) async {
    final tc = TextEditingController(text: ctrl.label);
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E20),
        title: const Text('按钮文字',
            style: TextStyle(color: Colors.white, fontSize: 15)),
        content: TextField(
          controller: tc,
          autofocus: true,
          maxLength: 8,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            counterStyle: const TextStyle(color: Colors.white38),
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: Colors.white.withOpacity(0.25)),
            ),
            focusedBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: Colors.white),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确定', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok == true) {
      final text = tc.text.trim();
      if (text.isNotEmpty) {
        _store.updateControl(ctrl.copyWith(label: text));
      }
    }
    tc.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!_store.enabled.value) {
        return const SizedBox.shrink();
      }
      final isEditing = _store.editing.value;
      final scheme = _store.activeScheme;
      final controls = scheme.controls;
      final opacity = scheme.opacity;

      // In live mode, compute the union of all control ids hidden by active toggleGroup buttons.
      final hiddenControlIds = <String>{};
      if (!isEditing && _activeHideToggleIds.isNotEmpty) {
        for (final c in controls) {
          if (c.type == KeymapControlType.toggleGroup &&
              _activeHideToggleIds.contains(c.id)) {
            hiddenControlIds.addAll(c.targetControlIds);
          }
        }
      }

      // Render camera pads underneath buttons/joysticks; keep toggleGroup buttons on top.
      final cameraPads = controls
          .where((c) =>
              c.type == KeymapControlType.cameraPad &&
              (isEditing || !hiddenControlIds.contains(c.id)))
          .toList();
      final interactiveControls = controls
          .where((c) =>
              c.type != KeymapControlType.cameraPad &&
              c.type != KeymapControlType.toggleGroup &&
              (isEditing || !hiddenControlIds.contains(c.id)))
          .toList();
      final toggleControls = controls
          .where((c) => c.type == KeymapControlType.toggleGroup)
          .toList();

      GameKeymapControl? selectedControl;
      if (isEditing && _selectedControlId != null) {
        for (final c in controls) {
          if (c.id == _selectedControlId) {
            selectedControl = c;
            break;
          }
        }
      }

      // Highlight targets managed by the currently selected toggleGroup in edit mode.
      final managedHighlightIds = (isEditing &&
              selectedControl != null &&
              selectedControl.type == KeymapControlType.toggleGroup)
          ? selectedControl.targetControlIds.toSet()
          : const <String>{};

      GameKeymapControl? targetsOwner;
      if (isEditing && _targetsPickerOpen && _targetsPickerOwnerId != null) {
        for (final c in controls) {
          if (c.id == _targetsPickerOwnerId) {
            targetsOwner = c;
            break;
          }
        }
      }

      final anyModalOpen = _keyPickerOpen || (_targetsPickerOpen && targetsOwner != null);

      return LayoutBuilder(
        builder: (context, constraints) {
          final area = Size(constraints.maxWidth, constraints.maxHeight);
          if (area.width <= 0 || area.height <= 0) {
            return const SizedBox.shrink();
          }

          return Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              if (isEditing)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _selectedControlId = null),
                    child: Container(color: const Color(0x40000000)),
                  ),
                ),

              // Layer 1: Camera look pads
              for (final ctrl in cameraPads)
                _buildPositionedCameraPad(
                  ctrl: ctrl,
                  area: area,
                  isEditing: isEditing,
                  isSelected: ctrl.id == _selectedControlId,
                  isManagedHighlight: managedHighlightIds.contains(ctrl.id),
                ),

              // Layer 2: Joysticks & Key buttons
              for (final ctrl in interactiveControls)
                _buildPositionedCircleControl(
                  ctrl: ctrl,
                  area: area,
                  opacity: opacity,
                  isEditing: isEditing,
                  isSelected: ctrl.id == _selectedControlId,
                  isManagedHighlight: managedHighlightIds.contains(ctrl.id),
                ),

              // Layer 2.5: ToggleGroup visibility buttons (always on top, never self-hidden)
              for (final ctrl in toggleControls)
                _buildPositionedCircleControl(
                  ctrl: ctrl,
                  area: area,
                  opacity: opacity,
                  isEditing: isEditing,
                  isSelected: ctrl.id == _selectedControlId,
                  isManagedHighlight: false,
                ),

              // Layer 3: Edit mode top toolbar
              if (isEditing)
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: _buildEditTopBar(scheme),
                  ),
                ),

              // Layer 4: Edit mode bottom inspector for selected control
              if (isEditing && selectedControl != null && !anyModalOpen)
                Positioned(
                  bottom: 64,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: _buildInspectorBar(selectedControl, controls),
                  ),
                ),

              // Layer 5: Inline key picker panel (no modal route push, never auto-dismisses)
              if (isEditing && _keyPickerOpen)
                Positioned.fill(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {},
                        child: Container(color: const Color(0x66000000)),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 56, 16, 64),
                          child: GameKeyPickerPanel(
                            key: ValueKey('picker_${_keyPickerInitial.join('_')}'),
                            initialBindings: _keyPickerInitial,
                            onCancel: _closeInlineKeyPicker,
                            onConfirm: (picked) {
                              final cb = _keyPickerOnConfirm;
                              _closeInlineKeyPicker();
                              cb?.call(picked);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Layer 6: Inline toggle-targets multi-select panel
              if (isEditing && _targetsPickerOpen && targetsOwner != null)
                Positioned.fill(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {},
                        child: Container(color: const Color(0x66000000)),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 56, 16, 64),
                          child: GameToggleTargetsPanel(
                            key: ValueKey('targets_${targetsOwner.id}'),
                            candidates: controls
                                .where((c) =>
                                    c.id != targetsOwner!.id &&
                                    c.type != KeymapControlType.toggleGroup)
                                .toList(),
                            initialSelectedIds: targetsOwner.targetControlIds,
                            onCancel: _closeTargetsPicker,
                            onConfirm: (selectedIds) {
                              final owner = targetsOwner!;
                              _closeTargetsPicker();
                              _store.updateControl(
                                  owner.copyWith(targetControlIds: selectedIds));
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
    });
  }

  Widget _buildPositionedCameraPad({
    required GameKeymapControl ctrl,
    required Size area,
    required bool isEditing,
    required bool isSelected,
    required bool isManagedHighlight,
  }) {
    final w = (ctrl.widthRatio * area.width).clamp(80.0, area.width);
    final h = (ctrl.heightRatio * area.height).clamp(80.0, area.height);
    final left = (ctrl.x * area.width - w / 2)
        .clamp(0.0, math.max(0.0, area.width - w))
        .toDouble();
    final top = (ctrl.y * area.height - h / 2)
        .clamp(0.0, math.max(0.0, area.height - h))
        .toDouble();

    return Positioned(
      key: ValueKey('pad_${ctrl.id}_${isEditing ? 'e' : 'l'}'),
      left: left,
      top: top,
      width: w,
      height: h,
      child: isEditing
          ? _EditableCameraPad(
              control: ctrl,
              selected: isSelected,
              managedHighlight: isManagedHighlight,
              area: area,
              onSelect: () => setState(() => _selectedControlId = ctrl.id),
              onUpdate: _store.updateControl,
            )
          : _LiveCameraPad(
              control: ctrl,
              dispatcher: _dispatcher,
            ),
    );
  }

  Widget _buildPositionedCircleControl({
    required GameKeymapControl ctrl,
    required Size area,
    required double opacity,
    required bool isEditing,
    required bool isSelected,
    required bool isManagedHighlight,
  }) {
    final d = ctrl.size;
    final left = (ctrl.x * area.width - d / 2)
        .clamp(0.0, math.max(0.0, area.width - d))
        .toDouble();
    final top = (ctrl.y * area.height - d / 2)
        .clamp(0.0, math.max(0.0, area.height - d))
        .toDouble();

    Widget liveChild;
    switch (ctrl.type) {
      case KeymapControlType.joystick:
        liveChild = _LiveJoystick(
          control: ctrl,
          dispatcher: _dispatcher,
        );
        break;
      case KeymapControlType.toggleGroup:
        liveChild = _LiveToggleGroupButton(
          control: ctrl,
          isHidden: _activeHideToggleIds.contains(ctrl.id),
          onToggle: () => _toggleHideGroup(ctrl.id),
        );
        break;
      case KeymapControlType.keyButton:
      case KeymapControlType.cameraPad:
        liveChild = _LiveKeyButton(
          control: ctrl,
          dispatcher: _dispatcher,
        );
        break;
    }

    return Positioned(
      key: ValueKey('ctrl_${ctrl.id}_${isEditing ? 'e' : 'l'}'),
      left: left,
      top: top,
      width: d,
      height: d,
      child: isEditing
          ? _EditableCircleControl(
              control: ctrl,
              selected: isSelected,
              managedHighlight: isManagedHighlight,
              area: area,
              onSelect: () => setState(() => _selectedControlId = ctrl.id),
              onUpdate: _store.updateControl,
            )
          : Opacity(
              opacity: ctrl.type == KeymapControlType.toggleGroup &&
                      _activeHideToggleIds.contains(ctrl.id)
                  ? math.max(opacity, 0.85)
                  : opacity,
              child: liveChild,
            ),
    );
  }

  Widget _buildEditTopBar(GameKeymapScheme scheme) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xCC18181A),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: Colors.white.withOpacity(0.22),
                width: 0.75,
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _barAction(
                    icon: Icons.layers_outlined,
                    label: scheme.name,
                    onTap: () => showGameKeymapManagerSheet(context),
                  ),
                  _barDivider(),
                  _barAction(
                    icon: Icons.add_circle_outline,
                    label: '按键',
                    onTap: () {
                      _openInlineKeyPicker(
                        initialBindings: const ['space'],
                        onConfirm: (picked) {
                          if (picked.isEmpty) return;
                          final added = _store.addControl(
                            KeymapControlType.keyButton,
                            bindings: picked,
                            label: GameKeyCatalog.formatBindings(picked),
                          );
                          setState(() => _selectedControlId = added.id);
                        },
                      );
                    },
                  ),
                  _barAction(
                    icon: Icons.control_camera,
                    label: '摇杆',
                    onTap: () {
                      final added =
                          _store.addControl(KeymapControlType.joystick);
                      setState(() => _selectedControlId = added.id);
                    },
                  ),
                  _barAction(
                    icon: Icons.crop_free,
                    label: '视角区',
                    onTap: () {
                      final added =
                          _store.addControl(KeymapControlType.cameraPad);
                      setState(() => _selectedControlId = added.id);
                    },
                  ),
                  _barAction(
                    icon: Icons.visibility_outlined,
                    label: '显隐',
                    onTap: () {
                      final added =
                          _store.addControl(KeymapControlType.toggleGroup);
                      setState(() => _selectedControlId = added.id);
                    },
                  ),
                  _barDivider(),
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _store.setEditing(false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text(
                        '完成',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInspectorBar(
      GameKeymapControl ctrl, List<GameKeymapControl> allControls) {
    final validTargetCount = ctrl.type == KeymapControlType.toggleGroup
        ? ctrl.targetControlIds
            .where((id) => allControls.any((c) => c.id == id))
            .length
        : 0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 560),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xD818181A),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.white.withOpacity(0.22),
                width: 0.75,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (ctrl.type == KeymapControlType.keyButton) ...[
                              _pillChip(
                                label:
                                    '键位: ${GameKeyCatalog.formatBindings(ctrl.bindings)}',
                                active: false,
                                onTap: () {
                                  _openInlineKeyPicker(
                                    initialBindings: ctrl.bindings,
                                    onConfirm: (picked) {
                                      if (picked.isEmpty) return;
                                      final prevAuto =
                                          GameKeyCatalog.formatBindings(
                                              ctrl.bindings);
                                      final nextLabel = ctrl.label == prevAuto
                                          ? GameKeyCatalog.formatBindings(
                                              picked)
                                          : ctrl.label;
                                      _store.updateControl(ctrl.copyWith(
                                        bindings: picked,
                                        label: nextLabel,
                                      ));
                                    },
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              _pillChip(
                                label: '文字: ${ctrl.label}',
                                active: false,
                                onTap: () => _promptEditLabel(ctrl),
                              ),
                              const SizedBox(width: 6),
                              _pillChip(
                                label: '边按边瞄',
                                active: ctrl.holdToAim,
                                onTap: () => _store.updateControl(
                                    ctrl.copyWith(holdToAim: !ctrl.holdToAim)),
                              ),
                              const SizedBox(width: 6),
                              _pillChip(
                                label: '锁定',
                                active: ctrl.toggleMode,
                                onTap: () => _store.updateControl(ctrl.copyWith(
                                    toggleMode: !ctrl.toggleMode)),
                              ),
                            ] else if (ctrl.type ==
                                KeymapControlType.toggleGroup) ...[
                              _pillChip(
                                label: '控制项: $validTargetCount',
                                active: validTargetCount > 0,
                                onTap: () => _openTargetsPicker(ctrl.id),
                              ),
                              const SizedBox(width: 6),
                              _pillChip(
                                label: '文字: ${ctrl.label}',
                                active: false,
                                onTap: () => _promptEditLabel(ctrl),
                              ),
                            ] else if (ctrl.type ==
                                KeymapControlType.joystick) ...[
                              const Text('WASD 摇杆',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(width: 10),
                              _pillChip(
                                label: '满推冲刺',
                                active: ctrl.autoSprint,
                                onTap: () => _store.updateControl(ctrl.copyWith(
                                    autoSprint: !ctrl.autoSprint)),
                              ),
                            ] else ...[
                              const Text('视角滑屏区',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.copy_outlined,
                          color: Colors.white70, size: 17),
                      onPressed: () {
                        final dup = _store.duplicateControl(ctrl.id);
                        if (dup != null) {
                          setState(() => _selectedControlId = dup.id);
                        }
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.white70, size: 18),
                      onPressed: () {
                        _store.removeControl(ctrl.id);
                        setState(() => _selectedControlId = null);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                if (ctrl.type != KeymapControlType.cameraPad)
                  _inspectorSlider(
                    label: '大小',
                    value: ctrl.size,
                    min: ctrl.type == KeymapControlType.joystick ? 96 : 38,
                    max: ctrl.type == KeymapControlType.joystick ? 220 : 110,
                    display: '${ctrl.size.round()}',
                    onChanged: (v) =>
                        _store.updateControl(ctrl.copyWith(size: v)),
                  ),
                if (ctrl.type == KeymapControlType.cameraPad ||
                    (ctrl.type == KeymapControlType.keyButton &&
                        ctrl.holdToAim))
                  _inspectorSlider(
                    label: '灵敏度',
                    value: ctrl.sensitivity,
                    min: 0.3,
                    max: 4.5,
                    display: '${ctrl.sensitivity.toStringAsFixed(1)}x',
                    onChanged: (v) =>
                        _store.updateControl(ctrl.copyWith(sensitivity: v)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _inspectorSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(label,
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
                overlayColor: Colors.white12,
                trackHeight: 2.2,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 6.5),
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged,
              ),
            ),
          ),
          SizedBox(
            width: 38,
            child: Text(
              display,
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _barAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 15),
            const SizedBox(width: 4),
            Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _barDivider() => Container(
        width: 0.75,
        height: 16,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        color: Colors.white24,
      );

  Widget _pillChip({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.white12,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? Colors.white : Colors.white24,
            width: 0.75,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.black : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Transparent multi-touch camera look pad (sends native relative mouse deltas).
class _LiveCameraPad extends StatefulWidget {
  final GameKeymapControl control;
  final GameKeymapInputDispatcher dispatcher;

  const _LiveCameraPad({
    required this.control,
    required this.dispatcher,
  });

  @override
  State<_LiveCameraPad> createState() => _LiveCameraPadState();
}

class _LiveCameraPadState extends State<_LiveCameraPad> {
  int? _activePointer;
  Offset? _lastPos;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_activePointer != null) return;
        _activePointer = e.pointer;
        _lastPos = e.position;
      },
      onPointerMove: (e) {
        if (e.pointer != _activePointer || _lastPos == null) return;
        final delta = e.position - _lastPos!;
        _lastPos = e.position;
        if (delta.dx != 0 || delta.dy != 0) {
          widget.dispatcher.sendCameraDelta(
            delta.dx,
            delta.dy,
            sensitivity: widget.control.sensitivity,
          );
        }
      },
      onPointerUp: (e) {
        if (e.pointer == _activePointer) {
          _activePointer = null;
          _lastPos = null;
        }
      },
      onPointerCancel: (e) {
        if (e.pointer == _activePointer) {
          _activePointer = null;
          _lastPos = null;
        }
      },
      child: const SizedBox.expand(),
    );
  }
}

/// 8-way WASD virtual joystick with optional outer-ring Shift auto-sprint.
class _LiveJoystick extends StatefulWidget {
  final GameKeymapControl control;
  final GameKeymapInputDispatcher dispatcher;

  const _LiveJoystick({
    required this.control,
    required this.dispatcher,
  });

  @override
  State<_LiveJoystick> createState() => _LiveJoystickState();
}

class _LiveJoystickState extends State<_LiveJoystick> {
  int? _activePointer;
  Offset _knobOffset = Offset.zero;
  Set<String> _heldKeys = <String>{};

  void _updateFromLocal(Offset local) {
    final radius = widget.control.size / 2;
    final maxTravel = radius * 0.62;
    final raw = local - Offset(radius, radius);
    final dist = raw.distance;
    final clamped =
        dist > maxTravel && dist > 0 ? raw * (maxTravel / dist) : raw;
    final nx = maxTravel > 0 ? (clamped.dx / maxTravel) : 0.0;
    final ny = maxTravel > 0 ? (clamped.dy / maxTravel) : 0.0;

    final nextKeys = computeJoystickActiveKeys(
      nx: nx,
      ny: ny,
      bindings: widget.control.bindings,
      autoSprint: widget.control.autoSprint,
    );
    _syncKeys(nextKeys);
    setState(() => _knobOffset = clamped);
  }

  void _syncKeys(Set<String> nextKeys) {
    for (final k in _heldKeys) {
      if (!nextKeys.contains(k)) {
        widget.dispatcher.releaseBinding(k);
      }
    }
    for (final k in nextKeys) {
      if (!_heldKeys.contains(k)) {
        widget.dispatcher.pressBinding(k);
      }
    }
    _heldKeys = nextKeys;
  }

  void _release() {
    _activePointer = null;
    _syncKeys(const <String>{});
    if (mounted) {
      setState(() => _knobOffset = Offset.zero);
    }
  }

  @override
  void dispose() {
    _syncKeys(const <String>{});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.control.size;
    final knobSize = size * 0.38;
    final isActive = _activePointer != null;
    final sprinting = _heldKeys.contains('shift');

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_activePointer != null) return;
        _activePointer = e.pointer;
        _updateFromLocal(e.localPosition);
      },
      onPointerMove: (e) {
        if (e.pointer != _activePointer) return;
        _updateFromLocal(e.localPosition);
      },
      onPointerUp: (e) {
        if (e.pointer == _activePointer) _release();
      },
      onPointerCancel: (e) {
        if (e.pointer == _activePointer) _release();
      },
      child: CustomPaint(
        size: Size(size, size),
        painter: _JoystickPainter(
          knobOffset: _knobOffset,
          knobRadius: knobSize / 2,
          active: isActive,
          sprinting: sprinting,
        ),
      ),
    );
  }
}

class _JoystickPainter extends CustomPainter {
  final Offset knobOffset;
  final double knobRadius;
  final bool active;
  final bool sprinting;

  const _JoystickPainter({
    required this.knobOffset,
    required this.knobRadius,
    required this.active,
    required this.sprinting,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 1;

    // Base ring
    final bgPaint = Paint()
      ..color = active ? const Color(0x701C1C1E) : const Color(0x521C1C1E);
    canvas.drawCircle(center, radius, bgPaint);

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = sprinting ? 2.0 : 1.2
      ..color = sprinting
          ? Colors.white
          : Colors.white.withOpacity(active ? 0.65 : 0.35);
    canvas.drawCircle(center, radius, borderPaint);

    // Subtle 4-way tick marks
    final tickPaint = Paint()
      ..color = Colors.white.withOpacity(0.28)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    final r1 = radius * 0.78;
    final r2 = radius * 0.88;
    canvas.drawLine(center + Offset(0, -r1), center + Offset(0, -r2), tickPaint);
    canvas.drawLine(center + Offset(0, r1), center + Offset(0, r2), tickPaint);
    canvas.drawLine(center + Offset(-r1, 0), center + Offset(-r2, 0), tickPaint);
    canvas.drawLine(center + Offset(r1, 0), center + Offset(r2, 0), tickPaint);

    // Knob
    final knobCenter = center + knobOffset;
    final knobFill = Paint()
      ..color = active
          ? Colors.white.withOpacity(0.88)
          : Colors.white.withOpacity(0.45);
    canvas.drawCircle(knobCenter, knobRadius, knobFill);
  }

  @override
  bool shouldRepaint(covariant _JoystickPainter old) =>
      old.knobOffset != knobOffset ||
      old.active != active ||
      old.sprinting != sprinting;
}

/// Interactive key/mouse button supporting hold, toggle-latch, and hold-to-aim drag.
class _LiveKeyButton extends StatefulWidget {
  final GameKeymapControl control;
  final GameKeymapInputDispatcher dispatcher;

  const _LiveKeyButton({
    required this.control,
    required this.dispatcher,
  });

  @override
  State<_LiveKeyButton> createState() => _LiveKeyButtonState();
}

class _LiveKeyButtonState extends State<_LiveKeyButton> {
  int? _activePointer;
  Offset? _lastPos;
  bool _latched = false;
  bool _pressed = false;

  void _releaseAllLocal() {
    if (_pressed) {
      _pressed = false;
      widget.dispatcher.releaseBindings(widget.control.bindings);
    }
    if (_latched) {
      _latched = false;
      widget.dispatcher.releaseBindings(widget.control.bindings);
    }
    _activePointer = null;
    _lastPos = null;
  }

  @override
  void dispose() {
    _releaseAllLocal();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _pressed || _latched;
    final d = widget.control.size;
    final fontSize = (d * 0.25).clamp(10.0, 16.0);

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_activePointer != null) return;
        _activePointer = e.pointer;
        _lastPos = e.position;
        if (widget.control.toggleMode) {
          if (_latched) {
            _latched = false;
            widget.dispatcher.releaseBindings(widget.control.bindings);
          } else {
            _latched = true;
            widget.dispatcher.pressBindings(widget.control.bindings);
          }
          setState(() {});
        } else {
          _pressed = true;
          widget.dispatcher.pressBindings(widget.control.bindings);
          setState(() {});
        }
      },
      onPointerMove: (e) {
        if (e.pointer != _activePointer || _lastPos == null) return;
        if (!widget.control.holdToAim) return;
        final delta = e.position - _lastPos!;
        _lastPos = e.position;
        if (delta.dx != 0 || delta.dy != 0) {
          widget.dispatcher.sendCameraDelta(
            delta.dx,
            delta.dy,
            sensitivity: widget.control.sensitivity,
          );
        }
      },
      onPointerUp: (e) {
        if (e.pointer != _activePointer) return;
        _activePointer = null;
        _lastPos = null;
        if (!widget.control.toggleMode && _pressed) {
          _pressed = false;
          widget.dispatcher.releaseBindings(widget.control.bindings);
          if (mounted) setState(() {});
        }
      },
      onPointerCancel: (e) {
        if (e.pointer != _activePointer) return;
        _activePointer = null;
        _lastPos = null;
        if (!widget.control.toggleMode && _pressed) {
          _pressed = false;
          widget.dispatcher.releaseBindings(widget.control.bindings);
          if (mounted) setState(() {});
        }
      },
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? Colors.white.withOpacity(0.88) : const Color(0x661C1C1E),
          border: Border.all(
            color: active ? Colors.white : Colors.white.withOpacity(0.48),
            width: active ? 1.8 : 1.1,
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            widget.control.label,
            style: TextStyle(
              color: active ? Colors.black : Colors.white,
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap button that hides/shows its configured [targetControlIds]
/// (including camera pads) so underlying game UI becomes directly tappable.
class _LiveToggleGroupButton extends StatelessWidget {
  final GameKeymapControl control;
  final bool isHidden;
  final VoidCallback onToggle;

  const _LiveToggleGroupButton({
    required this.control,
    required this.isHidden,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final d = control.size;
    final iconSize = (d * 0.38).clamp(14.0, 24.0);
    final fontSize = (d * 0.19).clamp(8.5, 12.0);
    final fg = isHidden ? Colors.black : Colors.white;

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => onToggle(),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isHidden
              ? Colors.white.withOpacity(0.90)
              : const Color(0x661C1C1E),
          border: Border.all(
            color: isHidden ? Colors.white : Colors.white.withOpacity(0.55),
            width: isHidden ? 1.8 : 1.1,
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isHidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: iconSize,
              color: fg,
            ),
            if (control.label.isNotEmpty)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  control.label,
                  style: TextStyle(
                    color: fg,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    height: 1.05,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EditableCircleControl extends StatelessWidget {
  final GameKeymapControl control;
  final bool selected;
  final bool managedHighlight;
  final Size area;
  final VoidCallback onSelect;
  final ValueChanged<GameKeymapControl> onUpdate;

  const _EditableCircleControl({
    required this.control,
    required this.selected,
    required this.managedHighlight,
    required this.area,
    required this.onSelect,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final d = control.size;
    final fontSize = (d * 0.24).clamp(10.0, 16.0);
    final isToggle = control.type == KeymapControlType.toggleGroup;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onSelect,
      onPanStart: (_) => onSelect(),
      onPanUpdate: (details) {
        final nx = (control.x + details.delta.dx / area.width).clamp(0.03, 0.97);
        final ny = (control.y + details.delta.dy / area.height).clamp(0.06, 0.94);
        onUpdate(control.copyWith(x: nx, y: ny));
      },
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected
              ? const Color(0xAA2C2C2E)
              : managedHighlight
                  ? Colors.white.withOpacity(0.20)
                  : const Color(0x781C1C1E),
          border: Border.all(
            color: selected
                ? Colors.white
                : managedHighlight
                    ? Colors.white.withOpacity(0.92)
                    : Colors.white.withOpacity(0.55),
            width: selected
                ? 2.2
                : managedHighlight
                    ? 1.8
                    : 1.1,
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        child: isToggle
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.visibility_outlined,
                    size: (d * 0.34).clamp(13.0, 22.0),
                    color: Colors.white,
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      control.label,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: (d * 0.19).clamp(8.5, 12.0),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  control.label,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
      ),
    );
  }
}

class _EditableCameraPad extends StatelessWidget {
  final GameKeymapControl control;
  final bool selected;
  final bool managedHighlight;
  final Size area;
  final VoidCallback onSelect;
  final ValueChanged<GameKeymapControl> onUpdate;

  const _EditableCameraPad({
    required this.control,
    required this.selected,
    required this.managedHighlight,
    required this.area,
    required this.onSelect,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onSelect,
            onPanStart: (_) => onSelect(),
            onPanUpdate: (details) {
              final nx =
                  (control.x + details.delta.dx / area.width).clamp(0.08, 0.92);
              final ny =
                  (control.y + details.delta.dy / area.height).clamp(0.08, 0.92);
              onUpdate(control.copyWith(x: nx, y: ny));
            },
            child: Container(
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withOpacity(0.14)
                    : managedHighlight
                        ? Colors.white.withOpacity(0.12)
                        : Colors.white.withOpacity(0.07),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected
                      ? Colors.white
                      : managedHighlight
                          ? Colors.white.withOpacity(0.85)
                          : Colors.white.withOpacity(0.38),
                  width: selected
                      ? 1.8
                      : managedHighlight
                          ? 1.6
                          : 1.0,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                '视角滑屏区',
                style: TextStyle(
                  color: Colors.white.withOpacity(selected ? 0.9 : 0.55),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 2,
          bottom: 2,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onSelect(),
            onPanUpdate: (details) {
              final nextW = (control.widthRatio + details.delta.dx / area.width)
                  .clamp(0.18, 0.92);
              final nextH =
                  (control.heightRatio + details.delta.dy / area.height)
                      .clamp(0.18, 0.92);
              onUpdate(control.copyWith(widthRatio: nextW, heightRatio: nextH));
            },
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: selected ? Colors.white : Colors.white54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.open_in_full,
                size: 14,
                color: Colors.black,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

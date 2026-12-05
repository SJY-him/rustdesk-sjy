import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/game_keymap_model.dart';
import 'package:get/get.dart';

/// Opens the minimalist monochrome frosted-glass scheme manager sheet.
Future<void> showGameKeymapManagerSheet(BuildContext context) async {
  final store = GameKeymapStore.instance;
  store.ensureLoaded();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => const _GameKeymapManagerSheet(),
  );
}

/// Opens the key binding picker for a control (supports single key or multi-key combo).
Future<List<String>?> showGameKeyPickerSheet(
  BuildContext context, {
  required List<String> initialBindings,
  int maxKeys = 3,
}) async {
  return showModalBottomSheet<List<String>>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _GameKeyPickerSheet(
      initialBindings: initialBindings,
      maxKeys: maxKeys,
    ),
  );
}

class _FrostedSheetFrame extends StatelessWidget {
  final Widget child;
  final double maxHeightFactor;

  const _FrostedSheetFrame({
    required this.child,
    this.maxHeightFactor = 0.72,
  });

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * maxHeightFactor;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              constraints: BoxConstraints(maxHeight: maxH, maxWidth: 520),
              decoration: BoxDecoration(
                color: const Color(0xCC161618),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: Colors.white.withOpacity(0.18),
                  width: 0.75,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _GameKeymapManagerSheet extends StatelessWidget {
  const _GameKeymapManagerSheet();

  Future<void> _promptCreateScheme(BuildContext context) async {
    final ctrl = TextEditingController();
    bool useFpsPreset = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E20),
          title: const Text('新建方案',
              style: TextStyle(color: Colors.white, fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: '方案名称',
                  hintStyle: TextStyle(color: Colors.white.withOpacity(0.4)),
                  enabledBorder: UnderlineInputBorder(
                    borderSide:
                        BorderSide(color: Colors.white.withOpacity(0.25)),
                  ),
                  focusedBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  ChoiceChip(
                    label: const Text('FPS 模板'),
                    selected: useFpsPreset,
                    selectedColor: Colors.white,
                    backgroundColor: const Color(0xFF2C2C2E),
                    labelStyle: TextStyle(
                      color: useFpsPreset ? Colors.black : Colors.white70,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => useFpsPreset = true),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('基础空白'),
                    selected: !useFpsPreset,
                    selectedColor: Colors.white,
                    backgroundColor: const Color(0xFF2C2C2E),
                    labelStyle: TextStyle(
                      color: !useFpsPreset ? Colors.black : Colors.white70,
                      fontSize: 12,
                    ),
                    onSelected: (_) => setState(() => useFpsPreset = false),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消', style: TextStyle(color: Colors.white70)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('创建', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      GameKeymapStore.instance
          .createScheme(ctrl.text, fromFpsPreset: useFpsPreset);
    }
    ctrl.dispose();
  }

  Future<void> _promptRenameScheme(
      BuildContext context, GameKeymapScheme scheme) async {
    final ctrl = TextEditingController(text: scheme.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E20),
        title: const Text('重命名',
            style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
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
            child: const Text('保存', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok == true) {
      GameKeymapStore.instance.renameScheme(scheme.id, ctrl.text);
    }
    ctrl.dispose();
  }

  Future<void> _promptImportJson(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E20),
        title: const Text('导入方案 JSON',
            style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          style: const TextStyle(color: Colors.white, fontSize: 12),
          decoration: InputDecoration(
            hintText: '粘贴 JSON',
            hintStyle: TextStyle(color: Colors.white.withOpacity(0.35)),
            border: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
            ),
            focusedBorder: const OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              final data = await Clipboard.getData(Clipboard.kTextPlain);
              if (data?.text != null) {
                ctrl.text = data!.text!;
              }
            },
            child: const Text('粘贴', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('导入', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (ok == true) {
      final imported = GameKeymapStore.instance.importSchemeJson(ctrl.text);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(imported != null ? '已导入：${imported.name}' : 'JSON 格式无效'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = GameKeymapStore.instance;
    return Center(
      heightFactor: 1.0,
      child: _FrostedSheetFrame(
        child: Obx(() {
          final isEnabled = store.enabled.value;
          final active = store.activeScheme;
          final schemes = store.schemes;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header row: title + master switch + edit layout
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                child: Row(
                  children: [
                    const Icon(Icons.sports_esports,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    const Text(
                      '按键方案',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(color: Colors.white.withOpacity(0.35)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.tune, size: 16),
                      label: const Text('编辑布局', style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        Navigator.of(context).pop();
                        store.setEditing(true);
                      },
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      value: isEnabled,
                      activeColor: Colors.black,
                      activeTrackColor: Colors.white,
                      inactiveThumbColor: Colors.white70,
                      inactiveTrackColor: Colors.white24,
                      onChanged: store.setEnabled,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.white.withOpacity(0.12)),

              // Opacity slider
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                child: Row(
                  children: [
                    const Text('透明度',
                        style: TextStyle(color: Colors.white70, fontSize: 13)),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: Colors.white,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Colors.white,
                          overlayColor: Colors.white12,
                          trackHeight: 2.5,
                        ),
                        child: Slider(
                          value: active.opacity,
                          min: 0.15,
                          max: 1.0,
                          divisions: 17,
                          onChanged: store.setActiveOpacity,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 38,
                      child: Text(
                        '${(active.opacity * 100).round()}%',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.white.withOpacity(0.12)),

              // Schemes list
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: schemes.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: Colors.white.withOpacity(0.08)),
                  itemBuilder: (ctx, i) {
                    final s = schemes[i];
                    final selected = s.id == active.id;
                    return InkWell(
                      onTap: () => store.selectScheme(s.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Icon(
                              selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: selected ? Colors.white : Colors.white38,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                s.name,
                                style: TextStyle(
                                  color:
                                      selected ? Colors.white : Colors.white70,
                                  fontSize: 14,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${s.controls.length}',
                              style: const TextStyle(
                                  color: Colors.white38, fontSize: 12),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.edit_outlined,
                                  color: Colors.white60, size: 17),
                              onPressed: () => _promptRenameScheme(ctx, s),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.copy_outlined,
                                  color: Colors.white60, size: 17),
                              onPressed: () => store.duplicateScheme(s.id),
                            ),
                            if (schemes.length > 1)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.delete_outline,
                                    color: Colors.white60, size: 17),
                                onPressed: () => store.deleteScheme(s.id),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Divider(height: 1, color: Colors.white.withOpacity(0.12)),

              // Bottom actions bar
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('新建', style: TextStyle(fontSize: 13)),
                      onPressed: () => _promptCreateScheme(context),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.file_download_outlined, size: 17),
                      label: const Text('导入', style: TextStyle(fontSize: 13)),
                      onPressed: () => _promptImportJson(context),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.file_upload_outlined, size: 17),
                      label: const Text('导出', style: TextStyle(fontSize: 13)),
                      onPressed: () async {
                        final raw = store.exportActiveJson();
                        await Clipboard.setData(ClipboardData(text: raw));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('已复制 JSON 到剪贴板'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                    const Spacer(),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white54,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: store.resetActiveToFpsPreset,
                      child: const Text('重置默认', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _GameKeyPickerSheet extends StatefulWidget {
  final List<String> initialBindings;
  final int maxKeys;

  const _GameKeyPickerSheet({
    required this.initialBindings,
    required this.maxKeys,
  });

  @override
  State<_GameKeyPickerSheet> createState() => _GameKeyPickerSheetState();
}

class _GameKeyPickerSheetState extends State<_GameKeyPickerSheet> {
  late List<String> _selected;
  String _activeGroup = GameKeyCatalog.groups.first;

  @override
  void initState() {
    super.initState();
    _selected = List<String>.from(widget.initialBindings);
  }

  void _toggleKey(String id) {
    setState(() {
      if (_selected.contains(id)) {
        if (_selected.length > 1) {
          _selected.remove(id);
        }
      } else {
        if (_selected.length >= widget.maxKeys) {
          _selected.removeAt(0);
        }
        _selected.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final items =
        GameKeyCatalog.all.where((k) => k.group == _activeGroup).toList();
    return Center(
      heightFactor: 1.0,
      child: _FrostedSheetFrame(
        maxHeightFactor: 0.68,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  const Text(
                    '绑定按键',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      GameKeyCatalog.formatBindings(_selected),
                      style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selected.clear()),
                    child:
                        const Text('清空', style: TextStyle(color: Colors.white54)),
                  ),
                  TextButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_selected),
                    child:
                        const Text('确定', style: TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: Colors.white.withOpacity(0.12)),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: GameKeyCatalog.groups.map((g) {
                  final active = g == _activeGroup;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _activeGroup = g),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                          color: active ? Colors.white : Colors.white10,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          g,
                          style: TextStyle(
                            color: active ? Colors.black : Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: items.map((spec) {
                    final isSel = _selected.contains(spec.id);
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _toggleKey(spec.id),
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 52),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSel ? Colors.white : const Color(0xFF28282B),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSel
                                ? Colors.white
                                : Colors.white.withOpacity(0.16),
                            width: 0.75,
                          ),
                        ),
                        child: Text(
                          spec.label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isSel ? Colors.black : Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

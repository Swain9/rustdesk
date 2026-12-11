// flutter/lib/mobile/widgets/key_mapping/key_mapping_overlay.dart
//
// The layer itself: one Stack over the session canvas.
//
// How events reach the canvas: a control is a Positioned child with its own
// Listener. Stack hit-tests its children last-to-first and only descends into
// the ones whose rect contains the point, so a touch outside every control
// simply falls through to the canvas underneath. Nothing here wraps the layer in
// an IgnorePointer - that would disable the buttons too - and nothing sets a
// full-size barrier unless we are editing.
//
// While editing, a full-size barrier sits at the bottom of the stack. It takes
// every touch that no control claimed, so configuring the layout can never
// pan, zoom or click the remote desktop.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'key_picker.dart';
import 'layout_editor_sheet.dart';
import 'control_dpad.dart';
import 'control_joystick.dart';
import 'control_key.dart';
import 'control_viewpad.dart';
import 'key_mapping_model.dart';

class KeyMappingOverlay extends StatefulWidget {
  const KeyMappingOverlay({
    super.key,
    required this.model,
    this.onSelectionChanged,
  });

  final KeyMappingModel model;
  final ValueChanged<String?>? onSelectionChanged;

  @override
  State<KeyMappingOverlay> createState() => _KeyMappingOverlayState();
}

class _KeyMappingOverlayState extends State<KeyMappingOverlay> {
  String? _selectedId;
  Timer? _saveDebounce;

  /// Pointers currently inside this layer. When the set empties while the model
  /// still holds something down, that is the signature of a lost up event.
  final Set<int> _pointers = <int>{};

  @override
  void initState() {
    super.initState();
    // The layer paints straight out of layout.value, so an opacity change made
    // from the menu has to come back as a rebuild here.
    widget.model.layout.addListener(_onLayout);
  }

  void _onLayout() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.model.layout.removeListener(_onLayout);
    _saveDebounce?.cancel();
    super.dispose();
  }

  void _select(String? id) {
    if (_selectedId == id) return;
    setState(() => _selectedId = id);
    widget.onSelectionChanged?.call(id);
  }

  void _dragBy(MappingControl c, Offset delta, BoxConstraints box) {
    if (box.maxWidth <= 0 || box.maxHeight <= 0) return;
    setState(() {
      c.x = (c.x + delta.dx / box.maxWidth).clamp(-0.1, 1.0).toDouble();
      c.y = (c.y + delta.dy / box.maxHeight).clamp(-0.1, 1.0).toDouble();
    });
    _scheduleSave();
  }

  /// Writing on every drag frame would hammer the local option store; a short
  /// debounce keeps the last position without the churn.
  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(widget.model.save());
    });
  }

  void _onPointerGone(int pointer) {
    _pointers.remove(pointer);
    if (_pointers.isEmpty && widget.model.hasHeldInput) {
      // Some up event never made it home. Flushing the whole set is the only
      // safe move: a stuck key on the remote is far worse than a dropped one.
      widget.model.releaseAll();
    }
  }

  MappingControl? get _selected {
    final id = _selectedId;
    if (id == null) return null;
    for (final c in widget.model.layout.value.controls) {
      if (c.id == id) return c;
    }
    return null;
  }

  void _addControl() {
    final layout = widget.model.layout.value;
    final id =
        'c${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    layout.controls.add(MappingControl(
      id: id,
      type: ControlType.key,
      x: 0.42,
      y: 0.42,
      w: 0.13,
      h: 0.13,
      code: 'VK_SPACE',
    ));
    setState(() {});
    _select(id);
    unawaited(widget.model.save());
  }

  void _deleteSelected() {
    final id = _selectedId;
    if (id == null) return;
    widget.model.layout.value.controls.removeWhere((c) => c.id == id);
    _select(null);
    setState(() {});
    unawaited(widget.model.save());
  }

  Future<void> _pickKey() async {
    final c = _selected;
    if (c == null) return;
    final result = await showKeyPicker(
      context,
      allowMouse: true,
      currentCode: c.code,
      currentButton: c.button,
    );
    if (result == null || !mounted) return;
    setState(() {
      c.type = result.type;
      if (result.type == ControlType.mouse) {
        c.button = result.value;
        c.code = null;
      } else {
        c.code = result.value;
        c.button = null;
      }
      // Let the label follow the new binding instead of showing the old one.
      c.label = null;
    });
    unawaited(widget.model.save());
  }

  void _restoreDefault() {
    widget.model.resetToDefault();
    _select(null);
    setState(() {});
  }

  void _done() {
    _select(null);
    widget.model.setMode(KeyMappingMode.active);
  }

  Widget _toolButton(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white.withOpacity(0.9), size: 16),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withOpacity(0.9),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final short = math.min(box.maxWidth, box.maxHeight);
        final editing = widget.model.editing;
        final controls = widget.model.layout.value.controls;

        final children = <Widget>[];

        if (editing) {
          // Bottom-most: swallows every touch that no control claimed, so the
          // canvas never sees an editing session.
          children.add(Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _select(null),
            ),
          ));
        }

        for (final c in controls) {
          final widgetForControl = _buildControl(c, box, short, editing);
          if (widgetForControl != null) children.add(widgetForControl);
        }

        if (editing) {
          // Toolbar on top, property card at the bottom: the middle of the
          // screen stays free for dragging, which is where the hands are.
          children.add(Positioned(
            top: 6,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xF21F1F1F),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white24, width: 0.5),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _toolButton(Icons.add, 'Add', _addControl),
                    _toolButton(Icons.restore, 'Reset', _restoreDefault),
                    _toolButton(Icons.check, 'Done', _done),
                  ],
                ),
              ),
            ),
          ));

          final sel = _selected;
          if (sel != null) {
            children.add(Positioned(
              left: 0,
              right: 0,
              bottom: 6,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: LayoutEditorSheet(
                      control: sel,
                      onChanged: () {
                        setState(() {});
                        _scheduleSave();
                      },
                      onDelete: _deleteSelected,
                      onPickKey: _pickKey,
                    ),
                  ),
                ),
              ),
            ));
          }
        }

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            _pointers.add(e.pointer);
          },
          onPointerUp: (e) => _onPointerGone(e.pointer),
          onPointerCancel: (e) => _onPointerGone(e.pointer),
          child: Stack(children: children),
        );
      },
    );
  }

  Widget? _buildControl(
    MappingControl c,
    BoxConstraints box,
    double short,
    bool editing,
  ) {
    final isRound = c.type == ControlType.joystick || c.type == ControlType.dpad;
    final w = isRound ? c.size * short : c.w * short;
    final h = isRound ? c.size * short : c.h * short;
    if (w <= 0 || h <= 0) return null;

    // A view pad on a peer that cannot do relative movement would send deltas
    // the host ignores. Hidden at runtime, but still shown while editing so it
    // can be seen and deleted instead of silently disappearing from the list.
    if (!editing &&
        c.type == ControlType.viewpad &&
        !widget.model.inputModel.isRelativeMouseModeSupported) {
      return null;
    }

    final selected = editing && _selectedId == c.id;

    Widget child;
    switch (c.type) {
      case ControlType.key:
      case ControlType.mouse:
        child = ControlKey(
          control: c,
          model: widget.model,
          width: w,
          height: h,
          editing: editing,
          selected: selected,
          onSelected: () => _select(c.id),
          onDragDelta: (d) => _dragBy(c, d, box),
        );
        break;
      case ControlType.joystick:
        child = ControlJoystick(
          control: c,
          model: widget.model,
          size: w,
          editing: editing,
          selected: selected,
          onSelected: () => _select(c.id),
          onDragDelta: (d) => _dragBy(c, d, box),
        );
        break;
      case ControlType.dpad:
        child = ControlDpad(
          control: c,
          model: widget.model,
          size: w,
          editing: editing,
          selected: selected,
          onSelected: () => _select(c.id),
          onDragDelta: (d) => _dragBy(c, d, box),
        );
        break;
      case ControlType.viewpad:
        child = ControlViewpad(
          control: c,
          model: widget.model,
          width: w,
          height: h,
          editing: editing,
          selected: selected,
          onSelected: () => _select(c.id),
          onDragDelta: (d) => _dragBy(c, d, box),
        );
        break;
    }

    return Positioned(
      left: c.x * box.maxWidth,
      top: c.y * box.maxHeight,
      width: w,
      height: h,
      child: child,
    );
  }
}

/// The session-bar entry point: one sheet with the switch, the editor entry,
/// opacity and reset. Keeping it in one sheet rather than three toolbar buttons
/// keeps the bar from overflowing on a narrow screen.
Future<void> showKeyMappingMenu(
  BuildContext context,
  KeyMappingModel model,
) {
  const titleStyle = TextStyle(color: Colors.white, fontSize: 14);

  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: MyTheme.canvasColor,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final enabled = model.enabled;
        final gameMode = gFFI.canvasModel.gameMode;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Independent of the mapping layer: a physical mouse benefits
              // just as much, so this switch stays available when the layer is
              // off.
              SwitchListTile(
                value: gameMode,
                title: Text(translate('Game mode'), style: titleStyle),
                subtitle: Text(
                  translate(
                      'Keep the canvas still while a mouse button is held'),
                  style: TextStyle(
                      color: Colors.white.withOpacity(0.55), fontSize: 11),
                ),
                onChanged: (v) {
                  gFFI.canvasModel.setGameMode(v);
                  setSheetState(() {});
                },
              ),
              const Divider(height: 1, color: Colors.white24),
              SwitchListTile(
                value: enabled,
                // No activeColor: the property was renamed across Flutter
                // versions and this build does not pin one.
                title: Text(translate('Key mapping'), style: titleStyle),
                onChanged: (v) {
                  model.setMode(
                      v ? KeyMappingMode.active : KeyMappingMode.disabled);
                  setSheetState(() {});
                },
              ),
              if (enabled) ...[
                ListTile(
                  leading: const Icon(Icons.edit,
                      color: Colors.white70, size: 20),
                  title: Text(translate('Edit layout'), style: titleStyle),
                  trailing:
                      const Icon(Icons.chevron_right, color: Colors.white38),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    model.setMode(KeyMappingMode.editing);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Text(translate('Opacity'),
                          style: TextStyle(
                              color: Colors.white.withOpacity(0.7),
                              fontSize: 12)),
                      Expanded(
                        child: Slider(
                          value: model.layout.value.globalOpacity,
                          min: 0.15,
                          max: 0.9,
                          activeColor: MyTheme.accent,
                          inactiveColor: Colors.white24,
                          onChanged: (v) {
                            model.layout.value.globalOpacity = v;
                            // Re-emit so the layer repaints while dragging.
                            model.touch();
                            setSheetState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.restore,
                      color: Colors.white70, size: 20),
                  title: Text(translate('Restore default'),
                      style: titleStyle),
                  onTap: () {
                    model.resetToDefault();
                    setSheetState(() {});
                  },
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

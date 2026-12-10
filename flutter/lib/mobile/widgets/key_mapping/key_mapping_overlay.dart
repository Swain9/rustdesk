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
  void dispose() {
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
    // the host ignores. Hide it rather than leave a dead rectangle on screen.
    if (c.type == ControlType.viewpad &&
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

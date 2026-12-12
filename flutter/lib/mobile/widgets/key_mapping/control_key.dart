// flutter/lib/mobile/widgets/key_mapping/control_key.dart
//
// One rectangular button: a keyboard key or a mouse button.
//
// Uses Listener, never GestureDetector, in the active state. GestureDetector
// participates in the gesture arena, so two fingers landing on two different
// buttons still race for the same arena slot and the second press is frequently
// dropped. Listener has no arena: each pointer is delivered straight through.
//
// ExcludeFocus is not cosmetic either. RawKeyFocusScope routes hardware keys
// through _physicalFocusNode; any focusable widget in the session view can take
// primary focus away and every later physical key press is dropped silently
// until the session is reconnected.

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'key_mapping_model.dart';

class ControlKey extends StatefulWidget {
  const ControlKey({
    super.key,
    required this.control,
    required this.model,
    required this.width,
    required this.height,
    required this.editing,
    this.selected = false,
    this.onSelected,
    this.onDragDelta,
  });

  final MappingControl control;
  final KeyMappingModel model;
  final double width;
  final double height;
  final bool editing;
  final bool selected;

  /// Editing hooks, wired by the overlay. Null in the active state.
  final VoidCallback? onSelected;
  final ValueChanged<Offset>? onDragDelta;

  @override
  State<ControlKey> createState() => _ControlKeyState();
}

class _ControlKeyState extends State<ControlKey> {
  /// How many pointers currently sit on this button. Rendered as "pressed",
  /// released only when the last one leaves.
  int _pointers = 0;

  bool get _isMouse => widget.control.type == ControlType.mouse;

  String get _text {
    final label = widget.control.label;
    if (label != null && label.isNotEmpty) return label;
    if (_isMouse) return buttonLabel(widget.control.button ?? 'left');
    return codeLabel(widget.control.code ?? '');
  }

  MouseButtons get _button => buttonFromName(widget.control.button ?? 'left');

  void _down() {
    if (widget.editing) return;
    if (_isMouse) {
      widget.model.pressButton(_button);
    } else {
      widget.model.pressKey(widget.control.code ?? 'VK_SPACE');
    }
  }

  void _up() {
    if (widget.editing) return;
    if (_isMouse) {
      widget.model.releaseButton(_button);
    } else {
      widget.model.releaseKey(widget.control.code ?? 'VK_SPACE');
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = (widget.height * 0.22).clamp(6.0, 18.0).toDouble();
    final fontSize = (widget.height * 0.32).clamp(11.0, 18.0).toDouble();
    final baseOpacity =
        (0.28 * widget.control.opacity * widget.model.layout.value.globalOpacity)
            .clamp(0.05, 0.9)
            .toDouble();

    final pressed = _pointers > 0;
    final fillOpacity = pressed ? (baseOpacity * 2.0).clamp(0.0, 0.85) : baseOpacity;

    final borderColor = widget.selected
        ? MyTheme.accent
        : Colors.white.withOpacity(widget.editing ? 0.55 : 0.35);
    final borderWidth = widget.selected ? 2.0 : (pressed ? 1.5 : 0.5);

    final body = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: MyTheme.accent.withOpacity(fillOpacity.toDouble()),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      alignment: Alignment.center,
      child: Text(
        _text,
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(
          color: Colors.white.withOpacity(0.95),
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
        ),
      ),
    );

    if (widget.editing) {
      return ExcludeFocus(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelected,
          onPanUpdate: (d) => widget.onDragDelta?.call(d.delta),
          child: body,
        ),
      );
    }

    return ExcludeFocus(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          setState(() => _pointers++);
          _down();
        },
        onPointerUp: (e) {
          if (_pointers == 0) return;
          setState(() => _pointers--);
          _up();
        },
        onPointerCancel: (e) {
          if (_pointers == 0) return;
          setState(() => _pointers--);
          _up();
        },
        child: body,
      ),
    );
  }
}

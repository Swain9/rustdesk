// flutter/lib/mobile/widgets/key_mapping/control_viewpad.dart
//
// The 3D look-around region: hold the right mouse button, move, release.
//
// Two constraints from the host side shape this widget.
//
// 1. MOUSE_TYPE_DOWN carries no coordinates and the host never reads them
//    (src/server/input_service.rs:1373), so nothing has to be positioned before
//    the press. Deliberately NOT sending moveMouse here: an absolute move clears
//    the host's relative flag (input_service.rs:1322), which would kill the
//    relative stream that follows.
//
// 2. HitTestBehavior.opaque is mandatory. If a drag inside this rectangle leaked
//    through to the canvas, the canvas would emit absolute movement underneath
//    the relative stream and the look-around would keep cutting out.

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'key_mapping_model.dart';

class ControlViewpad extends StatefulWidget {
  const ControlViewpad({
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
  final VoidCallback? onSelected;
  final ValueChanged<Offset>? onDragDelta;

  @override
  State<ControlViewpad> createState() => _ControlViewpadState();
}

class _ControlViewpadState extends State<ControlViewpad> {
  int? _pointerId;
  Offset _last = Offset.zero;
  bool _active = false;

  MouseButtons get _button =>
      buttonFromName(widget.control.button ?? 'right');

  @override
  void dispose() {
    // Leaving the page while the finger is still down must not strand the
    // right button pressed on the host.
    if (_active) widget.model.releaseButton(_button);
    _active = false;
    super.dispose();
  }

  void _begin(Offset local) {
    _last = local;
    _active = true;
    widget.model.pressButton(_button);
    if (mounted) setState(() {});
  }

  void _move(Offset local) {
    final delta = local - _last;
    _last = local;
    widget.model.moveView(
      delta.dx,
      delta.dy,
      widget.control.sensitivity,
    );
  }

  void _end() {
    if (!_active) return;
    _active = false;
    widget.model.releaseButton(_button);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final opacity = widget.control.opacity *
        widget.model.layout.value.globalOpacity;

    final borderColor = widget.selected
        ? MyTheme.accent
        : (_active
            ? MyTheme.accent.withOpacity(0.8)
            : Colors.white.withOpacity(widget.editing ? 0.55 : 0.22));

    final body = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity((0.04 * opacity).clamp(0.0, 0.12)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: widget.selected ? 2.0 : (_active ? 1.5 : 0.5),
        ),
      ),
      alignment: Alignment.center,
      child: widget.editing
          ? Text(
              'VIEW',
              style: TextStyle(
                color: Colors.white.withOpacity(0.85),
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 1,
              ),
            )
          : null,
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
          if (_pointerId != null) return;
          _pointerId = e.pointer;
          _begin(e.localPosition);
        },
        onPointerMove: (e) {
          if (e.pointer != _pointerId) return;
          _move(e.localPosition);
        },
        onPointerUp: (e) {
          if (e.pointer != _pointerId) return;
          _pointerId = null;
          _end();
        },
        onPointerCancel: (e) {
          if (e.pointer != _pointerId) return;
          _pointerId = null;
          _end();
        },
        child: body,
      ),
    );
  }
}

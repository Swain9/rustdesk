// flutter/lib/mobile/widgets/key_mapping/control_dpad.dart
//
// Four independent walk keys, arranged as a cross (W / A / S / D around an empty
// centre) or as a 2x2 grid.
//
// Unlike the joystick, this one does NOT support sliding from one key to the
// next. Flutter binds a pointer to the widget that passed the hit test on
// pointer-down; moving the finger over a sibling never re-runs the hit test, so
// the sibling receives nothing and the original key stays down until the finger
// lifts. Making that work would need a single parent Listener plus a
// pointer -> cell map, which is a different complexity tier. The joystick is the
// answer for sliding; this control is for people who want discrete keys.
//
// Each cell is a real ControlKey, so multi-touch works for free: two fingers on
// W and D are two widgets and two independent reference counts.

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'control_key.dart';
import 'key_mapping_model.dart';

class ControlDpad extends StatelessWidget {
  const ControlDpad({
    super.key,
    required this.control,
    required this.model,
    required this.size,
    required this.editing,
    this.selected = false,
    this.onSelected,
    this.onDragDelta,
  });

  final MappingControl control;
  final KeyMappingModel model;
  final double size;
  final bool editing;
  final bool selected;
  final VoidCallback? onSelected;
  final ValueChanged<Offset>? onDragDelta;

  String _code(String dir, String fallback) =>
      control.keys[dir] ?? fallback;

  @override
  Widget build(BuildContext context) {
    final cross = control.arrange != 'grid';

    // Both arrangements share the same outer box, so switching between them
    // does not move the control on screen.
    final cell = size * (cross ? 0.30 : 0.44);
    final step = size * (cross ? 0.35 : 0.56);

    // Cross: up at top-centre, left and right on the middle row, down at
    // bottom-centre. Grid: clockwise W / D / S / A.
    final up = cross ? Offset(step, 0) : Offset(0, 0);
    final left = cross ? Offset(0, step) : Offset(0, step);
    final right = cross ? Offset(step * 2, step) : Offset(step, 0);
    final down = cross ? Offset(step, step * 2) : Offset(step, step);

    final cells = <Widget>[
      _placed(up, cell, _code('up', 'VK_W')),
      _placed(left, cell, _code('left', 'VK_A')),
      _placed(right, cell, _code('right', 'VK_D')),
      _placed(down, cell, _code('down', 'VK_S')),
    ];

    final body = SizedBox(
      width: size,
      height: size,
      child: Stack(children: cells),
    );

    final framed = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: selected
            ? Border.all(color: MyTheme.accent, width: 2)
            : null,
      ),
      child: body,
    );

    if (editing) {
      // The whole pad moves as one unit while editing, so the cells must not
      // compete for the drag.
      return ExcludeFocus(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onSelected,
          onPanUpdate: (d) => onDragDelta?.call(d.delta),
          child: IgnorePointer(child: framed),
        ),
      );
    }

    return framed;
  }

  Widget _placed(Offset at, double cell, String code) {
    return Positioned(
      left: at.dx,
      top: at.dy,
      width: cell,
      height: cell,
      child: ControlKey(
        control: MappingControl(
          id: '${control.id}.$code',
          type: ControlType.key,
          code: code,
          opacity: control.opacity,
        ),
        model: model,
        width: cell,
        height: cell,
        editing: editing,
      ),
    );
  }
}

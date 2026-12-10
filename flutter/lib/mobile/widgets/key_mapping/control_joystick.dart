// flutter/lib/mobile/widgets/key_mapping/control_joystick.dart
//
// Eight-way walk stick. One finger, one Listener, four keys.
//
// Direction is derived by separating the two axes with a threshold instead of
// slicing the circle into eight sectors. Sector slicing produces a hard jump
// when the finger crosses a boundary near the rim; two independent thresholds
// give the diagonal naturally, and a finger that only slightly favours one axis
// keeps walking straight instead of steering sideways.
//
// Only the axis set changes are sent. Pressing W+A and then rotating to W sends
// nothing for W and one release for A, which is what the remote expects - a
// stream of repeated key-downs would be both wasteful and, on some games,
// mistimed.

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'key_mapping_model.dart';

class ControlJoystick extends StatefulWidget {
  const ControlJoystick({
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

  @override
  State<ControlJoystick> createState() => _ControlJoystickState();
}

class _ControlJoystickState extends State<ControlJoystick> {
  int? _pointerId;

  /// Thumb offset from the centre, in pixels, already clamped to the radius.
  Offset _thumb = Offset.zero;

  /// What this stick has pressed. Kept separate from the model so the axis
  /// diff has something to diff against.
  Set<String> _held = <String>{};

  double get _radius => widget.size / 2;

  String _code(String dir, String fallback) =>
      widget.control.keys[dir] ?? fallback;

  @override
  void dispose() {
    _releaseHeld();
    super.dispose();
  }

  void _releaseHeld() {
    for (final code in _held) {
      widget.model.releaseKey(code);
    }
    _held = <String>{};
  }

  void _applyDirection(Offset normalised) {
    final want = <String>{};
    if (normalised.distance >= widget.control.deadZone) {
      final t = widget.control.threshold;
      if (normalised.dx < -t) want.add(_code('left', 'VK_A'));
      if (normalised.dx > t) want.add(_code('right', 'VK_D'));
      if (normalised.dy < -t) want.add(_code('up', 'VK_W'));
      if (normalised.dy > t) want.add(_code('down', 'VK_S'));
    }

    for (final code in want.difference(_held)) {
      widget.model.pressKey(code);
    }
    for (final code in _held.difference(want)) {
      widget.model.releaseKey(code);
    }
    _held = want;
  }

  void _track(Offset local) {
    final center = Offset(_radius, _radius);
    var delta = local - center;
    final len = delta.distance;
    if (len > _radius && len > 0) {
      delta = delta * (_radius / len);
    }
    setState(() => _thumb = delta);
    _applyDirection(delta / _radius);
  }

  void _reset() {
    _releaseHeld();
    _pointerId = null;
    if (mounted) setState(() => _thumb = Offset.zero);
  }

  @override
  Widget build(BuildContext context) {
    final opacity = widget.control.opacity *
        widget.model.layout.value.globalOpacity;

    final base = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withOpacity((0.22 * opacity).clamp(0.03, 0.5)),
        border: Border.all(
          color: widget.selected
              ? MyTheme.accent
              : Colors.white.withOpacity(widget.editing ? 0.55 : 0.30),
          width: widget.selected ? 2.0 : 0.5,
        ),
      ),
      child: Center(
        child: Transform.translate(
          offset: _thumb,
          child: Container(
            width: widget.size * 0.36,
            height: widget.size * 0.36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: MyTheme.accent.withOpacity((0.55 * opacity).clamp(0.1, 0.9)),
              border: Border.all(
                color: Colors.white.withOpacity(0.55),
                width: 0.5,
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.editing) {
      return ExcludeFocus(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelected,
          onPanUpdate: (d) => widget.onDragDelta?.call(d.delta),
          child: base,
        ),
      );
    }

    return ExcludeFocus(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          // One stick, one finger. A second finger is ignored rather than
          // fighting the first for the thumb.
          if (_pointerId != null) return;
          _pointerId = e.pointer;
          _track(e.localPosition);
        },
        onPointerMove: (e) {
          if (e.pointer != _pointerId) return;
          _track(e.localPosition);
        },
        onPointerUp: (e) {
          if (e.pointer != _pointerId) return;
          _reset();
        },
        onPointerCancel: (e) {
          if (e.pointer != _pointerId) return;
          _reset();
        },
        child: base,
      ),
    );
  }
}

// flutter/lib/mobile/widgets/key_mapping/layout_editor_sheet.dart
//
// The property card shown while editing, for whichever control is selected.
//
// It is a Positioned card inside the overlay, not a modal sheet: the control it
// edits stays visible above it, so a drag and a slider change can be seen taking
// effect together. Only the key chooser opens as a real route.

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'key_mapping_model.dart';

class LayoutEditorSheet extends StatelessWidget {
  const LayoutEditorSheet({
    super.key,
    required this.control,
    required this.onChanged,
    required this.onDelete,
    required this.onPickKey,
  });

  final MappingControl control;

  /// Called after any field was mutated in place.
  final VoidCallback onChanged;
  final VoidCallback onDelete;
  final VoidCallback onPickKey;

  String get _typeName {
    switch (control.type) {
      case ControlType.key:
        return 'Key';
      case ControlType.mouse:
        return 'Mouse';
      case ControlType.joystick:
        return 'Stick';
      case ControlType.dpad:
        return 'D-pad';
      case ControlType.viewpad:
        return 'View area';
    }
  }

  bool get _isWalk =>
      control.type == ControlType.joystick || control.type == ControlType.dpad;

  bool get _isButton =>
      control.type == ControlType.key || control.type == ControlType.mouse;

  String get _bindingLabel {
    if (control.type == ControlType.mouse) {
      final b = control.button ?? 'left';
      switch (b) {
        case 'right':
          return 'Right button';
        case 'wheel':
          return 'Middle button';
        case 'back':
          return 'Back button';
        case 'forward':
          return 'Forward button';
        default:
          return 'Left button';
      }
    }
    if (_isWalk) {
      final keys = control.keys;
      return '${codeLabel(keys['up'] ?? 'VK_W')} '
          '${codeLabel(keys['left'] ?? 'VK_A')} '
          '${codeLabel(keys['down'] ?? 'VK_S')} '
          '${codeLabel(keys['right'] ?? 'VK_D')}';
    }
    return codeLabel(control.code ?? '');
  }

  double get _sizeValue {
    if (_isWalk) return control.size.clamp(0.15, 0.50).toDouble();
    return control.w.clamp(0.05, 0.90).toDouble();
  }

  double get _sizeMax => _isWalk ? 0.50 : 0.90;
  double get _sizeMin => _isWalk ? 0.15 : 0.05;

  void _setSize(double v) {
    if (_isWalk) {
      control.size = v;
    } else if (control.type == ControlType.viewpad) {
      // Keep the aspect ratio when the width is dragged.
      final ratio = control.w <= 0 ? 1.0 : control.h / control.w;
      control.w = v;
      control.h = (v * ratio).clamp(0.05, 0.9).toDouble();
    } else {
      control.w = v;
      control.h = v;
    }
    onChanged();
  }

  void _swapWalkType() {
    control.type = control.type == ControlType.joystick
        ? ControlType.dpad
        : ControlType.joystick;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xF21F1F1F),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white24, width: 0.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                _typeName,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _bindingLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.6),
                    fontSize: 12,
                  ),
                ),
              ),
              InkWell(
                onTap: onDelete,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Icon(Icons.delete_outline,
                      color: Colors.redAccent.withOpacity(0.9), size: 18),
                ),
              ),
            ],
          ),
          if (_isButton) _row('Binding', 'Change', onPickKey),
          if (_isWalk) _row('Shape', 'Swap', _swapWalkType),
          _slider(
            'Size',
            _sizeValue,
            _sizeMin,
            _sizeMax,
            _setSize,
          ),
          _slider(
            'Opacity',
            control.opacity.clamp(0.15, 1.0).toDouble(),
            0.15,
            1.0,
            (v) {
              control.opacity = v;
              onChanged();
            },
          ),
          if (control.type == ControlType.viewpad)
            _slider(
              'Sensitivity',
              control.sensitivity.clamp(0.2, 3.0).toDouble(),
              0.2,
              3.0,
              (v) {
                control.sensitivity = v;
                onChanged();
              },
            ),
        ],
      ),
    );
  }

  Widget _row(String label, String action, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 12),
          ),
          const Spacer(),
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                action,
                style: TextStyle(color: MyTheme.accent80, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChange,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 12),
          ),
        ),
        Expanded(
          child: SizedBox(
            height: 28,
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              activeColor: MyTheme.accent,
              inactiveColor: Colors.white24,
              onChanged: onChange,
            ),
          ),
        ),
      ],
    );
  }
}

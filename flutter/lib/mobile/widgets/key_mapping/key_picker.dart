// flutter/lib/mobile/widgets/key_mapping/key_picker.dart
//
// Key / mouse-button chooser. Shown as a modal sheet from the layout editor.
//
// The list is grouped the way a keyboard is: letters, digits, a compact row of
// editing keys, function keys, arrows, then the five mouse buttons. Only names
// that exist in the host's KEY_MAP (src/client.rs:5094) are offered, so anything
// picked here is guaranteed to reach the remote instead of silently vanishing
// in UiSession::input_key().

import 'package:flutter/material.dart';

import 'package:flutter_hbb/common.dart';
import 'key_mapping_model.dart';

class KeyPickResult {
  const KeyPickResult(this.type, this.value);

  final ControlType type;
  final String value;
}

const _letters = <String>[
  'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M',
  'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
];

const _digits = <String>['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];

const _editing = <String>[
  'VK_TAB',
  'VK_SPACE',
  'VK_ESCAPE',
  'VK_RETURN',
  'VK_BACK',
  'VK_SHIFT',
  'VK_CONTROL',
  'VK_MENU',
];

const _arrows = <String>['VK_UP', 'VK_DOWN', 'VK_LEFT', 'VK_RIGHT'];

const _mouseButtons = <String>['left', 'right', 'wheel', 'back', 'forward'];

Future<KeyPickResult?> showKeyPicker(
  BuildContext context, {
  required bool allowMouse,
  String? currentCode,
  String? currentButton,
}) {
  final height = MediaQuery.of(context).size.height;
  return showModalBottomSheet<KeyPickResult>(
    context: context,
    backgroundColor: MyTheme.canvasColor,
    isScrollControlled: true,
    builder: (ctx) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * 0.62),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                _section('Letters'),
                _grid(_letters
                    .map((l) => _tile(ctx, 'VK_$l', l,
                        selected: currentCode == 'VK_$l'))
                    .toList()),
                _section('Digits'),
                _grid(_digits
                    .map((d) => _tile(ctx, 'VK_$d', d,
                        selected: currentCode == 'VK_$d'))
                    .toList()),
                _section('Editing'),
                _grid(_editing
                    .map((c) => _tile(ctx, c, codeLabel(c),
                        selected: currentCode == c))
                    .toList()),
                _section('Arrows'),
                _grid(_arrows
                    .map((c) => _tile(ctx, c, codeLabel(c),
                        selected: currentCode == c))
                    .toList()),
                _section('Function'),
                _grid(List<String>.generate(12, (i) => 'VK_F${i + 1}')
                    .map((c) => _tile(ctx, c, codeLabel(c),
                        selected: currentCode == c))
                    .toList()),
                if (allowMouse) ...[
                  _section('Mouse'),
                  _grid(_mouseButtons.map((b) {
                    final label = b == 'left'
                        ? 'Left'
                        : b == 'right'
                            ? 'Right'
                            : b == 'wheel'
                                ? 'Middle'
                                : b == 'back'
                                    ? 'Back'
                                    : 'Forward';
                    return _tile(
                      ctx,
                      b,
                      label,
                      isMouse: true,
                      selected: currentButton == b,
                    );
                  }).toList()),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _section(String title) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.white.withOpacity(0.55),
          fontSize: 11,
          letterSpacing: 0.5,
        ),
      ),
    );

Widget _grid(List<Widget> tiles) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: tiles,
    );

Widget _tile(
  BuildContext ctx,
  String value,
  String label, {
  bool isMouse = false,
  bool selected = false,
}) {
  final width = label.length > 3 ? 62.0 : 44.0;
  return SizedBox(
    width: width,
    height: 40,
    child: Material(
      color: selected
          ? MyTheme.accent.withOpacity(0.45)
          : Colors.white.withOpacity(0.08),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.of(ctx).pop(
          KeyPickResult(
            isMouse ? ControlType.mouse : ControlType.key,
            value,
          ),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
    ),
  );
}

// flutter/lib/mobile/widgets/key_mapping/key_mapping_model.dart
//
// State, persistence and the single event sink for the on-screen key mapping
// layer.
//
// Everything that reaches the remote funnels through this class. Two reasons:
//
//   1. The press/down encoding is easy to get wrong. InputModel.inputKey()
//      defaults `press` to true, and the Rust side turns that into a full
//      down+up pair (src/ui_session_interface.rs:1137 ->
//      press ? 3 : (down ? 1 : 0), then src/server/connection.rs:1275 expands
//      press into two handle_key() calls). So "hold a key" must always pass
//      press: false explicitly. Having one place that does it means no widget
//      can forget.
//
//   2. Holding a key means the remote keeps a key stuck down. The only safe way
//      to guarantee a release is to own the set of everything currently down,
//      and to flush that set on every path out: pointer cancel, lifecycle
//      change, dispose, session close, mode switch.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/input_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// The overlay is either off, usable, or being edited.
///
/// Editing deliberately suppresses every outgoing event: moving a button around
/// must not fire a skill on the remote.
enum KeyMappingMode { disabled, active, editing }

enum ControlType { key, mouse, joystick, dpad, viewpad }

/// One widget on the overlay.
///
/// Positions are normalised to the overlay box; sizes are normalised to its
/// shorter side, so a landscape/portrait flip does not squash the buttons.
class MappingControl {
  MappingControl({
    required this.id,
    required this.type,
    this.x = 0.0,
    this.y = 0.0,
    this.w = 0.12,
    this.h = 0.12,
    this.size = 0.28,
    this.code,
    this.button,
    this.label,
    this.keys = const <String, String>{},
    this.deadZone = 0.25,
    this.threshold = 0.38,
    this.arrange = 'cross',
    this.sensitivity = 1.0,
    this.opacity = 1.0,
  });

  final String id;
  ControlType type;

  /// Top-left corner, as a fraction of the overlay width / height.
  double x;
  double y;

  /// Size as a fraction of the overlay's shorter side. Joystick and dpad use
  /// only [size]; key, mouse and viewpad use [w] and [h].
  double w;
  double h;
  double size;

  /// Keyboard controls.
  String? code;

  /// Mouse controls: left / right / wheel / back / forward.
  String? button;

  /// Optional display text; falls back to [codeLabel].
  String? label;

  /// Walk controls: up / left / down / right -> VK_ name.
  Map<String, String> keys;

  double deadZone;
  double threshold;
  String arrange;
  double sensitivity;
  double opacity;

  MappingControl copy() => MappingControl(
        id: id,
        type: type,
        x: x,
        y: y,
        w: w,
        h: h,
        size: size,
        code: code,
        button: button,
        label: label,
        keys: Map<String, String>.from(keys),
        deadZone: deadZone,
        threshold: threshold,
        arrange: arrange,
        sensitivity: sensitivity,
        opacity: opacity,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'type': type.name,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'size': size,
        if (code != null) 'code': code,
        if (button != null) 'button': button,
        if (label != null) 'label': label,
        if (keys.isNotEmpty) 'keys': keys,
        'deadZone': deadZone,
        'threshold': threshold,
        'arrange': arrange,
        'sensitivity': sensitivity,
        'opacity': opacity,
      };

  static MappingControl? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;

    return MappingControl(
      id: id,
      type: _parseType(raw['type']),
      x: _d(raw['x'], 0.0),
      y: _d(raw['y'], 0.0),
      w: _d(raw['w'], 0.12),
      h: _d(raw['h'], 0.12),
      size: _d(raw['size'], 0.28),
      code: raw['code'] is String ? raw['code'] as String : null,
      button: raw['button'] is String ? raw['button'] as String : null,
      label: raw['label'] is String ? raw['label'] as String : null,
      keys: _stringMap(raw['keys']),
      deadZone: _d(raw['deadZone'], 0.25).clamp(0.0, 0.5).toDouble(),
      threshold: _d(raw['threshold'], 0.38).clamp(0.2, 0.6).toDouble(),
      arrange: raw['arrange'] == 'grid' ? 'grid' : 'cross',
      sensitivity: _d(raw['sensitivity'], 1.0).clamp(0.2, 3.0).toDouble(),
      opacity: _d(raw['opacity'], 1.0).clamp(0.15, 1.0).toDouble(),
    );
  }

  static ControlType _parseType(Object? raw) {
    switch (raw) {
      case 'mouse':
        return ControlType.mouse;
      case 'joystick':
        return ControlType.joystick;
      case 'dpad':
        return ControlType.dpad;
      case 'viewpad':
        return ControlType.viewpad;
      default:
        return ControlType.key;
    }
  }

  static double _d(Object? raw, double fallback) {
    if (raw is num) return raw.toDouble();
    return fallback;
  }

  static Map<String, String> _stringMap(Object? raw) {
    if (raw is! Map) return const <String, String>{};
    final out = <String, String>{};
    raw.forEach((k, v) {
      if (k is String && v is String && v.isNotEmpty) out[k] = v;
    });
    return out;
  }
}

/// A whole layout, serialised to one local-option value.
class KeyMappingLayout {
  KeyMappingLayout({
    required this.controls,
    this.name = 'default',
    this.globalOpacity = 0.45,
    this.version = kKeyMappingLayoutVersion,
  });

  final List<MappingControl> controls;
  String name;
  double globalOpacity;
  final int version;

  KeyMappingLayout copy() => KeyMappingLayout(
        controls: controls.map((c) => c.copy()).toList(),
        name: name,
        globalOpacity: globalOpacity,
        version: version,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'name': name,
        'globalOpacity': globalOpacity,
        'controls': controls.map((c) => c.toJson()).toList(),
      };

  static KeyMappingLayout? fromJson(Object? raw) {
    if (raw is! Map) return null;
    // An unknown version is not patched field by field: a half-understood
    // layout is far harder to debug than falling back to the built-in one.
    if (raw['version'] is! num ||
        (raw['version'] as num).toInt() != kKeyMappingLayoutVersion) {
      return null;
    }
    final rawControls = raw['controls'];
    if (rawControls is! List || rawControls.isEmpty) return null;

    final controls = <MappingControl>[];
    for (final item in rawControls) {
      final c = MappingControl.fromJson(item);
      if (c != null) controls.add(c);
    }
    if (controls.isEmpty) return null;

    return KeyMappingLayout(
      controls: controls,
      name: raw['name'] is String ? raw['name'] as String : 'default',
      globalOpacity:
          (raw['globalOpacity'] is num ? (raw['globalOpacity'] as num).toDouble() : 0.45)
              .clamp(0.15, 0.9)
              .toDouble(),
    );
  }

  /// The built-in WOW layout: walk on the left, view pad in the middle-right,
  /// skills 1-4 in the top right, mouse buttons under the walk stick.
  static KeyMappingLayout fallback() {
    const walkKeys = <String, String>{
      'up': 'VK_W',
      'left': 'VK_A',
      'down': 'VK_S',
      'right': 'VK_D',
    };

    return KeyMappingLayout(
      name: 'WOW',
      controls: <MappingControl>[
        MappingControl(
          id: 'walk',
          type: ControlType.joystick,
          x: 0.04,
          y: 0.50,
          size: 0.28,
          keys: Map<String, String>.from(walkKeys),
        ),
        MappingControl(
          id: 'ml',
          type: ControlType.mouse,
          x: 0.03,
          y: 0.80,
          w: 0.12,
          h: 0.12,
          button: 'left',
          label: 'L',
        ),
        MappingControl(
          id: 'mr',
          type: ControlType.mouse,
          x: 0.13,
          y: 0.80,
          w: 0.12,
          h: 0.12,
          button: 'right',
          label: 'R',
        ),
        MappingControl(
          id: 'view',
          type: ControlType.viewpad,
          x: 0.55,
          y: 0.18,
          w: 0.45,
          h: 0.58,
          sensitivity: 1.0,
          button: 'right',
        ),
        MappingControl(
          id: 'k1',
          type: ControlType.key,
          x: 0.78,
          y: 0.08,
          w: 0.13,
          h: 0.13,
          code: 'VK_1',
        ),
        MappingControl(
          id: 'k2',
          type: ControlType.key,
          x: 0.92,
          y: 0.08,
          w: 0.13,
          h: 0.13,
          code: 'VK_2',
        ),
        MappingControl(
          id: 'k3',
          type: ControlType.key,
          x: 0.78,
          y: 0.23,
          w: 0.13,
          h: 0.13,
          code: 'VK_3',
        ),
        MappingControl(
          id: 'k4',
          type: ControlType.key,
          x: 0.92,
          y: 0.23,
          w: 0.13,
          h: 0.13,
          code: 'VK_4',
        ),
      ],
    );
  }
}

/// Display text for a VK_ name. `VK_A` -> `A`, `VK_F1` -> `F1`,
/// `VK_NUMPAD1` -> `Num1`, everything else gets the prefix stripped.
String codeLabel(String code) {
  if (!code.startsWith('VK_')) return code;
  final bare = code.substring(3);
  switch (bare) {
    case 'SPACE':
      return 'Space';
    case 'TAB':
      return 'Tab';
    case 'ESCAPE':
      return 'Esc';
    case 'RETURN':
    case 'ENTER':
      return 'Enter';
    case 'BACK':
      return 'Bksp';
    case 'SHIFT':
      return 'Shift';
    case 'CONTROL':
      return 'Ctrl';
    case 'MENU':
      return 'Alt';
    case 'UP':
      return '\u2191';
    case 'DOWN':
      return '\u2193';
    case 'LEFT':
      return '\u2190';
    case 'RIGHT':
      return '\u2192';
    default:
      return bare;
  }
}

String buttonLabel(String button) {
  switch (button) {
    case 'left':
      return 'L';
    case 'right':
      return 'R';
    case 'wheel':
      return 'M';
    case 'back':
      return 'B';
    case 'forward':
      return 'F';
    default:
      return '?';
  }
}

MouseButtons buttonFromName(String name) {
  switch (name) {
    case 'right':
      return MouseButtons.right;
    case 'wheel':
      return MouseButtons.wheel;
    case 'back':
      return MouseButtons.back;
    case 'forward':
      return MouseButtons.forward;
    default:
      return MouseButtons.left;
  }
}

class KeyMappingModel {
  KeyMappingModel(this.inputModel);

  final InputModel inputModel;

  final ValueNotifier<KeyMappingMode> mode =
      ValueNotifier<KeyMappingMode>(KeyMappingMode.disabled);

  final ValueNotifier<KeyMappingLayout> layout =
      ValueNotifier<KeyMappingLayout>(KeyMappingLayout.fallback());

  /// Reference-counted so two fingers on the same button cannot release each
  /// other's press prematurely.
  final Map<String, int> _keyRefs = <String, int>{};
  final Map<MouseButtons, int> _buttonRefs = <MouseButtons, int>{};

  /// Last-resort safety net. Cleared by [_maybeStopWatchdog] as soon as
  /// nothing is held.
  Timer? _watchdog;

  bool get enabled => mode.value != KeyMappingMode.disabled;
  bool get editing => mode.value == KeyMappingMode.editing;

  // ---------------------------------------------------------------- lifecycle

  void toggle() {
    if (mode.value == KeyMappingMode.disabled) {
      mode.value = KeyMappingMode.active;
    } else {
      releaseAll();
      mode.value = KeyMappingMode.disabled;
    }
  }

  void setMode(KeyMappingMode next) {
    if (mode.value == next) return;
    // never carry a held key across a mode change
    releaseAll();
    mode.value = next;
  }

  void dispose() {
    releaseAll();
    _watchdog?.cancel();
    _watchdog = null;
    // The two notifiers are intentionally NOT disposed here. Child widgets tear
    // down after their parent State does, so ControlJoystick.dispose() and the
    // overlay's own listener removal still run against them - and Flutter
    // asserts on addListener after dispose, not on removeListener, which makes
    // this an ordering trap rather than a leak. The model itself is unreachable
    // once the page is gone, so nothing outlives it.
  }

  // ------------------------------------------------------------------ sending

  /// Hold a key down. Idempotent while any finger is on it.
  void pressKey(String code) {
    // A press can race a mode switch that lands between the widget's own guard
    // and this call. Releasing is always allowed; pressing is not.
    if (editing) return;
    final refs = (_keyRefs[code] ?? 0) + 1;
    _keyRefs[code] = refs;
    if (refs == 1) {
      // press: false is mandatory here. See the header comment.
      inputModel.inputKey(code, down: true, press: false);
      _startWatchdog();
    }
  }

  void releaseKey(String code) {
    final refs = _keyRefs[code] ?? 0;
    if (refs <= 0) return;
    if (refs > 1) {
      _keyRefs[code] = refs - 1;
      return;
    }
    _keyRefs.remove(code);
    inputModel.inputKey(code, down: false, press: false);
    _maybeStopWatchdog();
  }

  /// A single key stroke, down+up in one message.
  void tapKey(String code) {
    if (editing) return;
    inputModel.inputKey(code);
  }

  void pressButton(MouseButtons button) {
    if (editing) return;
    final refs = (_buttonRefs[button] ?? 0) + 1;
    _buttonRefs[button] = refs;
    if (refs == 1) {
      inputModel.sendMouse('down', button);
      _startWatchdog();
    }
  }

  void releaseButton(MouseButtons button) {
    final refs = _buttonRefs[button] ?? 0;
    if (refs <= 0) return;
    if (refs > 1) {
      _buttonRefs[button] = refs - 1;
      return;
    }
    _buttonRefs.remove(button);
    inputModel.sendMouse('up', button);
    _maybeStopWatchdog();
  }

  bool isKeyHeld(String code) => (_keyRefs[code] ?? 0) > 0;

  bool isButtonHeld(MouseButtons button) => (_buttonRefs[button] ?? 0) > 0;

  bool get hasHeldInput => _keyRefs.isNotEmpty || _buttonRefs.isNotEmpty;

  /// Release everything. Safe to call repeatedly and from anywhere.
  void releaseAll() {
    if (_keyRefs.isEmpty && _buttonRefs.isEmpty) return;
    for (final code in _keyRefs.keys.toList()) {
      inputModel.inputKey(code, down: false, press: false);
    }
    for (final button in _buttonRefs.keys.toList()) {
      inputModel.sendMouse('up', button);
    }
    _keyRefs.clear();
    _buttonRefs.clear();
    _watchdog?.cancel();
    _watchdog = null;
  }

  /// Relative mouse movement for the view pad. Fractional deltas are kept
  /// inside InputModel, so passing raw pixel deltas is correct here.
  void moveView(double dx, double dy, double sensitivity) {
    if (editing) return;
    if (dx == 0 && dy == 0) return;
    inputModel.sendMobileRelativeMouseMove(dx * sensitivity, dy * sensitivity);
  }

  // ----------------------------------------------------------------- watchdog
  //
  // The overlay flushes on pointer-up and on lifecycle changes, so this timer
  // should never fire in practice. It exists for the one case neither of those
  // catches: a pointer whose up event was delivered to a different route than
  // its down (a dialog pushed over the session, for example).

  void _startWatchdog() {
    _watchdog ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (!hasHeldInput) {
        _watchdog?.cancel();
        _watchdog = null;
      }
    });
  }

  void _maybeStopWatchdog() {
    if (hasHeldInput) return;
    _watchdog?.cancel();
    _watchdog = null;
  }

  // -------------------------------------------------------------- persistence

  /// Reads the stored layout. A missing / malformed / version-mismatched value
  /// falls back to the built-in one without touching the store.
  void load() {
    String raw;
    try {
      raw = bind.mainGetLocalOption(key: kKeyMappingLocalKey);
    } catch (e) {
      debugPrint('[KeyMapping] local option read failed: $e');
      return;
    }
    if (raw.isEmpty) return;

    try {
      final parsed = KeyMappingLayout.fromJson(jsonDecode(raw));
      if (parsed == null) {
        debugPrint('[KeyMapping] stored layout rejected, keeping default');
        return;
      }
      layout.value = parsed;
    } catch (e) {
      debugPrint('[KeyMapping] stored layout is not valid JSON: $e');
    }
  }

  Future<void> save() async {
    try {
      await bind.mainSetLocalOption(
        key: kKeyMappingLocalKey,
        value: jsonEncode(layout.value.toJson()),
      );
    } catch (e) {
      debugPrint('[KeyMapping] save failed: $e');
    }
  }

  void resetToDefault() {
    releaseAll();
    layout.value = KeyMappingLayout.fallback();
    unawaited(save());
  }

  /// Re-emit the layout so listeners rebuild after a field was mutated in place
  /// (global opacity, for instance). The copy also detaches the previous
  /// instance, so nothing keeps editing a layout that is no longer displayed.
  void touch() {
    layout.value = layout.value.copy();
  }
}

# 移动端按键映射（触屏手柄）设计

状态：V1 已实现，等 CI 编译验证
作者：小一
日期：2026-12-10
分支：`feat/mobile-edge-scroll`（当前），计划切 `feat/mobile-gamepad`

---

## 0. 一句话

在远程会话的画布之上叠一层可编辑的触屏按键，把触摸翻译成键盘/鼠标事件，走 RustDesk **现有的输入通道**发给远端。Rust 侧不改一行代码。

---

## 1. 范围

### 1.1 本版要做

| 编号 | 能力 | 说明 |
|---|---|---|
| G1 | 走位控件（二选一，可互换） | ① **8 向摇杆**：单指，斜推自动同时按下 W+A<br>② **四键方向盘**：W/A/S/D 四个独立方块，所见即所得 |
| G2 | 数字键 1/2/3/4 | 单击下发一次按键，支持多指同时按 |
| G3 | 鼠标左键 / 右键 | 按住保持、抬起释放（右键用于 WOW 的视角锁定也是这条通道） |
| G4 | 视角区 | 屏幕上的一块**固定矩形**，按住右键 + 相对鼠标移动，用于 3D 转视角；宽高与灵敏度可调 |
| G5 | 布局可自定义 | 进入编辑态后拖动位置、改绑键位、改标签、删按键、加按键 |
| G6 | 布局持久化 | 存本地配置，重启/重连后原样恢复 |
| G7 | 全局透明度 | 一条滑块，避免按键挡视线 |
| G8 | 游戏模式 | 会话级开关：按住鼠标键期间画布不跟随光标平移，专治 3D 转视角时画面乱滑（见 §6.5） |

### 1.2 本版不做

- 宏、连发、一键连招 —— **明确不做**。加了就改变了产品性质（见 §9）。
- 组合键（Shift+1 这种），V2 预留字段。
- 手柄 HID 直通、官方方案库、分享码导入导出。
- iOS（本次只对 Android 验证）。

---

## 2. 参考：网易 UU 远程的能力矩阵

从官方功能页和教程整理，作为取舍依据。

| UU 的能力 | 我们的处置 | 理由 |
|---|---|---|
| 连接后 `[操作]` → `[启用按键映射]` | **照抄入口逻辑**，但入口放底部操作栏直接一个手柄图标 | 少一次点击；`more_vert` 菜单里再放一个"编辑当前方案" |
| 官方方案库（300+ 游戏） | 不做 | 我们是个人 fork，没有方案库服务；V1 内置一套 WOW 默认布局 |
| 编辑：增减按键、大小、透明度、命名 | **做**，这是"自定义"的核心 | 用户明确要求 |
| 分享码导入导出 | V1 不做，只预留 JSON 格式 | 单人使用，无分享需求 |
| 全键鼠映射（含小键盘、侧键） | 部分做：V1 支持 `VK_*` 全集 + 5 个鼠标键 | 键位集合走现成 `KEY_MAP`，成本几乎为零 |
| 视角：左/右/中键按住滑动 | **只做右键** | WOW 转视角就是按住右键 |
| 显示鼠标时自动隐藏虚拟按键 | V1 不做，V2 考虑 | 需要和 `cursorModel` 联动，先不加耦合 |
| 锁定鼠标时禁用鼠标点击 | **必须处理**，但不是"禁用"，是保证相对模式下不误发绝对移动 | 见 §6.3，这是个真实的坑 |
| 按键透明度 | 做，一条全局滑块 | 成本低 |
| 手感：按键"锁定"（防误拖） | 浏览态本来就不可拖，编辑态才可拖，等价于锁定 | 用两态设计替代 |

---

## 3. 现状盘点：哪些零件已经现成

这一节是设计的地基，每一条都经过源码核对。

### 3.1 键盘事件

```
InputModel.inputKey()            flutter/lib/models/input_model.dart:1343
  → bind.sessionInputKey()       （flutter_rust_bridge 生成）
  → UiSession::input_key()        src/ui_session_interface.rs:893
  → UiSession::_input_key()       src/ui_session_interface.rs:1127
  → 组装 KeyEvent → self.send()   → 远端 hbbs 转发 → 被控端 enigo
```

键名字符串由 `KEY_MAP` 解析，覆盖全 VK 名：

```
src/client.rs:5094  lazy_static KEY_MAP
  "VK_A".."VK_Z"   "VK_0".."VK_9"   "VK_F1".."VK_F12"
  "VK_SPACE" "VK_TAB" "VK_ESCAPE" "VK_RETURN" "VK_BACK"
  "VK_LEFT/UP/RIGHT/DOWN" "VK_SHIFT" "VK_CONTROL" "VK_MENU" ...
```

**结论：不需要改 Rust，也不需要新加键名映射。**

### 3.2 `press` 的语义陷阱（最高优先级的坑）

`_input_key` 的三态编码（`src/ui_session_interface.rs:1137-1143`）：

```rust
let v = if press { 3 } else if down { 1 } else { 0 };
```

| 调用 | 服务端行为 | 语义 |
|---|---|---|
| `press: true` | `key_event.press = true`，被 `connection.rs:1275` 展开成 **down → up 两次** | 点一下 |
| `press: false, down: true` | `key_event.down = true`，**只发一次** | 按住 |
| `press: false, down: false` | 两个都不设 | 抬起 |

而 Dart 侧 `inputKey` 的签名是：

```dart
void inputKey(String name, {bool? down, bool? press, ...}) {
  bind.sessionInputKey(..., down: down ?? false, press: press ?? true, ...);
}
```

`press` **默认 `true`**。所以 `inputKey('VK_W', down: true)` 会变成"按一下就抬"，不是"按住"。

> **硬性规则：所有按住类事件必须显式写 `press: false`。**
> 按住：`inputKey('VK_W', down: true, press: false)`
> 松开：`inputKey('VK_W', down: false, press: false)`
> 点一下：`inputKey('VK_1')`（默认值正好）

### 3.3 鼠标事件

```
InputModel.sendMouse(type, MouseButtons)   input_model.dart:1459
  → sessionSendMouse({type, buttons})      // 注意：不带坐标
  → src/flutter_ffi.rs:2069  "down" => MOUSE_TYPE_DOWN
  → src/server/input_service.rs:1373
     MOUSE_TYPE_DOWN => en.mouse_down(MouseButton::Right)
```

`MOUSE_TYPE_DOWN` 分支**完全不读 x/y**，所以按住右键不需要先定位光标。

`MouseButtons` 枚举（`input_model.dart:28`）：`left, right, wheel, back, forward`。

### 3.4 相对鼠标（转视角）

```
InputModel.sendMobileRelativeMouseMove(dx, dy)   input_model.dart:1510
  → {type: 'move_relative', x, y}
  → src/flutter_ffi.rs:2073  => MOUSE_TYPE_MOVE_RELATIVE
  → src/server/input_service.rs:1349
     set_relative_mouse_active(conn, true);
     en.mouse_move_relative(dx, dy);
```

源码注释原话：

> `MOUSE_TYPE_MOVE_RELATIVE`: Relative mouse movement for gaming/3D applications.

前置条件：`isRelativeMouseModeSupported`（`models/relative_mouse_model.dart:190`）—— 对端版本 ≥ `1.4.5`（`consts.dart:315`），且对端平台不是 Linux。

### 3.5 ⚠️ 绝对移动会踢掉相对模式

`src/server/input_service.rs:1322` 附近：

```rust
MOUSE_TYPE_MOVE => {
    // Switching back to absolute movement implicitly disables relative mouse mode.
    set_relative_mouse_active(conn, false);
```

意思是：只要本次会话里还有别的地方在发 `mousemove`（画布点击、光标同步、`FloatingMouse` 的绝对模式拖动），相对模式就会被关掉，视角立刻失效。

> **设计约束：按键映射层激活期间，不允许任何组件并发发送绝对 `mousemove`。**
> 具体做法见 §7.4。

### 3.6 挂载点

`flutter/lib/mobile/pages/remote_page.dart:718` —— `getBodyForMobile()` 返回一个 `Stack`，末尾用 `paints.add(...)` 追加图层。这是整个会话画面的最上层，插进去即可，天然覆盖在 `ImagePaint` 之上。

底部操作栏 `getBottomAppBar()`（`remote_page.dart:604`）已经有 6 个 `IconButton`，加第 7 个（`Icons.gamepad`）就行。

### 3.7 配置持久化

`bind.mainGetLocalOption(key:)` / `bind.mainSetLocalOption(key:, value:)`，现成范例见 `flutter/lib/common/widgets/keyboard_shortcuts/page_body.dart:80-95`（读 JSON → 解析 → 写回 JSON）。按键布局走同一套，不需要引入 `shared_preferences`。

---

## 4. 交互设计

### 4.1 三态

```
disabled ──[点手柄图标]──> active（浏览态，可用）
                              │
                    [长按手柄图标 / 编辑按钮]
                              ↓
                           editing（编辑态，所有按键不下发事件）
                              │
                    [点空白 / 点完成] ──> active
```

- **disabled**：overlay 不渲染，画布手势完全原样。
- **active**：按键半透明显示；按到按键才发事件，按键以外的一切手势**原样透传给画布**（`Stack` 命中测试天然如此，见 §7.2）。
- **editing**：按键变成不透明并出现虚线边框；手指拖动移动位置；点击选中后底部弹出编辑面板；**此态下任何按键都不下发**，防止配置时打到远端。

### 4.2 默认布局（WOW）

横屏，参考 §2 的 UU 方案：

```
┌──────────────────────────────────────────────┐
│                                              │
│                  远端画面                     │
│                                              │
│   ╭───╮                              ┌────┐  │
│   │ ● │  摇杆 / 四键方向盘      │视角│  │ 1  │  │
│   ╰───╯  W/A/S/D                 │    │  └────┘  │
│                                  └────┘  ┌────┐  │
│   ┌────┐  ┌────┐                 │ 2  │  │ 3  │  │
│   │ 左键│  │ 右键│                 └────┘  └────┘  │
│   └────┘  └────┘                 ┌────┐            │
│                                  │ 4  │            │
│                                  └────┘            │
└──────────────────────────────────────────────┘
```

两个已定的选择：

- **走位控件**：默认 8 向摇杆，编辑态可整体换成四键方向盘，位置与键位一起带走（见 §4.5）。
- **视角区**：固定矩形，只有落在矩形内的手指才转视角，其余画面的缩放、拖动、点击**完全不受影响**。宽高在编辑面板里用滑块调。

具体坐标见 §5.2。

### 4.3 编辑态的操作

| 手势 | 行为 |
|---|---|
| 单击按键 | 选中，底部弹出面板 |
| 拖动按键 | 移动；松手后吸附到最近的 1% 网格 |
| 双指捏合（全局） | 不缩放（会和画布缩放冲突），改尺寸走面板滑块 |
| 点空白 | 取消选中 |
| 面板：键位 | 弹出键位选择器，选完即改绑，标签自动跟随 |
| 面板：尺寸 | 单键用 0.6×～1.6× 的滑块；视角区用宽、高两个独立滑块 |
| 面板：透明度 | 单键透明度 |
| 面板：切换控件 | 摇杆 ⇄ 四键方向盘，一次替换，位置与四个键位原样带走 |
| 面板：删除 | 红色按钮，二次确认 |
| 工具栏：添加按键 | 在中心插入一个待绑定的按键，自动选中 |
| 工具栏：恢复默认 | 弹确认，重置为本布局 |
| 工具栏：完成 | 退出编辑态并保存 |

### 4.4 视觉规范

- 按键：圆角矩形，`rx = 高度 × 0.22`；填充 `MyTheme.accent.withOpacity(0.28)`；边框 0.5px `Colors.white.withOpacity(0.35)`。
- 按下态：填充透明度提到 0.55，边框 1.5px，无缩放动画（缩放在触屏上会显得延迟）。
- 编辑态：边框换成虚线（`dash 4-3`），填充 0.45，右上角一个 8px 的拖动提示点。
- 选中态：边框 2px `MyTheme.accent`。
- 文字：`VK_` 前缀去掉，`VK_A` 显示 `A`，`VK_NUMPAD1` 显示 `Num1`，鼠标键显示"左/右/中"。
- 全局透明度滑块范围 0.15～0.9，默认 0.45。

### 4.5 摇杆与四键方向盘互换

两种控件共用**同一套键位字段**（`up` / `left` / `down` / `right` 四个 `VK_` 名）和同一个 `size`，所以互换时只需要改 `type`，数据不会丢。

| | 摇杆 | 四键方向盘 |
|---|---|---|
| 斜走 | 单指推斜向，自动 W+A | 十字排布下需要两指；田字排布时 W 与 A 上下相邻，可一指压住两键 |
| 精度 | 连续方向，适合跑位、绕圈 | 离散、明确，适合"走位躲技能"这种要精确一格的场合 |
| 单键可控 | 不能只松 A 而保持 W | 可以 |
| 占地 | 一个圆形，边长即 `size` | 一个正方形，边长即 `size` |

**视觉上**，两种排布共用同一个 `size` 外框：

- `cross`（默认）：3×3 网格，每键边长 `size × 0.30`，间隙 `size × 0.05`，只用上 / 左 / 右 / 下四格，中心格空着。
- `grid`：2×2，每键边长 `size × 0.44`，间隙 `size × 0.12`。

**实现上**：`control_dpad.dart` 内部直接复用 `control_key.dart` 的 `ControlKey` 子组件，不重写按钮逻辑。四个子键各自独立 `Listener`，因此天然支持多指同按。

---

## 5. 数据模型

### 5.1 JSON 结构

```json
{
  "version": 1,
  "name": "WOW 默认",
  "globalOpacity": 0.45,
  "controls": [
    { "id": "walk", "type": "joystick", "x": 0.04, "y": 0.52, "size": 0.20,
      "deadZone": 0.25, "threshold": 0.38,
      "keys": { "up": "VK_W", "left": "VK_A", "down": "VK_S", "right": "VK_D" } },

    { "id": "view", "type": "viewpad", "x": 0.52, "y": 0.30, "w": 0.26, "h": 0.50,
      "sensitivity": 1.0, "button": "right" },

    { "id": "k1", "type": "key", "x": 0.86, "y": 0.10, "w": 0.07, "h": 0.13,
      "code": "VK_1", "label": "1", "opacity": 1.0 },
    { "id": "k2", "type": "key", "x": 0.86, "y": 0.26, "w": 0.07, "h": 0.13,
      "code": "VK_2", "label": "2", "opacity": 1.0 },
    { "id": "k3", "type": "key", "x": 0.94, "y": 0.10, "w": 0.07, "h": 0.13,
      "code": "VK_3", "label": "3", "opacity": 1.0 },
    { "id": "k4", "type": "key", "x": 0.94, "y": 0.26, "w": 0.07, "h": 0.13,
      "code": "VK_4", "label": "4", "opacity": 1.0 },

    { "id": "ml", "type": "mouse", "x": 0.03, "y": 0.86, "w": 0.08, "h": 0.11,
      "button": "left", "label": "左" },
    { "id": "mr", "type": "mouse", "x": 0.13, "y": 0.86, "w": 0.08, "h": 0.11,
      "button": "right", "label": "右" }
  ]
}
```

把上面那个走位控件换成四键方向盘，只改 `type` 和 `size`，`id`、`keys`、坐标都不动：

```json
{ "id": "walk", "type": "dpad", "x": 0.04, "y": 0.52, "size": 0.26,
  "arrange": "cross",
  "keys": { "up": "VK_W", "left": "VK_A", "down": "VK_S", "right": "VK_D" } }
```

### 5.2 坐标规范

| 字段 | 含义 |
|---|---|
| `x` / `y` | 相对容器左上角的归一化位置，`0.0`–`1.0`，允许为负（可拖出屏幕边缘一半） |
| `w` / `h` | 相对**短边**的尺寸比例。用短边而不是各自方向的边，切换横竖屏时不至于压扁 |
| `size` | 走位控件专用：摇杆是圆盘直径，方向盘是外框边长，都相对短边 |
| `sensitivity` | 视角区专用，`0.2`–`3.0` |
| `deadZone` | 摇杆死区，`0.0`–`0.5`，相对半径 |
| `threshold` | 摇杆单轴触发阈值，`0.2`–`0.6`，默认 `0.38`（见 §6.2） |
| `arrange` | 方向盘排布，`cross`（默认）或 `grid` |

渲染时用 `LayoutBuilder` 拿容器尺寸：

```dart
final short = math.min(size.width, size.height);
Positioned(
  left: c.x * size.width,
  top:  c.y * size.height,
  width:  c.w * short,
  height: c.h * short,
  child: ...,
)
```

越界不裁剪（允许贴边），但编辑态松手时 clamp 到 `[-0.1, 1.0]`。

### 5.3 默认值兜底

读到的 JSON 缺字段、类型不对、`version` 不认识时，**整份丢弃，回落到内置默认布局**，并打一条 `debugPrint`。不做逐字段修补 —— 半个坏布局比默认布局更难排查。

---

## 6. 事件模型

### 6.1 统一出口

所有下发都收口到一个类，禁止各个 widget 直接调 `inputKey`：

```dart
class KeyMappingModel {
  final Set<String> _heldKeys = {};                       // 当前按住的 VK 名
  final Set<MouseButtons> _heldButtons = {};              // 当前按住的鼠标键
  bool _viewActive = false;

  void pressKey(String code) {
    if (!_heldKeys.add(code)) return;                     // 幂等
    inputModel.inputKey(code, down: true, press: false);   // 注意 press: false
  }

  void releaseKey(String code) {
    if (!_heldKeys.remove(code)) return;
    inputModel.inputKey(code, down: false, press: false);
  }

  void tapKey(String code) => inputModel.inputKey(code);   // press 默认 true，正好

  void pressButton(MouseButtons b) {
    if (!_heldButtons.add(b)) return;
    inputModel.sendMouse('down', b);
  }

  void releaseButton(MouseButtons b) {
    if (!_heldButtons.remove(b)) return;
    inputModel.sendMouse('up', b);
  }

  void releaseAll() { /* 遍历两个集合全部释放，然后清空 */ }
}
```

幂等的意义：一根手指滑出按键 A 又滑进按键 A，不重复发 down；多指覆盖同一个键时，只有第一根算数。

### 6.2 摇杆

不用扇区法，用**双轴阈值分离**，斜向天然组合、无边界跳变：

```dart
final nx = offset.dx / radius;
final ny = offset.dy / radius;
final len = math.sqrt(nx * nx + ny * ny);

final want = <String>{};
if (len >= deadZone) {
  const t = 0.38;                    // 单轴触发阈值
  if (nx < -t) want.add(keys['left']!);
  if (nx >  t) want.add(keys['right']!);
  if (ny < -t) want.add(keys['up']!);
  if (ny >  t) want.add(keys['down']!);
}
// 只发差集
for (final k in want.difference(_held)) pressKey(k);
for (final k in _held.difference(want)) releaseKey(k);
```

阈值 0.38 是在 45° 斜推时刚好触发两个轴的分界；小于这个值只走一轴，适合"轻轻偏一点微调朝向"。

> 注意：`ny` 为负是**上方**（Flutter 坐标 y 向下），对应 `VK_W`。

### 6.2.1 四键方向盘

`dpad` 不走上面那套差集，它由四个独立的 `ControlKey` 组成，每个方块各自一个 `Listener`：

- **多指天然支持**：W 和 D 是两个 widget，两根手指互不干扰，都在 `_heldKeys` 里各自记账。
- **不支持滑键**。Flutter 的指针在 `onPointerDown` 那一刻就绑定到命中的 widget，手指从 W 的方框滑到 A 的方框时，事件仍然只发往 W，A 收不到 down，W 也不会自动 up（要等抬手）。表现为"手指到了 A，人物还在往前走"。

  这是有意的取舍：支持滑键需要改成"父容器一个 `Listener` + `Map<int, String>` 记录每个 pointer 落在哪一格"，多指逻辑复杂度上一个台阶。V1 不做，**想滑键就用摇杆**（摇杆本来就是连续判定，没有这个问题）。这条限制要写进编辑面板的说明文案里，别让用户以为是 bug。

- 方向盘没有 `deadZone`，`threshold` 对它无效；命中即触发，判定就是方块本身。

### 6.3 视角区

```dart
onPointerDown: (e) async {
  await model.pressButton(MouseButtons.right);   // 先按住右键
  _last = e.localPosition;
  model.viewActive = true;
}
onPointerMove: (e) {
  final d = e.localPosition - _last;
  _last = e.localPosition;
  inputModel.sendMobileRelativeMouseMove(d.dx * sens, d.dy * sens);
}
onPointerUp / onPointerCancel:
  await model.releaseButton(MouseButtons.right); // 一定要和 down 配对
  model.viewActive = false;
```

**不要**在 `onPointerDown` 里先发 `moveMouse` 定位 —— `MOUSE_TYPE_MOVE` 会把相对模式关掉（§3.5），而且 `MOUSE_TYPE_DOWN` 根本不读坐标（§3.3），纯属自伤。

视角区自己的 rect 必须把事件吃干净（`HitTestBehavior.opaque`），不能漏给画布，否则画布的拖动会发绝对移动，把相对模式踢掉。

### 6.4 卡键防御（必须有，不是可选项）

以下四个时机全部调 `releaseAll()`：

| 时机 | 挂点 |
|---|---|
| 手指被系统取消（来电、手势返回） | 每个 `Listener` 的 `onPointerCancel` |
| 应用切后台 | `WidgetsBindingObserver.didChangeAppLifecycleState` → `paused` / `inactive` |
| overlay 被销毁 | `dispose()` |
| 退出会话 / 切到编辑态 / 关闭映射 | 手柄图标回调、`clientClose` 前 |

第五道是一个**指针集合**：overlay 最外层挂一个 `HitTestBehavior.translucent` 的 `Listener`，记录当前落在这一层里的指针；集合变空而模型里还有按住的东西时，说明某个 up 事件走丢了（弹窗抢了路由、指针换了投递目标），立即 `releaseAll()`。

不做定时器兜底。定时器分不清"用户就是按了十秒 W"和"up 事件丢了"，任何超时要么打断正常长按、要么永远不会触发 —— 这个判断只能靠指针集合。

> 没有这一节，用户会遇到的最典型故障是：接了个电话，回来人物一直在原地转圈。

### 6.5 游戏模式：按住鼠标键时不平移画布

**问题**：3D 游戏里按住右键拖动是转视角。但远端光标会跟着移动，跑到画面边缘就触发画布平移，视野在转的同时整个世界在滑走 —— 转视角的手感被彻底破坏。

**做法**：新增一个会话级开关「游戏模式」。开启后，只要有鼠标键处于按下状态，`CanvasModel._edgeTractionMouse()` 直接返回，画布不动。

**只做这一件事**。不拦截输入、不改增量、不动远端光标：

| | 游戏模式关 | 游戏模式开 + 按住 |
|---|---|---|
| 远端光标 | 跟着移动 | 一样跟着移动（到边界被系统裁切） |
| 远端游戏收到的增量 | 正常 | 正常，视角照转 |
| 本地画布平移 | 到边缘就平移 | **不动** |

**为什么不把远端光标也锁住**：`MOUSE_TYPE_MOVE_RELATIVE` 在服务端只做 `en.mouse_move_relative()`（`input_service.rs:1349`），没有回中；客户端也拿不到远端光标位置。要锁光标只能改 Rust 并在每次增量后补一次绝对移动 —— 而绝对移动会触发 `set_relative_mouse_active(false)`（`input_service.rs:1322`），把相对模式关掉，自相矛盾。所以光标位置这一层交给游戏自己处理（WOW 按住右键时会 ClipCursor 到窗口中心，本来就不跑）。

**按键状态的来源**（这是实现的关键，两路都要覆盖）：

| 输入路径 | 记录点 | 字段 |
|---|---|---|
| 虚拟按键 / 视角区 / tap 助手 | `InputModel._sendMouseUnchecked()` 的 `type == 'down'/'up'` | `_heldMouseButtons` |
| 物理鼠标（蓝牙） | `InputModel.processEventToPeer()` 的 down/up | `_heldMouseMask` |

两路汇成一个 `InputModel.anyMouseButtonHeld`。**没有复用 `_pressedMouseButtons`**：那个字段只在桌面端维护，是相对鼠标逻辑的依赖，移动端恒为 0，动它风险大。

**清理**：`enterOrLeave(false)` 时把两个字段清零。否则一次丢掉的 up 事件会让画布在整个会话里永久拒绝平移。

### 6.6 与画布的关系

| 交互 | overlay 处于 active | overlay 处于 editing |
|---|---|---|
| 点在按键上 | 发事件，**不**给画布 | 选中/拖动，不发事件 |
| 点在空白处 | 透传给画布（缩放、拖动、点击） | 取消选中，**不**给画布 |
| 双指缩放 | 透传给画布 | 禁用（避免误操作） |

实现依据：`Stack` 的命中测试自上而下，只有 `Positioned` 子节点的 rect 命中才吞掉事件，空白处没有 widget 就自动落到下层。**不需要** `IgnorePointer` 包裹整层 —— 包了反而会连按键一起失效。

---

## 7. 结构设计

### 7.1 文件清单

新增（`flutter/lib/mobile/widgets/key_mapping/`）：

| 文件 | 行数（实际） | 职责 |
|---|---|---|
| `key_mapping_model.dart` | 611 | 布局 JSON 的读写、`KeyMappingModel` 事件出口、卡键保险 |
| `key_mapping_overlay.dart` | 459 | 容器：LayoutBuilder、图层循环、三态切换、编辑态工具栏与手势 |
| `control_key.dart` | 152 | 单键与鼠标键按钮（`Listener` + 按下高亮） |
| `control_joystick.dart` | 183 | 8 向摇杆，双轴阈值，差集下发 |
| `control_dpad.dart` | 123 | 四键方向盘，复用 `ControlKey`，支持十字 / 田字排布 |
| `control_viewpad.dart` | 162 | 视角区，右键保持 + 相对移动，矩形尺寸可调 |
| `layout_editor_sheet.dart` | 241 | 选中控件的属性卡：键位、尺寸、透明度、灵敏度、删除 |
| `key_picker.dart` | 184 | 键位选择器（分组：字母 / 数字 / 功能键 / 方向 / 鼠标键） |

合计 2115 行。

修改：

| 文件 | 改动 |
|---|---|
| `mobile/pages/remote_page.dart` | `getBodyForMobile()` 的 `paints` 追加一层；`getBottomAppBar()` 加手柄 `IconButton`；新增 `_showKeyMapping` 状态与 `_keyMappingModel` 生命周期 |
| `flutter/lib/consts.dart` | 加 `kKeyMappingLocalKey`、`kKeyMappingLayoutVersion`、`kGameModeLocalKey` |
| `models/input_model.dart` | 加 `_heldMouseButtons` / `_heldMouseMask` 与 `anyMouseButtonHeld`；在 `_sendMouseUnchecked`、`processEventToPeer` 维护，`enterOrLeave(false)` 清零 |
| `models/model.dart` | `CanvasModel` 加 `gameMode` 与持久化；`_edgeTractionMouse()` 在按住鼠标键时直接返回 |
| `mobile/widgets/key_mapping/key_mapping_overlay.dart` | `showKeyMappingMenu()` 里加游戏模式开关（独立于映射开关，物理鼠标也受用） |
| `src/lang/cn.rs` | 加 6 条中文文案（`en.rs` 不需要，缺 key 时回落原文） |

### 7.2 图层注入

```dart
// remote_page.dart, getBodyForMobile() 内，CursorPaint 之后
paints.add(
  Obx(() => gFFI.keyMappingModel.enabled.value
      ? KeyMappingOverlay(
          model: gFFI.keyMappingModel,
          inputModel: inputModel,
          canvasSize: ...,
        )
      : const SizedBox.shrink()),
);
```

放在 `FloatingMouse` 之前还是之后？**之后**（更上层），因为按键要盖住虚拟鼠标手柄；但视角区会让出右下角，实际不冲突。

### 7.3 入口

`getBottomAppBar()` 里，插在"显示桌面"和 `more_vert` 之间：

```dart
ExcludeFocus(                       // 见 §7.4，焦点问题
  child: IconButton(
    color: Colors.white,
    icon: Icon(gFFI.keyMappingModel.enabled.value
        ? Icons.gamepad
        : Icons.gamepad_outlined),
    onPressed: () => gFFI.keyMappingModel.toggle(),
  ),
),
```

显示条件：`!isWebDesktop && !ffiModel.viewOnly && ffiModel.keyboard && !isIOS`。对端不支持键鼠时直接不显示，而不是显示一个点了没用的按钮。

### 7.4 焦点：一个已经踩过的坑

`remote_page.dart:660` 附近那段注释写得很清楚：

> `ExcludeFocus` matters here: hardware keys are delivered by `RawKeyFocusScope` through `_physicalFocusNode`, so a focusable widget in this bar can take the primary focus away and every later key press is dropped silently until the session is reconnected.

按键映射里的按钮**全部**不可聚焦：

- 每个 `Listener` 外层包 `ExcludeFocus`
- 不要调用 `requestFocus()`
- 编辑面板的 `TextField`（改标签用）关闭后必须把手动焦点交回 `_physicalFocusNode`

否则会出现"开了按键映射之后蓝牙键盘失灵"的故障 —— 和上次那个 bug 是同一个根因。

### 7.5 文案

| key | en | zh_cn |
|---|---|---|
| `key-mapping` | Key mapping | 按键映射 |
| `enable-key-mapping` | Enable key mapping | 启用按键映射 |
| `edit-layout` | Edit layout | 编辑布局 |
| `add-control` | Add button | 添加按键 |
| `restore-default` | Restore default | 恢复默认 |
| `mapping-opacity` | Opacity | 透明度 |
| `mapping-sensitivity` | Sensitivity | 灵敏度 |
| `mapping-done` | Done | 完成 |

`translate()` 在缺 key 时回落原文，所以即使只加 `en.rs` 也不会崩，加 `zh_cn.rs` 只是为了中文显示。

---

## 8. 风险与对策

| # | 风险 | 触发条件 | 对策 | 验证方式 |
|---|---|---|---|---|
| R1 | 远端卡键 | 手指滑出、来电、后台、断线 | §6.4 四个时机 + 定时兜底 | 按住 W 时按 Home 键，回来人物应停 |
| R2 | 右键卡住 | 视角区抬手事件丢失 | `releaseAll` 覆盖鼠标键；`viewActive` 变 false 时强制 `mouse up` | 按住视角区时下拉通知栏 |
| R3 | 相对模式被踢 | 别处发绝对 `mousemove` | 视角区 `HitTestBehavior.opaque`；active 时禁用 `FloatingMouse` 的绝对拖动 | 转视角时另一手点画布空白，视角应继续可用 |
| R4 | 多指丢事件 | 用 `GestureDetector.tap` 走手势竞技场 | 全用 `Listener`，各按钮独立 | 同时按 1 和 3，远端两个技能都放 |
| R5 | 物理键盘失灵 | overlay 抢焦点 | `ExcludeFocus` + 不 requestFocus | 开着映射，蓝牙键盘打字正常 |
| R6 | 按键挡视线 | 全覆盖布局 | 全局透明度滑块 + 单键透明度 | 目测 |
| R7 | 编辑态误发事件 | 配置时手抖 | 编辑态所有 `Listener` 不下发 | 编辑时远端角色应完全静止 |
| R8 | 横竖屏切换错位 | 归一化基准不一致 | 尺寸统一按短边归一化；`OrientationBuilder` 触发重排 | 转屏后按键仍在原位 |
| R9 | 对端版本太老 | 远端 < 1.4.5 | 视角区降级为"按住右键 + 绝对坐标环绕"，或直接隐藏视角区并提示 | 用旧版对端连一次 |

R9 的降级路径要写进代码，不能只在文档里：

```dart
if (!inputModel.isRelativeMouseModeSupported) {
  // 隐藏 viewpad，并在编辑面板里给一条提示
}
```

---

## 9. 合规说明（写进代码注释）

本功能只做**一对一的手动输入转发**，等价于把蓝牙键盘接到远端。

以下能力明确不实现，也不留接口：

- 按一次触发连续多次按键（连发/宏）
- 定时、条件判断、循环
- 录制回放

原因：一旦具备"一次输入产生多次动作"，就从"远程输入设备"变成了"自动化脚本工具"，性质不同。

---

## 10. 验收清单

- [ ] 未启用时，画布缩放/拖动/点击手感与现在完全一致（逐项对照）
- [ ] 摇杆推到 45° 斜向，远端同时按下 W+A（远端开个记事本按住能看出字）
- [ ] 摇杆回中，所有移动键立即释放
- [ ] 摇杆 ⇄ 四键方向盘来回切换三次，位置不漂移，四个键位原样保留
- [ ] 四键方向盘同时按 W 和 D，两个键同时到达
- [ ] 方向盘上从 W 滑到 A 不转身（已知限制，抬手重按生效）—— 确认是设计如此而非 bug
- [ ] 单指点 1/2/3/4，远端技能正常触发，无重复
- [ ] 双指同时按 1 和 3，两个键同时到达
- [ ] 按住鼠标左键在远端拖选，抬手停止
- [ ] 按住视角区滑动，视野连续转动，不跳变
- [ ] 把视角区拖大/拖小后，只有矩形内的手指转视角，矩形外照常缩放画布
- [ ] 视角区抬手后，远端右键确实抬起（远端开右键菜单验证）
- [ ] 游戏模式开：按住视角区拖动到画面边缘，**画布不动**，视野继续转
- [ ] 游戏模式开：蓝牙鼠标按住右键拖动，画布同样不动
- [ ] 游戏模式开：松开按键后画布恢复可平移，且不会突然跳一段
- [ ] 游戏模式关：平移行为与改动前完全一致
- [ ] 按住 W 时下拉通知栏 / 接电话，回来后人物停止移动
- [ ] 编辑态拖动按键，松手位置与手指一致，抖动 < 2px
- [ ] 改绑键位后立即生效，标签同步
- [ ] 删掉一个按键再添加回来，位置正确
- [ ] 杀掉 App 重进，布局原样恢复
- [ ] 开着映射用蓝牙键盘打字，远端输入正常
- [ ] 转屏后按键位置比例正确
- [ ] 只读会话（viewOnly）下入口不出现
- [ ] 对端 < 1.4.5 时视角区隐藏，其余功能正常

---

## 11. 分期

| 期 | 内容 | 预估 |
|---|---|---|
| V1 | §1.1 全部 7 项 | 已实现：新增 2115 行 + 2 处修改 |
| V2 | 组合键、多套方案、分享码、显示鼠标时自动隐藏、按键长按重复（可选的"按住连续触发"，只对方向键开放） | — |

V1 内部建议拆两次提交：先 `model + overlay + key + joystick + dpad`（能跑通走位和数字键、鼠标键），再 `viewpad + editor`（视角和自定义）。

---

## 12. 决策记录

| # | 议题 | 结论 | 理由 |
|---|---|---|---|
| D1 | 走位控件 | **摇杆与四键方向盘都做，可互换** | 两者适用场景不同：跑位绕圈用摇杆，走位躲技能用方向盘。共用 `keys` 字段，互换只改 `type`，成本约 +120 行 |
| D2 | 视角区形态 | **固定矩形，宽高可调** | 不与画布手势打架；想点远端界面元素时不必先关映射 |
| D3 | 按键能否拖出屏幕 | 允许，松手 clamp 到 `[-0.1, 1.0]` | 贴边布局对大屏手型有用；不做硬边界 |
| D4 | 宏 / 连发 | **不做，且不留扩展口** | 见 §9，性质问题 |

以上四项已确认，无需再讨论。

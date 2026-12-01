class_name InputSetup
extends RefCounted
## Registers every input action in code (keyboard + mouse + gamepad) so the
## project file stays free of binding noise and tests can rely on the actions.

const AXIS_DEADZONE: float = 0.2

## action -> list of events. Keys are physical keycodes (layout independent).
static func _bindings() -> Dictionary:
	return {
		"move_forward": [_key(KEY_W), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"move_back": [_key(KEY_S), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"move_left": [_key(KEY_A), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"move_right": [_key(KEY_D), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"look_left": [_axis(JOY_AXIS_RIGHT_X, -1.0)],
		"look_right": [_axis(JOY_AXIS_RIGHT_X, 1.0)],
		"look_up": [_axis(JOY_AXIS_RIGHT_Y, -1.0)],
		"look_down": [_axis(JOY_AXIS_RIGHT_Y, 1.0)],
		"jump": [_key(KEY_SPACE), _btn(JOY_BUTTON_A)],
		"sprint": [_key(KEY_SHIFT), _btn(JOY_BUTTON_LEFT_STICK)],
		"crouch": [_key(KEY_C), _key(KEY_CTRL), _btn(JOY_BUTTON_B)],
		"fly_up": [_key(KEY_E), _btn(JOY_BUTTON_RIGHT_SHOULDER)],
		"fly_down": [_key(KEY_Q), _btn(JOY_BUTTON_LEFT_SHOULDER)],
		"fly_speed_up": [_key(KEY_EQUAL), _btn(JOY_BUTTON_DPAD_UP)],
		"fly_speed_down": [_key(KEY_MINUS), _btn(JOY_BUTTON_DPAD_DOWN)],
		"tool_primary": [_mouse(MOUSE_BUTTON_LEFT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
		"tool_secondary": [_mouse(MOUSE_BUTTON_RIGHT), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)],
		"tool_next": [_mouse(MOUSE_BUTTON_WHEEL_DOWN), _btn(JOY_BUTTON_DPAD_RIGHT)],
		"tool_prev": [_mouse(MOUSE_BUTTON_WHEEL_UP), _btn(JOY_BUTTON_DPAD_LEFT)],
		"tool_modifier": [_key(KEY_ALT), _btn(JOY_BUTTON_X)],
		"hotbar_1": [_key(KEY_1)], "hotbar_2": [_key(KEY_2)], "hotbar_3": [_key(KEY_3)],
		"hotbar_4": [_key(KEY_4)], "hotbar_5": [_key(KEY_5)], "hotbar_6": [_key(KEY_6)],
		"hotbar_7": [_key(KEY_7)],
		"cycle_camera": [_key(KEY_V), _btn(JOY_BUTTON_BACK)],
		"interact": [_key(KEY_F), _btn(JOY_BUTTON_RIGHT_STICK)],
		"inspect": [_key(KEY_I)],
		"pause": [_key(KEY_ESCAPE), _btn(JOY_BUTTON_START)],
		"toggle_map": [_key(KEY_M), _btn(JOY_BUTTON_Y)],
		"toggle_diagnostics": [_key(KEY_F3)],
		"toggle_env_panel": [_key(KEY_F2)],
		"time_slower": [_key(KEY_BRACKETLEFT)],
		"time_faster": [_key(KEY_BRACKETRIGHT)],
		"time_pause": [_key(KEY_P)],
	}


## Idempotent: safe to call from every scene and from tests.
static func register() -> void:
	var b: Dictionary = _bindings()
	for action: String in b:
		if not InputMap.has_action(action):
			InputMap.add_action(action, AXIS_DEADZONE)
		InputMap.action_erase_events(action)
		for ev: InputEvent in b[action]:
			InputMap.action_add_event(action, ev)


static func action_names() -> PackedStringArray:
	return PackedStringArray(_bindings().keys())


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


static func _mouse(button: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	return e


static func _btn(button: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.device = -1
	return e


static func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	e.device = -1
	return e

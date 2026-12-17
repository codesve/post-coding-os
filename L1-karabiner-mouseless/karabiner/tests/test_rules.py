"""Structural and behavioral checks for the generated L1 Karabiner configuration.

These tests intentionally avoid asserting specific application names, website
lists, or exact rule/manipulator counts, so editing the real entries later
does not break them.
"""

import json
import re
import unittest
from pathlib import Path

KARABINER_DIR = Path(__file__).resolve().parents[1]
CONFIG_PATH = KARABINER_DIR / "karabiner.json"

EXPECTED_SPACE_KEYS = {
    "h", "j", "k", "l", "s", "d", "f", "g", "v", "c",
    "m", "comma", "period", "slash", "u", "p", "i", "o",
    "b", "w", "delete_or_backspace",
}

EXPECTED_WINDOW_ACTIONS = {
    "h": "left-half",
    "l": "right-half",
    "k": "top-half",
    "j": "bottom-half",
    "y": "top-left",
    "u": "top-right",
    "n": "bottom-left",
    "m": "bottom-right",
    "f": "maximize",
    "c": "center",
    "r": "restore",
    "g": "toggle-fullscreen",
    "comma": "side-toggle",
    "period": "next-display",
    "slash": "previous-display",
    "i": "display-1",
    "o": "display-2",
    "p": "display-3",
    "right_arrow": "wider",
    "left_arrow": "narrower",
    "down_arrow": "taller",
    "up_arrow": "shorter",
}

SAFE_SHELL_PATTERNS = (
    re.compile(r"^open https?://[^\s';|&$`]+$"),
    re.compile(r"^open -g 'hammerspoon://[^\s';|&$`]+'$"),
    re.compile(r"^osascript -e 'quit app \"[^\"]+\"'$"),
)


class RulesConfigTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.raw_text = CONFIG_PATH.read_text(encoding="utf-8")
        cls.data = json.loads(cls.raw_text)
        profiles = cls.data.get("profiles") or []
        selected = [p for p in profiles if p.get("selected")]
        if not selected:
            raise AssertionError("no selected profile in karabiner.json")
        cls.profile = selected[0]
        cls.rules = cls.profile["complex_modifications"]["rules"]
        cls.rules_by_description = {r["description"]: r for r in cls.rules}

    def test_profile_structure(self):
        self.assertTrue(self.rules, "complex_modifications.rules must not be empty")
        self.assertEqual(self.profile.get("devices", []), [])
        for rule in self.rules:
            self.assertIsInstance(rule.get("description"), str)
            self.assertTrue(rule["description"])
            self.assertTrue(rule.get("manipulators"), rule["description"])
            for manipulator in rule["manipulators"]:
                self.assertEqual(manipulator.get("type"), "basic")
                self.assertIn("from", manipulator)

    def test_space_navigation_and_mouse_layer(self):
        nav_rules = {
            rule["description"].removeprefix("navigation_mode + "): rule
            for rule in self.rules
            if rule["description"].startswith("navigation_mode + ")
        }
        for key in EXPECTED_SPACE_KEYS:
            self.assertIn(key, nav_rules, f"missing Space navigation mapping for {key}")

        for key in EXPECTED_SPACE_KEYS:
            rule = nav_rules[key]
            active, entry = rule["manipulators"]
            self.assertEqual(active["from"]["key_code"], key)
            self.assertEqual(
                active["conditions"],
                [{"type": "variable_if", "name": "navigation_mode", "value": 1}],
            )
            self.assertEqual(
                entry["parameters"]["basic.simultaneous_threshold_milliseconds"],
                300,
            )
            self.assertEqual(
                entry["from"]["simultaneous"],
                [{"key_code": "spacebar"}, {"key_code": key}],
            )
            self.assertEqual(
                entry["from"]["simultaneous_options"]["to_after_key_up"],
                [{"set_variable": {"name": "navigation_mode", "value": 0}}],
            )
            self.assertEqual(entry["to"][0], {"set_variable": {"name": "navigation_mode", "value": 1}})
            action = entry["to"][1:]
            self.assertEqual(active["to"], action)

            if key == "h":
                self.assertEqual(action, [{"key_code": "left_arrow"}])
            elif key == "j":
                self.assertEqual(action, [{"key_code": "down_arrow"}])
            elif key == "k":
                self.assertEqual(action, [{"key_code": "up_arrow"}])
            elif key == "l":
                self.assertEqual(action, [{"key_code": "right_arrow"}])
            elif key in {"s", "d", "f", "g"}:
                axis = "x" if key in {"s", "g"} else "y"
                expected_sign = -1 if key in {"s", "d"} else 1
                mouse_key = action[0]["mouse_key"]
                self.assertEqual(set(mouse_key), {axis})
                self.assertEqual(abs(mouse_key[axis]), 768)
                self.assertGreater(mouse_key[axis] * expected_sign, 0)
            elif key == "v":
                self.assertEqual(action, [{"pointing_button": "button1"}])
            elif key == "c":
                self.assertEqual(action, [{"pointing_button": "button2"}])
            elif key == "m":
                self.assertEqual(action, [{"mouse_key": {"vertical_wheel": -64}}])
            elif key == "comma":
                self.assertEqual(action, [{"mouse_key": {"vertical_wheel": 64}}])
            elif key == "period":
                self.assertEqual(action, [{"mouse_key": {"horizontal_wheel": -64}}])
            elif key == "slash":
                self.assertEqual(action, [{"mouse_key": {"horizontal_wheel": 64}}])
            elif key == "u":
                self.assertEqual(action, [{"key_code": "left_arrow", "modifiers": ["left_command"]}])
            elif key == "p":
                self.assertEqual(action, [{"key_code": "right_arrow", "modifiers": ["left_command"]}])
            elif key == "i":
                self.assertEqual(action, [{"key_code": "page_up"}])
            elif key == "o":
                self.assertEqual(action, [{"key_code": "page_down"}])
            elif key == "b":
                self.assertEqual(action, [{"key_code": "left_arrow", "modifiers": ["left_option"]}])
            elif key == "w":
                self.assertEqual(action, [{"key_code": "right_arrow", "modifiers": ["left_option"]}])
            elif key == "delete_or_backspace":
                self.assertEqual(action, [{"key_code": "delete_forward"}])

        # Lock the signed horizontal scroll values to the actual rules.ts code:
        # period (Space + .) = -64, slash (Space + /) = 64.
        period_value = nav_rules["period"]["manipulators"][1]["to"][1]["mouse_key"]["horizontal_wheel"]
        slash_value = nav_rules["slash"]["manipulators"][1]["to"][1]["mouse_key"]["horizontal_wheel"]
        self.assertEqual(period_value, -64)
        self.assertEqual(slash_value, 64)
        # Karabiner to.mouse_key convention: positive horizontal_wheel scrolls
        # left, negative scrolls right. Therefore Space + . scrolls right and
        # Space + / scrolls left; these labels must not be swapped later.
        semantic_direction = {period_value: "right", slash_value: "left"}
        self.assertEqual(semantic_direction, {-64: "right", 64: "left"})

    def test_tab_variable_key(self):
        rule = self.rules_by_description["tab -> open_app(tab if alone)"]
        manipulator = rule["manipulators"][0]
        self.assertEqual(manipulator["from"], {"key_code": "tab", "modifiers": {"optional": ["any"]}})
        self.assertEqual(manipulator["to_if_alone"], [{"key_code": "tab"}])
        self.assertEqual(manipulator["to"], [{"set_variable": {"name": "open_app", "value": 1}}])
        self.assertEqual(
            manipulator["to_after_key_up"],
            [{"set_variable": {"name": "open_app", "value": 0}}],
        )

    def test_window_management_sublayer(self):
        rule = self.rules_by_description['open_app sublayer "w"']
        toggle, *commands = rule["manipulators"]
        self.assertEqual(toggle["from"]["key_code"], "w")
        self.assertEqual(toggle["to"], [{"set_variable": {"name": "open_app_sublayer_w", "value": 1}}])
        self.assertEqual(
            toggle["to_after_key_up"],
            [{"set_variable": {"name": "open_app_sublayer_w", "value": 0}}],
        )
        self.assertIn(
            {"type": "variable_if", "name": "open_app", "value": 1},
            toggle["conditions"],
        )

        actual = {}
        for manipulator in commands:
            key = manipulator["from"]["key_code"]
            conditions = manipulator["conditions"]
            self.assertIn(
                {"type": "variable_if", "name": "open_app_sublayer_w", "value": 1},
                conditions,
            )
            self.assertIn(
                {"type": "variable_if", "name": "open_app", "value": 1},
                conditions,
            )
            self.assertEqual(len(manipulator["to"]), 1)
            actual[key] = manipulator["to"][0]["shell_command"]

        expected = {
            key: f"open -g 'hammerspoon://window?action={action}'"
            for key, action in EXPECTED_WINDOW_ACTIONS.items()
        }
        self.assertEqual(actual, expected)

    def test_releasing_tab_first_disables_window_actions(self):
        """Both the sublayer variable and parent open_app variable are required.

        If Tab is released before W, open_app becomes 0 while the sublayer
        variable can remain 1 until W is released; the parent check must stop
        the window action from firing.
        """
        tab_rule = self.rules_by_description["tab -> open_app(tab if alone)"]
        self.assertEqual(
            tab_rule["manipulators"][0]["to_after_key_up"],
            [{"set_variable": {"name": "open_app", "value": 0}}],
        )
        window_rule = self.rules_by_description['open_app sublayer "w"']
        _, *commands = window_rule["manipulators"]
        for manipulator in commands:
            conditions = manipulator["conditions"]
            self.assertIn(
                {"type": "variable_if", "name": "open_app_sublayer_w", "value": 1},
                conditions,
            )
            self.assertIn(
                {"type": "variable_if", "name": "open_app", "value": 1},
                conditions,
            )

    def test_direct_launchers_require_parent_variable(self):
        direct_rules = [
            rule
            for rule in self.rules
            if rule["description"].startswith("open_app + ")
        ]
        # Each configured direct launcher must require the parent Tab variable.
        for rule in direct_rules:
            for manipulator in rule["manipulators"]:
                conditions = manipulator["conditions"]
                self.assertIn(
                    {"type": "variable_if", "name": "open_app", "value": 1},
                    conditions,
                )

    def test_shell_commands_are_whitelisted_patterns(self):
        commands = []
        for rule in self.rules:
            for manipulator in rule["manipulators"]:
                for field in ("to", "to_after_key_up", "to_if_alone"):
                    for action in manipulator.get(field, []):
                        if "shell_command" in action:
                            commands.append(action["shell_command"])
        self.assertTrue(commands)
        for command in commands:
            self.assertTrue(
                any(pattern.match(command) for pattern in SAFE_SHELL_PATTERNS),
                f"unexpected shell command shape: {command!r}",
            )

    def test_no_credentials_paths_or_secret_patterns(self):
        # Generic secret / path checks only; real app and site lists are
        # intentionally present in the working configuration.
        self.assertNotIn("/Users/", self.raw_text)
        self.assertNotIn("~/.config", self.raw_text)
        self.assertNotIn("BEGIN " "PRIVATE KEY", self.raw_text)
        self.assertIsNone(re.search(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", self.raw_text))
        self.assertIsNone(re.search(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}", self.raw_text))
        self.assertIsNone(re.search(r"\b(?:gh[p|o]_|sk-[A-Za-z0-9]{16,}|AKIA[0-9A-Z]{16})", self.raw_text))


if __name__ == "__main__":
    unittest.main()

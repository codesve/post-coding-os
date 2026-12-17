import fs from "fs";
import { KarabinerRules } from "./types";
import {
  createVariableKeySubLayers,
  createSimultaneousLayer,
  app,
  open,
  createHyperKey,
  quit,
  window,
  hammerspoon,
} from "./utils";
import { createVariableKey } from "./utils";

// Hold Space and press a navigation key within this window to enter the navigation layer; also the maximum wait for the first trigger while holding a layer key.
const NAVIGATION_THRESHOLD_MS = 300;

// Pointer movement speed, aligned with the default Mouseless free mode speed (base_move_speed 5px/tick, about 300px/s at 60Hz).
// Karabiner sends value/128 HID counts every 20ms: 768 is about 300 counts/s; actual pixels also depend on system pointer tracking speed.
const MOUSE_MOVE_SPEED = 768;

const TERMINALS = [
  "com.superlogical.rex",
  "org.alacritty",
  "net.kovidgoyal.kitty",
  "com.googlecode.iterm2",
  "com.apple.Terminal",
  "io.appmakes.otty",
];

const rules: KarabinerRules[] = [
  createHyperKey(["f24"]),
  {
    description: "Caps Lock -> left_control(ESC + English if alone)",
    manipulators: [
      {
        from: { key_code: "caps_lock" },
        to: [{ key_code: "left_control" }],
        to_if_alone: [
          { key_code: "escape" },
          ...hammerspoon("switch-to-english").to,
        ],
        type: "basic",
      },
    ],
  },
  {
    description: "Right Command -> right_command(Chinese if alone)",
    manipulators: [
      {
        from: {
          key_code: "right_command",
          modifiers: { optional: ["any"] },
        },
        to: [{ key_code: "right_command" }],
        to_if_alone: hammerspoon("switch-to-chinese").to,
        type: "basic",
      },
    ],
  },
  {
    description: "Force English on Terminal Prefix",
    manipulators: [
      {
        type: "basic",
        from: {
          key_code: "a",
          modifiers: { mandatory: ["control"] },
        },
        to: [
          ...hammerspoon("switch-to-english").to,
          { key_code: "a", modifiers: ["left_control"] },
        ],
        conditions: [
          {
            type: "frontmost_application_if",
            bundle_identifiers: TERMINALS,
          },
        ],
      },
    ],
  },
  {
    description:
      "F13 -> English, F14 -> Chinese (via Vial Layer 3 + Hammerspoon)",
    manipulators: [
      {
        type: "basic",
        from: { key_code: "f13" },
        to: hammerspoon("switch-to-english").to,
      },
      {
        type: "basic",
        from: { key_code: "f14" },
        to: hammerspoon("switch-to-chinese").to,
      },
    ],
  },
  {
    description: "PC Application -> Fn(Small Keyboard)",
    manipulators: [
      {
        from: { key_code: "application" },
        to: [{ key_code: "fn" }],
        type: "basic",
      },
    ],
  },
  // Makes it easier to close multiple Chrome Profile windows; after closing, the pointer moves to the center of the new window.
  {
    description: "Cmd+Shift+W -> Hammerspoon Window Close",
    manipulators: [
      {
        from: {
          key_code: "w",
          modifiers: { mandatory: ["command", "shift"] },
        },
        to: window("close").to,
        type: "basic",
      },
    ],
  },
  ...createSimultaneousLayer(
    "spacebar",
    "navigation_mode",
    {
      h: { to: [{ key_code: "left_arrow" }], description: "Left Arrow" },
      j: { to: [{ key_code: "down_arrow" }], description: "Down Arrow" },
      k: { to: [{ key_code: "up_arrow" }], description: "Up Arrow" },
      l: { to: [{ key_code: "right_arrow" }], description: "Right Arrow" },
      // Pointer movement (mapped to fingers and hjkl: index finger down, middle finger up): Space + s / d / f / g
      s: {
        to: [{ mouse_key: { x: -MOUSE_MOVE_SPEED } }],
        description: "Mouse Left",
      },
      d: {
        to: [{ mouse_key: { y: -MOUSE_MOVE_SPEED } }],
        description: "Mouse Up",
      },
      f: {
        to: [{ mouse_key: { y: MOUSE_MOVE_SPEED } }],
        description: "Mouse Down",
      },
      g: {
        to: [{ mouse_key: { x: MOUSE_MOVE_SPEED } }],
        description: "Mouse Right",
      },
      // Mouse clicks: Space + v / c (b / w remain word movement)
      v: { to: [{ pointing_button: "button1" }], description: "Left Click" },
      c: { to: [{ pointing_button: "button2" }], description: "Right Click" },
      // Mouse scrolling (same as Mouseless free mode): Space + m / , / . / /
      m: {
        to: [{ mouse_key: { vertical_wheel: -64 } }],
        description: "Scroll Up",
      },
      comma: {
        to: [{ mouse_key: { vertical_wheel: 64 } }],
        description: "Scroll Down",
      },
      period: {
        to: [{ mouse_key: { horizontal_wheel: -64 } }],
        description: "Scroll Left",
      },
      slash: {
        to: [{ mouse_key: { horizontal_wheel: 64 } }],
        description: "Scroll Right",
      },
      u: {
        to: [{ key_code: "left_arrow", modifiers: ["left_command"] }],
        description: "Home (Line Start)",
      },
      p: {
        to: [{ key_code: "right_arrow", modifiers: ["left_command"] }],
        description: "End (Line End)",
      },
      i: { to: [{ key_code: "page_up" }], description: "Page Up" },
      o: { to: [{ key_code: "page_down" }], description: "Page Down" },
      b: {
        to: [{ key_code: "left_arrow", modifiers: ["left_option"] }],
        description: "Word Left",
      },
      w: {
        to: [{ key_code: "right_arrow", modifiers: ["left_option"] }],
        description: "Word Right",
      },
      delete_or_backspace: {
        to: [{ key_code: "delete_forward" }],
        description: "Forward Delete",
      },
    },
    NAVIGATION_THRESHOLD_MS,
  ),
  createVariableKey(["tab"], "open_app"),
  ...createVariableKeySubLayers("open_app", {
    a: app("Activity Monitor"),
    b: {
      // Browsers
      j: app("ego lite"),
      k: app("Safari"),
    },
    c: {
      // Chat
      j: app("Orca"),
      k: app("ChatGPT"),
      l: app("Gemini"),
      semicolon: app("Antigravity"),
      w: app("WeChat"),
      m: app("QQ"),
    },
    d: app("DBeaver"),
    e: {
      // Engineering/Dev
      b: app("Bruno"),
      h: app("Herd"),
      i: app("IntelliJ IDEA"),
      y: app("Android Studio"),
    },
    f: app("Finder"),
    // g: available
    h: {
      // Hammerspoon
      d: hammerspoon("toggle-dock"),
      r: hammerspoon("reload"),
      b: hammerspoon("copy-bundle-id"),
      v: hammerspoon("copy-app-name"),
      z: hammerspoon("toggle-lid-sleep"),
      l: hammerspoon("move-lark-windows"),
      k: hammerspoon("show-app-shortcuts"),
      slash: hammerspoon("toggle-cheatsheet"),
      p: hammerspoon("toggle-show-keypress"),
      c: hammerspoon("clean-keyboard"),
    },
    i: {
      // Apple
      p: app("Podcasts"),
      s: app("App Store"),
    },
    j: app("Google Chrome"),
    k: app("Telegram"),
    l: app("LarkSuite"),
    // m available
    n: {
      // Notes
      a: app("Anki"),
      f: app("Notion"),
      d: app("Microsoft OneNote"),
      o: app("Obsidian"),
      s: app("Notes"),
    },
    o: {
      // Others
      p: app("1Password"),
      d: app("Docker Desktop"),
      i: app("iPhone Mirroring"),
      k: app("Karabiner-Elements"),
      m: app("Mouseless"),
      t: app("TextEdit"),
      h: app("Hammerspoon"),
      l: app("Lark Helper (Iron)"),
    },
    p: app("Preview"),
    q: {
      // Quit
      k: quit("Karabiner-Elements"),
      l: quit("ReadAloud"),
      m: quit("Mouseless"),
      o: quit("Ollama"),
      t: quit("Snipaste"),
      u: quit("UURemote"),
    },
    r: app("Rex"),
    s: {
      // Sites
      g: open("https://github.com"),
      x: open("https://x.com"),
      r: open("https://reddit.com"),
      c: open("https://coinmarketcap.com/zh/"),
      d: open("https://www.baidu.com/s?wd=%E6%97%A5%E5%8E%86"),
      h: open("https://news.ycombinator.com"),
      y: open("https://youtube.com"),
    },
    t: app("kitty"),
    u: app("UURemote"),
    // v: VsCode before
    v: app("Otty"),
    w: {
      // Windows
      h: window("left-half"),
      l: window("right-half"),
      k: window("top-half"),
      j: window("bottom-half"),
      y: window("top-left"),
      u: window("top-right"),
      n: window("bottom-left"),
      m: window("bottom-right"),
      f: window("maximize"),
      g: window("toggle-fullscreen"),
      c: window("center"),
      r: window("restore"),
      comma: window("side-toggle"),
      period: window("next-display"),
      slash: window("previous-display"),
      i: window("display-1"),
      o: window("display-2"),
      p: window("display-3"),
      right_arrow: window("wider"),
      left_arrow: window("narrower"),
      down_arrow: window("taller"),
      up_arrow: window("shorter"),
    },
    x: {
      // eXtract/Capture
      l: app("ReadAloud"),
      t: app("Snipaste"),
    },
    // y: available
    z: {
      b: app("哔哩哔哩"),
      m: app("QQMusic"),
      t: app("TencentMeeting"),
    },
    quote: app("System Settings"),
  }),
];

fs.writeFileSync(
  "karabiner.json",
  JSON.stringify(
    {
      global: {
        ask_for_confirmation_before_quitting: true,
        check_for_updates_on_startup: true,
        show_in_menu_bar: false,
        show_profile_name_in_menu_bar: false,
        unsafe_ui: false,
      },
      profiles: [
        {
          name: "Default",
          selected: true,
          complex_modifications: {
            rules,
          },
          fn_function_keys: [
            {
              from: { key_code: "f4" },
              to: [{ apple_vendor_keyboard_key_code: "launchpad" }],
            },
            {
              from: { key_code: "f5" },
              to: [{ apple_vendor_top_case_key_code: "illumination_down" }],
            },
            {
              from: { key_code: "f6" },
              to: [{ apple_vendor_top_case_key_code: "illumination_up" }],
            },
          ],
          devices: [],
          virtual_hid_keyboard: { keyboard_type_v2: "ansi" },
        },
        {
          name: "Clean",
          selected: false,
          complex_modifications: {
            rules: [
              {
                description: "Block Fn key in Clean profile",
                manipulators: [
                  {
                    from: {
                      key_code: "fn",
                      modifiers: { optional: ["any"] },
                    },
                    to: [{ key_code: "vk_none" }],
                    type: "basic",
                  },
                ],
              },
            ],
          },
          fn_function_keys: [],
          devices: [],
          virtual_hid_keyboard: { keyboard_type_v2: "ansi" },
        },
      ],
    },
    null,
    2,
  ),
);

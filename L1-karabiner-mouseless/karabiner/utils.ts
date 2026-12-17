/**
 * Small TypeScript DSL helpers that generate Karabiner-Elements rules.
 *
 * Adapted from mxstbr/karabiner (https://github.com/mxstbr/karabiner),
 * Copyright (c) 2022 Maximilian Stoiber, MIT License.
 * See LICENSE.md in this directory for the full license and modifications.
 *
 * Local changes:
 * - replace upstream's fixed Hyper sublayers with generic variable-key
 *   sublayers and add createSimultaneousLayer() (hold-trigger threshold)
 * - add quit() (AppleScript) and hammerspoon() helpers
 * - route window() and app() through Hammerspoon URL schemes; upstream
 *   window() used the Raycast scheme and app() used `open -a`
 */

import type { KeyCode, KarabinerRules, Manipulator, To } from "./types";

export const HYPER_MODIFIERS = [
  "left_shift",
  "left_command",
  "left_control",
  "left_option",
] as const;

/**
 * Custom way to describe a command inside a layer.
 */
export interface LayerCommand {
  to: To[];
  description?: string;
}

export type VariableKeySublayer = {
  // The ? makes every key code optional; only used keys need an entry.
  [key_code in KeyCode]?: LayerCommand;
};

type AnySublayer = VariableKeySublayer | LayerCommand;

/**
 * Create a sublayer that is active while the variable key and a sublayer key
 * are held. For example, holding Tab and then W exposes the window actions.
 *
 * Only one sublayer can be active at a time; this lets a layer contain both
 * direct commands and nested key chords.
 */
export function createVariableKeySubLayer(
  variable_name: string,
  sublayer_key: KeyCode,
  commands: VariableKeySublayer,
  allSubLayerVariables: string[]
): Manipulator[] {
  const subLayerVariableName = generateSubLayerVariableName(
    variable_name,
    sublayer_key
  );

  return [
    // While the sublayer key is held (and the parent variable key is held),
    // set the sublayer variable to 1; clear it on key up.
    {
      description: `Toggle ${variable_name} + ${sublayer_key}`,
      type: "basic",
      from: {
        key_code: sublayer_key,
        modifiers: {
          optional: ["any"],
        },
      },
      to_after_key_up: [
        {
          set_variable: {
            name: subLayerVariableName,
            // Default variable value is 0, so checking "value: 1" works from startup.
            value: 0,
          },
        },
      ],
      to: [
        {
          set_variable: {
            name: subLayerVariableName,
            value: 1,
          },
        },
      ],
      conditions: [
        // Only enter this sublayer when no other sublayer is active.
        ...allSubLayerVariables
          .filter(
            (subLayerVariable) => subLayerVariable !== subLayerVariableName
          )
          .map((subLayerVariable) => ({
            type: "variable_if" as const,
            name: subLayerVariable,
            value: 0,
          })),
        {
          type: "variable_if",
          name: variable_name,
          value: 1,
        },
      ],
    },
    // Commands available while this sublayer variable is active.
    ...(Object.keys(commands) as KeyCode[]).map(
      (command_key): Manipulator => ({
        ...commands[command_key]!,
        type: "basic" as const,
        from: {
          key_code: command_key,
          modifiers: {
            optional: ["any"],
          },
        },
        conditions: [
          {
            type: "variable_if",
            name: subLayerVariableName,
            value: 1,
          },
          // Also require the parent variable key: releasing Tab first must
          // disable the sublayer even while its sublayer key is still held.
          {
            type: "variable_if",
            name: variable_name,
            value: 1,
          },
        ],
      })
    ),
  ];
}

/**
 * Create all variable-key sublayers. A sublayer entry can be either a nested
 * map of commands (e.g. Tab + W + H) or a single LayerCommand (e.g. Tab + A).
 */
export function createVariableKeySubLayers(
  variable_name: string,
  subLayers: {
    [key_code in KeyCode]?: AnySublayer;
  }
): KarabinerRules[] {
  const entries = Object.entries(subLayers) as [
    KeyCode,
    AnySublayer,
  ][];
  const allSubLayerVariables = entries.map(([sublayer_key]) =>
    generateSubLayerVariableName(variable_name, sublayer_key)
  );

  return entries.map(([key, value]) =>
    "to" in value
      ? {
          description: `${variable_name} + ${key}`,
          manipulators: [
            {
              ...value,
              type: "basic" as const,
              from: {
                key_code: key,
                modifiers: {
                  optional: ["any"],
                },
              },
              conditions: [
                {
                  type: "variable_if",
                  name: variable_name,
                  value: 1,
                },
                ...allSubLayerVariables.map((subLayerVariable) => ({
                  type: "variable_if" as const,
                  name: subLayerVariable,
                  value: 0,
                })),
              ],
            },
          ],
        }
      : {
          description: `${variable_name} sublayer "${key}"`,
          manipulators: createVariableKeySubLayer(
            variable_name,
            key,
            value,
            allSubLayerVariables
          ),
        }
  );
}

function generateSubLayerVariableName(variable_name: string, key: KeyCode) {
  return `${variable_name}_sublayer_${key}`;
}

/**
 * Open a URL, file or other argument with macOS `open`.
 * Use app() when you want app launching to go through Hammerspoon.
 */
export function open(...what: string[]): LayerCommand {
  return {
    to: what.map((w) => ({
      shell_command: `open ${w}`,
    })),
    description: `Open ${what.join(" & ")}`,
  };
}

/**
 * Local addition (not part of upstream mxstbr/karabiner): quit an application
 * by its display name via AppleScript.
 */
export function quit(name: string): LayerCommand {
  return {
    to: [
      {
        shell_command: `osascript -e 'quit app "${name}"'`,
      },
    ],
    description: `Quit ${name}`,
  };
}

/**
 * Local addition: trigger a Hammerspoon URL-scheme action, e.g.
 * hammerspoon("reload").
 */
export function hammerspoon(action: string): LayerCommand {
  return {
    to: [
      {
        shell_command: `open -g 'hammerspoon://${action}'`,
      },
    ],
    description: `Hammerspoon: ${action}`,
  };
}

/**
 * Manage window sizing through Hammerspoon's URL scheme.
 * Replaces the upstream Raycast URL scheme; window geometry lives in L2.
 */
export function window(action: string): LayerCommand {
  return {
    to: [
      {
        shell_command: `open -g 'hammerspoon://window?action=${action}'`,
      },
    ],
    description: `Window: ${action}`,
  };
}

/**
 * Launch an app through Hammerspoon's URL scheme instead of upstream's
 * `open -a`, so app-specific policy (for example input source selection) can
 * stay in L2.
 */
export function app(name: string): LayerCommand {
  return {
    to: [
      {
        shell_command: `open -g 'hammerspoon://app?name=${encodeURIComponent(
          name
        )}'`,
      },
    ],
    description: `Open ${name}`,
  };
}

/**
 * SpaceFN-style layer: hold trigger, then press a layer key within
 * threshold_ms to enter the layer. The layer stays active until trigger is
 * released. strict_inverse key-up order keeps fast typing from triggering it.
 */
export function createSimultaneousLayer(
  trigger: KeyCode,
  variable_name: string,
  commands: { [key_code in KeyCode]?: LayerCommand },
  threshold_ms: number
): KarabinerRules[] {
  return (Object.keys(commands) as KeyCode[]).map((key_code) => {
    const command = commands[key_code]!;
    return {
      description: `${variable_name} + ${key_code}`,
      manipulators: [
        // Layer is already active: map the key directly.
        {
          ...command,
          type: "basic",
          from: { key_code, modifiers: { optional: ["any"] } },
          conditions: [{ type: "variable_if", name: variable_name, value: 1 }],
        },
        // Enter the layer: trigger and key are pressed together within the threshold.
        {
          description: command.description,
          type: "basic",
          from: {
            simultaneous: [{ key_code: trigger }, { key_code }],
            simultaneous_options: {
              key_down_order: "strict",
              key_up_order: "strict_inverse",
              to_after_key_up: [
                { set_variable: { name: variable_name, value: 0 } },
              ],
            },
            modifiers: { optional: ["any"] },
          },
          parameters: {
            "basic.simultaneous_threshold_milliseconds": threshold_ms,
          },
          to: [
            { set_variable: { name: variable_name, value: 1 } },
            ...command.to,
          ],
        },
      ],
    };
  });
}

/**
 * Map one key (or a key chord) to a Karabiner variable while it is held.
 * A single key still produces its normal key press when pressed alone.
 */
export function createVariableKey(
  key_code: KeyCode[],
  variable_name: string
): KarabinerRules {
  const rules: KarabinerRules = {
    description: `${key_code} -> ${variable_name}${
      key_code.length === 1 ? `(${key_code[0]} if alone)` : ""
    }`,
    manipulators: [
      {
        description: `${key_code} -> ${variable_name}`,
        from: {
          modifiers: {
            optional: ["any"],
          },
        },
        to: [
          {
            set_variable: {
              name: variable_name,
              value: 1,
            },
          },
        ],
        to_after_key_up: [
          {
            set_variable: {
              name: variable_name,
              value: 0,
            },
          },
        ],
        type: "basic",
      },
    ],
  };

  if (key_code.length === 1) {
    rules.manipulators![0].from.key_code = key_code[0];
    rules.manipulators![0].to_if_alone = [{ key_code: key_code[0] }];
  } else {
    rules.manipulators![0].from.simultaneous = key_code.map((key) => ({
      key_code: key,
    }));
  }

  return rules;
}

/**
 * Turn a key (or chord) into a Hyper key: Shift + Control + Option + Command.
 */
export function createHyperKey(key_code: KeyCode[]): KarabinerRules {
  const rules: KarabinerRules = {
    description: `${key_code} -> Hyper${
      key_code.length === 1 ? `(${key_code[0]} if alone)` : ""
    }`,
    manipulators: [
      {
        from: {
          modifiers: {
            optional: ["any"],
          },
        },
        to: [
          {
            key_code: HYPER_MODIFIERS[0],
            modifiers: [...HYPER_MODIFIERS.slice(1)],
          },
        ],
        type: "basic",
      },
    ],
  };

  if (key_code.length === 1) {
    rules.manipulators![0].from.key_code = key_code[0];
    rules.manipulators![0].to_if_alone = [{ key_code: key_code[0] }];
  } else {
    rules.manipulators![0].from.simultaneous = key_code.map((key) => ({
      key_code: key,
    }));
  }

  return rules;
}

/**
 * Small self-test for the DSL helpers exported by utils.ts. rules.ts also
 * calls these helpers directly; this test verifies their generated shapes
 * with isolated synthetic inputs.
 */
import assert from "node:assert/strict";
import {
  app,
  createHyperKey,
  createSimultaneousLayer,
  createVariableKey,
  createVariableKeySubLayers,
  hammerspoon,
  open,
  quit,
  window,
} from "../utils";

const hyper = createHyperKey(["f24"]);
assert.equal(hyper.manipulators?.[0].from.key_code, "f24");
assert.deepEqual(hyper.manipulators?.[0].to_if_alone, [{ key_code: "f24" }]);
assert.equal(hyper.manipulators?.[0].to?.[0].key_code, "left_shift");

const chordHyper = createHyperKey(["right_command", "left_control"]);
assert.deepEqual(chordHyper.manipulators?.[0].from.simultaneous, [
  { key_code: "right_command" },
  { key_code: "left_control" },
]);

const variableKey = createVariableKey(["tab"], "demo_layer");
assert.equal(variableKey.manipulators?.[0].from.key_code, "tab");
assert.deepEqual(variableKey.manipulators?.[0].to_if_alone, [
  { key_code: "tab" },
]);

assert.equal(
  window("left-half").to[0].shell_command,
  "open -g 'hammerspoon://window?action=left-half'"
);
assert.equal(
  hammerspoon("reload").to[0].shell_command,
  "open -g 'hammerspoon://reload'"
);
assert.equal(
  app("Sample App").to[0].shell_command,
  "open -g 'hammerspoon://app?name=Sample%20App'"
);
assert.equal(open("https://example.com").to[0].shell_command, "open https://example.com");
assert.equal(
  quit("Demo").to[0].shell_command,
  `osascript -e 'quit app "Demo"'`
);

const layer = createSimultaneousLayer(
  "spacebar",
  "demo_nav",
  {
    h: { to: [{ key_code: "left_arrow" }], description: "Left" },
    v: { to: [{ pointing_button: "button1" }], description: "Click" },
  },
  250
);
assert.equal(layer.length, 2);
for (const rule of layer) {
  const entry = rule.manipulators?.[1];
  assert.equal(
    entry?.parameters?.["basic.simultaneous_threshold_milliseconds"],
    250
  );
  assert.equal(entry?.from.simultaneous?.[0].key_code, "spacebar");
}

const subLayers = createVariableKeySubLayers("demo_layer", {
  a: { to: [{ shell_command: "echo a" }] },
  w: {
    h: { to: [{ shell_command: "echo wh" }] },
  },
});
assert.equal(subLayers.length, 2);
assert.equal(subLayers[0].manipulators?.length, 1);
assert.equal(subLayers[1].manipulators?.length, 2);
assert.equal(
  subLayers[1].manipulators?.[0].to_after_key_up?.[0].set_variable?.name,
  "demo_layer_sublayer_w"
);
assert.deepEqual(subLayers[1].manipulators?.[1].conditions, [
  { type: "variable_if", name: "demo_layer_sublayer_w", value: 1 },
  { type: "variable_if", name: "demo_layer", value: 1 },
]);

console.log("utils self-test passed");

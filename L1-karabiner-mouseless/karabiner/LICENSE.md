# License and attribution

The Karabiner TypeScript DSL in this directory is based on
[mxstbr/karabiner](https://github.com/mxstbr/karabiner) by Max Stoiber, used
under the MIT License. The upstream copyright notice and permission text are
reproduced below.

## Upstream license

MIT License

Copyright (c) 2022 Maximilian Stoiber

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Modifications

Copyright (c) 2026 codesve

The files in this directory are a modified version of the upstream approach,
archived as part of the L1 layer:

- `rules.ts` is adapted from the author's local Karabiner rules, with comments
  translated to English and selected entries removed. It retains the author's
  real application and site mappings.
- Replaced the upstream fixed Hyper sublayers with generic variable-key
  sublayers (`createVariableKeySubLayer()` / `createVariableKeySubLayers()`)
  and added `createSimultaneousLayer()` (hold-trigger layer with a 300ms
  threshold), plus local `createHyperKey()` and `createVariableKey()` helpers.
- Kept the upstream `open()` helper; added `quit()` (AppleScript) and
  `hammerspoon()` helpers. Changed `window()` from the upstream Raycast URL
  scheme to `hammerspoon://window?action=...`, and routed `app()` launches
  through `hammerspoon://app?name=...` instead of upstream `open -a`.
- Added `verify.sh`, `verify` scripts and tests for structure, mapping
  behavior, generator/committed-config consistency, YAML/JSON parsing, image
  dimensions and generic secret/path checks.
- Mouseless and Vimium C files in the sibling directories are generic
  configuration samples with placeholder values.

These modifications are released under the same MIT License.

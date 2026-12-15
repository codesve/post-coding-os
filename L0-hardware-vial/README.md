# L0 · Corne v4 and Vial

[← Part 0 · The seven-layer map](../README.md)

My 46-key Corne v4 had no dedicated number row. To type a digit, I held the left thumb layer key. To type the symbol above that digit, I used the right one. The same ten fingers could stay in place while the keyboard changed underneath them.

![Four Vial layers for the 46-key Corne v4](keymap-4layers.png)

[Open the full-size map](keymap-4layers.png) · 3200 × 1800

## Reading the four layers

The numbers below refer to layers inside the keyboard. All four belong to L0 of the wider setup. Each heading links to the original Vial screenshot. Blank keys and triangle markers are shown as captured.

### [0 · Base](images/layer-0-base.png)

Split QWERTY, with Ctrl and Alt on the inside edges. The left thumb cluster reads `LGui`, `Fn1 (Fn3)`, `Space` from left to right. The right reads `Enter`, `Fn2 (Fn3)`, `RGui`. Escape sits just to the right of the slash key.

### [1 · Numbers and Vim navigation](images/layer-1-num-nav.png)

Fn1 puts 1 through 0 across the top letter row. H, J, K and L send left, down, up and right. That gives me Vim-style movement in any text field that accepts arrow keys.

### [2 · Coding symbols](images/layer-2-symbols.png)

Fn2 applies Left Shift (`LSft`) to the digits. The right hand gets two matching rows of punctuation. For example, the K position types an opening bracket and the key directly below it types an opening brace.

```text
Top row         ! @ # $ %    ^ & * ( )
Right home row               - = [ ] \ `
Right lower row              _ + { } | ~
```

### [3 · RGB and bootloader](images/layer-3-rgb.png)

The top-left key enters the bootloader. The next row has RGB toggle, hue up, saturation up and brightness up. The bottom row cycles RGB mode and lowers hue, saturation and brightness.

## Why I went back to the MacBook keyboard

When I typed code all day, reaching for braces was a problem worth solving in firmware. Now agents write most of the code. I spend more time describing what I want, switching between sessions and checking the result. I still need shortcuts for that work, but I rarely need a dedicated layer for braces.

For over three months, my daily setup has been the built-in MacBook keyboard with Karabiner-Elements, Hammerspoon and Rex. The idea I kept from the Corne is simple. Put the actions I repeat under the fingers that are already there.

**Archive status.** All four original screenshots are here. I'll add a fresh `.vil` export from the physical keyboard once I've checked it against these screenshots.

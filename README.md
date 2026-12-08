# Key Lookup for Omarchy

Ever wondered what a key combo does, without wanting to find out the hard way?
Key Lookup opens a panel where **pressing a combo shows what it's bound to
instead of running it**. You can also type to search your bindings by name,
and run the one you want with Enter.

![Key Lookup](preview.png)

- **Press a combo** with Super, Ctrl or Alt: the panel shows what it does, plus
  the same key with every other modifier.
- **Type** to search bindings by name or by key. Plain letters aren't bindings,
  so typing is safe. Backspace edits the search.
- **↑ / ↓** moves the highlight; hovering with the mouse does too.
- **Enter** (or a click) runs the highlighted binding, the same way Omarchy's
  keybindings menu (Super+K) runs it.
- **Esc** closes it without running anything.

Nothing runs until you press Enter.

## Install

```bash
omarchy plugin add https://github.com/keithven/omarchy-key-lookup.git --enable
```

Then add a shortcut to open it. Super+K is the natural home, since that's
where Omarchy keeps its own keybindings list; this moves that list to
Super+Shift+K. In `~/.config/hypr/bindings.lua`:

```lua
o.rebind("SUPER + K", "Key lookup", { panel = "io.github.keithven.key-lookup" })
o.bind("SUPER + SHIFT + K", "Keybindings", { menu = "learn.keybindings" })
```

`o.rebind` replaces Omarchy's Super+K binding; the second line keeps the
built-in list one key away. Prefer to leave Super+K alone? Any free combo
works with `o.bind` instead. You can also open it from a terminal or script:

```bash
omarchy-shell shell summon io.github.keithven.key-lookup
```

## Remove

```bash
omarchy plugin remove io.github.keithven.key-lookup
```

and delete the lines you added to `bindings.lua` (Super+K then goes back to
Omarchy's keybindings list).

## Dependencies

None beyond Omarchy itself: it uses `hyprctl`, `jq`, `xkbcli` (part of
libxkbcommon, which Hyprland depends on), `python3`, and Omarchy's own
`omarchy-menu-keybindings` and `omarchy-shell`. Needs the Omarchy shell with
Hyprland's Lua config (Omarchy Quattro).

## How it works

- While the panel is open your normal shortcuts are paused, so a combo is
  shown instead of run. The plugin does this by registering a Hyprland
  *submap* (named `io.github.keithven.key-lookup`) whose only binding is Esc,
  and switching to it. It's registered at runtime with `hyprctl eval` each
  time the panel opens, so nothing is written to your config.
- Closing the panel any way at all switches back to the submap you were in
  before, but only if Key Lookup's is still the active one. Switching in and
  out run one after the other, so even opening and instantly closing the
  panel can't leave your shortcuts paused. Esc is a real Hyprland binding in
  that submap that drops straight back to your normal shortcuts first, so it
  still gets you out even if the shell itself were to crash. The submap is
  registered once and left in place; nothing is ever unbound.
- `keylookup-data` reads `hyprctl binds`, matches each binding to a physical
  key through your active keyboard layout, and pairs it with how
  `omarchy-menu-keybindings` runs it. That's what Enter uses.
- A few bindings can't be run from a menu (for example copy and paste, which
  need to go to the window you were in). For those the panel tells you to
  press the keys themselves.

## License

MIT

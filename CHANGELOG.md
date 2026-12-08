# Changelog

## 1.0.1

- Opening and closing the panel can no longer leave your shortcuts paused:
  switching into and out of the lookup submap now happen one after the
  other, so a quick open-then-close always finishes entering first.
- Closing goes back to the submap you were in before (not always the
  default), and only while Key Lookup's submap is still the active one.
- The submap is namespaced (`io.github.keithven.key-lookup`).
- The submap is registered once and never unbound (unbinding a key inside a
  submap also strips it from every other submap). Escape goes straight back
  to the default submap inside Hyprland, then returns you to the submap you
  were in and closes the panel.
- The panel stays loaded (`keepLoaded`), so a switch in progress is never cut
  off by the panel unloading; if it is unloaded anyway (plugin switched off,
  shell restart), it switches back on the way out.
- README: recommends Super+K, moving Omarchy's keybindings list to
  Super+Shift+K.

## 1.0.0

- First release: look up any key combo without running it, search bindings
  by name, move with ↑/↓ and press Enter to run one.

# Changelog

## 1.0.2

- Leaving the submap reads the previous submap that entering saved, under
  the same lock, so unloading the panel mid-entry still returns you to the
  right place.
- Lock and state files live only in the session's private runtime directory
  (`XDG_RUNTIME_DIR`, which must be owned by you with mode 700); there is no
  fallback to a shared temporary directory, links at those paths are
  refused, and the state file is replaced atomically rather than written
  through.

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

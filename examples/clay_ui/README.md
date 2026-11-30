# Clay UI

Build a Clay menu that pauses simulation and captures gameplay input while remaining interactive.

<img src="../../docs/screenshots/clay-ui.png" alt="A pause menu with a focused Resume button and a master volume slider" width="720">

**Controls:** Mouse or Up/Down/Tab navigates; Enter selects; Left/Right adjusts volume. Escape toggles the menu. Gamepad D-pad, A, and B also work. A/D moves when resumed; F11 toggles borderless fullscreen.

**Try editing:** [main.odin](main.odin): layout, focus, input capture, and audio volume. [input/default.input.json](input/default.input.json): UI actions.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/clay_ui -o:none -linker:msvc -collection:rune=rune "-out:build/clay_ui$exe"
```

[All examples](../README.md)

Controller: Left stick moves the player when the menu has released gameplay input. Stick/D-pad navigates menus; A accepts and B cancels. Hold Start for one second to exit. Button names use Xbox layout.

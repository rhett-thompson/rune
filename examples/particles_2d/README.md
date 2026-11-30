# Particles 2D

Compare continuous emitters with a burst triggered from Odin.

<img src="../../docs/screenshots/particles-2d.png" alt="A gold fountain, a column of smoke, and a cyan particle burst" width="720">

**Controls:** Space emits a burst; E toggles the fountain and smoke; C clears live particles; F3 toggles gizmos.

**Try editing:** [scenes/main.scene.json](scenes/main.scene.json): rates, lifetime, velocity, colors, and blending. [assets/soft.png](assets/soft.png): smoke texture. [main.odin](main.odin): burst and toggle controls.

Run from the repository root on Windows:

```powershell
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin run examples/particles_2d -o:none -linker:msvc -collection:rune=rune "-out:build/particles_2d$exe"
```

[All examples](../README.md)

Controller: A emits a burst, X toggles the emitter, B clears particles. Hold Start for one second to exit. Button names use Xbox layout.

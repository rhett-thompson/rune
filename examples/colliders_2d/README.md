# 2D collider playground

A small scene demonstrating a capsule player, a horizontal capsule platform,
a capsule sensor, and independently offset box/circle colliders. Green outlines
show collision geometry; white crosses mark entity origins.

<img src="../../docs/screenshots/colliders-2d.png" alt="Green debug outlines around a capsule player, horizontal capsule platform, offset circle, and gold sensor" width="720">

```powershell
odin build examples/colliders_2d -o:none -linker:msvc -collection:rune=rune -out:build/colliders_2d.exe
./build/colliders_2d.exe
```

On Linux, omit `.exe` from both paths and `-linker:msvc` from the build command.
Move with **A/D** and jump with **Space**.
The orange ray checks solid colliders; entering the gold sensor increments the
counter. Gameplay is ordinary Odin code in `main.odin`.

The player's transform is at its feet, while its capsule has an offset of
`[0, -32]`. Its visible body consists of simple child shapes. This makes it easy
to see what moves when editing only collision geometry.

Open the console with backtick, or use `.\tools\console.bat` with an opt-in inbox:

```text
pause
inspect player CapsuleCollider2D
set player CapsuleCollider2D.offset [20,-32]
set player CapsuleCollider2D.axis "horizontal"
step 1
reload
resume
```

Runtime edits rebuild the native body and refresh its gizmo without saving the
scene. Edit `scenes/main.scene.json` to persist changes.

See [physics authoring and queries](../../docs/physics.md).

Controller: D-pad left/right moves; A jumps. Hold Start for one second to exit. Button names use Xbox layout.

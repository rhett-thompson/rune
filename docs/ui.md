# Clay UI

`rune:ui` is an optional Odin API over Clay layout and raylib drawing. It supplies
panels, text, buttons, sliders, images, keyboard/gamepad focus, and pointer
capture. UI is currently defined in Odin. Scene/project JSON remains the game
data format; there is no separate UI JSON format yet.

Clay v0.14 is vendored with matching Odin bindings and native libraries. No new
collection flag or install step is needed. See the [source pin and license
information](../third_party/clay/README.rune.md). Windows AMD64 is validated.
Programs that do not import `rune:ui` do not link Clay.

## Example

From the repository root:

```powershell
# Windows PowerShell; on Linux omit .exe and -linker:msvc, and use ./build/...
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin build examples/clay_ui -o:none -linker:msvc -collection:rune=rune "-out:build/clay_ui$exe"
& "./build/clay_ui$exe"
```

The demo starts paused. Resume starts the moving orb; A/D moves it horizontally.
Escape or gamepad B opens/closes the menu. Use mouse clicks/drags, Up/Down or
Tab, and Enter. Gamepad D-pad navigates/adjusts and A selects. Left/Right changes
the focused slider in discrete steps. The volume slider controls Rune's master
audio bus; the demo itself has no soundtrack. Resize the window to see Clay
reflow and center the menu. F11 toggles borderless fullscreen. The example uses
a 1280x720 logical window with DPI support enabled; see [display settings](display.md).

## Lifecycle

Keep a `ui.Context` at a stable address for its lifetime. Initialize it after
raylib creates the window, and destroy it in the owning system's shutdown
callback. Do not copy an initialized context. It owns the Clay arena and frame
scratch; it borrows the selected raylib font and any textures.

Rune systems now have a `ui_update` callback. Scene loops call it every rendered
frame after input/console sampling and scene reload, before simulation. It runs
while either game pause or developer-console pause is active. Build and evaluate
UI here, then draw the completed commands in `draw_ui`. Use
`game.frame_delta_time` for UI timing; it is capped at 0.1 seconds and continues
while paused. `game.delta_time` is simulation time and can be zero or the fixed
step interval during console stepping.

```odin
interface: ui.Context // Stable storage; do not return an initialized copy.
menu_open: bool

start :: proc(game: ^rune.Engine, world: ^ecs.World) {
    assert(ui.init(&interface)) // Borrows raylib's default font.
}

ui_update :: proc(game: ^rune.Engine, world: ^ecs.World) {
    controls := ui.read_input(&interface, rune.input_state(game), game.frame_delta_time)
    controls.blocked = controls.blocked || console.is_open(rune.developer_console(game))
    if menu_open || controls.blocked {input.capture(rune.input_state(game))}

    size := [2]f32{f32(rl.GetScreenWidth()), f32(rl.GetScreenHeight())}
    if !ui.begin(&interface, size, controls, game.frame_delta_time) {return}
    resume_requested := false
    ui.panel(&interface, "screen", {
        layout = {
            sizing = {width = ui.grow({}), height = ui.grow({})},
            padding = ui.padding(24),
            childAlignment = {x = .Center, y = .Center},
        },
    })
    if menu_open {
        ui.panel(&interface, "menu", {
            layout = {
                sizing = {width = ui.grow({max = 420}), height = ui.fit({})},
                layoutDirection = .TopToBottom,
                padding = ui.padding(24), childGap = 16,
            },
            backgroundColor = {20, 29, 44, 255},
            cornerRadius = ui.corners(8),
        })
        ui.label(&interface, "Paused", interface.style.text, 32)
        resume_requested = ui.button(&interface, "resume", "Resume")
        ui.end_panel(&interface)
    }
    ui.end_panel(&interface)
    if !ui.finish(&interface) {
        console.error(rune.developer_console(game), ui.last_error(&interface))
        return
    }
    if resume_requested {menu_open = false}
    rune.set_paused(game, menu_open)
}

draw_ui :: proc(game: ^rune.Engine, world: ^ecs.World) {
    ui.draw(&interface)
}

shutdown :: proc(game: ^rune.Engine, world: ^ecs.World) {
    ui.destroy(&interface)
}
```

Register these callbacks in the matching `rune.System` fields, including
`draw_ui`, to keep menus at native resolution when the game uses a scaled 2D
canvas. The complete example also handles
opening/closing the menu and captures input on the closing frame so the same
click/key does not reach gameplay. Apply scene changes after `ui.finish`, since
scene shutdown may destroy the UI context.

`rune.set_paused(game, bool)` controls game pause independently of developer
pause. `rune.is_paused` and console `status.paused` report either pause source.
Closing a menu leaves developer pause intact; console `resume` clears developer
pause and leaves game pause intact. Console `step` works under either pause
source. Physics, gameplay updates, cameras, animations and particles stop while
paused. Rendering, UI updates, hot reload, and audio servicing continue; pausing
does not automatically mute or pause audio.

The low-level callback overload of `rune.run` does not dispatch registered
systems. For a custom raylib loop, explicitly run UI layout every frame outside
the simulation pause condition, then call `ui.draw` during drawing.

## Controls and input ownership

| API | Behavior |
| --- | --- |
| `ui.panel(ctx, id, declaration)` / `ui.end_panel(ctx)` | Open/close a Clay layout element. Balance every pair. |
| `ui.scroll_panel(ctx, id, declaration, horizontal = false, vertical = true)` | Open a clipped viewport with automatic draggable scrollbars; close with `end_panel`. |
| `ui.label(ctx, text, color, size = 0)` | Wrapped text; zero size uses the context style. |
| `ui.button(ctx, id, text, enabled = true, icon = {}, icon_size = {}, icon_above = false)` | True on pointer release inside the pressed button or focused accept. Can display a borrowed texture. |
| `ui.dropdown(ctx, id, &state, &selected, options, enabled = true, height = 240, icons = nil, icon_size = {}, align_left = false)` | Floating, scrollable option picker with optional icons. Returns true when the zero-based selection changes. |
| `ui.slider(ctx, id, &value, min, max, step = 0.05, enabled = true)` | A bar slider; returns true when value changes. Left/right uses `step`; pointer dragging is continuous. Focus, hover, and dragging brighten the fill and outline, including at minimum and maximum values. |
| `ui.text_input(ctx, id, &field, enabled = true)` | Single-line UTF-8 field; returns `changed`, `committed`, and `canceled`. Click or focused accept activates editing. |
| `ui.text_area(ctx, id, &area, enabled = true, height = 160, wrap = false)` | Multiline UTF-8 editing with optional word wrap. Enter inserts a newline, Ctrl+Enter commits, and Escape cancels. |
| `ui.image(ctx, id, texture, size, tint)` | A borrowed texture stretched to a rectangle. |
| `ui.focused(ctx, id)` / `ui.reset_focus(ctx)` | Inspect focus or reset it to the first enabled control on the next build. |
| `ui.focus_widget(ctx, id)` | Request focus during a build and reveal the widget in its scroll panels. |
| `ui.bounds(ctx, id)` | Bounds and a found flag from the last completed layout, for tools/tests. |

Use stable, unique IDs across panels and controls. Focus follows enabled controls
in declaration order and wraps. Pointer motion/clicks can take focus; a stationary
pointer does not override keyboard focus. Disabled controls cannot activate and
are skipped in navigation. A press captures its widget until release; releasing
outside a button cancels its activation. Sliders keep dragging outside their
bounds and clamp to their range.

Call `ui.focus_widget(ctx, id)` between `ui.begin` and `ui.finish` to route
custom navigation to a widget. Blocked input leaves focus where it is. At
`ui.finish`, Rune checks that the target was declared and enabled. If the target
is absent or disabled, focus falls back to the first enabled widget.

Pass a texture and positive `icon_size` in UI pixels to draw an image within the
button. Leave `text` empty for an image-only button. The image sits beside the
label by default. Set `icon_above = true` to stack them and set `ctx.style.height`
to fit the image, label, gap, and padding. The button's ID owns focus and pointer
activation across the full control, including its image. Keep the borrowed
texture valid through `ui.draw`, as with `ui.image`.

`ui.Dropdown` is caller-owned interaction state; initialize it to `{}` and keep
the selected `int` and `[]string` options in application storage. The control
borrows options only during layout. A valid selection displays its option; an
invalid index displays "Select..." until a choice is committed. Empty or disabled
pickers cannot open and leave the selected value untouched.

Pass `icons` as a slice of textures indexed alongside `options` and set
`icon_size` in UI pixels. The selected icon appears beside the trigger label,
and other icons appear beside their option labels in the popup. Options with
missing or zero texture handles display text alone. Each icon shares focus and
pointer activation with its button. Keep the textures valid through `ui.draw`.
Set `align_left = true` to left-align the trigger and option contents. With an
icon slice, the trigger and rows share icon and label columns. Entries without
an image reserve the same icon space.

Click or focused accept opens a floating list anchored to the trigger. The list
matches its width, opens above when space below is limited, and has a bounded
scroll viewport. Up/Down, Tab, and mapped gamepad navigation move within the
options and reveal the focused row; Enter/A commits. Cancel or a click outside
closes without changing selection. Opening, choosing, and dismissal consume the
input so an action underneath cannot also activate. Declare the dropdown before
other controls in its menu so it can capture their keyboard input. Its popup does
not change surrounding layout. Use `ui.read_input(ctx, actions, dt)` to include
the ordinary stick-repeat navigation as well as mapped keyboard/D-pad input.

`ui.Text_Field` is caller-owned, allocation-free storage for up to 1024 UTF-8
bytes. Initialize or replace its value with `ui.text_field_set(&field, text)`;
read the borrowed value with `ui.text_field_text(&field)`. Fields activate only
on click or focused accept. Enter or moving focus commits; Escape cancels and
lets the caller restore the prior value. Active fields support arrows, Home/End,
Backspace/Delete and Ctrl+A/C/V/X. Invalid UTF-8, control characters, and pastes
that exceed capacity are rejected without modifying the selection. A selected
field uses accent text; the caret is shown while editing. Applications should
gate their own raw keyboard shortcuts while `field.active`, and use
`Inputs.blocked` when a console or another modal owns input. Text fields read
raylib's character queue only while active and unblocked.

`ui.Text_Area` provides separate caller-owned storage for up to **8192 UTF-8
bytes**, including newlines and tabs. Use `ui.text_area_set`, `text_area_text`,
`text_area_insert`, `text_area_delete`, and `text_area_move` to initialize/read
or edit it. Set/paste normalizes Windows CRLF and carriage returns to LF;
invalid UTF-8, unsupported controls, and overcapacity replacements are rejected
atomically. Single-line `Text_Field` behavior and capacity stay the same.

Click or focused accept starts editing. Enter inserts a paragraph; Ctrl+Enter,
controller/custom accept, or transferring focus commits, while Escape cancels so the application can
restore its saved value. Left/right move across whole Unicode characters;
up/down preserve the column across lines. Home/End move within a line, and
Ctrl+Home/End reach the document edges. Shift extends the selection; Ctrl+A
selects everything, and Ctrl+C/V/X, Backspace, and Delete work on the selected
range. `cursor` and `anchor` are byte offsets on UTF-8 boundaries. Tabs remain in
the value and display at four-column stops. Text areas scroll horizontally and
vertically by default. Set `wrap = true` to fit text to the viewport width at
word boundaries. Words wider than the viewport can break between Unicode
characters. These soft wraps leave the text buffer unchanged. Cursor movement
reveals the caret, while wheel scrolling leaves it at the chosen viewport. Only
visible lines are built, so thousands of empty lines do not exhaust Clay's
element budget.

Hit testing uses the previous completed Clay layout, as with Clay's normal
immediate-mode interaction model. A newly shown control needs one completed
layout before pointer hit testing is available. Build once per frame; repeated
`ui.draw` calls do not generate additional button presses or slider changes.
Only one context may be between `begin` and `finish` at a time; multiple contexts
can be built sequentially. Render outside any active 2D/3D camera mode.

`ui.read_input` reads these ordinary Rune input actions: `ui_next`,
`ui_previous`, `ui_accept`, `ui_cancel`, `ui_left`, and `ui_right`. Configure
bindings in input JSON, or supply `ui.Inputs` directly for custom controllers,
replays, or headless tests. `cancel` is an application menu action rather than
an automatic library dismissal. The context overload also polls the strongest
left stick across pads 0–3. It emits one dominant direction at a time, with a
0.6 threshold, 0.35-second initial delay, and 0.14-second repeat interval. Adjust
`ctx.nav.threshold`, `delay`, and `repeat` to tune navigation; `ui.reset_focus`
also resets repeat state. The one-argument overload reads only mapped actions,
allowing applications to provide their own navigation policy.

`input.capture` gates gameplay `action`, `is_down`, `pressed`, `released`, `strength`,
and `axis` queries for the remainder of the frame. Sampling resets capture next
frame, so visible modal UI must capture every frame. Raw raylib input remains
ungated. This is a single modal capture gate, not a general stack of input maps.

UI uses `input.frame_action`, which ignores capture and consumes injected UI
edges even while simulation is paused. Read each UI action once per frame and
pass the resulting `ui.Inputs` to the context that owns input. Use
separate action names for UI and gameplay; injected gameplay edges retain their
existing simulation-step behavior.

## Appearance, fonts, scrolling, and custom drawing

Edit `ctx.style` for widget colors, text size, button height, and corner radius.
`ui.Element` aliases Clay's element declaration, exposing its sizing, padding,
alignment, floating anchors, clipping, borders, and background configuration.
`ui.grow`, `fit`, `fixed`, `percent`, `padding`, and `corners` mirror the Clay
helpers. Percentage values are 0–1. Application code can compose these primitives
into more specialized controls.

Pass a borrowed font to `ui.init`, including one obtained from Rune's asset
manager. `ui.set_font` changes the font before layout and clears Clay's text
measurement cache when the font identity changes. Text measuring/drawing uses
raylib's UTF-8 functions; available glyphs depend on the loaded font. One font is
used per UI context in this first version. Call `set_font` after asset refresh
before using a hot-reloaded font, and keep all borrowed assets alive through draw.

Rune's asset manager rasterizes `.ttf` and `.otf` fonts at 64 pixels by default
with bilinear filtering. For an interface with small labels, pass a smaller
`raster_size` to `assets.font` to reduce the amount of downscaling. The manager
caches and reloads each size independently. Bitmap fonts retain their original
filtering.
The examples share [Inter](../examples/assets/fonts/README.md), including their
HUD text, scene text, and the Clay menu.

For scroll panels, use `ui.scroll_panel` with a constrained viewport height/width
and declare its children normally. Each enabled axis reserves a 16-pixel edge
gutter; a track and proportional thumb appear when content overflows. Drag the
thumb or click the track to center the thumb at that position. Dragging continues
outside the track and clamps at either end. Gutters participate in normal layout,
so ancestor clipping applies to their drawing and pointer hits. The original
panel ID still identifies the clipped viewport in `ui.bounds` and Clay scroll
queries. As with other widgets, overflow and interaction use the last completed
layout; a new panel needs one layout before its scrollbar appears.

`Inputs.scroll` contains wheel notches. `ctx.style.scroll_step` controls pixels
per notch and defaults to 60; nonpositive or nonfinite values use that default.
Wheel movement works over either content or a scrollbar and clamps to the content
range. Each axis uses the deepest hovered viewport with overflow on that axis;
vertical wheel input over a single-line text field scrolls its surrounding panel,
while horizontal input can scroll the field. Fitting nested panels pass wheel
input to an overflowing ancestor. `Inputs.blocked` disables wheel, track clicks, and dragging and cancels an
active drag. `ui.reset_focus` also cancels dragging. Scrollbar presses and releases
are consumed before buttons or sliders, without changing keyboard focus.

The wrapper applies Clay's stored scroll position. Keyboard and controller
next/previous navigation and `ui.focus_widget` reveal the focused widget in its
scroll panels. The following layout applies the updated offsets. Idle focus
leaves wheel-scrolled positions unchanged. Direct Clay access is available through
the vendored Odin package; do not call its `BeginLayout`/`EndLayout` inside a
Rune-owned layout. The renderer
intersects nested scissors and restores the outer clip after each inner one.

The renderer handles rectangles with independent corner radii, borders, text,
rectangular images, and nested clipping. Images are stretched without rounded
image masking. `ui.draw(ctx, custom_callback)` supports Clay custom commands;
an unhandled custom command returns false with `ui.last_error`. Keep custom draw
callbacks free of gameplay mutations.

## Validation

```powershell
# Windows PowerShell; on Linux omit .exe and -linker:msvc, and use ./build/...
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
odin build tools/ui_validation -linker:msvc -collection:rune=rune "-out:build/ui_validation$exe"
& "./build/ui_validation$exe"
& "./build/ui_validation$exe" --runtime
```

Headless checks cover the native ABI/layout, resizing, focus traversal and scroll
reveal through nested viewports, disabled widgets, clicks and canceled clicks,
dragging, bounded memory, context ownership,
input capture, UI input while paused, and independent pause/step controls.
Headless dropdown tests also cover pointer and keyboard selection, focus and
scroll reveal, dismissal ownership, disabled/empty state, and floating placement.
`--runtime` adds hidden-window pixel checks for rendering and nested clipping.
The main validation script discovers this validator and builds the example with
`--all-examples`. Accessibility APIs and automatic directional
spatial navigation are outside this first integration.

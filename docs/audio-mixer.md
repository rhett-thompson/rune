# Audio mixer buses

Each Rune audio system owns a runtime mixer with six built-in buses,
`master`, `music`, `sfx`, `ui`, `dialogue`, and `ambience`.
All buses start at volume 1, unmuted.
Scene audio defaults to SFX. Set `AudioPlayer.bus` to choose a different bus.

```json
"AudioPlayer": {
  "greeting": { "sound": "assets/hello.wav", "bus": "dialogue" },
  "waves": { "sound": "assets/waves.ogg", "bus": "ambience", "looping": true },
  "theme": { "sound": "assets/theme.ogg", "bus": "music", "volume": 0.7,
             "looping": true, "play_on_start": true }
}
```

```odin
import "rune:audio"

audio.set_bus_volume(&game.audio.mixer, .master, 0.8)
audio.set_bus_volume(&game.audio.mixer, .music, 0.5)
audio.set_bus_volume(&game.audio.mixer, .dialogue, 0.9)
audio.set_bus_volume(&game.audio.mixer, .ambience, 0.6)
audio.mute_bus(&game.audio.mixer, .sfx, true)
audio.fade_bus(&game.audio.mixer, .music, 0, 2.0)
```

Volumes range from 0 to 1. Setters reject invalid values and return success.
Gain is player volume (including per-voice variation) times distance attenuation,
playback gain, bus volume, and master volume. Players routed directly to master apply
master once. Mute preserves the slider value. A new linear fade replaces the
previous fade starting at the current value; setting volume cancels a fade.

Spatial audio measures XYZ distance between the emitter and listener's composed
3D world positions, including ancestor translation, rotation, and scale. The
distance settings are world units. Gain is full through `min_distance`, then
falls linearly to silence at `max_distance`. Stereo pan follows the source's
direction relative to the listener: a listener with `Camera3D` uses that
camera's world-space `target` and `up`; a standalone listener uses its composed
Transform's local +X axis as right. Turning or rolling the camera updates pan
for every active voice. Nonspatial players stay centered and unattenuated.
Both entities require their own `Transform`. This is stereo positioning and
distance falloff; it does not add geometry occlusion or HRTF processing.

Changes affect buffered sounds, all overlapping aliases, looping sounds, and
streaming music on the next audio update. A newly played sound uses the current
gain immediately. Preloaded spatial buffered one-shots skip spatial updates before
their first play. Playback applies the current position, gain, pan, and pitch before
starting the voice. Scene loops advance fades using frame time even when gameplay
is paused. For manually managed audio call `audio.update(&system, &world, dt)`;
the optional third argument defaults to zero for compatibility.

Bus settings survive scene changes in the same Engine. They are not saved and
do not alter authored player volumes. Raw raylib playback bypasses the mixer;
raylib's own master gain is an additional output gain if the game changes it.

The Audio Components example demonstrates SFX controls: M toggles mute, F fades
out over two seconds, R restores volume, and left-click plays the bell. The Clay
example's volume slider controls the master bus.

## Custom buses

List additional names in the top-level `audio_buses` array in `project.json`.
For example, this project adds a weather bus to control rain separately
from other background sounds.

```json
{
  "name": "Coastal Walk",
  "window": {},
  "startup_scene": "scenes/main.scene.json",
  "audio_buses": ["weather"]
}
```

Omit the array or use `[]` for the six defaults. Names are case-sensitive
and must be unique, nonempty, and free of leading or trailing whitespace.
Rune rejects built-in names in the array and unknown bus names on players.
If an older project lists `"dialogue"` or `"ambience"` in `audio_buses`,
remove those entries. Keep the same `bus` names on the players.
Restart the game after editing the list. Scene and prefab reloads can switch
players between any buses already declared.

In a scene or prefab, use the name on each player in the `components` map.

```json
{
  "AudioPlayer": {
    "rain": { "sound": "assets/rain.ogg", "bus": "weather", "looping": true },
    "waves": { "sound": "assets/waves.ogg", "bus": "ambience", "looping": true }
  }
}
```

Look up a name once and use the returned `audio.Bus` with the usual controls.
Each custom bus feeds master directly. Muting ambience silences the waves
while the rain keeps playing.

```odin
if weather, found := audio.find_bus(&game.audio.mixer, "weather"); found {
    audio.set_bus_volume(&game.audio.mixer, weather, 0.8)
    audio.set_bus_reverb(&game.audio, weather, 0.15)
}
```

The same handle works with `audio.mute_bus`, `audio.fade_bus`, `audio.bus_gain`
and `AudioPlayer.bus` via `ecs.set_audio_player`. Read a volume and mute snapshot
with `state, ok := audio.bus_state(&game.audio.mixer, weather)`. The
`mixer.buses` array covers only the built-ins. Use `game.project.audio_buses`
to enumerate custom names and `audio.bus_name(&game.audio.mixer, player.bus)`
to get the borrowed name for either kind of bus.

Custom handles depend on the project's declaration order. Store names in game settings
and resolve them again at startup. Component inspection and checkpoints that
include `AudioPlayer` preserve the name. Mixer volumes and fades live only in
the audio system.

Rune configures the registry and mixer automatically. Standalone tools can use
`ecs.init_registry(project.audio_buses)` before registering built-ins and
`audio.init(project_directory, project.audio_buses)` for playback. Both copy
the validated names in order. For direct decoding or validation, pass the list
to `ecs.audio_player_from_json(data, project.audio_buses)` or
`validation.validate_scene_with_layers(path, project.layers, project.audio_buses)`.

## Playback gain

Pass an initial `gain` to start a named player at a specific level. Change the
gain of an existing playback instance without restarting playback or changing
its `AudioPlayer` component.

```odin
rune.play_audio(&game, world, entity, "theme", gain=0)
rune.set_audio_gain(&game, entity, "theme", 0.25)
```

Each explicit play defaults to gain `1`. Both calls accept finite gains from
`0` through `1`. `set_audio_gain` returns `false` if the instance is missing or
the gain is invalid. A successful change applies on the next audio update to
the stream or all buffered voices on that instance. The gain multiplies the
authored volume and works with the bus controls and stop fades. The direct
audio-system APIs are `audio.play` and `audio.set_gain`.

## Pause and resume a stream

Pause a playing named stream to retain the current decoder, playback position,
and sequence position. Resume applies the supplied gain and current player
settings before the stream returns to the mixer. The default resume gain is `1`.

```odin
rune.pause_audio_stream(&game, entity, "theme")
rune.resume_audio_stream(&game, world, entity, "theme", gain=0.5)
```

The pause persists through regular audio updates and entity activation changes.
Resume requires an enabled owner, matching clip settings and a finite gain
from `0` through `1`. Check the return value to determine whether a retained
stream resumed. Explicit play starts a new play, and stop discards the paused
position. These calls operate on streaming players. The direct audio-system
APIs are `audio.pause_stream` and `audio.resume_stream`.

Use `rune.audio_stream_time(&game, entity, "theme")` to read the elapsed time
and duration in seconds, followed by a success flag. The cursor belongs to the
current clip and stays at its retained position while paused. The query returns
`false` before playback starts, after playback ends, for buffered audio, or
when the stream is unavailable. The direct audio-system API is `audio.stream_time`.

## Room reverb

Set a bus's room send from the game thread with `audio.set_bus_reverb`. The
send defaults to zero and accepts finite values from 0 through 1. The call
returns whether the value was accepted.

```odin
audio.set_bus_reverb(&game.audio, .sfx, 0.3)
// On leaving the room, stop feeding the reverb and let its tail decay.
audio.set_bus_reverb(&game.audio, .sfx, 0)
```

The stereo return is added to the existing dry signal. It follows source
volume, distance attenuation, playback gain, and stop fades. The bus and master control
its output gain and mute. Buffered voices, loops, and streaming players all
feed the selected bus. The send smooths changes and the return keeps ringing
after a source stops. Rune sends affect only players on the selected bus. Raw
raylib playback bypasses the effect. Games supply the room send for the current
listener environment and reset it on scene changes as appropriate.

The first nonzero send claims the process-wide raylib mix processor for that
audio system until shutdown. A nonzero request needs a live device and returns
`false` if another audio system already owns the processor. Up to 256 native
playback streams feed the effect at once. Finished streams free their slots
for reuse, and playback continues dry if all slots are in use.

## Audio device lifetime

`audio.init` opens raylib's process-wide audio device only when it is not already
ready. `Audio_System.owns_device` is true only when that system successfully
opened the device; an existing device is borrowed. `audio.shutdown` releases the
system's playback resources and closes the device only when the system owns it.
Failed initialization leaves both `available` and `owns_device` false.

Keep the device owner alive until all borrowing audio systems have shut down.
The Engine owns its audio system for its full lifetime, including scene changes
and quickloads; game code using that device should leave it open until shutdown.

## Continue playback across scenes

Scene replacement normally removes the old World's players on the next audio
update. To continue an existing track or buffered voices, author a compatible
`AudioPlayer` in the destination scene and rebind its playback during the
destination's start/reload callback, before that update:

```odin
rune.rebind_audio(&game, new_world, previous_owner, "theme", next_owner, "theme")
// The direct audio-system API is audio.rebind(&system, new_world, ...).
```

Retain only the previous entity handle and instance name, then reacquire the
destination entity from the new World. The old World may already be destroyed.
The destination must be live and match the source's `sound`, ordered `clips`,
`buffered`, and `sequential` settings. A missing source or occupied destination
leaves both players unchanged. Rebinding to the same compatible key succeeds
unchanged.

The audio system moves ownership of the decoder, cursor, selected clip,
sequence index, buffered aliases, playback gain, suspension, explicit stream
pause, and pending stop fade. Destination volume, bus, looping, and spatial
settings apply during normal audio servicing. Mixer gains and fades stay intact.
Removing the destination releases the resources normally. Games own which
transitions preserve a player. For seamless continuation, leave the player's
ongoing playback in place.
For a move within one World, remove the source `AudioPlayer` before servicing
audio so its separate autoplay setting cannot start another instance.

The serial `rune/audio` tests cover ownership and rejected transfers without a
device. `tools/mixer_validation --runtime` additionally exercises the actual MP3
decoder and buffered aliases across World destruction.

## Fade out on stop

Set `AudioPlayer.fade_out_on_stop` to fade a named player's active playback to
silence before stopping it. The duration is seconds, must be finite and
nonnegative, and defaults to `0` for an immediate stop.

```json
"AudioPlayer": {
  "motor": { "sound": "assets/motor.ogg", "looping": true,
             "fade_out_on_stop": 0.5 }
}
```

```odin
rune.stop_audio(&game, entity, "motor") // Use the component's duration.
rune.stop_audio(&game, entity, "motor", 1.0) // Override this stop to one second.
rune.stop_audio(&game, entity, "motor", 0) // Stop immediately.
```

The optional duration on `rune.stop_audio` and `audio.stop` defaults to `-1`,
which uses the configured duration. A finite nonnegative override applies only
to that stop and leaves the component unchanged. Other negative or nonfinite
durations are rejected.

`rune.audio_is_stopping` / `audio.is_stopping` report a pending fade. Playback
remains active until the fade finishes; an explicit play cancels the fade.

The linear fade applies to the streaming channel and every active buffered
voice, independently of bus fades and distance attenuation. It advances using
frame time passed to `audio.update`, including while gameplay is paused. Repeated
stop calls leave an existing fade's deadline unchanged. An explicit play cancels
the pending stop and starts playback at the normal player gain. Removing the
player or shutting down the audio system still releases playback immediately.
An explicit stop also suppresses `play_on_start` from automatically restarting
the player until another explicit play or a source configuration change.

```powershell
# Windows PowerShell; on Linux omit .exe and -linker:msvc, and use ./build/...
New-Item -ItemType Directory -Force build | Out-Null
$exe = '.exe'
.\tools\odin.bat build tools/mixer_validation -linker:msvc -collection:rune=rune "-out:build/mixer_validation$exe"
& "./build/mixer_validation$exe"
& "./build/mixer_validation$exe" --runtime
```

Run `rune/audio` tests with `-define:ODIN_TEST_THREADS=1`. Add
`-define:RUNE_SEQUENTIAL_AUDIO_RUNTIME_TEST=true` and
`-define:ODIN_TEST_NAMES=audio.audio_sequential_streams_advance_wrap_and_resume`
to select the live-device sequence test. It covers natural clip endings,
looping, pause/resume at a pending transition, and mixed streamed/buffered clips.

## Random clip players

An `AudioPlayer` can use an arbitrary-length `clips` array instead of a single
`sound`. By default, each explicit `rune.play_audio`/`audio.play` call and
initial autoplay choose an entry uniformly. Set `avoid_repeat: true` to exclude
the last successfully started path for this player when another path exists.
Duplicate entries weight the eligible choices. A nonempty list overrides
`sound`. An empty list requires a valid `sound` fallback.

```json
"AudioPlayer": {
  "footsteps": {
    "clips": ["assets/step_1.ogg", "assets/step_2.ogg", "assets/step_3.ogg"],
    "avoid_repeat": true,
    "buffered": true,
    "volume": 0.5,
    "random_pitch": 0.04,
    "max_voices": 4
  }
}
```

Buffered clips load on first selection or preload. Players in the same audio
system share one decoded sample buffer for each configured path. Each player
and overlapping voice has independent playback, volume, pitch, pan and
reverb routing. Samples are released after their last player is removed.
Overlapping plays share `max_voices` across all clips; when full, the oldest
voice is replaced. Mixer changes affect every voice, including older clips.
Changing `sound`, `clips`, `buffered`, or `sequential` replaces the old resources
on the next update or play. Volume and pitch edits keep the selected clip. Typed
setters copy clip lists, which survive scene snapshots and reloads.

Ogg Vorbis and other streaming formats use one playback channel by default.
Selecting another stream or switching between a stream and buffered sound
replaces the previous playback. Set `buffered: true` on short compressed clips
to decode them into memory and allow overlapping voices.
Looping repeats the selected clip until the next explicit play; it does not
randomize the clip at each loop boundary. Sources and aliases are released when
the player is removed or the audio system shuts down.

## Sequential clip players

Set `sequential: true` to play two or more clips in array order. Autoplay and
each explicit play start at the first clip. Each clip plays to completion
before the next one starts. With `looping: true`, playback wraps to the first
clip. Otherwise, playback ends after the last clip. Players with zero or one
clip use ordinary playback behavior.

```json
"AudioPlayer": {
  "music": {
    "clips": ["assets/intro.ogg", "assets/theme.ogg", "assets/outro.ogg"],
    "sequential": true,
    "looping": true,
    "play_on_start": true,
    "bus": "music"
  }
}
```

A sequence can mix streamed and buffered clips and plays one at a time. The
`max_voices` limit applies to ordinary buffered one-shots. Suspending the entity
retains the current clip and playback position. The stream pause and resume
APIs support the same behavior while the current clip is streamed. Rebinding a
compatible player preserves the sequence position across scenes.

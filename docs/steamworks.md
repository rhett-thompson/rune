# Steamworks achievements

`rune:steamworks` exposes a small part of Valve's flat client API on Windows
AMD64 and Linux AMD64. It loads the redistributable beside the game executable
at runtime. Games can compile and launch standalone without the Steamworks SDK,
a Steam client, or any additional linker flags.

## Client lifecycle

- Keep one `steamworks.Client` for the process. On the main thread, call
  `steamworks.init(&client, expected_app_id)` before creating the graphics
  context. A nonzero expected App ID checks that Steam launched the intended
  title. A zero expected App ID accepts the valid App ID Steam provides.
  Continue standalone when initialization returns a result other than `.OK`.
- Call `steamworks.pump(&client)` each frame on the main thread. Rune's
  `System.ui_update` also runs while simulation is paused. Call
  `steamworks.shutdown(&client)` on process exit.
- Publish a client-set achievement in the game's Steamworks App Admin.
  Pass its NUL-terminated API name to `get_achievement` and `set_achievement`.
  On a successful change, call `store_stats` soon afterward. After
  `store_stats` accepts the request, wait for the store result from `pump`
  before issuing another store request. Use the result to decide whether to
  retry a submission or investigate a rejection. The game owns achievement
  rules and the timing of retries.

The binding uses the SDK 1.64 flat ABI and manual callback dispatch. Steam
provides the current user's achievement state at launch.
[Valve's Steamworks API overview](https://partner.steamgames.com/doc/sdk/api) ·
[Achievement API reference](https://partner.steamgames.com/doc/api/ISteamUserStats)

## Staging and verification

Get Valve's Steamworks SDK 1.64 and stage the matching AMD64 redistributable
alongside the game executable. [Valve's SDK downloads](https://partner.steamgames.com/doc/sdk)

| Target | SDK path |
| --- | --- |
| Windows AMD64 | `redistributable_bin/win64/steam_api64.dll` |
| Linux AMD64 | `redistributable_bin/linux64/libsteam_api.so` |

Use the regular Rune player package as the base for a separate SteamPipe
content directory. The Rune publisher's manifest and native audit cover the
original package. Verify the Steam content directory with its staged Valve
library on each target you ship. Steam supplies the App ID on a normal Steam
launch. For a direct local test, create `steam_appid.txt` with just the game's
App ID in the executable directory and launch with that directory as the
working directory. Remove the file before uploading. Use a Steam account with
access to the app and verify the unlock remains visible after a relaunch.
Test a standalone launch separately. [Valve SDK setup](https://partner.steamgames.com/doc/sdk/api) ·
[SteamPipe upload guide](https://partner.steamgames.com/doc/sdk/uploading)

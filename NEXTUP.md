# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **end of R3 (2026-12-12)**. Next session: **R4 — real board & replay**.
Order (user, 2026-12-12): **R4 board & replay -> R5 abilities (14) -> R6 look, sound, feel -> R7 all champions (full W2F) -> R8 gods/augments ->
R9 mobile + faster (6 players) -> R10 multiplayer -> R11 story mode -> R12 launch** (phase table at the top of `docs/ROADMAP.md`). The full W2F game vs 7 bots comes before multiplayer.

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules, **MCP safety**, Locked Mechanics), this file, `docs/ROADMAP.md` (R4 section), `docs/ARCHITECTURE.md` (Client section,
   "Combat log -> visuals").
2. `export PATH="$HOME/.rokit/bin:$PATH"` and run `./check.sh`. It must say `ALL CLEAN` before you touch anything.
3. Studio: the Roblox Studio MCP is connected (place `W2F.rbxl`, a local dev file). Start `rojo serve` in the background, then click Connect in the Rojo
   widget (`PluginGuiService["Rojo 7.7.1"]`, Enabled = true; plugin_gui_id `edit_user_RojoManagedPlugin.rbxm_Rojo 7.7.1`). If Rojo shows an error, click its
   Okay button first. Check the sync by reading a script's Source with execute_luau (read only: never edit scripts in Studio).
4. Blender MCP is configured (`claude mcp add -s user blender -- uvx blender-mcp`); the user opens Blender and clicks "Connect to MCP server" before use.
5. Say in one short message what you will do this session, then do it. Commit and push after each numbered step.

## Multiplayer rules stay in force until R10 (user)
All game state on the server; the client only sends requests and shows what it receives; every command validated; no shortcut that only works for 1 player
(e.g. the camera and arena code must work for any seat, home or away, and for a spectator).

## State after R3
* Server: `Shared/Protocol/Session.luau` (the loop, tested) + `Server/Lobby.luau` (glue). Client (2D debug): `Client/App` (screen, selection, messages),
  `Client/Arena` (2D hexes + block replay), `Client/Net`, `Client/Ui`. A whole match was played in Studio through the MCP with no errors.
* Combat logs: up to ~870 events / ~77 KB as JSON per fight late in stage 3; no visible delay. Do not pack into `buffer` unless R4 shows a problem.
* Known: only 4 of 14 champions have abilities, so fights are long (often into overtime) and spells are rare in the replay.

## R4 plan (user's brief, 2026-12-12)
1. **`Client/Board/Arena.luau`: 3D hex arena built in code** — 7 x 8 tiles (odd-r, same coords as the engine), bench slots, anchored, CanCollide off,
   CanQuery only on tiles/slots. Keep the hex <-> world math in a PURE module (e.g. `Shared/Protocol/HexLayout.luau` or similar, no Roblox types:
   return numbers) and test it in Lune first (round trips, neighbours = engine `Hex` neighbours, mirroring for the away side).
2. **Fixed camera** over your half; away fights turn the view 180 degrees (same rule as the 2D client: the away player's client flips the log).
3. **Placeholder unit models** (cost colour, name, star pips, item icons, HP/mana bars as BillboardGui). Existing art to try: `~/dev/w2f/server/docs/models/*.glb`
   (hex tiles home/away, bench slot, arena base/floor/scenery, 6 champions). Source files go to `assets/`, imported models as `.rbxm` in `src/Assets`
   (CLAUDE.md MCP safety). "Vex" is a renamed champion: never ship that name. Check Roblox mesh limits before importing the big arena .glb files.
4. **Drag-and-drop with hex highlight** (valid green, invalid red; mouse AND touch; keep tap-to-select / tap-to-place too); sell by dropping on the shop.
   The drop only sends `move`; the unit snaps back until the server's state says otherwise (no prediction).
5. **Readable replay** (presentation contract in ARCHITECTURE): windups (`windup` ticks before impact), projectiles with `flight`, spell areas, DoT tints,
   death fades, overtime banner. Pure helpers (event -> start tick, interpolation) tested in Lune first.
* Keep the 2D HUD panels (shop, players, traits, bag) from `Client/App` for now; R6 redoes the UI.
* **R4 exit:** a fight is readable: who attacks whom, when a spell lands, why a unit died. Playtest with the Studio MCP and show the user screenshots.

## Pitfalls we already hit (do not repeat)
* A callback that uses a local defined by the same statement (`local arena = Arena.new(..., function() arena:X() end)`) sees `nil`: declare first.
* `stylua` may join a line that starts with `(` onto the previous `end)` (ambiguous call): use a local instead of `(expr :: T).Prop = v`.
* Roblox chat: `StarterGui:SetCoreGuiEnabled(Chat)` does not hide TextChatService; disable `ChatWindowConfiguration` / `ChatInputBarConfiguration`.
* `rojo serve` can crash when files move under it; check `pgrep -fl "rojo serve"` and reconnect if the Studio scripts look stale.
* `lune run tests combat` runs one file (no `--`). Selene flags shadowed names and `assert` without a message. Run `./check.sh`, not just the tests.
* The isolation test greps `src/Shared` for `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`, `Vector3`, `CFrame` — even in comments.
* Type checker: string-literal unions widen to `string`; cast (`c.t :: string`) or use typed locals.
* Never let `pairs` order matter for gameplay; `Data/Generated/*` only via `lune run tools/convert_data`.

## End of the R4 session (do this last)
* Update `CLAUDE.md` Status + Locked Mechanics, mark R4 DONE in `docs/ROADMAP.md`, add decisions to `docs/DECISIONS.md`, run `./check.sh`, commit, push,
  then rewrite this file for R5.

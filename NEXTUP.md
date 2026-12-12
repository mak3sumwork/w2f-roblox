# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **end of R5 (2026-12-13)**. Next session: **R6 — look, sound, feel**.
Order (user, 2026-12-12): R4 board & replay -> R5 abilities (14) -> **R6 look, sound, feel** -> R7 all champions (full W2F) -> R8 gods/augments ->
R9 mobile + faster (6 players) -> R10 multiplayer -> R11 story mode -> R12 launch (phase table at the top of `docs/ROADMAP.md`).

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules, **MCP safety**, Locked Mechanics), this file, `docs/ROADMAP.md` (R6), `docs/ART_PIPELINE.md` (the user's pipeline, all of it),
   `docs/ARCHITECTURE.md` ("Combat log -> visuals").
2. `export PATH="$HOME/.rokit/bin:$PATH"` and run `./check.sh`. It must say `ALL CLEAN` before you touch anything.
3. **R4 is still open:** ask the user how their playtest went (unit billboards, drag-and-drop, a fight; see "R4 open items"). Fix what they report, then mark
   R4 DONE in `docs/ROADMAP.md` and `CLAUDE.md` Status.
4. Studio: Roblox Studio MCP on `W2F.rbxl`; `rojo serve` in the background, then Connect in the Rojo widget (`PluginGuiService["Rojo 7.7.1"]`,
   Enabled = true; plugin_gui_id `edit_user_RojoManagedPlugin.rbxm_Rojo 7.7.1`, the Connect button is at about (121, 114)). Blender MCP: the user opens
   Blender and clicks "Connect to MCP server" (check with get_addon_status).
5. Say in one short message what you will do this session, then do it. Commit after each numbered step; push only when the user says so.

## Multiplayer rules stay in force until R10 (user)
All game state on the server; the client only sends requests and shows what it receives; every command validated; no shortcut that only works for 1 player.

## R4 open items (the user's playtest)
* MCP screenshots do NOT draw BillboardGuis: unit name / stars / items / HP + mana bars and every popup (damage, spell names, "DOWN...", "ROCKETS!",
  steals) are unverified by Claude. The user checks them in Play.
* While the Mac's screen is locked, Studio renders the 3D view black in MCP screenshots (seen 2026-12-13): test logic with execute_luau instead.

## State after R5
* All 14 champions have their spells and passives (docs/PORTING.md "R5 primitives"). 200 bot matches: 0 errors, mean PvP fight 22.5 s, 18.9% overtime,
  top champion Ravik 61.5% top 4. Weak in bot games: Rot 17.5%, Bit 18.4%, Mira 24.5% top 4 (few boards; recheck in R7).
* The replayer (`Client/Combat/Replayer`) plays every event type; tested by forcing 6 full logs through it, live and late, from both sides.

## R6 plan (ROADMAP R6 + ART_PIPELINE "Order of work")
The user makes the art (Midjourney, Meshy, Animation Editor, ElevenLabs); Claude wires it in. Ask the user what they have ready before starting.
1. **Before the first unit (user decisions, ART_PIPELINE "Before the first unit"):** the ONE asset owner (a Roblox group), licences checked. Do not upload
   anything until the owner is decided.
2. **Alesk pilot end to end:** source `.glb` in `assets/units/alesk/`, cleaned in Blender if needed (Blender MCP), imported into Studio, Humanoid removed,
   AnimationController + Animator, anchored, saved as `src/Assets/Units/Alesk.rbxm`. Unit spec file `docs/units/alesk.md` (look only). The replayer picks the
   model by champion (fall back to the placeholder), plays idle / walk / attack / cast with `Animator:LoadAnimation`, the cast moment on the SpellCast tick.
3. **Shared VFX set** (`src/Assets/Vfx/*.rbxm`): projectile + trail, area ring + burst, beam, shield bubble, heal sparkle, hit flash, death fade; recoloured per
   trait / element. Replace the Neon placeholder parts in the Replayer one by one.
4. **SFX:** generic hits / casts from `../w2f/server/docs/sfx/*.wav` (CC0, upload under the one owner) or the Creator Store; PlaybackSpeed 0.9-1.1.
5. **UI pass:** TFT-readable shop cards, trait panel with breakpoints, item combine preview, round / stage banner, end screen with placement. Keep
   tap-to-select + drag; test on a phone-sized viewport with the Device Simulator skill.
6. Write down every problem from the Alesk pilot in ART_PIPELINE, then roll out to the other 13.
* **R6 exit:** a stranger can learn to play from the screen alone in one match.

## Pitfalls we already hit (do not repeat)
* A callback that uses a local defined by the same statement (`local arena = Arena.new(..., function() arena:X() end)`) sees `nil`: declare first.
* `stylua` may join a line that starts with `(` onto the previous `end)` (ambiguous call): use a local instead of `(expr :: T).Prop = v`.
* Roblox chat: `StarterGui:SetCoreGuiEnabled(Chat)` does not hide TextChatService; disable `ChatWindowConfiguration` / `ChatInputBarConfiguration`.
* `rojo serve` can crash when files move under it; check `pgrep -fl "rojo serve"` and reconnect if the Studio scripts look stale. Stop + start Play after a sync.
* `lune run tests combat` runs one file (no `--`). Selene flags shadowed names and `assert` without a message. Run `./check.sh`, not just the tests.
* `./check.sh` type-checks only `src/Shared`. For the client: `rojo sourcemap -o build/sourcemap.json` then
  `luau-lsp analyze --definitions=build/globalTypes.d.luau --sourcemap=build/sourcemap.json src/Client`.
* The isolation test greps `src/Shared` for `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`, `Vector3`, `CFrame` — even in comments.
* Type checker: string-literal unions widen to `string`; cast (`c.t :: string`) or use typed locals. `for _, x in t.list or {}` fails strict: use a typed local.
* Never let `pairs` order matter for gameplay; `Data/Generated/*` only via `lune run tools/convert_data`.
* Studio MCP mouse input uses coordinates WITHOUT the 58 px top inset: compute targets with `Camera:WorldToScreenPoint`, not `WorldToViewportPoint`.
* Studio MCP screenshots skip BillboardGuis: ask the user to look at anything drawn on a billboard.
* Never change a list while a callback can reach it: a shield burst can break (and burst) another unit's shields, so expiry collects first, then bursts.
* `tools/balance` takes ~2 minutes for 200 matches: run it in the foreground (a background `&` in a subshell died silently).

## End of the R6 session (do this last)
* Update `CLAUDE.md` Status + Locked Mechanics, mark R6 DONE in `docs/ROADMAP.md`, add decisions to `docs/DECISIONS.md`, tick ART_PIPELINE's order of work,
  run `./check.sh`, commit, then rewrite this file for R7.

# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **end of the R4 build session (2026-12-13)**. Next session: **R5 — abilities for the first 14 champions**.
Order (user, 2026-12-12): R4 board & replay -> **R5 abilities (14)** -> R6 look, sound, feel -> R7 all champions (full W2F) -> R8 gods/augments ->
R9 mobile + faster (6 players) -> R10 multiplayer -> R11 story mode -> R12 launch (phase table at the top of `docs/ROADMAP.md`).

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules, **MCP safety**, Locked Mechanics), this file, `docs/ROADMAP.md` (R5 section), `docs/design/ROSTER_V2.md` (the 14 champions +
   "Engine work this roster needs" A and B), `docs/PORTING.md` (how primitives are added).
2. `export PATH="$HOME/.rokit/bin:$PATH"` and run `./check.sh`. It must say `ALL CLEAN` before you touch anything.
3. **Close R4 first:** ask the user how their playtest went (see "R4 open items" below). Fix what they report, then mark R4 DONE in `docs/ROADMAP.md`
   and `CLAUDE.md` Status.
4. Studio (only needed for the R5 playtest at the end): Roblox Studio MCP on `W2F.rbxl`; `rojo serve` in the background, then Connect in the Rojo widget
   (`PluginGuiService["Rojo 7.7.1"]`, Enabled = true; plugin_gui_id `edit_user_RojoManagedPlugin.rbxm_Rojo 7.7.1`, the Connect button is at about (121, 114)).
5. Say in one short message what you will do this session, then do it. Commit after each numbered step; push only when the user says so.

## Multiplayer rules stay in force until R10 (user)
All game state on the server; the client only sends requests and shows what it receives; every command validated; no shortcut that only works for 1 player.

## R4 open items (the user's playtest, 2026-12-13)
* The Studio MCP screenshot does NOT draw BillboardGuis, so these are unverified: unit name / star pips / item badges / HP + mana bars
  (`Board/UnitModel`, pixel-sized 96 x 46), damage / heal / miss / spell-name popups (`Combat/Replayer`). The user checks them in Play.
* Verified by Claude in Play: arena + bench framing, drag with green / red hex highlight, sell hint, a real `move` accepted by the server, replay of a
  5 v 5 log (lunges, projectiles + trails, cast glow, spell rings, DoT tint, team discs), the away view turned 180 degrees.
* Old `.glb` art (`~/dev/w2f/server/docs/models/`) is NOT imported: ART_PIPELINE puts real unit models in R6 (Alesk pilot). Tiles / arena art can go with it.
* Possible polish if the user asks: camera framing on phones (tuned on a wide Studio window), bag buttons overlapping the arena's bottom edge.

## R5 plan (ROADMAP R5)
Turn on the 10 left-out spells and 3 left-out passives of the first 14. `lune run tools/convert_data` prints the "not built yet" list; it must end empty.
Every piece = a GENERAL primitive in the engine + data in `tools/data_src/champions.json` + tests. Never `if champion == X`. Suggested order (small first,
each a numbered step with its own commit):
1. **Small new primitives:** buff that ends after N attacks (Bit: +50% AS for 3 attacks, plus the dash behind the target), line damage growing +25% per enemy
   hit (Pyra), attack-speed stack per attack + form switch (Cyla Spin-Up / Rocketbox).
2. **Death hooks:** self-revive after a delay (Bone), DoT jumps to the nearest enemy on the holder's death (Rot), cast on death (Faire), recast on kill (Ravik).
3. **Shields / heals:** overheal becomes a shield (Fern), shield that never expires + refills on attack and "cannot be healed" (Soul), taunt + shield burst =
   absorbed damage (Alesk; Helios Plating).
4. **Targeting / movement:** blink to the lowest-Health enemy (Ravik), opening leap + `Untargetable` status and kill-drop aggro (Lunis), cone shape (Lunis),
   waves on the densest enemy group with a bonus vs units the last wave hit (Baira), damage-scaled stun from damage dealt in the last 5 s (Faire),
   damage-redirect tether to the top-damage ally (Mira; C++ status `Tether`).
5. **Balance pass:** `lune run tools/balance -- --matches 200 --seed 1000` clean; mean PvP fight 15-25 s; no champion above ~65% top 4. Update the goldens
   deliberately (a golden change = a rule change: say which).
6. **Replay check:** every new event type / status must show in `Combat/Replayer` (fall back to the generic popup + ring). Playtest a fight in Studio and
   show the user screenshots (remember: billboards don't show in MCP screenshots).

C++ reference for the ports (read-only): `~/dev/w2f/server/src/Ability.cpp`, `CombatSimulator.cpp`, `include/w2f/Ability.h`, `include/w2f/Combat.h`,
tests in `server/tests/tests.cpp`. Port the idea, not the code; keep our tick phases, integer math and determinism rules.

## Pitfalls we already hit (do not repeat)
* A callback that uses a local defined by the same statement (`local arena = Arena.new(..., function() arena:X() end)`) sees `nil`: declare first.
* `stylua` may join a line that starts with `(` onto the previous `end)` (ambiguous call): use a local instead of `(expr :: T).Prop = v`.
* Roblox chat: `StarterGui:SetCoreGuiEnabled(Chat)` does not hide TextChatService; disable `ChatWindowConfiguration` / `ChatInputBarConfiguration`.
* `rojo serve` can crash when files move under it; check `pgrep -fl "rojo serve"` and reconnect if the Studio scripts look stale. Stop + start Play after a sync.
* `lune run tests combat` runs one file (no `--`). Selene flags shadowed names and `assert` without a message. Run `./check.sh`, not just the tests.
* `./check.sh` type-checks only `src/Shared`. For the client: `rojo sourcemap -o build/sourcemap.json` then
  `luau-lsp analyze --definitions=build/globalTypes.d.luau --sourcemap=build/sourcemap.json src/Client`.
* The isolation test greps `src/Shared` for `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`, `Vector3`, `CFrame` — even in comments.
* Type checker: string-literal unions widen to `string`; cast (`c.t :: string`) or use typed locals.
* Never let `pairs` order matter for gameplay; `Data/Generated/*` only via `lune run tools/convert_data`.
* Studio MCP mouse input uses coordinates WITHOUT the 58 px top inset: compute targets with `Camera:WorldToScreenPoint`, not `WorldToViewportPoint`.
* Studio MCP screenshots skip BillboardGuis: ask the user to look at anything drawn on a billboard.

## End of the R5 session (do this last)
* Update `CLAUDE.md` Status + Locked Mechanics (every new primitive, 1-2 lines), mark R5 DONE in `docs/ROADMAP.md`, add decisions to `docs/DECISIONS.md`,
  document new primitives in `docs/PORTING.md`, run `./check.sh`, commit, then rewrite this file for R6.

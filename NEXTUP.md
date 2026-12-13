# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **R6 part 2a + R7 (2026-12-13)**. Next session: **FIRST creep rounds like TFT + their
consequences (section right below), then R6 part 2 continued — playtest fixes, art/sounds when the user has them**.
Order (user, 2026-12-12): R4 board & replay -> R5 abilities (14) -> **R6 look, sound, feel** -> R7 all champions (full W2F) -> R8 gods/augments ->
R9 mobile + faster (6 players) -> R10 multiplayer -> R11 story mode -> R12 launch (phase table at the top of `docs/ROADMAP.md`).

## NEXT SESSION FIRST: creep (PvE) rounds just like TFT (user, 2026-12-13: "write it down, don't do it now")
The user asked for TFT's creep timing. Do these as numbered, committed steps after the usual start of session (below). Ask the user only
where it says ASK.
1. **Timing.** TFT: 1-2, 1-3, 1-4 (1-1 is the carousel), then the 7th round of every later stage (2-7, 3-7, 4-7, ...). We have no carousel:
   keep stage 1 = 1-1..1-3 all creeps (`firstStagePveRounds = 3`), set `pveRoundInLaterStages = 7` in `Match/Config.luau` (the last round
   of each 7-round stage). Check `Config.IsPveRound`, `StageOf` and the round counts still add up. ASK only if the user wants a carousel.
2. **Encounters for 2-7, 3-7, 4-7, 5-7, 6-7, 7-7+.** Today `Pve.Select` finds nothing for them, so the round is fought by nobody (log nil).
   Each needs an encounter in `tools/data_src/pve.json`, stronger every stage (TFT: a different camp each stage, bosses late). The C++
   `../w2f/server/data/pve.json` may have monsters / camps to reuse (strip its `//` comments properly; a plain regex broke on a
   mid-line comment). Monster names must be original (CLAUDE.md naming rule). ASK the user for camp names / monsters if the C++ has none
   that fit; never invent lore.
3. **Drops, the same for every player** (user rule, enforced by Validate: items only from `guaranteedDrops`). ITEMS.md says creeps drop
   gold, champions or components; bosses drop components, and finished items from stage 4. Put that into each later encounter's
   guaranteedDrops (same count for all). ASK the counts if ITEMS.md does not give them.
4. **Item Removers then actually follow the schedule:** 1-1, 1-2, 1-3 -> 1 each; 2-7 -> 2; 3-7 and later -> 1 (`removersPerCreepRound`
   {1,1,1,2,1}). Add a test with the REAL config (today only a test with an override proves it).
5. **Seed / Orb have no source** (they were in the removed random line). ASK the user: wait for the opening encounters (planned: may change
   the item count per game, extra drops like +1 XP a round), or a fixed reward in a later creep round, the same for everyone.
6. **Losing a later creep round** costs Health from stage 2 (`pveLossDamageFromStage = 2`), like TFT: keep; check `Config.PlayerDamage`
   for PvE losses makes sense against monsters (survivor count).
7. **Ripple checks:** tests that assume no PvE after stage 1 (`tests/match.luau`, `session.luau`, `views.luau`, `origins_match.luau`),
   `tools/balance` (rounds per match, PvP fight stats skip PvE), the Bot (plays PvE rounds the same), origins that count only player
   combats (Selini, Najmi, Phaisa: PvE must NOT count), the client (banner "Monsters!", coach hint, fight view vs monsters). Run 200 bot
   matches; write the new mean rounds per match into ROADMAP.
8. Update CLAUDE.md Locked Mechanics (Economy / MatchManager lines say "PvE = 1-1..1-3"), ROADMAP, DECISIONS, then this file.

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules, **MCP safety**, Locked Mechanics: "R6 look" and "Texts"), this file, `docs/ROADMAP.md` (R6 progress),
   `docs/ART_PIPELINE.md`, `docs/units/alesk.md`.
2. `export PATH="$HOME/.rokit/bin:$PATH"` and run `./check.sh`. It must say `ALL CLEAN` before you touch anything.
3. **Ask the user** (all three were open at the end of R6 part 1):
   * the playtest (checklist below): R4 billboards + the R6 HUD + the new effects. Fix what they report; then mark R4 DONE (ROADMAP + CLAUDE.md Status).
   * what art is ready for Alesk (`docs/units/alesk.md`), and whether Claude may upload sounds to their account (step 4).
   * the 3 number mismatches below (doc text vs engine data).
4. Studio: Roblox Studio MCP on `W2F.rbxl`; `rojo serve` in the background, then Connect in the Rojo widget (`PluginGuiService["Rojo 7.7.1"]`,
   Enabled = true; plugin_gui_id `edit_user_RojoManagedPlugin.rbxm_Rojo 7.7.1`, the Connect button is at about (121, 114)). Blender MCP: the user opens
   Blender and clicks "Connect to MCP server" (check with get_addon_status).
5. Say in one short message what you will do this session, then do it. Commit after each numbered step; push only when the user says so.

## Multiplayer rules stay in force until R10 (user)
All game state on the server; the client only sends requests and shows what it receives; every command validated; no shortcut that only works for 1 player.

## Decided this session
* **Asset owner = the user's PERSONAL Roblox account** (DECISIONS 2026-12-13). The game must stay owned by that account too.
* Shared VFX is Luau code (`Client/Combat/Vfx`), built-in textures, no uploads. Spell colour = caster's first trait (`Client/Look`).
* Player-facing texts are the design docs' own words (`Data.texts` via `convert_data`); never retype them in code.

## State after R6 part 1 (commits 01d3780..HEAD)
* R5 committed (it was uncommitted at the start of the session).
* VFX: bolts + trails, impact bursts, cast channel (glow + swirl + light), spell bursts + beams + rings, heal sparkles, shield pops, death smoke.
  A forced 14-champion, 663-event log played through it in Studio with no errors. **Not seen by Claude**: the 3D view was black in every MCP
  screenshot this session (Mac screen locked), so how the effects LOOK is unverified.
* Art slot: `Look.UNITS.<Name> = { model = "Alesk", yaw, idle, walk, attack, cast, castMoment, castSound, impactSound, attackSound }`, model from
  `ReplicatedStorage.Assets.Units` (= `src/Assets/Units/*.rbxm`). `UnitModel` strips any Humanoid, anchors the root (loose parts only with Motor6Ds),
  scales to the placeholder's height, puts the feet on the ground. **Untested with a real rig.** Sound fields exist but nothing plays them yet.
* HUD (seen in screenshots, works): shop cards, hover/tap info with ability + passive texts, trait rows (tap = trait text), coach line, red Board
  count, banners, end screen (standings), item combine preview (not seen: no items in the test).

## R7 DONE (2026-12-13): the full W2F game vs 7 bots
* Champions (35), origins (every system), items (36 + Seed / Orb + 16 emblems + 24 prototypes + Item Remover), special units, origin offers
  in the client. Commits up to HEAD, NOT pushed (the user pushes when they say so).
* **Ask the user:** the R7 choices in docs/DECISIONS.md marked NEEDS USER CONFIRMATION (Protector's heal / shield numbers, plant / Vyolith /
  Queen stats, drop weights, Najmi / Selini readings), Skeleton stats, Hexa's missile type, the 3-star number mismatches.
* Playtest list (add to the R6 one): buy 2 Hexagon units -> the module panel appears above the bench; 2 Nature units -> a Stonebark grows
  in the front row (drag it anywhere, even to the bench; it cannot be sold); after each creep round your bag has Item Removers (1, 1, 1, then 2, then 1)
  and every player has the same number of items; tap Selini / Najmi / Hexagon in the trait list -> your path / dust / modules show.
* Next from the user: opening encounters (may change the item count per game, extra drops like +1 XP a round). Seed / Orb have no source
  yet (see "NEXT SESSION FIRST" step 5).
* Balance (build/balance.txt) is a first look only: report it, never retune the user's numbers on our own.

## R7 champions done (2026-12-13, same day, on the user's request "do all champ abilities, finish all roster")
* All 35 champions built (3 batches, commits 39f4ddf..HEAD): see ROADMAP R7, docs/PORTING.md "R7 primitives", CLAUDE.md "R7 primitives".
* **Ask the user** (in DECISIONS, marked NEEDS USER CONFIRMATION): Skeleton armor / MR / attack speed / range (Fighter line used), Hexa's missile
  damage type (physical used). Balance first look (build/balance.txt, 200 matches): Aureon 89% top 4, Alesk 70%, the 1-costs 12-29%.
  Numbers are the user's design: report, never retune on our own.
* R7 still open: origins (Selini, Phaisa, Coregons, Hexagon, Najmi, Nature, Omnilium, Blade Brothers, Hexa: match-level systems + UI), the
  other 28 items. Nothing of R7 was playtested by the user yet (it plays in the normal match: the shop now sells all 35).

## State after R6 part 2a (2026-12-13, commit after 7c67300; NOTHING pushed yet: 7 commits waiting)
* User answers: playtest **later** (still open); **no Alesk art yet; no uploads** (sounds wait); the 3-star numbers question was not
  understood — it is re-explained to the user in plain words, still open.
* Rig path PROVED with a stand-in R15 rig (ART_PIPELINE "Rig pilot findings"): scale, feet, idle loop, attack at windup, cast moment on the
  cast tick. Fixed: new R15 rigs use AnimationConstraint joints (no Motor6Ds), UnitModel now handles them; scripts stripped from art.
* Phone pass (Device Simulator, iPhone 17 Pro = 750x381 points, LandscapeSensor): shop cards / top bar / players read fine (16-22 pt).
  Fixed: scaled text never below `Ui.MIN_TEXT` 11 (traits header was 9); touch has no hover -> **press and hold a shop card (0.35 s) to read
  it**, a tap still buys; the idle info hint names hold vs hover by `PreferredInput`. **Hold-to-read is untested** (the MCP mouse tool hung
  under the simulator and the viewport stopped rendering): the user must try it. Left for R9 (mobile): the side panels are only ~135 pt
  wide on a phone, so long ability texts scroll at 11 pt.

## Playtest checklist for the user (Play in Studio, one match)
1. Units: name, stars, HP (green yours / red theirs) and mana bars above each unit; item letters under them.
2. Hover a shop card: the right panel shows the ability text. A card glows gold and says "2-star!" when you own 2 copies.
3. Drag a unit to the board: hex lights green; Board count turns from red to white. Tap a trait on the right: its text shows.
4. In a fight: coloured bolts with trails, sparks on hits, a glow + swirl before a spell, then a burst + beam on the targets, green motes on heals,
   smoke when a unit dies. Damage numbers pop up. Overtime / Victory banners.
5. Get an item (PvE loot), tap it: it shows its stats and what it makes with your other bag items. Tap a unit to give it.
6. End of match: the end screen lists the placements.
7. Phone: in Studio, Test tab -> Device -> iPhone 17 Pro, Play. Press and HOLD a shop card: its text shows on the right and nothing is bought.
   A quick tap buys. All text readable.

## Open questions for the user
* ROSTER_V2 text vs engine data (3-star values): Bone Skull Bash 385 vs 380, Fern Verdant Bloom 385 vs 380, Nyx Nightfall shield 565 vs 560.
  Nothing in DECISIONS explains it. The doc text is what players read now. Which number is right?

## R6 part 2 plan
1. Fix the playtest findings (incl. hold-to-read on a phone); R4 DONE.
2. **Alesk pilot** when the art exists: source `.glb` in `assets/units/alesk/` (Blender MCP clean-up if needed), import, save
   `src/Assets/Units/Alesk.rbxm` (see CLAUDE.md "MCP safety": the .rbxm must land in the repo; Lune's `@lune/roblox` can pull a model out of a
   saved .rbxl into an .rbxm), fill `Look.UNITS.Alesk`, test idle / walk / attack / cast timing. Write every problem into ART_PIPELINE.
   (Path already proved with a stand-in rig, 2026-12-13.)
3. **Sounds:** only after the user says yes to uploading: `../w2f/server/docs/sfx/*.wav` (CC0) -> upload under the user's account -> ids in
   `Look` -> play in the replayer (cast / impact / attack hit, PlaybackSpeed 0.9-1.1; one SoundGroup, a cap on sounds at once). Check
   get_best_practices: the Audio API (AudioPlayer / AudioEmitter) replaces `Sound`.
4. ~~Phone-size check~~ done 2026-12-13 (see State after R6 part 2a).
5. Roll out to the other 13 as art arrives. **R6 exit:** a stranger can learn to play from the screen alone in one match.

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
* An MCP `execute_luau` script cannot keep a `RenderStepped` connection: to drive a test replay call `Replayer:Step()` in its own loop.
* A table that mixes array and string keys loses its string keys when `execute_luau` returns it: return a plain list or a plain map.
* `user_mouse_input` can hang under the Device Simulator; stop the task and do not count on it for touch tests.
* `tools/balance` takes ~2 minutes for 200 matches: run it in the foreground (a background `&` in a subshell died silently).
* A `ScreenGui` made with `Instance.new` uses GLOBAL ZIndex: labels inside a ZIndex-30 frame need ZIndex 31+, else they draw under it.
* In a test table literal, `{ field = nil }` does not override a default: set the field to nil after building the table.
* Strict mode also rejects `for k, v in props or {}` and `for _ in if x then a else {}`: give the list a typed local first.

## End of the R6 session (do this last)
* Update `CLAUDE.md` Status + Locked Mechanics, mark R6 DONE in `docs/ROADMAP.md`, add decisions to `docs/DECISIONS.md`, tick ART_PIPELINE's order of work,
  run `./check.sh`, commit, then rewrite this file for R7.

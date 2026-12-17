> **⚠️ OLD (tagged 2026-12-17).** Roblox was stopped (account banned over splash art). This file is kept for history only and is NOT the current plan. Start at `~/W2F/START_HERE.md`.

# NEXTUP — read this first, then continue

Rewritten at the end of every session. Last updated: **the user's art in the repo + Pyra -> Syra (2026-12-14, pushed)**.
Order (user, 2026-12-12): R4 board & replay -> R5 abilities -> **R6 HUD** -> R7 full W2F (done) -> R6.5 art / sounds -> R8 work mechanics (contracts + hiring) -> R9 mobile + faster
(6 players) -> R10 multiplayer -> R11 story -> R12 launch (phase table: top of `docs/ROADMAP.md`).

## HUD ART IS IN THE REPO (user, 2026-12-14) — not used by the game yet
* Source files only (PNG, not uploaded to Roblox). The game still draws initials on the cost / trait colour.
* `assets/units/<unit>/splash.png` (1456 x 816) for every unit (41 + Protector). Extra versions: `alesk/splash_2.png` + `splash_cast.png`,
  `nihila/splash_2.png`, `vyolith/splash_2.png`, `thorn/splash_2.png` (thornoriginal; `splash` = the newer THORN), `myna/splash_2.png`
  (`splash` = MYNAFINAL, 1024 x 1024 square). `protector/` = the user's "defender".
* Les / Lum: the user said "divide the duo by 2" (SPLASH_GUIDE: solos skipped, the duo covers them). The duo is the user's 4K upscale
  `les_lum_duo/splash.png` (5824 x 3264, 27 MB; the older "les lum duo" image was dropped by the user). `les/` = LEFT half (male stone giant,
  cold teal), `lum/` = RIGHT half (woman warrior, warm gold), each 2912 x 3264. Scale to 1024 before upload (Roblox cap).
* `assets/items/<item>.png` (1024 x 1024), 52 icons, named after the item in snake_case. One icon per prototype FAMILY (`cosmic_loom.png`
  serves Cosmic Loom I-IV). `emblem_base.png` = THE emblem medallion (ITEM_ICONS.md: one image for all 16 emblems, the HUD stamps each trait's
  symbol + colour on it). Desktop names checked against ITEM_ICONS.md prompts: `lums_glove.png` = Selini's Gloves, `omnilium's heart.png` = Omnilium's Book.
* Special-unit icons (SPLASH_GUIDE prompts): `assets/units/skeleton/icon.png`, `assets/units/invention/icon.png`.
* MISSING: no splashes missing any more (2026-12-14). Icons for Phaisa's Magic, Twin Snipers, Crown of the Seed, Orb of Echoes, the other special units, trait symbols.
* ~120 MB of PNGs in a PUBLIC repo (user OK'd committing them). Roblox caps images at 1024 px: splashes must be scaled down before upload.
* **To wire it (R6.5, ASK before uploading):** upload under the user's personal account (DECISIONS) -> ids into a table in `Client/Look.luau`
  (`UNITS.<Name>.splash`, an `ITEMS` table) -> shop cards, tooltips, item slots use the image, initials stay the fallback.

## Pyra is now SYRA (user, 2026-12-14)
Same id 105, same kit. Data, tools, tests, ROSTER_V2 and the art guides (LORE, UNIT_LOOKS, SPLASH_GUIDE, FRONT_VIEWS) renamed; DECISIONS logged. Two golden checksums moved only because unit names are hashed
(winner / end tick / event count unchanged).

## How the user works (read this)
* Blunt feedback; they want exactly what they show. For the HUD they gave a reference screenshot and said: "exact same, only colours
  and trait icons change". We match layout, sizes and behaviour 1:1 and draw our OWN frames / icons / fonts (no copied art).
  Do not invent panels, effects or themes they did not ask for (the dark "orrery" arena got a 1/10). Show screenshots after every step.
* Cost colours (user): 1 `#948353`, 2 `#1e3d18`, 3 `#1d4d49`, 4 `#4a151e`, 5 `#35287a` (`Hud/Style.Cost`, `Style.CostLight` for frames / text).
* Interest coins are public for everyone (user, 2026-12-13): `PlayerView.interest`.

## State now
* **Arena = the user's floating island**: `tools/blender/arena.py` (headless Blender) -> `assets/arena/Arena.glb` + textures + previews -> imported once by the
  user in Studio -> turned 180, colours set -> `src/Assets/Arena.rbxm` (Lune extract from the saved place, see below). Board ~80% of the platform, thin rim,
  benches one slot deep, braziers, a 5-socket gold holder per side, waterfall at the front-left beside your bench, Sun Shrine (left), Moon Gate (right),
  9 trees, 4 islets, clouds. `Board/Scene` animates it; `Board/Arena` draws the drag grid (your half + bench outlines, gold under the held unit) and the coins.
* **Camera** solves its position so both benches show (yours bottom, the enemy's top) between the HUD's top strip and shop bar.
* **HUD** (`Client/Hud/*`) on the reference layout: top strip (stage, round markers, players left, timer line), 10 item slots far left, trait rows beside
  them, players right (you on top), gear top right, planner button left of the shop, shop bar 1324 x 262 (level / XP, odds, gold, streak, lock, timer box =
  Ready; Buy XP + Refresh with F / D; 5 cards), "x / level" in the middle while a unit is held, sell zone, tooltips everywhere (engine-baked stats,
  per-star numbers lit), Team Planner, Settings (hotkeys, UI size, toggles), damage recap, toasts, banners, end screen. Old `Ui` is still used by the Replayer only.
* Placeholders: card art and trait / item icons are initials on the cost / trait colour until R6.5 art.

## NEXT SESSION: the user's playtest of R6 (ask them first, fix what they report)
Seen by Claude in Studio: arena, camera, shop bar, top strip, players, item column, grid look (switched on by hand). NOT seen yet — check each with a
screenshot and fix: tooltips (shop card, board unit, bench unit, fight unit, item, trait, odds, buttons), Team Planner, Settings (rebind a key, UI size,
toggles), damage recap during a fight, coins appearing at 10 / 20 gold, the "x / level" count while dragging, trait rows with units fielded, item drag onto a
unit, origin offers panel, scouting (click a player, Space back), end screen, a real hand drag (grid shows, gold hex, disappears on drop), the waterfall /
sun disc / moonstone motion, legacy chat really gone, phone size (Device Simulator, touch: hold a card to read it).
Then mark R6 DONE in ROADMAP + CLAUDE.md Status.

## Arena pipeline (if it must change)
1. Edit `tools/blender/arena.py`, run `/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P tools/blender/arena.py -- --preview <dir>`;
   look at `arena_game.png` (the game camera) and `arena_wide.png`. Keep every mesh under 20,000 triangles (the script splits and reports).
2. The user imports `assets/arena/Arena.glb` (File > Import; Name Arena; Insert Using Scene Position + Anchored) — or, once the place is saved to Roblox and
   `assets/arena` is an approved MCP upload folder, Claude uploads it (`open_cloud_invoke` POST /assets/v1/assets, user id 12177846248).
3. Turn the model 180 degrees about Y through the origin, re-apply the colours / materials by name (see the commit "Arena: the user's floating-island stage"),
   save the place, then extract: Lune `roblox.deserializePlace(...)` -> `Workspace.Arena` -> `roblox.serializeModel({ arena })` -> `src/Assets/Arena.rbxm`.
   Delete the Workspace copy afterwards (the client clones the asset).

## Lum returned (user, 2026-12-14) — 100 bot matches, report only (build/balance_lum.txt)
* 0 errors, 30.0 rounds a match, fights 26.2 s, 40.6% reach overtime, 1 hard-limit end.
* Lum (4): 335 boards, 57.3% top 4, place 4.16 (middle of the 4-costs). Omnilium (2): 52 boards, 94.2% top 4, place 2.33
  (needs Les, a 5-cost, so it is late-game boards: partly survivorship). Omnilium (1): 360 boards, 56.4% top 4.
* NOT retuned: the user decides. Open: the shield duration of THE OATH (Claude used 4 s).

## Playtest findings (user, 2026-12-14)
* FIXED: Hexagon module / Najmi prototype picks (and now contracts) changed the server but the client never got a new state
  (no match event fired). `Session.Handle` now resends the state after EVERY accepted command.
* FIXED: dragging a unit lit every hex it passed (`Arena.Highlight` never un-lit the previous spot). Now only the spot under the unit is lit.
  The user has to check it by hand (MCP drags do not arrive as drags).

**All work-mechanics ideas and decisions in one place: `docs/design/WORK_MECHANICS.md`.**
**Also decided 2026-12-14: launch with 6 players; the Train (units ride to the other island for away fights, simple, R6.5) — both in that file.**

## WORKERS = our avatars (user, 2026-12-14: "note them, don't create anything now")
* Name: **Workers** (the game is Work to Fight). Three to start. COSMETIC ONLY (chibi-style avatars): no stats,
  no gameplay effect. Each player has one on their island and moves it with the cursor (click / tap the ground -> it walks there). Emotes later.
* Must be unique, our own design (no copied look). The user picks the three concepts; ASK before modelling anything.
* Multiplayer rule still applies: the server owns the worker's position (the client sends "move to"), everyone sees everyone's.
* Pipeline when we build them: same as the units (docs/ART_PIPELINE.md, Blender headless -> glb -> user import -> .rbxm).

## WORK MECHANICS = our replacement for the usual carousel AND augments (user, 2026-12-14)
* We have neither a carousel nor augments. "Working" mechanics are the extra layer that fills those two slots. Belongs to R8
  (gods DELETED by the user, 2026-12-14). Nothing decided, nothing built; the user designs it, Claude only proposes. ASK.
* **ROUND STRUCTURE (user, DECIDED 2026-12-14; replaces the x-7 creep timing below):**
  ```
  Stage 1:   1-1 Creep   1-2 Creep   1-3 Creep                              (start of the game only)
  Stage 2:   2-1 PvP*    2-2 PvP     2-3 Hiring   2-4 PvP   2-5 PvP   2-6 Creep
  Stage 3+:  x-1 PvP     x-2 PvP*    x-3 Hiring   x-4 PvP   x-5 PvP   x-6 Creep
  * = contract pick on that round's planning phase, which is LONGER so players have time to think.
  ```
  Contracts: the FIRST one is on the first combat (2-1); every later one on the 2nd combat after the creep round (3-2, 4-2, 5-2 ...).
  Config: `roundsPerStage = 6`, `pveRoundInLaterStages = 6`, hiring at round 3 of every later stage, a contract-round list
  {2-1, 3-2, 4-2, ...} with its own longer planning time. Hiring round timing is NOT tied to the creep rounds (user).
  Built for 6 players (R9 mobile), so two PvP fights per half-stage.
* **CONTRACTS — BASIC SET BUILT (2026-12-14), placeholders to rework HARD with the user.** `Match/Contracts.luau`.
  Three per match ONLY (user). Tiers Coal < Ruby < Diamond; each contract round's tier is rolled from the match seed, the
  same for the whole lobby, so it changes every game. Each player gets 3 different contracts of that tier (own stream, never
  one already signed) and signs one (`sign_contract`); an open offer is signed (the first) when Planning ends. Planning is
  20 s longer on those rounds. Basic set: Economy = Signing Bonus (8/14/22 gold now), Steady Wage (+1/2/3 gold a round),
  Training Course (+1/2/3 XP a round); Combat = Hazard Gear (+10/20/35 Armor & MR), Health Plan (+80/160/280 Health),
  Performance Bonus (+6/12/20% damage), via `SideContext.teamMods`. HUD: the offers row ("RUBY CONTRACT · SIGN ONE").
  Bots: economy first, combat after. NOW at 2-1 / 3-2 / 4-2 of today's 7-round stages; moves with the round structure.
  Not shown yet: the signed contracts anywhere in the HUD (ASK where: a strip by the traits?).
* **Rework direction (user asked Claude's opinion, 2026-12-14; nothing decided):** make them REAL contracts = terms +
  deadline + pay + penalty, e.g. "win 3 player fights before 4-1 -> 2 components; fail -> lose 6 Health", "end 2 rounds
  above 50 gold -> +1 interest cap", "field 3 Nature by 3-5 -> a Nature emblem". Coal = small ask, small pay, no penalty;
  Diamond = hard ask, big pay, real penalty. ASK the user before building any.
* Still to design with the user: what the hiring round offers (Claude's idea: units with an item each on a moving line,
  lowest HP picks first, your Worker walks over to grab one; a fair source for Seed / Orb).

## AFTER THE PLAYTEST: creep (PvE) rounds (user, 2026-12-13: "write it down, don't do it now")
The user asked for creep timing. Do these as numbered, committed steps after the usual start of session (below). Ask the user only
where it says ASK.
1. **Timing — SUPERSEDED (user, 2026-12-14): stages are 6 rounds, creep at x-6; see "ROUND STRUCTURE" above. Read every "x-7" below as "x-6".**
   Old text: keep stage 1 = 1-1..1-3 all creeps (`firstStagePveRounds = 3`), set `pveRoundInLaterStages = 7` in `Match/Config.luau` (the last round
   of each 7-round stage). Check `Config.IsPveRound`, `StageOf` and the round counts still add up. ASK only if the user wants a carousel.
2. **Encounters for 2-7, 3-7, 4-7, 5-7, 6-7, 7-7+.** Today `Pve.Select` finds nothing for them, so the round is fought by nobody (log nil).
   Each needs an encounter in `tools/data_src/pve.json`, stronger every stage (a different camp each stage, bosses late). The C++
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
6. **Losing a later creep round** costs Health from stage 2 (`pveLossDamageFromStage = 2`): keep; check `Config.PlayerDamage`
   for PvE losses makes sense against monsters (survivor count).
7. **Ripple checks:** tests that assume no PvE after stage 1 (`tests/match.luau`, `session.luau`, `views.luau`, `origins_match.luau`),
   `tools/balance` (rounds per match, PvP fight stats skip PvE), the Bot (plays PvE rounds the same), origins that count only player
   combats (Selini, Najmi, Phaisa: PvE must NOT count), the client (banner "Monsters!", coach hint, fight view vs monsters). Run 200 bot
   matches; write the new mean rounds per match into ROADMAP.
8. Update CLAUDE.md Locked Mechanics (Economy / MatchManager lines say "PvE = 1-1..1-3"), ROADMAP, DECISIONS, then this file.

## R6.5 — sounds, VFX, models, animations, art (later; user, 2026-12-13)
Everything from the old R6 that is not HUD: the Alesk pilot and the other units' models (docs/ART_PIPELINE.md, docs/units/*.md), animations,
per-ability VFX on top of the shared set, sounds (Audio API; uploads only after the user says yes, under their personal account), HUD art
(portraits, trait / item icons, splash). The "R6 part 2 plan" further down is the R6.5 plan now.

## Multiplayer rules stay in force until R10 (user)
All game state on the server; the client only sends requests and shows what it receives; every command validated; no shortcut that only works for 1 player.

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

## Open questions for the user
* ROSTER_V2 text vs engine data (3-star values): Bone Skull Bash 385 vs 380, Fern Verdant Bloom 385 vs 380, Nyx Nightfall shield 565 vs 560.
  Nothing in DECISIONS explains it. The doc text is what players read now. Which number is right?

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
* Studio MCP mouse input uses viewport coordinates INCLUDING the 58 px top inset (`WorldToScreenPoint` + 58). A held-button drag through the MCP mouse tool does NOT arrive as a drag: test drags by hand or drive the code directly.
* Studio MCP screenshots skip BillboardGuis: ask the user to look at anything drawn on a billboard.
* Never change a list while a callback can reach it: a shield burst can break (and burst) another unit's shields, so expiry collects first, then bursts.
* An MCP `execute_luau` script cannot keep a `RenderStepped` connection: to drive a test replay call `Replayer:Step()` in its own loop.
* A table that mixes array and string keys loses its string keys when `execute_luau` returns it: return a plain list or a plain map.
* `user_mouse_input` can hang under the Device Simulator; stop the task and do not count on it for touch tests.
* `tools/balance` takes ~2 minutes for 200 matches: run it in the foreground (a background `&` in a subshell died silently).
* A `ScreenGui` made with `Instance.new` uses GLOBAL ZIndex: labels inside a ZIndex-30 frame need ZIndex 31+, else they draw under it.
* In a test table literal, `{ field = nil }` does not override a default: set the field to nil after building the table.
* Strict mode also rejects `for k, v in props or {}` and `for _ in if x then a else {}`: give the list a typed local first.
* The glTF importer turns the model 180 degrees about Y and drops every flat (untextured) colour: fix both on the model before saving the .rbxm.
* Roblox images are capped at 1024 px: use tiling textures with world-planar UVs (tools/blender/arena.py `box_uvs`), not one big baked atlas.
* `bl_kit.read_factory_settings` resets Blender: run generators HEADLESS (`/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P script.py -- args`), never in the user's open Blender (it would kill the MCP add-on).
* MCP uploads only work for places saved to Roblox; for a local .rbxl the user imports by hand (File > Import, ⌘M; Name = Arena, tick Insert Using Scene Position + Anchored).
* The place runs the LEGACY chat (ChatVersion = LegacyChatService): only `StarterGui:SetCoreGuiEnabled(Chat, false)` hides it, retried until the core scripts are up.
* Strict typing infers a table literal's element type from its first entry: mixed child lists (`{ corner, stroke, gradient }`) need `{ any }` parameters.
* Rojo must be reconnected after Studio reconnects (widget `Connect`, then `Accept` the sync); check that new .rbxm assets actually arrived.

## Start of session (do this in order)
1. Read `CLAUDE.md`, this file. `export PATH="$HOME/.rokit/bin:$PATH"` and `./check.sh` must say `ALL CLEAN` (it also type-checks the client when
   `build/globalTypes.d.luau` exists).
2. Studio MCP on `W2F.rbxl` (Desktop); `rojo serve` running, Rojo widget Connect + Accept; check `ReplicatedStorage.Assets.Arena` has 38 MeshParts.
3. Ask the user for the playtest result, then work through it. Commit after each step; push only when the user says so.

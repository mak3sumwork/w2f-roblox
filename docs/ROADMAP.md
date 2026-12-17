> **⚠️ OLD (tagged 2026-12-17).** Roblox was stopped (account banned over splash art). This file is kept for history only and is NOT the current plan. Start at `~/W2F/START_HERE.md`.

# W2F Roblox — Roadmap

Each phase ends with an **exit check**. Each bullet is about one Claude Code session. Don't start a phase before the previous exit check passes.
Mark phases DONE here (with the date and what's still open) in the same change that finishes them.

## Phases at a glance (numbers = the order we build them)
| Phase | What | Status |
|---|---|---|
| R0 | Project setup (Rojo, Lune, tests, check script) | DONE 2026-12-12 |
| R1 | Engine core: the fight simulator (headless) | DONE 2026-12-12 |
| R2 | Match rules: shop, pool, economy, PvE, bots (headless) | DONE 2026-12-12 |
| R3 | Server glue + 2D debug client: first playable in Studio | DONE 2026-12-12 |
| **R4** | **Real board & replay (3D arena, camera, drag-and-drop, readable fights)** | **IN PROGRESS** (built 2026-12-13, user playtest open) |
| R5 | Abilities for the first 14 champions | DONE 2026-12-13 |
| **R6** | **HUD / UI: every screen looks and acts great (our own art and words, never copied)** | **NEXT** (user, 2026-12-13) |
| R6.5 | Sounds, VFX, models, animations, art (icons, portraits, splash) | effects + rig path built in R6 part 1/2a |
| R7 | **All champions, abilities and items: the full W2F game** | DONE 2026-12-13 |
| R8 | Work mechanics: contracts (replace augments) + the hiring round (replaces the carousel), on the user's round structure (NEXTUP). Gods deleted (user, 2026-12-14) | |
| R9 | **Mobile + faster game: 6 players, shorter rounds and fights, phone layout** | |
| R10 | Multiplayer (several humans, reconnect, lobby + matchmaking) | |
| R11 | Story mode (single player) | |
| R12 | Launch (profiles, leaderboard, cosmetics, store page) | |

Why this order (user, 2026-12-12): **the game must be the full W2F game (every champion with its ability) against 7 bots before multiplayer and story
mode.** Then the mobile + faster version (R9, a whole new pace), then multiplayer, then story mode last. Until multiplayer, its rules still hold: all state on the server, the client only sends requests
and shows what it receives, every command validated, no shortcut that only works for one player.
Solo vs 7 bots is playable in Studio at every phase from R3 on. Publishing (e.g. solo vs bots for friends) is the user's call at any point; never without asking.
(Renumbered twice on 2026-12-12; the old numbers in commit messages before that day's end do not match this table. See DECISIONS.)

> Honest scope note: the C++ game has 49 champions, 9+ classes, trait system v2, 55 items, Mother Nature, bots and a whole UE5 client.
> Rebuilding all of that on Roblox alone is many months. The MVP below is deliberately small: **a full, fun match with 13 champions** beats a
> half-working port of 49. Content gets added back in R7 once the engine and the client are solid.

## MVP content (allow-list for `tools/convert_data`)
The roster is **`docs/design/ROSTER_V2.md`** (36 champions since Lum returned on 2026-12-14, 8 origins + 3 unique traits, 7 classes, one stat formula). The old
`../w2f/server/data/champions.json` is NOT the roster any more: use it only for the data FORMAT and for abilities that were kept.
* **First batch (R1–R3): 14 champions**, chosen by the user (2026-12-12): **Bit, Bone, Mira, Nyx, Pyra, Rot, Fern, Lunis, Baira, Cyla,
  Faire, Ravik, Soul, Alesk.** The allow-list for `tools/convert_data` is exactly this list. Their new primitives: Bone (self-revive),
  Rot (DoT jumps on death), Fern (overheal -> shield), Ravik (recast on kill), Alesk (taunt, shield burst), Pyra / Bit / Cyla (small ones),
  plus the C++ ports in ROSTER_V2 section B. Build each primitive when its champion enters the game.
* **The other 21 champions** come in later batches (R7). The full roster stays `docs/design/ROSTER_V2.md`.
* **Before multiplayer (R10): the full roster** (the user's rule: the full W2F game first).
* **Full roster: all 35** (R7). Build each new primitive only when a champion that needs it enters the game.
* **MVP traits: the 7 classes + Helios only.** Other origins need match-level systems (ROSTER_V2 "Engine work" section C) and come in R7.
* **MVP items = the 8 components + 8 items from `docs/design/ITEMS.md` (marked MVP there):** Sayona's Casket, Fishtank, Soul's Sword, Full Kit, Final Rampart,
  Twin Snipers, Overcharger, Pulsing Heart. Together they use every component. Combining two components that make a non-MVP item is refused (`NoRecipe`).
  The other 28 items, the emblems, Seed/Orb, the Najmi Prototypes and the Item Remover come in R7. No Mother Nature / contracts / hiring yet (R8).

## R0 — Project setup — DONE 2026-12-12 (Studio Play check passed the same day)
* Create `rokit.toml` (rojo, wally, lune, selene, stylua, luau-lsp), `default.project.json` per ARCHITECTURE, `selene.toml`, `stylua.toml`,
  `.luaurc` (`"languageMode": "strict"`), `.gitignore` (`build/`, `Packages/`, `sourcemap.json`).
* `tests/init.luau`: a tiny CHECK runner for Lune (like the C++ `CHECK` macro: file, line, expected/actual, total pass/fail, exit code 1 on fail).
* `tests/isolation.luau`: fails if `src/Shared/**` mentions `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`,
  `Vector3`, `CFrame`.
* Hello-world `Main.server.luau` / `Main.client.luau` that print the loaded data count.
* **Exit:** `rokit install && lune run tests` is green; the user runs `rojo serve`, connects Studio, presses Play, sees the prints.

## R1 — Engine core (headless) — DONE 2026-12-12
* `Fixed`, `Rng` (xoshiro128** with `bit32`, named streams), `Hex` (+ BFS path) with tests.
* `Types.luau` + `tools/convert_data` + `Data/Validate` for the MVP allow-list.
* `Unit` + basic combat: move to nearest enemy, attack with attack speed / range / armor, deaths, end of fight. `CombatLog` + checksum.
* Mana + abilities: Damage, Shield, Heal, Status, DoT + targeting set. Overtime + hard limit.
* `tools/sim_fight`: prints a fight log as text for two hand-written boards.
* **Exit:** 100+ checks green; same seed → same checksum; `lune run tools/sim_fight` shows a believable fight between two MVP boards.
* **Done:** 543 checks green (`./check.sh`); same seed gives the same checksum; `lune run tools/sim_fight` shows a believable 27 s fight; 120 random fights with the real roster all replay cleanly.
* **Still open from R1:** the primitives for the other 10 champions (built when each champion's batch enters, see ROSTER_V2 "Engine work"); crits on abilities; heal/shield scaling; the Studio Play check of the string requires.

## R2 — Match rules (headless) — DONE 2026-12-12
**Result (`lune run tools/balance -- --matches 200 --seed 1000`):** 200 bot matches, 0 errors, pool + roster integrity checked after all 146,516
actions, 0 fights to the hard limit, no champion above 65% top 4 (highest: Nyx 63.9% on 119 boards). **Open:** mean PvP fight 30.5 s (target
15–25 s): only 25% of fielded units have an ability (10 of 14 champions fight with basic attacks until their primitives land), so fights run on
attack damage alone; re-measure after the ability batches. Bastion (2) boards place top 4 71.6% of the time (a trait, watch it).
Trait / item readings to confirm with the user are in `docs/DECISIONS.md` (2026-12-12 entries).
* `Config`, `SharedPool` (+ integrity check), `Shop` (level odds, reroll, tier fallback), `Roster` (bench/board, star-ups, board = level).
* `PlayerState` (gold, interest, streaks, XP/levels, HP) + `MatchManager` phases (Planning 30 s → Combat → Resolution 3 s), pairings,
  player damage by stage + survivors, elimination, PvE 1-1..1-3.
* Traits + items in fights. `Bot.luau` (port the C++ bot economy rules from `CLAUDE.md` "Bot economy" in the original repo, simplified).
* `tools/balance`: 8 bots, N matches, win rate per champion/trait, mean fight length.
* **Exit:** 200 bot-only matches finish with no error, pool integrity holds every action, mean fight ~15–25 s, no champion above ~65% top-4.

## R3 — Server glue + 2D debug client (first playable in Studio) — DONE 2026-12-12
* Built: `Shared/Protocol` (commands, Validate, Views, Feed, RateLimiter, Session) tested in Lune; `Server/Lobby` + remotes; a 2D debug client
  (`Client/App`, `Arena`, `Net`, `Ui`): shop row, gold/level/XP, bench + board as flat hexes, traits, players with HP, tap-to-select / tap-to-place
  (mouse and touch), combat replay as moving blocks + floating numbers.
* Exit checked through the Studio MCP: a whole match from 1-1 to 8th place, the rest fast-forwarded, `match_over`, a new match 15 s later. Clicks verified:
  place on the board, buy, refused buy (no gold), Ready; the rest was played by a test driver sending the same commands as the buttons.
* Open: the user has not played a match by hand yet.

## R4 — Real board & replay (IN PROGRESS: everything below is built; open: the user's playtest, old .glb art)
* 3D hex arena built in code (`Client/Board/Arena.luau`): tiles in the engine's odd-r coordinates, bench slots, your board and the opponent's mirrored;
  hex <-> world math in a pure module tested in Lune first.
* Fixed angled camera over your half; away fights turn the view around (works for any seat and for a spectator).
* Placeholder unit models (old W2F `.glb` art where it fits: source in `assets/`, imported `.rbxm` in `src/Assets`), star pips, item icons, HP/mana bars.
* Drag-and-drop with hex highlight (valid = green, invalid = red), sell by dropping on the shop; tap-to-select / tap-to-place stays. A drop only sends
  `move`: the unit snaps back until the server's state says otherwise.
* Readable replay with the presentation contract: windups, projectiles with flight time, spell areas, DoT tints, death fades, overtime banner.
* **Exit:** a fight is readable: you can tell who's attacking whom, when a spell lands, and why a unit died.

## R5 — Abilities for the first 14 champions (DONE 2026-12-13)
* Done: all 10 spells + every passive of the 14 as general primitives (docs/PORTING.md "R5 primitives"); `convert_data` reports nothing "not built yet";
  200 bot matches clean, mean PvP fight 22.5 s, top champion Ravik 61.5% top 4. Replayer shows every new event.
* Open: the cheap 1-costs place low in bot games (Rot 17.5%, Bit 18.4% top 4; few boards, mostly early / losing ones): look again in R7 with the full roster.
* Build the missing engine pieces (ROSTER_V2 "Engine work" A + B, only those the first 14 need) and turn on the 10 left-out spells and the 3 left-out
  passives: Bit (dash behind the target), Mira (damage-redirect tether), Pyra (growing line pierce), Lunis (cone, opening leap + untargetable,
  kill-drop aggro), Baira (waves on the densest group), Cyla (Spin-Up stacks + form switch), Faire (damage-scaled stun, cast on death), Ravik (blink to
  lowest Health, recast on kill), Soul (permanent stat steal, permanent shield, cannot be healed), Alesk (taunt + shield burst, Helios Plating);
  passives: Bone (self-revive), Rot (poison jump on death), Fern (overheal becomes a shield). `lune run tools/convert_data` lists them.
* Each piece = a general primitive + tests (never `if champion == X`); data in `tools/data_src/champions.json`; update the goldens deliberately.
* **Exit:** `convert_data` reports nothing "not built yet" for the 14; 200 bot matches clean; mean PvP fight 15-25 s; no champion above ~65% top 4.

## R6 — HUD / UI (split 2026-12-13 by the user: effects, sounds and models moved to R6.5)
* The user: "all ui good, beautiful, but don't copy it; all settings just like that". Same
  layout logic, controls, hotkeys, tooltips and feedback as planned; our own art, colours, fonts and words (no copied art, icons or names).
* **Don't touch the effects** (Client/Combat/Vfx, the replayer's VFX) in R6.
* The full spec and the order of work are in NEXTUP.md "R6 — HUD".
* **Exit:** the user plays a match and says the HUD feels right; a stranger can learn to play from the screen alone in one match;
  every action works with mouse, hotkeys and touch; nothing overlaps at phone size.
* Done before the split (2026-12-13, kept): UI pass 1 (shop cards, trait rows, info panel with the docs' texts, item preview, coach,
  banners, end screen), origin offers panel, phone pass (MIN_TEXT, hold-to-read), plants excluded from the board count.

## R6.5 — Sounds, VFX, models, animations, art
* Champion models: the user's art pipeline (docs/ART_PIPELINE.md; Meshy / Blender -> .rbxm in src/Assets/Units, `AnimationController`).
  The rig path is PROVED with a stand-in R15 rig (2026-12-13). Alesk pilot first, then the other 34 + the 5 special units.
* Animations (idle / walk / attack / cast, cast moment), uploaded under the user's PERSONAL account (DECISIONS).
* VFX per ability (the shared set in `Client/Combat/Vfx` exists; per-champion effects where the shared one can't sell the spell).
* Sounds: Audio API (AudioPlayer / AudioEmitter), CC0 set in `../w2f/server/docs/sfx/`, ElevenLabs for spells; uploads only after the user says yes.
* Art for the HUD: champion portraits for shop cards and tooltips, trait icons, item icons, splash art (R6 uses placeholders for these). The user's splashes + item icons are in `assets/units/*/` and `assets/items/` since 2026-12-14 (NEXTUP), not wired yet.
* **Exit:** every unit has its model + animations + sounds; every ability reads on screen; the user signs off on the look.

## R7 — All champions, abilities and items (the full W2F game) — DONE 2026-12-13
* **Done 2026-12-13 (user asked to do every champion ahead of finishing R6):** all 35 champions with their abilities and passives, in 3 batches
  (docs/PORTING.md "R7 primitives", tests/roster_r7). 200 bot matches with the full roster: 0 errors, mean fight 25.0 s, 0 hard-limit ends.
  Client replays every new event (Spawn, Out/Return, Swap, Trap, Zone, MaxHp, Grow); 5 full-roster fights played through the replayer in
  Studio with no errors.
* **Done the same day (user: "do the origin traits ... do the missing items too"):** every origin (fight + match systems, Match/Origins),
  every item kind (36 items, Seed / Orb, 16 emblems, 24 Najmi Prototypes, Item Remover), 5 special units (plants, Vyolith, Phaisa Queen),
  origin offers in the client. 200 bot matches: 0 errors, 156k actions checked, mean fight 24.6 s, 0 hard-limit ends.
* **Left for later:** balance (5-costs and Sunna on top, 1-costs low: build/balance.txt); the choices in DECISIONS marked NEEDS USER
  CONFIRMATION; Protector's heal / cast shield (no numbers in the design); bosses dropping finished items from stage 4 (no stage-4 PvE yet).
* **Was open in R7 (now done):** the 7 origins' systems (Helios is in; Selini, Phaisa, Coregons, Hexagon, Najmi, Nature + Omnilium / Blade Brothers /
  Hexa uniques: ROSTER_V2 "Engine work" C), the other 28 items + emblems / Seed / Orb / Item Remover, balance (Aureon 89% top 4, 1-costs
  12-29%: first look in build/balance.txt), the Hexa trait text is referenced by Hexa's passive but not shown (origin not built).
* Add champions in batches of ~8 (each batch: convert, port any missing primitive, test, balance sim). Cost 4–5 units, more traits.
* Emblems, Seed/Orb, Item Remover, trait system v2 extras one by one (each needs its primitive + tests).
* Includes the other origins' match-level systems (ROSTER_V2 "Engine work" C) and the other 28 items.
* **Exit per batch:** balance sim has no extreme outlier, every ability's text matches what it does.
* **Exit:** all 35 (now 36 with Lum) champions with their abilities, every trait and item in; 200 bot matches clean; the game plays like W2F vs 7 bots.

## R8 — The new systems (user's redesign)
* The user's **work mechanics**: contracts (instead of augments) and the hiring round (instead of a carousel); gods DELETED (user, 2026-12-14). Design doc first
  (`docs/design/contracts.md`, `docs/design/hiring.md`), then data + primitives, then UI. Claude Code: **ask the user for the design; don't invent it.**
* Mother Nature only if the new systems don't replace her.

## R9 — Mobile + faster game (right before multiplayer)
* **6 players per match** instead of 8 (`Match/Config.playerCount`; the lobby seat limit and `tools/balance` must read it, not a hard-coded 8).
* **Faster pace:** shorter Planning / Resolution, shorter fights (combat timings, overtime start), possibly fewer rounds per stage; every number in
  `Match/Config` / `CombatConfig`, re-balanced with `tools/balance` (pool sizes per cost were sized for 8 players).
* **Phone layout:** touch-first UI (big targets, tap-to-select / tap-to-place, drag optional), portrait/landscape check with the Device Simulator, performance budget
  on a low-end phone (units on screen, particles, textures).
* **Exit:** a 6-player match vs bots plays well on a phone and is clearly shorter than the R7 game; 200 bot matches clean at the new numbers.

## R10 — Multiplayer
* Several humans in one server (Studio "Local Server" test with 2–4 players), bots fill after 30 s.
* Disconnect = seat becomes a bot (keeps playing); reconnect within the match takes it back.
* Start place (lobby) + `TeleportService` reserved server per match; queue for 2–8 humans.
* Uses the finished client: the point is to prove sync, privacy and anti-exploit with several real players.
* **Exit:** 4 people (friends) play one match together with no desync and no exploit through a modified client (test by firing bad commands).

## R11 — Story mode (single player, last)
Design: `docs/design/STORY_MODE.md`. Claude Code: **the lore, chapters and characters come from the user** (`../w2f/W2F_GameDesignDocument.md`
section 1 + what they write). Build the systems; don't invent the story.
* `Shared/Story/` (pure Luau): chapter + mission data, mission rules, star ratings. A mission = a sequence of fights against **hand-built enemy
  boards** (data, not bots), with optional modifiers (fixed starting units, limited gold, a banned trait, a boss with a special ability).
* Reuses the engine unchanged: every story fight is `CombatSimulator.Simulate(...)`. A mission is a small `StoryMatch` (no shared pool, no
  other players), so it can be tested headless like everything else.
* Story server: one player per server (or a private server), reached from the lobby; no matchmaking.
* Progress in DataStores: missions cleared, stars, unlocked champions/cosmetics. Rewards are **cosmetic or story unlocks**, never power in PvP.
* Dialogue + cutscene-lite: portraits + text boxes between fights, camera moves on the arena. No full cinematics.
* **Exit:** chapter 1 (5–8 missions) playable start to finish, progress survives leaving and rejoining.

## R12 — Launch
* DataStore profiles (wins, top-4s, rank), a leaderboard, daily first-win bonus (cosmetic currency only).
* Cosmetics shop (board skins, unit skins, emotes) — never gameplay power.
* Thumbnail, icon, description, a 30 s trailer; private test with friends → public.

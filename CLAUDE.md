# CLAUDE.md — W2F Roblox project memory

W2F Roblox is a **port of the W2F auto battler to Roblox**, written in **Luau** and synced into Roblox Studio with **Rojo**.
The original game lives in a separate repo (cloned at `~/dev/w2f`), `github.com/mak3sumwork/w2f` (a C++17 deterministic server + a UE5 client). That repo is the
**design and rules reference**. This repo is a new code base: we port the *ideas, rules and data*, not the C++ line by line.

Clone both repos side by side so you can read the original while working:

```
~/dev/w2f          <- C++ original (read-only reference: GDD, data/*.json, src/, docs/)
~/dev/w2f-roblox   <- this repo
```

The canonical design is still `../w2f/W2F_GameDesignDocument.md`. Where Roblox forces a change, write it down in `docs/DECISIONS.md` (one line per decision).

**First read `NEXTUP.md`** (what to do this session; rewritten at the end of every R-session).
Items live in `docs/design/ITEMS.md`, the roster in `docs/design/ROSTER_V2.md`, work mechanics (Workers, contracts, hiring round) in `docs/design/WORK_MECHANICS.md`.
Then read these before your first change: `docs/ARCHITECTURE.md`, `docs/PORTING.md`, `docs/ROADMAP.md` (what we are doing now).
The plan: the full W2F game vs bots first, then PvP multiplayer, then a **story mode** last (`docs/design/STORY_MODE.md`). Story lore and missions come from the user — never invent them.

## Toolchain & Commands
Tools are pinned in `rokit.toml` (Rokit is the toolchain manager; install once with its installer, then `rokit install` in the repo).

| What | Command |
|---|---|
| Install pinned tools (rojo, wally, lune, selene, stylua, luau-lsp) | `rokit install` |
| Install packages | `wally install` |
| Live-sync files into Studio (the user runs this; Studio needs the Rojo plugin) | `rojo serve` |
| Build a place file without Studio | `rojo build -o build/W2F.rbxl` |
| **Engine tests (headless, no Studio)** | `lune run tests` |
| One test file | `lune run tests combat` (no `--`: Lune passes it through as an argument) |
| Lint | `selene src tests tools` |
| Format | `stylua src tests tools` (check only: `stylua --check src tests tools`) |
| Type check (pure code) | `luau-lsp analyze --platform=standard src/Shared` |
| Type check (Roblox scripts) | `luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src` (sourcemap via `rojo sourcemap -o sourcemap.json`; needs the Roblox definitions file) |
| **Everything at once** | `./check.sh` (tests, selene, stylua, types, rojo build) |
| Regenerate the data tables (from `tools/data_src/*.json`, allow-list in `tools/mvp_roster.luau`) | `lune run tools/convert_data` |
| Print a fight as text | `lune run tools/sim_fight -- --seed 7` (add `--quiet` for the summary only) |
| Balance simulator (many bot matches, headless) | `lune run tools/balance -- --matches 200 --seed 1000` |

* **A change is not done until `./check.sh` is clean** (`lune run tests`, `selene`, `stylua --check`, the type check and `rojo build`). You can run all of these yourself, and playtest through the Studio MCP;
  for anything you hand to the user, tell them exactly what to look at in a playtest ("press Play, buy a unit, drag it onto the board:
  the hex should light up green").
* Do **not** commit or push unless the user asks.

## Layout
```
src/
  Shared/        -> ReplicatedStorage.Shared      pure Luau, NO Roblox APIs (runs in Studio AND in Lune)
    Engine/      combat simulator, hex math, rng, abilities, traits, items, statuses
    Match/       match manager, player state, shop, shared pool, economy, bots
    Data/        init.luau (validates on load) + Validate.luau + Generated/ (written by tools/convert_data, never edit by hand)
    Protocol/    command + message definitions, validators (shared by client and server)
    Story/       story mode: chapter/mission data + StoryMatch (single player vs hand-built boards)
  Server/        -> ServerScriptService.Server    Roblox glue: lobby, remotes, match runner, DataStores
  Client/        -> StarterPlayer.StarterPlayerScripts.Client   UI, board view, combat replay, input
  Assets/        -> ReplicatedStorage.Assets      .rbxm models / VFX (placeholders first)
tests/           Lune test runner + test files (engine + match only)
tools/           Lune scripts: convert_data (+ data_src/*.json, mvp_roster.luau), sim_fight, later balance sim
docs/            ARCHITECTURE, PORTING, ROADMAP, DECISIONS, PROTOCOL
```

## Hard Rules (carry these over from the C++ project, they are why it worked)
* **Server-authoritative.** The client never decides anything: gold, shop, rolls, fights, damage, items. The client only *sends requests*
  ("buy slot 3") and *shows* what the server sends. Treat every RemoteEvent argument as hostile: check type, range, ownership, phase, and
  rate-limit per player. A rejected request changes nothing.
* **`Shared/Engine` and `Shared/Match` are pure Luau.** No `game`, `workspace`, `Instance`, `task`, `Random`, `tick()`, `os.clock()`, no
  Roblox datatypes (`Vector3`, `CFrame`, `Color3`). That is what lets Lune run the engine headless in tests and lets Claude Code verify logic
  without Studio. A test enforces it (`tests/isolation.luau` greps for forbidden globals).
* **Fights are pure functions**: `Simulate(boardA, boardB, traits, items, seed) -> CombatLog`. Simulated instantly on the server, never
  mutating player/economy state; the match applies the result afterwards. The client **replays the log**; it never simulates.
* **Fixed 30 ticks/second inside the simulator.** Time is integer ticks, never seconds or `os.clock()`.
* **Integer math in game rules.** Luau numbers are doubles; integers are exact up to 2^53, so keep every gameplay value an integer:
  use `//` (floor division) and percent-of-100 math, never `/` followed by rounding in random places. Write one helper (`Fixed.lua`:
  `PercentOf(x, p)`, `MulDiv(a, b, c)`) and use it everywhere.
* **Deterministic.** Same seed + same inputs = same log. Our own RNG (`Engine/Rng.luau`, pure Luau, named streams like the C++ one), never
  `Random.new` or `math.random` in rules. **Never let `pairs()` order matter** for gameplay: dictionary order in Luau is unspecified.
  Iterate arrays with `ipairs`, or sort keys first; every sort needs a total order (tie-break on unit id).
* **Data-driven.** Champions, abilities, traits, items, PvE are data tables. A new champion = data + generic effect primitives, **never**
  `if champion.name == "Alesk"`. If data can't express something, add a general primitive, document it in `docs/PORTING.md`, test it.
* **Tick phases** (same as C++): expire -> act (units only *declare* attacks / casts / moves) -> resolve (mana, effects, damage, statuses,
  hooks, deaths) in ascending unit id. Only the resolve phase mutates HP / positions.
* **The shared champion pool is finite.** Every copy is in exactly one place (pool, a shop slot, a roster). `VerifyPoolIntegrity()` runs
  in tests after every action.
* **Privacy**: gold, shop and bench go only to their owner; boards are public; a combat log goes to the fight's participants (others can ask).
* **Original names only.** No champion, ability, item, unit or trait may reuse a name from League of Legends, TFT, Valorant, Dota 2 or other big games (Briar, Vex, Astra, Rift Herald and Fishbones were already renamed for this). Generic words (Assassin, Marksman) are fine. When unsure, ask the user.
* `--!strict` at the top of every file. Types for every public function and every data shape (`Types.luau`).
* Match the style around you. No dead code, no commented-out blocks. Add a test for every rule you add.

## Roblox-specific Rules
* Remotes live in one place (`ReplicatedStorage.Remotes`, created by the server at start). One `RemoteEvent` for commands (client->server),
  one for messages (server->client). No `RemoteFunction` from server to client (a client can hang it).
* Combat logs can be big: send them with a **reliable** RemoteEvent. Never an `UnreliableRemoteEvent` for game state (it drops payloads over
  1000 bytes and never resends). Compress with the `buffer` type later only if measured size is a problem.
* No `Humanoid` on board units (expensive, physics fights us). Units are anchored models moved by CFrame tweens on the client.
* Physics off for everything gameplay (anchored, `CanCollide = false`, `CanQuery` only where clicks need raycasts).
* DataStores: only in `Server/Persistence`, wrapped in `pcall`, with retries and session locking. Never save mid-match state there.
* Monetization (later): cosmetics only (board skins, unit skins, emotes). **Never pay-to-win**: no gold, rerolls, items or units for Robux.

MCP safety:
* All code lives in src/ and reaches Studio only through Rojo. NEVER
  edit, create or delete scripts inside Studio through the Studio MCP:
  Rojo syncs files → Studio only, so the next sync silently overwrites
  any change made in Studio, and git never sees it.
* Use the Studio MCP only to: start/stop playtests, read Output errors,
  inspect the DataModel, run test code, and insert/position models.
* If a fix is found while testing in Studio, write it into the files in
  src/ and let Rojo sync it. Never "fix it in Studio".
* Models (from Blender or anywhere): source files (.blend, .fbx, .glb)
  go in assets/ in the repo; the imported model is saved as .rbxm in
  src/Assets so Rojo owns it too. Nothing may exist only inside Studio.
* Only use MCPs on the dev place. Never connect them to a published
  place that real players use. Never publish without asking me.

## Auto-Memory Clause
When we lock down a mechanic, rule or convention (a new primitive, a phase rule, a data format decision, a Roblox workaround), add it to
**"Locked Mechanics"** below in the same change (1–2 lines each), and fix any entry the change makes wrong. Don't wait to be asked.
When a ROADMAP phase finishes, update `docs/ROADMAP.md` (mark it DONE, write what's still open) in the same change.

## Status (update every session)
* Phase: **R3 — server glue + debug client: DONE (2026-12-12).** A whole match ran in Studio Play (1 human seat + 7 bots, start to 8th place, fast-forward
  to the end, `match_over`, new match after 15 s) with no errors. Largest combat log ~77 KB as JSON (fine, no buffer packing needed).
* **R4 — real board & replay: BUILT (2026-12-13), waiting for the user's playtest.** 3D arena + camera + placeholder units + drag-and-drop + 3D replay
  played in Studio with no errors. The MCP screenshot does NOT render BillboardGuis, so names / bars / damage numbers are unverified by Claude. Old `.glb` art not imported yet.
* **R5 — abilities for the first 14: DONE (2026-12-13).** All 14 champions have their spells and passives; 200 bot matches clean, mean fight 22.5 s.
* **R6 — HUD / UI: BUILT (2026-12-13), waiting for the user's playtest.** Laid out on the user's reference screenshot (positions, sizes, behaviour); our own
  frames, icons and fonts (no TFT art). User cost colours: 1 #948353, 2 #1e3d18, 3 #1d4d49, 4 #4a151e, 5 #35287a. Open checks: NEXTUP.md.
* **Arena: the user's floating island (2026-12-13).** `tools/blender/arena.py` -> `assets/arena/Arena.glb` -> imported once in Studio -> `src/Assets/Arena.rbxm`.
* **R6.5 — sounds, VFX, models, animations, art:** VFX set, art slot + animation hooks and the rig path are built; waiting for the user's art and
  their OK to upload sounds (asset owner = the user's personal account).
* **R7 — the full W2F game: DONE (2026-12-13)** (user asked for it before R6 is closed): all 35 champions, all 17 traits (every origin's
  fight and match systems), all 36 items + Seed / Orb + 16 emblems + 24 Najmi Prototypes + Item Remover, 5 special units. 200 bot matches clean.
  Choices made where the design is silent are in DECISIONS (marked NEEDS USER CONFIRMATION).
* **Next:** R6 playtest fixes, creep rounds like TFT (NEXTUP), R6.5 art / sounds, then R8 work mechanics (contracts + hiring round; no gods), R9 mobile + faster game (6 players), R10 multiplayer, R11 story, R12 launch.
  Phase table: top of `docs/ROADMAP.md`. Multiplayer rules stay in force the whole time.
* Claude Code drives Studio through the **Roblox Studio MCP** (Play/Stop, Output, screenshots, GUI clicks by instance path). See "MCP safety" above;
  Rojo sync: `rojo serve` + the Rojo widget's Connect (the widget is `PluginGuiService["Rojo 7.7.1"]`).
* **Lum returned (user, 2026-12-14):** 4-cost Omnilium / Bruiser (36 champions, 8 four-costs). Omnilium is now (1 / 2): TEMPTED / THE OATH.
* `lune run tools/convert_data` lists anything "not built yet" (nothing: all 36 champions are built; only origin traits are dropped, with a warning).

## Locked Mechanics (living memory)
* Board 7 columns x 4 rows per player (arena 7 x 8, "odd-r" hex offset coords, same as C++ `Hex.h`), bench 9, max 3 items per unit,
  max level 10, board holds `level` units, 3 copies -> 2-star, 3 two-stars -> 3-star.
* Economy starts as the C++ `GameConfig` defaults: income {2,2,3,4} then 5, interest +1 per 10 gold (cap 5), streak bonuses {2:+1, 4:+2, 5:+3},
  passive XP 2/round, 100 starting HP.
* **Match numbers live in `Match/Config.luau` only** (`Config.new(overrides)` = validated copy of the defaults, unknown fields are errors). Stage-round: 1-1..1-3, then 7 rounds
  per stage (round 4 = 2-1). PvE = 1-1..1-3 (`pveRoundInLaterStages = 0` in the MVP). Player damage = `damageByStage[stage]` {0,2,5,8,11,14,18} (last repeats) + 1 per surviving winner unit.
* **SharedPool:** `poolCopies[cost]` copies of every champion; a draw picks one remaining COPY uniformly (ids walked ascending). A unit stands for 1 / 3 / 9 copies (1 / 2 / 3 star).
  `VerifyIntegrity(outstanding)` = pool + shop slots + rosters add up per champion; Return past the supply and Take past what remains are refused.
* **Shop:** a refresh returns the old offer FIRST, then draws: cost by the level's odds among costs with stock, then a copy. All rollable costs sold out = the nearest cost with stock
  to the level's favourite (cheaper on a tie); a slot is empty (0) only when the whole pool is. Gold / room checks live in PlayerState, not the shop.
* **Roster:** unit id = owner * 100000 + serial (never reused). New units: first free bench slot, else the first free board cell (row 0 first) under capacity. 3 copies -> next star,
  cascading; the survivor is a board copy (lowest row, then column), else the lowest bench slot; a copy that completes a set merges on arrival even with no free slot. Consumed copies'
  items go to the survivor (combining where they can), the rest overflow to the bag. Swaps never change the board count; a bench->board move onto an empty cell needs capacity.
  Items: max 3, a component that combines with a held one works even at the limit (the result takes the partner's slot), finished items never combine.
* **PlayerState:** income at round start = base + interest (gold // 10, cap 5) + streak bonus (|streak| >= 2/4/5 -> 1/2/3) + passive XP from round 2. Sell value = copies x cost,
  -1 for a merged unit costing 2+. Shop buy checks room BEFORE gold. While the board is locked a purchase must land on the bench and may only merge bench units (else
  `UnitInCombat`, or `RosterFull` with a full bench), tried on `Roster:Clone()`. Elimination returns the shop offer + every unit to the pool; items leave with the player.
* **MatchManager:** `Tick()` 30/s or `SkipPhase()` (tools/tests). Start = one free 1-cost to every seat (stream "opening"), then round 1. Round = income -> Planning (shops refresh
  unless locked) -> Combat (pairings + every fight simulated at once; phase = longest fight + 2 s, min 3 s, max 125 s) -> Resolution (results applied, eliminations) -> next.
  Pairings: Fisher-Yates on living seats (stream "pairings"); odd count -> the last fights a ghost of a random other living seat. Ghost: home's win hurts nobody; home's loss
  costs normal damage; the copied player gets no result. Draws hurt nobody. PvE: guaranteed loot win or lose, a win adds one weighted drop; a champion with no room pays its
  cost in gold. Simultaneous eliminations: lowest Health places worst, then the higher seat. Away boards are mirrored: (6 - x, 7 - y).
  Board lock (Combat + Resolution): sell / move / unequip a board unit = `UnitInCombat`; nothing joins the board; buying, rerolling, XP, bench moves and equipping still work.
* **Bot (`Match/Bot.luau`, port of C++ AIBotController):** once per round in Planning, only through `Try*`: XP above 50 gold; buys star-ups > synergy > strength,
  keeping (stage-1) x 10 savings (max 50, none at <= 50 Health) except for a 3rd copy; sells its weakest lone unit for a better offer; levels to {3,5,6,7,8,9,10} by stage;
  up to 8 rerolls from stage 2; fields the best `level` units (strength cost x 4 x {1,3,9} + items x 3, + 1.5 x synergy, 12 per breakpoint); melee front rows, ranged back
  (C++: tanks front); items to the fielded unit they fit (C++ ItemFit). Its only randomness is the shop-slot order (stream "bot<seat>").
* **Balance tool:** `lune run tools/balance -- --matches N --seed S` wraps every `Try*` with the pool + roster checks; fails (exit 1) on any error.
* Rng = xoshiro128** seeded by splitmix32; 32-bit multiplies go through `mul32` because `a * b` of two 32-bit values passes 2^53 and silently loses bits in Luau. `Rng:Stream(name)` derives an independent stream from seed + name. Tests compare against reference vectors from an independent Python implementation.
* Hex neighbour order is fixed: E, NE, NW, W, SW, SE (odd-r). `Hex.Path` is BFS in that order, excludes the start, includes the goal, and the goal may be blocked (it is the target's hex).
* `Fixed.TruncDiv` is C++-style integer division (toward zero); Luau `//` floors. Use `PercentOf` / `MulDiv` for percent math.
* In `tests/`, `init.luau` requires siblings with `@self/x`; the other test files use `./x`.
* **Tick phases (built):** expire -> act (units only DECLARE cast / attack / move) -> resolve (DoTs first, then declarations in ascending unit id, then mana from damage, deaths LAST).
  A unit at 0 Health still finishes its declared action; deaths are processed together at the end of the tick, so unit id never decides who lands the last hit.
  Two units that kill each other on the same tick = a draw.
* **Targeting:** sticky. A unit keeps its target until it dies, then picks the nearest living enemy (ties: lowest id). Exception (C++): while its target is out of
  range, an enemy IN range (the nearest, lowest id) replaces it. Units block paths; the target's own hex does not.
  If a step is taken by someone else earlier in the same resolve, the move is skipped and retried next tick. No route at all = no new search for 8 ticks (`REPATH_BACKOFF_TICKS`).
* **Casting:** needs `mana >= manaMax` AND `Ability.CanCast` (the first effect must have targets; a CurrentTarget must be within range). A cast replaces the attack, sets mana to 0
  and locks the unit for `castTicks` (`castUntil`); the attack timer pauses for the cast (`attackReady += castTicks`). Units with `mana.max = 0` never cast. Effects pick their targets at resolve time, in order.
* **Mana:** +10 per basic attack (also on a miss). Damage taken: the tick's PRE-mitigation damage (after the sudden-death ramp) is pooled per unit and paid at the end of the
  resolve phase as `min(20, total // 10)`; nothing while locked in a cast (the pool is dropped, not saved). Overtime does NOT multiply mana gains (only regeneration, which comes with items).
* **Damage:** physical/magic `amount * 100 // (100 + resist)`, minimum 1; true damage is unmitigated. Shields absorb first, oldest first. A Damage event's `amount` is Health actually lost
  (capped at the Health left), `absorbed` is what shields took, `hp` is Health afterwards; Health never goes negative. Armor/MR floor at 0 after statuses.
* **Basic attacks:** units start at 0% crit chance (only items and traits add it); a crit deals 140% (+40%, `Unit.CritAmount`). Rolled once per attack (even on a miss) from the
  `"combat"` stream; `Rng.Chance(0)` draws nothing, so a fight without crit sources uses no randomness until the limit coin. Abilities never crit yet. Blind = the attack misses and cannot crit.
* **Ability scaling:** magic ability damage and DoT totals scale with AP (everyone has 100). Physical ability damage scales with `current AD / star base AD` (1.0 until AD buffs exist).
  Heals and shields do not scale yet.
* **Statuses:** active while `tick < expires`; same kind + key refreshes instead of stacking, different keys stack. Stun = no acting, Root = no moving, Blind = attacks miss,
  Wound = heals reduced by `amount`% (strongest wins), AttackSpeed / AttackDamage = percent, Armor / MagicResist = flat, ArmorPercent / MagicResistPercent = percent of (base + flat). A status lands the tick AFTER actions already declared that tick.
* **DoT:** pays out every 30 ticks, the total split evenly, the remainder on the last payout. Same source + ability refreshes (replaces) the old one. Resolved before the tick's declarations.
* **Time:** a hex step takes 15 ticks. Overtime starts at tick 900 (30 s): attack speed, movement and mana regeneration x4 (running attack / move timers are shortened at once);
  cast locks, DoTs and statuses keep their length. **Sudden death** in overtime: every hit grows +10% per whole second of overtime (before mitigation), every heal and shield
  received is cut 50% (before Wound). Hard limit at tick 3600 (120 s): more survivors win, then more total Health, then a coin (`rng:Below(2)`, 0 = A). Only a same-tick wipe is a draw.
* **Log:** an event's tick is the tick of IMPACT. Presentation only: Attack `windup` = 6 ticks, `flight` = ceil(hexes * 2.5) ticks at 12 hexes/s for range >= 2 (min 1);
  SpellCast `windup` = 9 ticks; all three divided by 4 in overtime. Validate also checks the hard-limit decision (survivors, then Health; only a full tie may go either way).
  `CombatLog.Validate` replays a log (Health, positions, deaths, winner) and returns every inconsistency; `CombatLog.Checksum` is FNV-1a over the seed, units and events in sorted-key form.
* **Simulate(setup):** `setup = { boardA, boardB, seed, champions, traits?, items? }`; boards use ABSOLUTE arena coordinates (A rows 0..3, B rows 4..7 by convention, not enforced).
  Bad input is an error (unknown item included). No `traits` = no synergies. Unit ids are 1..n, side A first. `Prepare(setup)` = the fight before tick 1, `Step(sim)` = one tick.
* **Mods (traits + items, see docs/PORTING.md):** every trait/item effect is an `Engine/Mods` key implemented once in the engine. Trait tiers give mods to `members` / `team` /
  `others` (allies without the trait); items give stats + `effects`. Baked before tick 1: flat, then percent. Merge: sum / max / any per key.
* **Trait rules (MVP):** count DISTINCT champions per side, highest breakpoint. Bastion: +X Armor & MR, the same again as statuses until tick 300; (6) others +25 (not doubled).
  Bruiser: team +100/200 Health, Bruisers also +20/40% (of base + flat). Sorcerer: team +10 AP, Sorcerers +20/45/80 in all. Duelist: +4/8% AS per attack (12 stacks, counted
  on misses too), (4) 15% less damage at full stacks. Marksman: +12/28/50% AD, +5% per previous attack in a row on the same target (max 6). Assassin: crit chance and crit damage
  +15/35, ability hits can crit, 15/30 mana per takedown (damaged the victim in the last 90 ticks). Mystic: team +20/50 MR, (4) heals + shields received +20%.
  Helios: +15/30/55 Armor & MR; each 25% of the side's STARTING total Health lost (max 3) = one Rally: every living Helios heals 8/12/18% of max Health + 20 mana, (5) every enemy
  takes 6% of its own max Health as true damage once per Rally.
* **Item rules (MVP):** Sayona's Casket: allies in the wearer's START row (itself too) +2 mana/s, +20 MR. Fishtank: shields received +40%, +20 mana per shield broken by damage.
  Soul's Sword: +6% damage per dead enemy (all damage it deals). Full Kit: ability hits can crit; its attacks, twin shots and ability hits (not DoTs) execute below 12% Health
  (an `Execute` Damage event for the rest). Final Rampart: 20% less damage while another ally lives; when an ally's death leaves it alone: heal 25% + permanent +60% AS, once.
  Twin Snipers: every 2nd attack a `TwinShot` for 60% of the first bullet (same crit; not an attack for counters, mana or stacks); every bullet Wounds 33% for 90 ticks.
  Overcharger: +40% ability damage (Damage and DoT effects), +20 max mana (casters only). Pulsing Heart: every 120 ticks (no overtime speed-up) heal 3% max Health and 3% max Health
  magic damage (no AP) to each adjacent enemy. Mana regeneration: per second, carried in thirtieths, x4 in overtime, lost while casting.
* **Damage order:** source damage amp -> sudden-death ramp -> armor / MR (min 1) -> target damage reduction (no floor) -> shields -> Health -> execute. Heals: amp -> sudden death -> Wound.
* **Data pipeline:** `tools/data_src/*.json` (seconds, per-star lists as written in ROSTER_V2) -> `tools/convert_data` (allow-list, seconds -> ticks, drops non-MVP traits with a warning)
  -> `Data/Generated/*.luau` (`--!nocheck` on purpose) -> `Data/init.luau` runs `Validate` on every load and errors with exact paths. Ability seconds fields: `cast`, effect `duration`.
* **Items data:** `tools/data_src/items.json` -> `Data.items` (by id). Components 1..8 (C++ ids); finished items 10..45 numbered along the recipe grid's upper triangle
  (Helmet row first); only the 8 MVP items exist. Finished stats = sum of the components (converter computes, Validate checks). `Engine/Items.Rules` = isComponent + recipe.
  Equip: a component combines with the FIRST component the unit holds; no recipe = `NoRecipe`, nothing changes. Unequip is allowed (as in C++).
* **PvE data:** `tools/data_src/pve.json` -> `Data.monsters` (ids 10000+, cost 0, no traits, role optional), `Data.encounters` (stage/round, 0 = any; player-board coords),
  `Data.defaultDrops`. Drop line = Gold (min..max) | Champion (costs, from the pool) | Item (items); guaranteed lines pay `count` times.
* **Combat log extras:** `Placement.unit` (roster unit id) is copied to `UnitInfo.unit`; `log.survivors = { A, B }` counts living units at the end.
* **require paths:** string requires. In a normal file `./X` is a sibling and `../Engine/X` a cousin; in an `init.luau` module `./X` is relative to the module's PARENT and children are `@self/X`.
  (Lune and Roblox resolve them the same way: confirmed in Studio on 2026-12-12.)
* **3D board (R4):** `Shared/Protocol/HexLayout` = the only hex <-> world math (pointy-top, SIZE 4 studs, arena centred on the origin, A toward +z, column x toward +x,
  bench 10 studs behind row 0; side B = everything turned 180 degrees). The client uses log coordinates as they are; the away viewer's CAMERA turns, the arena never does.
  Replay timing = `Shared/Protocol/ReplayTiming.Cues` (Windup / Launch / Impact for attacks, Channel / Cast for spells, sorted by start tick then log order).
  Studio MCP mouse input: see the last Locked Mechanics line (2026-12-13: the inset IS included).
* **R5 primitives (docs/PORTING.md):** passives = per-star Mods keys on the champion (revive, castOnDeath, rallyRecast, openingLeap, start/attack shell shield,
  noHeal, rockets). New effects Dash / Blink / Steal; Damage growth + waves; Shield healthPercent + burst; Heal overhealShield; Status attacks / step-scaled
  duration / durationPercent; DoT jumps; `onKill`; ability `recastOnKill`. New statuses Tether / Untargetable / Taunt. New targets EnemiesWithin, AroundTarget,
  DensestEnemyArea, PierceLine, Cone, TopDamageAlly (anchored kinds need the current target in range to cast). New events Dash, Revive, Area, Passive, Steal.
  A downed unit (reviveAt) counts as alive; deaths loop until no death cast kills more; expired shields are all removed before any burst.
* **R6 look (client only):** `Client/Look` = trait colours (spell colour = caster's first trait) + `UNITS[name]` art slots (model in
  `ReplicatedStorage.Assets.Units`, yaw, idle/walk/attack/cast ids, castMoment, sounds). UnitModel without art = placeholder. Cast animation starts at
  Channel, skipped ahead by `castMoment - windup` so the moment lands on the cast tick. One Highlight per unit (flash > glow > tint): Roblox draws at most ~31.
  Shared VFX = `Client/Combat/Vfx` (rbxasset particle textures, `Emit` one-shots, self-cleaning). `ScreenGui` from `Instance.new` uses Global ZIndex:
  children of a high-ZIndex frame need their own ZIndex.
* **R7 primitives (docs/PORTING.md):** new effects Swap / ManaSteal / Duel / Trap / Execute / Summon / Banish / Throw / Echo / Delayed; statuses
  Reflect, Link, DeathWard, Duel, HealthPercent, DamageHeal, CcImmune; targets FarthestEnemy, TargetAndNearest, RandomEnemy, StrongestEnemies,
  Previous (the last effect's targets), RowAllies, ZoneEnemies/ZoneAllies (only inside Delayed). Ability `cycle`, `channel` (waves end with the
  caster), `interruptible` (enemy stun / swap / knock-back ends it). Units can be OUT of the fight (`outUntil`: banished, piloting): off the grid,
  never targeted or hit, no acting; `Unit.InFight` = alive and not out. Summons / Thralls (`summon`) keep a side alive but are no survivors.
  A declared move / attack / cast of a unit displaced or banished in the same tick is dropped. Kryx's Grow events -> `Roster.bonusHealth`
  (star-ups keep every copy's) -> `Placement.bonusHealth`. Events Spawn (with a UnitInfo), Out, Return, Swap, MaxHp, Trap, Zone, Grow.
* **R7 items (docs/PORTING.md "R7 items"):** every item = Mods keys implemented once. Crowd control only through `Engine/Control`
  (Immune / Shrugs / Interrupt (force = Head Shot) / Displace / Apply). Item kinds: Component, Catalyst (Seed, Orb), Item, Emblem (`trait`, no
  stats), Prototype (`tier`), Consumable (Item Remover). Emblems add their trait to the unit before traits are counted; never one it has.
* **R7 origins (docs/PORTING.md "R7 origins"):** traits count DISTINCT champions from each unit's own `traits` (emblems in, plants / summons
  out, Orb of Echoes counts classes twice). Tier `roles` = mods by role (Phaisa). The fight gets `Setup.sides[side]` = SideContext (level,
  Selini path + gold, Hexagon modules). Match keys (seliniXp, starDustPercent, moduleSlots, plantKinds, phaisaReward...) are read by
  `Match/Origins` through `Traits.TierMods`. `Match/Origins.Upkeep` runs at Planning start and after every successful action (plants,
  board slots incl. Crown, Vyolith's stay, offers); `AfterFight` after player combats (Selini XP / gold, Najmi dust, Phaisa count).
  Lum (2026-12-14): target TopDamageEnemy (most damage dealt this fight), effect Knockback (`range` hexes straight away, stops at a
  taken hex / the edge, Control.Displace), Mods allyCastFrom + allyCastShieldPercent / Ticks / Mana (an ally of that champion casts).
  Specials (`Data.specials`, ids 900+): never in the pool, sell for 0; plants take no slot, move like units (bench too), are never sold;
  the Queen takes 2 slots.
* **Item drops (user, 2026-12-13):** every player gets the same number of items each creep round: items only from guaranteedDrops (random
  drops pay gold / champions). Item Removers on `Config.removersPerCreepRound` {1,1,1,2,1} (the last repeats), to every living player.
* **Texts:** `Data.texts` (`Generated/Texts`, from ROSTER_V2 "**Name** —" blocks / "### Trait —" blocks and ITEMS.md "### Item" + 2nd line).
  `Protocol/Coach.Hint(situation)` = the one-line HUD hint, priority: out > combat > drag to board > buy first > items > room > copies > Ready.
* **Session (`Shared/Protocol/Session.luau`) = the server loop**, pure and tested: `Advance(dt)` -> 30 ticks/s (max 1 s backlog), bots play right after the tick that
  opens Planning (seats ascending); `Handle(seat, raw)` = rate limit (20 burst, 20/s, extras dropped silently) -> `Validate` -> `Apply`, refusals answered with `refused`;
  `ready` from every living human ends Planning (after the bots played); no living human = one `SkipPhase` per Advance to the end; `Leave` hands the seat to a bot.
  Views show Health clamped at 0 (the match keeps negatives for elimination order). `Server/Lobby` only seats players (join order, extras watch as seat 0) and moves messages.
* **R6 HUD (client):** `Client/Hud/*`, design pixels for a 1080-tall screen, one `UIScale` (x1.35 on touch, never narrower than 1500 design px); the HUD tells
  `Camera.SetSafe` its footprint and the camera SOLVES its position (pitch 54, FOV 30) so both benches and the board fit between the panels. Tooltip stats come
  from the engine (`Protocol/UnitStats` = `CombatSimulator.Prepare` against nobody); per-star ability numbers are highlighted in the design text (`Tips.StarText`).
  Hotkeys = one InputContext (Input Action System), rebinding edits the InputBinding. Settings / Team Planner last for the session only (no DataStore yet).
  `ScreenGui.ZIndexBehavior = Sibling` in the HUD. Style children lists are `{ any }` (strict typing infers a list from its first element).
* **Arena:** stage model in `ReplicatedStorage.Assets.Arena` (floor top y = 0, centred, home = +z, 1 Blender metre = 6.928 studs = one hex). The importer
  turns glTF 180 degrees and drops flat colours: both fixed on the model before it was saved to the .rbxm. The drag grid (your half + bench outlines, gold
  under the held unit) and the interest coins are built by `Board/Arena`; `Board/Scene` lights the world and moves the waterfall, sun disc, moonstone,
  orbiters and islets by their node names. Interest (0..cap) is PUBLIC in `PlayerView.interest`; gold stays private.
* **Contracts (`Match/Contracts`, user 2026-12-14, basic set):** 3 per match at `Config.contractRounds` (2-1, 3-2, 4-2), Planning +`contractPlanningBonusTicks`.
  Tier per contract round (1 Coal, 2 Ruby, 3 Diamond) from match stream "contract_tiers", same for everyone; 3 distinct offers per player
  (stream "contracts<seat>", never one already signed); open offer = first one signed at Combat start. Pay: once on signing / every round
  after income; combat ones = `SideContext.teamMods` added to every unit of the side before the bake. Every accepted command resends state.
* Pulling a model out of a saved place: Lune `@lune/roblox` `deserializePlace` -> `serializeModel` (see NEXTUP). MCP mouse coordinates = viewport
  coordinates INCLUDING the 58 px top inset (`WorldToScreenPoint` + 58); held-button drags do not arrive as drags through the MCP mouse tool.

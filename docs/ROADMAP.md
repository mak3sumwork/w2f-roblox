# W2F Roblox — Roadmap

Each phase ends with an **exit check**. Each bullet is about one Claude Code session. Don't start a phase before the previous exit check passes.
Order chosen by the user (2026-12-12, changed the same day): engine → first playable vs bots → **R5 real board & replay → R6 look/sound/feel → multiplayer (R4)** → **story mode** → more content.
Reason: the user plays against bots until the game feels real. While R5/R6 are built, the multiplayer rules stay: all state on the server, the client only sends
requests and shows what it receives, every command validated, no shortcut that only works for one player.
Mark phases DONE here (with the date and what's still open) in the same change that finishes them.

> Honest scope note: the C++ game has 49 champions, 9+ classes, trait system v2, 55 items, Mother Nature, bots and a whole UE5 client.
> Rebuilding all of that on Roblox alone is many months. The MVP below is deliberately small: **a full, fun match with 13 champions** beats a
> half-working port of 49. Content gets added back in R7 once the engine and the client are solid.

## MVP content (allow-list for `tools/convert_data`)
The roster is **`docs/design/ROSTER_V2.md`** (35 champions, 8 origins + 3 unique traits, 7 classes, one stat formula). The old
`../w2f/server/data/champions.json` is NOT the roster any more: use it only for the data FORMAT and for abilities that were kept.
* **First batch (R1–R3): 14 champions**, chosen by the user (2026-12-12): **Bit, Bone, Mira, Nyx, Pyra, Rot, Fern, Lunis, Baira, Cyla,
  Faire, Ravik, Soul, Alesk.** The allow-list for `tools/convert_data` is exactly this list. Their new primitives: Bone (self-revive),
  Rot (DoT jumps on death), Fern (overheal -> shield), Ravik (recast on kill), Alesk (taunt, shield burst), Pyra / Bit / Cyla (small ones),
  plus the C++ ports in ROSTER_V2 section B. Build each primitive when its champion enters the game.
* **The other 21 champions** come in later batches (R8). The full roster stays `docs/design/ROSTER_V2.md`.
* **Before multiplayer playtests (R4): 24–28 champions**, all 5 costs, every origin at its first breakpoint at least.
* **Full roster: all 35** (R8). Build each new primitive only when a champion that needs it enters the game.
* **MVP traits: the 7 classes + Helios only.** Other origins need match-level systems (ROSTER_V2 "Engine work" section C) and come in R8.
* **MVP items = the 8 components + 8 items from `docs/design/ITEMS.md` (marked MVP there):** Sayona's Casket, Fishtank, Soul's Sword, Full Kit, Final Rampart,
  Twin Snipers, Overcharger, Pulsing Heart. Together they use every component. Combining two components that make a non-MVP item is refused (`NoRecipe`).
  The other 28 items, the emblems, Seed/Orb, the Najmi Prototypes and the Item Remover come in R8. No Mother Nature / gods / augments yet (R9).

## R0 — Project setup (scaffold DONE 2026-12-12; open: Studio Play check by the user)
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

## R3 — Server glue + debug client (first playable in Studio) — DONE 2026-12-12
* Done: `Shared/Protocol` (commands, Validate, Views, Feed, RateLimiter, Session) tested in Lune; `Server/Lobby` + remotes; 2D debug client (`Client/App`,
  `Arena`, `Net`, `Ui`). Exit checked through the Studio MCP: a whole match from 1-1 to 8th place, the rest fast-forwarded, `match_over`, a new match 15 s later.
  Clicks verified: select + place on the board, buy, refused buy (no gold), Ready; the rest of the match was played by a test driver sending the same commands.
* Open: the user has not played a match by hand yet; R3.5's place in the new order is not decided.
* Remotes, `CommandRouter` (validation + rate limit), `Broadcaster` (private/public), `MatchRunner` (Heartbeat accumulator), `Lobby`
  (1 human + 7 bots).
* Ugly but complete UI: shop row, gold/level/XP, bench + board as **flat colored hexes with name labels**, trait list, player list with HP.
* Click-to-select, click-to-place (works on touch too). Combat replay as **moving colored blocks + floating damage numbers**.
* **Exit:** the user plays a whole match vs 7 bots in Studio from start to win/lose. No visual polish needed.

## R3.5 — Abilities batch for the first 14 champions (place in the order: open, the user moved R5/R6 first)
* Build the missing engine pieces (ROSTER_V2 "Engine work" A + B, only those the first 14 need) and turn on the 10 left-out spells and the 3 left-out
  passives: Bit (dash behind the target), Mira (damage-redirect tether), Pyra (growing line pierce), Lunis (cone, opening leap + untargetable,
  kill-drop aggro), Baira (waves on the densest group), Cyla (Spin-Up stacks + form switch), Faire (damage-scaled stun, cast on death), Ravik (blink to
  lowest Health, recast on kill), Soul (permanent stat steal, permanent shield, cannot be healed), Alesk (taunt + shield burst, Helios Plating);
  passives: Bone (self-revive), Rot (poison jump on death), Fern (overheal becomes a shield). `lune run tools/convert_data` lists them.
* Each piece = a general primitive + tests (never `if champion == X`); data in `tools/data_src/champions.json`; update the goldens deliberately.
* **Exit:** `convert_data` reports nothing "not built yet" for the 14; 200 bot matches clean; mean PvP fight 15-25 s; no champion above ~65% top 4.

## R4 — Multiplayer (moved AFTER R5 and R6 by the user, 2026-12-12: play vs bots until the game feels real)
* Several humans in one server (Studio "Local Server" test with 2–4 players), bots fill after 30 s.
* Disconnect = seat becomes a bot (keeps playing); reconnect within the match takes it back.
* Start place (lobby) + `TeleportService` reserved server per match; queue for 2–8 humans.
* Still with the R3 debug visuals: the point is to prove sync, privacy and anti-exploit before any art.
* **Exit:** 4 people (friends) play one match together with no desync and no exploit through a modified client (test by firing bad commands).

## R5 — Real board & replay
* 3D arena: hex tiles, bench pedestals, the user's board and the opponent's mirrored; fixed angled camera; jump to the opponent's arena when away.
* Unit placeholders from the `.glb` blockouts (imported once by the user, saved as models in `src/Assets`), star pips, item icons, HP/mana bars.
* Replayer with the presentation contract: windup, projectiles with flight time, spell area previews, DoT tints, death fade, overtime banner.
* Drag-and-drop with hex highlight (valid = green, invalid = red), sell by dragging onto the shop.
* **Exit:** a fight is readable: you can tell who's attacking whom, when a spell lands, and why a unit died.

## R6 — Look, sound, feel
* Champion models: the user's own art pipeline (Blender → FBX → Studio 3D Importer, or Roblox's avatar-style rigs). Animations via
  `AnimationController` + `Animator` (not Humanoid).
* VFX per ability type (ParticleEmitters, Beams, Trails) driven by the log; SFX (the existing CC0 set in `../w2f/server/docs/sfx/` is reusable).
* UI pass: TFT-readable shop cards, trait panel with breakpoints, item combine preview, round/stage banner, end screen with placement.
* Mobile layout pass.
* **Exit:** a stranger can learn to play from the screen alone in one match.

## R7 — Story mode (single player)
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

## R8 — Content back in
* Add champions in batches of ~8 (each batch: convert, port any missing primitive, test, balance sim). Cost 4–5 units, more traits.
* Emblems, Seed/Orb, Item Remover, trait system v2 extras one by one (each needs its primitive + tests).
* **Exit per batch:** balance sim has no extreme outlier, every ability's text matches what it does.

## R9 — The new systems (user's redesign)
* The user's planned **god system** and **augment system** (not TFT's carousel, not a copy of Set 17). Design doc first
  (`docs/design/gods.md`, `docs/design/augments.md`), then data + primitives, then UI. Claude Code: **ask the user for the design; don't invent it.**
* Mother Nature only if the new systems don't replace her.

## R10 — Launch
* DataStore profiles (wins, top-4s, rank), a leaderboard, daily first-win bonus (cosmetic currency only).
* Cosmetics shop (board skins, unit skins, emotes) — never gameplay power.
* Thumbnail, icon, description, a 30 s trailer; private test with friends → public.

# W2F Roblox — Roadmap

Each phase ends with an **exit check**. Each bullet is about one Claude Code session. Don't start a phase before the previous exit check passes.
Mark phases DONE here (with the date and what's still open) in the same change that finishes them.

> Honest scope note: the C++ game has 49 champions, 9+ classes, trait system v2, 55 items, Mother Nature, bots and a whole UE5 client.
> Rebuilding all of that on Roblox alone is many months. The MVP below is deliberately small: **a full, fun match with 13 champions** beats a
> half-working port of 49. Content gets added back in R7 once the engine and the client are solid.

## MVP content (allow-list for `tools/convert_data`)
* **13 champions**, costs 1–3 only (5 one-costs, 4 two-costs, 4 three-costs). Pick ones whose abilities use only Damage / Shield / Heal /
  Status / DoT with the Mana trigger. **Include Alesk and Baira** (the designer's own). The user picks the rest.
* **4 traits** (2 origins, 2 classes), breakpoints 2/4.
* **8 base components + 8 legendaries** with simple stats or one hook. No emblems, no Seed/Orb, no consumables.
* PvE: rounds 1-1..1-3 with 2 monster types; drops = gold or a component.
* No Mother Nature, no gods, no augments yet (the user is redesigning those — see R8).

---

## R0 — Project setup (scaffold DONE 2026-12-12; open: Studio Play check by the user)
* Create `rokit.toml` (rojo, wally, lune, selene, stylua, luau-lsp), `default.project.json` per ARCHITECTURE, `selene.toml`, `stylua.toml`,
  `.luaurc` (`"languageMode": "strict"`), `.gitignore` (`build/`, `Packages/`, `sourcemap.json`).
* `tests/init.luau`: a tiny CHECK runner for Lune (like the C++ `CHECK` macro: file, line, expected/actual, total pass/fail, exit code 1 on fail).
* `tests/isolation.luau`: fails if `src/Shared/**` mentions `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`,
  `Vector3`, `CFrame`.
* Hello-world `Main.server.luau` / `Main.client.luau` that print the loaded data count.
* **Exit:** `rokit install && lune run tests` is green; the user runs `rojo serve`, connects Studio, presses Play, sees the prints.

## R1 — Engine core (headless)
* `Fixed`, `Rng` (xoshiro128** with `bit32`, named streams), `Hex` (+ BFS path) with tests.
* `Types.luau` + `tools/convert_data` + `Data/Validate` for the MVP allow-list.
* `Unit` + basic combat: move to nearest enemy, attack with attack speed / range / armor, deaths, end of fight. `CombatLog` + checksum.
* Mana + abilities: Damage, Shield, Heal, Status, DoT + targeting set. Overtime + hard limit.
* `tools/sim_fight`: prints a fight log as text for two hand-written boards.
* **Exit:** 100+ checks green; same seed → same checksum; `lune run tools/sim_fight` shows a believable fight between two MVP boards.

## R2 — Match rules (headless)
* `Config`, `SharedPool` (+ integrity check), `Shop` (level odds, reroll, tier fallback), `Roster` (bench/board, star-ups, board = level).
* `PlayerState` (gold, interest, streaks, XP/levels, HP) + `MatchManager` phases (Planning 30 s → Combat → Resolution 3 s), pairings,
  player damage by stage + survivors, elimination, PvE 1-1..1-3.
* Traits + items in fights. `Bot.luau` (port the C++ bot economy rules from `CLAUDE.md` "Bot economy" in the original repo, simplified).
* `tools/balance`: 8 bots, N matches, win rate per champion/trait, mean fight length.
* **Exit:** 200 bot-only matches finish with no error, pool integrity holds every action, mean fight ~15–25 s, no champion above ~65% top-4.

## R3 — Server glue + debug client (first playable in Studio)
* Remotes, `CommandRouter` (validation + rate limit), `Broadcaster` (private/public), `MatchRunner` (Heartbeat accumulator), `Lobby`
  (1 human + 7 bots).
* Ugly but complete UI: shop row, gold/level/XP, bench + board as **flat colored hexes with name labels**, trait list, player list with HP.
* Click-to-select, click-to-place (works on touch too). Combat replay as **moving colored blocks + floating damage numbers**.
* **Exit:** the user plays a whole match vs 7 bots in Studio from start to win/lose. No visual polish needed.

## R4 — Real board & replay
* 3D arena: hex tiles, bench pedestals, the user's board and the opponent's mirrored; fixed angled camera; jump to the opponent's arena when away.
* Unit placeholders from the `.glb` blockouts (imported once by the user, saved as models in `src/Assets`), star pips, item icons, HP/mana bars.
* Replayer with the presentation contract: windup, projectiles with flight time, spell area previews, DoT tints, death fade, overtime banner.
* Drag-and-drop with hex highlight (valid = green, invalid = red), sell by dragging onto the shop.
* **Exit:** a fight is readable: you can tell who's attacking whom, when a spell lands, and why a unit died.

## R5 — Multiplayer for real
* Several humans in one server (Studio "Local Server" test with 2–4 players), bots fill after 30 s.
* Disconnect = seat becomes a bot (keeps playing); reconnect within the match takes it back.
* Start place (lobby) + `TeleportService` reserved server per match; queue for 2–8 humans.
* **Exit:** 4 people (friends) play one match together with no desync and no exploit through a modified client (test by firing bad commands).

## R6 — Look, sound, feel
* Champion models: the user's own art pipeline (Blender → FBX → Studio 3D Importer, or Roblox's avatar-style rigs). Animations via
  `AnimationController` + `Animator` (not Humanoid).
* VFX per ability type (ParticleEmitters, Beams, Trails) driven by the log; SFX (the existing CC0 set in `../w2f/server/docs/sfx/` is reusable).
* UI pass: TFT-readable shop cards, trait panel with breakpoints, item combine preview, round/stage banner, end screen with placement.
* Mobile layout pass.
* **Exit:** a stranger can learn to play from the screen alone in one match.

## R7 — Content back in
* Add champions in batches of ~8 (each batch: convert, port any missing primitive, test, balance sim). Cost 4–5 units, more traits.
* Emblems, Seed/Orb, Item Remover, trait system v2 extras one by one (each needs its primitive + tests).
* **Exit per batch:** balance sim has no extreme outlier, every ability's text matches what it does.

## R8 — The new systems (user's redesign)
* The user's planned **god system** and **augment system** (not TFT's carousel, not a copy of Set 17). Design doc first
  (`docs/design/gods.md`, `docs/design/augments.md`), then data + primitives, then UI. Claude Code: **ask the user for the design; don't invent it.**
* Mother Nature only if the new systems don't replace her.

## R9 — Launch
* DataStore profiles (wins, top-4s, rank), a leaderboard, daily first-win bonus (cosmetic currency only).
* Cosmetics shop (board skins, unit skins, emotes) — never gameplay power.
* Thumbnail, icon, description, a 30 s trailer; private test with friends → public.

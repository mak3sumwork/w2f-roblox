# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **end of R2 (2026-12-12)**. Next session: **R3 — server glue + debug client (first playable in Studio)**.

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules + Locked Mechanics), this file, then `docs/ROADMAP.md` (R3 section) and `docs/ARCHITECTURE.md` (Server, Client, Protocol sections).
2. `export PATH="$HOME/.rokit/bin:$PATH"` and run `./check.sh`. It must say `ALL CLEAN` (2142 checks) before you touch anything. If it does not, fix that first.
3. The Studio Play check PASSED (2026-12-12: server and client both print "loaded 14 champions, 8 traits"; string `require` works in Roblox). Studio and
   the Rojo plugin are installed. How the user tests: `rojo serve` in the repo + Plugins -> Rojo -> Connect in Studio (or `rojo build -o build/W2F.rbxl`
   and Studio File -> Open from File), press Play, Mac menu bar Window -> Output for logs. Studio does NOT open files passed by `open` from the shell.
   **Ask the user first (one message)** to confirm the
   trait and item readings in `docs/DECISIONS.md` (2026-12-12 entries "Trait readings" and "Item readings") or say what to change.
4. Say in one short message what you will do this session, then do it. Commit and push after each numbered step (repo is PUBLIC on purpose; `gh` is logged
   in as mak3sumwork).

## State after R2 (all headless, all tested)
* Engine: combat follows the C++ `CombatConfig` (sudden death, mana cap, 15-tick steps, limit decided by survivors -> Health -> coin, in-range retargeting).
  Traits (7 classes + Helios) and the 8 MVP items work in fights through `Engine/Mods` (data keys, one implementation each; see docs/PORTING.md).
  `CombatSimulator.Prepare(setup)` / `Step(sim)` / `Simulate(setup)`; the log carries `survivors`, `traits` per side, roster unit ids and items per unit.
* Match: `Match/Config`, `SharedPool`, `Shop`, `Roster`, `PlayerState`, `MatchManager`, `Pve`, `Bot`. `MatchManager` is driven by `Tick()` (30/s) and `Try*`
  methods and reports through listener tables (`OnPhaseChanged`, `OnCombatSimulated`, `OnPlayerDamaged`, `OnPlayerEliminated`, `OnMatchEnded`, `OnPveDrop`,
  `OnShopChanged`, `OnIncomeGranted`, `OnLevelUp`, `OnUnitBought`, `OnUnitSold`, `OnUnitMoved`, `OnUnitMerged`, `OnItemEquipped`, `OnItemUnequipped`,
  `OnBagItemsCombined`). Every `Try*` already validates hostile input (types, NaN, ranges, ownership, phase).
* Data: 14 champions, 8 traits with tiers, 8 components + 8 MVP items with effects, 3 monsters + 3 stage-1 encounters with drops.
* Balance (`lune run tools/balance -- --matches 200 --seed 1000`, ~3 min): 0 errors, integrity after 146,516 actions, no champion above 65% top 4,
  **mean fight 30.5 s (target 15-25 s) because 10 of 14 champions have no ability yet.** Not tuned on purpose; re-measure after the ability batches.

## R3 plan (from ROADMAP, in this order; Roblox code cannot run here, so keep logic in Shared and test it with Lune)
1. **`Shared/Protocol`** (pure, tested in Lune): command shapes (`buy {slot}`, `reroll`, `buy_xp`, `sell {unit}`, `move {unit, location, x, y}`,
   `equip {unit, item}`, `unequip {unit, slot}`, `combine {a, b}`, `lock_shop {locked}`), a `Validate(command)` that rejects every malformed table, and the
   message shapes (private state: gold, shop, bench, bag; public state: boards, HP, levels, traits; combat logs to the two fighters). Write `docs/PROTOCOL.md`.
2. **`Shared/Protocol/Views.luau`** (pure, tested): build the private and public views of a `MatchManager` (what each player may see: privacy rule in CLAUDE.md).
3. **Server:** `Net/CommandRouter` (rate limit per player, decode -> `Protocol.Validate` -> `Try*`, answer the result), `Net/Broadcaster` (listener -> messages,
   private vs public), `MatchRunner` (Heartbeat accumulator -> `Tick()` 30/s, runs the bots), `Lobby` (1 human + 7 bots, start on join). Remotes: one
   RemoteEvent each way, created by the server, reliable only.
4. **Debug client:** flat colored hexes with name labels for board + bench, shop row, gold/level/XP, trait list, player list with HP, click-to-select /
   click-to-place (touch too), combat replay as moving blocks + floating numbers (`Combat/Replayer` plays a log on a clock; it never simulates).
* **R3 exit:** the user plays a whole match vs 7 bots in Studio from start to win/lose. Give them an exact play-test script (what to click, what to expect).

## Things R3 must look at
* The combat log is big (a late fight ~900 events): measure the payload of one log as sent; only compress (`buffer`) if it is a problem.
* The client shows the shop as the server sends it: shops change on `OnShopChanged`, never predict a purchase.
* Bot seats run inside `MatchRunner` right after `Tick()` (the bot acts once per Planning phase).
* Open balance items (do not fix in R3): fight length (abilities missing), Bastion (2) at 71.6% top 4. **The user decided the order: R3, then R3.5 (abilities
  batch for the 14 champions, see ROADMAP), then R4.** Do not start abilities in R3.

## Pitfalls we already hit (do not repeat)
* `lune run tests combat` runs one file. NOT `lune run tests -- combat` (Lune passes the `--` through, and the filter then matches nothing).
* The type checker widens string-literal unions to `string` after `if x then return x end` / `~= "Ok"` checks: return `x :: Type`. Iterating `a.b or {}`
  needs a typed local (`local list: { number } = a.b or {}`). `{ "A", "B" }` in a `for` is `{string}`: use a typed constant (`SIDES: { Types.Side }`).
* Selene flags shadowed names (test helpers named `a`, `b`, `first`...) and `assert` without a message. Run `./check.sh`, not just the tests.
* `tests/init.luau` requires siblings with `@self/x`; every other test file uses `./x`. In an `init.luau` module `./X` is relative to its PARENT.
* The isolation test greps `src/Shared` for `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`, `Vector3`, `CFrame`
  — even in comments.
* 32-bit multiplies go through `Fixed.Mul32`. Never let `pairs` order matter for gameplay; sort keys or walk arrays.
* `Data/Generated/*` is written only by `lune run tools/convert_data` (after editing `tools/data_src/*.json`); never hand-edit.
* Golden fights pin checksums: a rule change that moves them must be intended; then update the numbers and the Locked Mechanics.
* In a shell, never run a bare `cat > file` without a heredoc; use `lune run ... < /dev/null` for ad-hoc scripts (and delete them).
* A fight with 100k-Health sponges runs into overtime: sudden death then grows every hit, so check exact damage numbers before tick 900.

## End of the R3 session (do this last)
* Update `CLAUDE.md` Status + Locked Mechanics, mark R3 DONE in `docs/ROADMAP.md`, add decisions to `docs/DECISIONS.md`, run `./check.sh`, commit, push,
  then **rewrite this file for R3.5** (abilities batch: ROADMAP R3.5 + ROSTER_V2 "Engine work" A/B; R4 multiplayer comes after it).

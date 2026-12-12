# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **end of R1 (2026-12-12)**. Next session: **R2 — match rules (headless)**.

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules + Locked Mechanics), this file, then `docs/ROADMAP.md` (R2 section), `docs/design/ROSTER_V2.md` (traits section) and `docs/ARCHITECTURE.md` (Shared/Match table).
2. Run `./check.sh`. It must say `ALL CLEAN` (543 tests) before you touch anything. If it does not, fix that first.
3. **Items:** the user is writing the item list. Look for `docs/design/ITEMS.md`, then `~/W2FROBLOX/items.md`, `~/W2FROBLOX/docs/design/ITEMS.md`, `~/W2FROBLOX/ITEMS.md`.
   If you find none, do NOT invent items: build everything in R2 that does not need them (steps 1-5 below) and ask the user for the file before step 6.
4. Say in one short message what you will do this session, then do it. Commit and push after each numbered step (the user wants the repo public on their GitHub; `gh` is logged in as mak3sumwork).

## State after R1
* Repo `~/dev/w2f-roblox` -> https://github.com/mak3sumwork/w2f-roblox (PUBLIC, keep it public). Tools via Rokit (`export PATH="$HOME/.rokit/bin:$PATH"` in a fresh shell).
* Done: Fixed, Rng, Hex, Types, Statuses, Unit, Targeting, Damage, Ability, CombatLog (+Validate, checksum), CombatSimulator, Data (Validate + Generated), convert_data, sim_fight.
* 14 champions in the data (Bit, Bone, Mira, Nyx, Pyra, Rot, Fern, Lunis, Baira, Cyla, Faire, Ravik, Soul, Alesk). Only Bone, Nyx, Rot, Fern have abilities; `lune run tools/convert_data` lists everything not built yet.
* Traits in the data (7 classes + Helios) are definitions only (name, breakpoints, members). **No trait or item has any effect in a fight yet.**
* `CombatSimulator.Simulate({ boardA, boardB, seed, champions })` is the fight function. R2 adds traits + items to that setup.
* Open from earlier: the user's Studio Play check of R0/R1 (string `require` in Roblox is unverified). If the user reports a Studio error, that comes before R2.

## R2 plan (from ROADMAP, in this order, tests first, ~1 session each)
1. **`Match/Config.luau`** — every number of the match rules in one file: phase timers (Planning 30 s, Combat, Resolution 3 s), income {2,2,3,4} then 5, interest +1 per 10 gold cap 5,
   streak bonuses {2:+1, 4:+2, 5:+3}, passive XP 2/round, XP table / level 1..10, shop odds per level, pool copies per cost (29/22/18/12/10 from ROSTER_V2), reroll cost 2, buy XP 4 gold for 4 XP,
   sell value, player damage by stage + per survivor, 100 starting HP, board 7x4, bench 9. Check `../w2f` C++ `Config.h` / `server/docs/game-loop.md` if that repo exists on this machine
   (it did not under `~/w2f` last time; ask the user) — otherwise use the numbers in CLAUDE.md "Locked Mechanics" and ask about the rest, do not guess silently.
2. **`Match/SharedPool.luau`** + `VerifyPoolIntegrity()` (every copy is in exactly one place: pool, a shop slot, a bench/board). Call it in tests after every action.
3. **`Match/Shop.luau`** (level odds, reroll, buy, tier fallback when a tier is empty) and **`Match/Roster.luau`** (bench 9, board = level, 3 copies -> 2-star, 3 two-stars -> 3-star, sell, move).
4. **`Match/PlayerState.luau`** (gold, interest, streak, XP/level, HP) and **`Match/MatchManager.luau`**: driven by `Tick()` + `Try*` methods, reports through a listener table, knows nothing about Roblox.
   Phases Planning -> Combat -> Resolution, pairings (8 players, odd count = ghost/bye rule: ask the user), player damage by stage + survivors, elimination, PvE rounds 1-1..1-3 (`Match/Pve.luau`,
   2 monster types, drops = gold or a component). Fights call `CombatSimulator.Simulate` and apply the result afterwards.
5. **Traits in fights** (`Engine/Traits.luau`): count DISTINCT champions, highest breakpoint, scopes. MVP traits = Bastion, Bruiser, Duelist, Assassin, Marksman, Sorcerer, Mystic, Helios — their effects are
   written in `docs/design/ROSTER_V2.md` (Traits section). Each needs hooks the engine lacks: Bastion "doubled for the first 10 s", Duelist stacking AS, Marksman same-target stacks, Assassin ability crits +
   mana on takedown, Mystic heal/shield amp, Helios Rally (`OnTeamHpLoss`). Add each as a general primitive + test; extend `Types.Setup` with the traits data and extend the golden fights deliberately.
6. **Items in fights** (`Engine/Items.luau`, data from the user's ITEMS.md): 8 base components + 8 legendaries (recipes, stats, max 3 per unit, simple hooks). Extend `tools/data_src` + `convert_data` + `Validate`.
7. **`Match/Bot.luau`** (economy + buy + place + equip, simplified from the C++ bot rules) and **`tools/balance`**: 8 bots, N matches, win rate per champion/trait, mean fight length.
   Run `lune run tools/balance -- --matches 200 --seed 1000`.
* **R2 exit:** 200 bot-only matches finish with no error, pool integrity holds every action, mean fight about 15-25 s, no champion above about 65% top-4.

## Things R2 must look at (found in R1)
* **Balance flags:** Nyx can blind-lock a whole board in overtime (mana gain x4 while shielded, ~120 casts in a stalled fight); Fern-only boards stall to the 120 s hard limit. Mean fight was 22 s with no traits/items.
* Fights between random real-roster boards were 60/59 A vs B: no side bias. Keep that true (fuzz test checks it).
* 10 of 14 champions fight with basic attacks only. Do not build their primitives in R2 unless the user asks; the batch plan is ROSTER_V2 "Engine work" A/B/C.
* Crits on abilities and heal/shield scaling do not exist yet (Assassin trait needs ability crits).

## Questions for the user (ask early, one message)
* The items file (see above) and whether items have effects beyond stats in the MVP.
* Odd player counts / eliminated players: ghost board or bye?
* Where is the C++ repo on this machine (`~/w2f` only had `_claude_memory` and `w2f_bpy`)? Need `Config.h` and `game-loop.md` for exact economy numbers, or confirm the numbers in CLAUDE.md are enough.

## Pitfalls we already hit (do not repeat)
* `tests/init.luau` requires siblings with `@self/x`; every other test file uses `./x`. In an `init.luau` module `./X` is relative to its PARENT, children are `@self/X`.
* The isolation test greps `src/Shared` for the words `game`, `workspace`, `Instance`, `task.`, `Random.`, `math.random`, `tick(`, `os.clock`, `Vector3`, `CFrame` — **even in comments** (write "rules", not "game").
* 32-bit multiplies must go through `Fixed.Mul32` (plain `*` passes 2^53 and loses bits). Never iterate a dictionary with `pairs` for gameplay order; sort keys.
* `Data/Generated/*` is `--!nocheck` and written only by `lune run tools/convert_data`; never hand-edit. Run it after changing `tools/data_src/*.json` or `tools/mvp_roster.luau`.
* Golden fights (`tests/golden.luau`) pin checksums: if a rule change moves them, confirm the change was intended, then update the numbers and add the rule to CLAUDE.md "Locked Mechanics".
* In a shell, never run a bare `cat > file` without a heredoc (it waits on stdin forever); use `lune run ... < /dev/null` for ad-hoc scripts.
* Type check is `luau-lsp analyze --platform=standard src/Shared` (inside `./check.sh`). Generated literals and `@lune/*` requires are the only expected non-clean spots outside it.

## End of the R2 session (do this last)
* Update `CLAUDE.md` Status + Locked Mechanics, mark R2 DONE in `docs/ROADMAP.md`, add decisions to `docs/DECISIONS.md`, run `./check.sh`, commit, push,
  then **rewrite this file for R3** (server glue + debug client; the user plays a full match in Studio).

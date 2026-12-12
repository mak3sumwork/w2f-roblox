# NEXTUP — read this first, then continue

Rewritten at the end of every R-session. Last updated: **end of R1 (2026-12-12), refreshed after the C++ repo was cloned**. Next session: **R2 — match rules (headless)**.

## Start of session (do this in order)
1. Read `CLAUDE.md` (rules + Locked Mechanics), this file, then `docs/ROADMAP.md` (R2 section), `docs/design/ROSTER_V2.md` (traits section) and `docs/ARCHITECTURE.md` (Shared/Match table).
2. Run `./check.sh`. It must say `ALL CLEAN` (543 tests) before you touch anything. If it does not, fix that first.
3. **Items are here: `docs/design/ITEMS.md`** (36 items, rules, emblems, Najmi Prototypes). MVP = the 8 components + the 8 items marked MVP. Do not build the other 28 in R2.
4. Say in one short message what you will do this session, then do it. Commit and push after each numbered step (the user wants the repo public on their GitHub; `gh` is logged in as mak3sumwork).

## State after R1
* Repo `~/dev/w2f-roblox` -> https://github.com/mak3sumwork/w2f-roblox (PUBLIC, keep it public). Tools via Rokit (`export PATH="$HOME/.rokit/bin:$PATH"` in a fresh shell).
* Done: Fixed, Rng, Hex, Types, Statuses, Unit, Targeting, Damage, Ability, CombatLog (+Validate, checksum), CombatSimulator, Data (Validate + Generated), convert_data, sim_fight.
* 14 champions in the data (Bit, Bone, Mira, Nyx, Pyra, Rot, Fern, Lunis, Baira, Cyla, Faire, Ravik, Soul, Alesk). Only Bone, Nyx, Rot, Fern have abilities; `lune run tools/convert_data` lists everything not built yet.
* Traits in the data (7 classes + Helios) are definitions only (name, breakpoints, members). **No trait or item has any effect in a fight yet.**
* `CombatSimulator.Simulate({ boardA, boardB, seed, champions })` is the fight function. R2 adds traits + items to that setup.
* Open from earlier: the user's Studio Play check of R0/R1 (string `require` in Roblox is unverified). If the user reports a Studio error, that comes before R2.

## C++ reference is now on this machine
`~/dev/w2f` (cloned from github.com/mak3sumwork/w2f, read-only). Key files: `server/include/w2f/Config.h` (every number), `server/src/Config.cpp`, `server/docs/game-loop.md`,
`server/docs/champions-json.md`, `server/docs/balance.md`, `server/docs/design-lock-v1.md`, `W2F_GameDesignDocument.md`. Read `Config.h` fully before R2 step 1.

## R2 step 0: reconcile the R1 combat rules with C++ `CombatConfig` — **DONE 2026-12-12** (682 checks; see DECISIONS.md)
R1 used guessed constants; the C++ game already solved the stalls I flagged. Differences found:
* **Sudden death (fixes the Fern-only stalls):** in overtime every heal/shield received is cut by 50%, and every hit grows +10% per whole second of overtime (after 10 s hits are doubled). R1 has neither.
* **Mana from damage per tick is capped** at 20 mana per unit per tick (fixes the Nyx blind-lock mana snowball). R1 has no cap. Also: no mana while locked in a cast animation (R1 gives mana during casts).
* **Overtime:** cast animations, DoT and status durations keep their normal length while attack speed, movement and mana run x4. R1 shortens nothing but also does not distinguish; check.
* **Hard limit (120 s) decides by: more surviving units, then more total HP, then a coin from the fight's seed. A fight always has a winner;** only a same-tick mutual wipe is a draw. R1 decides by HP only and allows a draw at equal HP.
* **Movement:** a hex step is 15 ticks (R1 used 12). **Crit (decided by the user in ITEMS.md): units start with 0% crit chance and a critical strike deals +40% damage** (C++ used +21%; R1 used 25% chance / 140%). Chance then comes only from items (Gloves +15%, Full Kit, ...) and traits (Assassin). Basic attacks still roll once per attack. Presentation defaults: attack windup 6 ticks, cast windup 9, ranged projectile 12 hexes/s (R1 used min(10, interval/4) and 2 ticks/hex).
* No-route repath backoff of 8 ticks (R1 retries every tick; fine but cheaper to match).
Update `Engine/CombatConfig.luau`, the simulator, the tests and the golden fights together, record each change in `CLAUDE.md` Locked Mechanics and `docs/DECISIONS.md`.

## R2 plan (from ROADMAP, in this order, tests first, ~1 session each)
1. **DONE** **`Match/Config.luau`** — every number of the match rules in one file: phase timers (Planning 30 s, Combat, Resolution 3 s), income {2,2,3,4} then 5, interest +1 per 10 gold cap 5,
   streak bonuses {2:+1, 4:+2, 5:+3}, passive XP 2/round, XP table / level 1..10, shop odds per level, pool copies per cost (29/22/18/12/10 from ROSTER_V2), reroll cost 2, buy XP 4 gold for 4 XP,
   sell value, player damage by stage + per survivor, 100 starting HP, board 7x4, bench 9. Check `../w2f` C++ `Config.h` / `server/docs/game-loop.md` if that repo exists on this machine
   (now at `~/dev/w2f/server/...`). Port the numbers from there (stage/round layout, PvE rounds, `baseDamageByStage = {0,2,5,8,11,14,18}` + 1 per surviving winner unit, pool sizes, shop odds, XP table).
2. **DONE** **`Match/SharedPool.luau`** + `VerifyPoolIntegrity()` (every copy is in exactly one place: pool, a shop slot, a bench/board). Call it in tests after every action.
3. **DONE** **`Match/Shop.luau`** (level odds, reroll, buy, tier fallback when a tier is empty) and **`Match/Roster.luau`** (bench 9, board = level, 3 copies -> 2-star, 3 two-stars -> 3-star, sell, move).
4. **DONE** **`Match/PlayerState.luau`** (gold, interest, streak, XP/level, HP) and **`Match/MatchManager.luau`**: driven by `Tick()` + `Try*` methods, reports through a listener table, knows nothing about Roblox.
   Phases Planning -> Combat -> Resolution, pairings (8 players; **odd count = ghost board, see below**), player damage by stage + survivors, elimination, PvE rounds 1-1..1-3 (`Match/Pve.luau`,
   2 monster types, drops = gold or a component). Fights call `CombatSimulator.Simulate` and apply the result afterwards.
5. **DONE** **Traits in fights** (`Engine/Traits.luau`): count DISTINCT champions, highest breakpoint, scopes. MVP traits = Bastion, Bruiser, Duelist, Assassin, Marksman, Sorcerer, Mystic, Helios — their effects are
   written in `docs/design/ROSTER_V2.md` (Traits section). Each needs hooks the engine lacks: Bastion "doubled for the first 10 s", Duelist stacking AS, Marksman same-target stacks, Assassin ability crits +
   mana on takedown, Mystic heal/shield amp, Helios Rally (`OnTeamHpLoss`). Add each as a general primitive + test; extend `Types.Setup` with the traits data and extend the golden fights deliberately.
6. **DONE** **Items in fights** (`Engine/Items.luau`, data from `docs/design/ITEMS.md`): the 8 components + 8 MVP items. Max 3 per unit, an item's stats = the sum of its two components, a finished item never
   combines again, any other recipe returns `NoRecipe`. Extend `tools/data_src` (items.json) + `convert_data` + `Validate`. Component stats need new stat plumbing: Magic Resist, Armor, Attack Damage,
   +% Attack Speed, Ability Power, crit chance, Health, and **Mana per second** (the engine has no mana regeneration yet). The 8 MVP items need these engine pieces (each a general primitive + tests):
   * Sayona's Casket: row target (C++ `AlliesInStartLine`), start-of-combat aura.
   * Fishtank: shield amp (+40% shields received), OnShieldBreak hook -> mana.
   * Soul's Sword: OnEnemyDeath hook + stacking damage-amp status (+6% per enemy dead).
   * Full Kit: ability crits, ExecuteBelow (12%), crit chance stat.
   * Final Rampart: damage reduction while another ally is alive; "last ally alive" condition -> one-time heal + AS.
   * Twin Snipers: EveryNthAttack second bullet at 60% (applies on-attack effects), Wound 3 s.
   * Overcharger: +40% ability damage, +20 max mana.
   * Pulsing Heart: EveryInterval hook (every 4 s): heal 3% max HP + 3% max HP magic damage to adjacent enemies.
   Shared with the roster list (ROSTER_V2 "Engine work" A): Interrupt, OnCrit and the hex zone are NOT needed by the 8 MVP items, so leave them for their batches.
7. **`Match/Bot.luau`** (economy + buy + place + equip, simplified from the C++ bot rules) and **`tools/balance`**: 8 bots, N matches, win rate per champion/trait, mean fight length.
   Run `lune run tools/balance -- --matches 200 --seed 1000`.
* **R2 exit:** 200 bot-only matches finish with no error, pool integrity holds every action, mean fight about 15-25 s, no champion above about 65% top-4.

## Decided by the user: ghost board (matches the C++ `game-loop.md`)
When the number of alive players is odd, one player fights a GHOST: a copy of another player's board. If the player beats the ghost, nobody takes damage. If the player LOSES to the ghost, the player takes
the normal damage (stage damage + surviving ghost units). The ghost's owner is never hurt by the copy, gets no win/loss result and no streak change from it (the owner still plays their own real fight).
Draws hurt nobody. Test all of: win vs ghost, lose vs ghost, ghost owner untouched, 7 / 5 / 3 alive players.

## Things R2 must look at (found in R1)
* **Balance flags (step 0 should fix both):** Nyx blind-lock in overtime (mana snowball, ~120 casts); Fern-only boards stall to the 120 s hard limit. Mean fight was 22 s with no traits/items.
* Fights between random real-roster boards were 60/59 A vs B: no side bias. Keep that true (fuzz test checks it).
* 10 of 14 champions fight with basic attacks only. Do not build their primitives in R2 unless the user asks; the batch plan is ROSTER_V2 "Engine work" A/B/C.
* Crits on abilities and heal/shield scaling do not exist yet (Assassin trait needs ability crits).

## Questions for the user (ask early, one message)
* (Answered 2026-12-12: YES, the 8 MVP items get their full effects in R2, not just stats.)
* (Answered: odd player counts use a ghost board, see above. The C++ repo is cloned at `~/dev/w2f`.)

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

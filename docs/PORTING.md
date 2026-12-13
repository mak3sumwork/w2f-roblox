# Porting W2F (C++) to Luau — what to take, what to leave, how

The C++ repo is ~9.7k lines of engine (`server/src`), plus networking, tools, and a UE5 client. We do **not** translate it file by file.
We take the **rules, data and architecture**, and rewrite them in idiomatic Luau with tests.

## Take
| From `../w2f` | Why |
|---|---|
| `W2F_GameDesignDocument.md` | the design: lore, traits, roster, items |
| `server/data/*.json` | balanced numbers. Converted to Luau tables by `tools/convert_data` |
| `server/docs/champions-json.md` | the data format = our data format |
| `server/docs/game-loop.md` | stages, PvE rounds, timers, damage, streaks |
| `server/docs/design-lock-v1.md`, `server/docs/balance.md` | locked rules + what balance found |
| `server/include/w2f/Config.h` | every economy / timing number |
| `server/src/Hex.cpp`, `Rng`, `CombatSimulator.cpp`, `Ability.cpp`, `Trait.cpp`, `Item.cpp` | **read for behaviour**, rewrite in Luau |
| `server/docs/sample_fights/*.json`, `tests/golden/fights.golden` | reference fights to compare our simulator against (by outcome, see below) |
| `server/docs/UE5-Integration.md` section 7 | the presentation contract (windup, flight, shapes) |

## Leave behind (not needed on Roblox)
* `server/net/*` (sockets, WebSocket, TCP, accounts, queue server, resume files) → Roblox gives us servers, players, remotes, DataStores.
* `Dockerfile`, `deploy/`, `docker-compose.yml`, CI for MSVC/macOS/Windows, sanitizers, UE compat flags.
* Binary snapshots / crash recovery (`Snapshot.cpp`): a Roblox server that dies loses its match. Acceptable for v1.
* `tools/unreal/*`, `tools/blender/*`, `tools/mixamo/*`: UE / Blender pipelines. Roblox models are made differently (see ROADMAP R6).
  The `.glb` blockouts in `server/docs/blockouts/` **can** be imported into Studio (3D Importer) as placeholders.
* Protocol 1 / JSON Schemas: we design a smaller Roblox protocol (`docs/PROTOCOL.md`).

## C++ → Luau translation rules
| C++ | Luau |
|---|---|
| `struct` / class with methods | table + metatable (`Class.new(...)`), or plain table + module functions for data |
| `std::vector<T>` | array `{T}`; **1-based**. Hex coords stay 0-based (`x` 0..6, `y` 0..7) to match the C++ docs and logs |
| `std::optional<T>` | `T?` |
| `enum class` | string literal unions in types (`"Damage" \| "Shield"`); numeric ids only where the log needs them |
| `bool + std::string* error` / `ActionResult` | `return false, "NotEnoughGold"` (string codes, same names as C++ `ActionResult`) |
| `int` math, `/` on ints | `//` floor division (careful: C++ `/` truncates toward zero, Luau `//` floors — differs for negatives; use `Fixed.TruncDiv` where the C++ relied on it) |
| `uint64_t` RNG (xoshiro256**) | Luau has no 64-bit ints: implement **xoshiro128\*\*** (or PCG32) with `bit32`. Our RNG ≠ C++ RNG, so fights won't match bit-for-bit (see below) |
| `std::map` iteration | sorted arrays or `table.sort` on keys first |
| `unordered_map` lookup | Luau table lookup is fine; just never iterate it for gameplay order |
| `std::unique_ptr` / references | normal tables; no ownership worries (GC) |

## Will our fights match the C++ fights exactly?
**No, and that's fine.** The RNG is different and some rounding will differ. What we check instead:
1. **Deterministic in itself**: same seed → identical log + checksum (test).
2. **Mechanics tests**: port the *ideas* of the C++ tests (e.g. "a shield absorbs damage before HP", "Blind makes the next attack miss",
   "a 2-star uses the second value of every per-star list"). Use small hand-made fixtures, not the production data.
3. **Behaviour against the reference**: for the sample fights in `../w2f/server/docs/sample_fights/`, same boards → same winner in most seeds
   and similar fight length. A tool prints a comparison table; big differences mean a mechanic is wrong.
4. **Balance sim**: `tools/balance` win rates per champion should look like `../w2f/server/docs/balance.md`. If a champion is wildly
   different, our port of its ability is probably wrong.

## Data conversion (`tools/convert_data.luau`, Lune)
* Read `../w2f/server/data/{champions,traits,items,pve,mother_nature,progression}.json`.
* Strip `//` and `/* */` comments (the files allow them), then `serde.decode("json", ...)`.
* Convert seconds → ticks exactly like the C++ loader (`round half up`, 30 ticks/s), per-star values to `{a, b, c}`.
* Write `src/Shared/Data/Generated/*.luau` (`return { ... }`) with a header "GENERATED — edit the source JSON or the converter".
* Validate on load (`Data/Validate.luau`): unknown effect type, unknown trait, bad target → error with the exact path
  (`champions[12].ability.effects[2].target`), like the C++ loader.
* Content not supported yet by the engine is **skipped with a warning list**, not silently ignored. During the MVP the converter takes an
  allow-list (`tools/mvp_roster.luau`) so only the MVP champions/traits/items are emitted.

## Port order inside the engine (each step = tests first)
1. `Fixed`, `Rng`, `Hex` (pure math, easiest, tests from `Hex.h` comments)
2. `Unit` + star scaling + basic attack loop (attack speed, range, move toward target, BFS)
3. Mana + `Damage` effect + armor/MR formula + crits
4. `Shield`, `Heal`, `Status` (stun, armor/MR/AD/AS modifiers, Blind), `DoT`
5. Targeting set: Self, CurrentTarget, LowestHpEnemy, HighestHpEnemy, AllEnemies, AllAllies, areas with `count`
6. Hooks: OnBasicAttack, EveryNthAttack, OnDeath, OnAllyDeath, OnEnemyDeath
7. `Teleport`, `Displace`, `Summon`, `Mana`
8. Overtime (30 s regulation, then ×4 attack speed / move / mana; 120 s hard limit decides)
9. Traits (counting distinct champions, breakpoints, scopes `AllAllies` / `TraitHolders` / `Team`)
10. Items (stats, recipes, item hooks)
11. Trait system v2 extras (paths, mutations, modules, plants, Najmi star dust …) — only after the MVP plays well

What the production data uses most (count of effect types in `champions.json`): Status 70, Damage 55, Shield 14, Teleport 6, Heal 6,
DoT 4, Displace 4, Summon/Mana/AllyStrike 1 each. Triggers: Mana 54, OnBasicAttack 4, EveryNthAttack 3, and one each of
EveryInterval / OnAllyDealDamage / OnAllyDeath / OnDeath / OnEnemyDeath / OnTeamHpLoss. → Status + Damage + Shield + Mana trigger cover most champions.

## Modifiers: how traits and items reach a fight (built in R2)
Traits and items never get their own code paths. Both are **data that lists `Engine/Mods` keys**; the simulator implements each key once.
* A trait tier says which mods go to its `members`, to the whole `team`, and to the allies WITHOUT the trait (`others`). An item lists its
  `effects`; its stats (the sum of its components) become mods of the same names. JSON writes timers as `xSeconds`, the converter makes `xTicks`.
* Before tick 1 (`CombatSimulator.Prepare`): items -> traits (count DISTINCT champions per side, highest breakpoint) -> row auras -> `Unit.Bake`
  (flat stats first, then percents: Health `(base + flat) x (100 + %)`, AD the same) -> early-resist statuses -> each side's starting Health.
* Merge rule per key (`Mods.KEYS`): "sum" adds (two Soul's Swords stack), "max" keeps the larger (intervals, caps, timers), "any" ORs flags.
* Where each behaviour runs in the tick: regeneration and pulses at the start of resolve; attack streaks, twin shots, wound-on-hit and attack
  stacks in the attack; damage amp, damage reduction, shield-break mana, takedown tracking and execute in `Damage.Deal`; heal/shield amps in
  `Damage.Heal` / `GrantShield`; ability crit and ability damage in `Ability`; rallies after mana-from-damage; takedown mana and the last
  ally standing in the death pass.
* A new trait or item that only needs existing keys is data only. A new behaviour = a new key in `Mods.KEYS` (+ `Validate` pairing rules) +
  one implementation in the simulator + a test in `tests/traits.luau` or `tests/items.luau`.

## R5 primitives (built 2026-12-13)
Everything the first 14 champions need, each once in the engine and tested in `tests/abilities.luau`.
| Primitive | Where | Data |
|---|---|---|
| Passives as mods | `Unit.new` adds `Mods.AtStar(def.passive, star)` | champion `passive` (Mods keys, per-star lists allowed, `xSeconds` -> `xTicks`) |
| Revive (down, then up) | death pass + `resolveTimers` | `revivePercent`, `reviveSeconds` |
| Cast on death | death pass (loops until nobody new dies) | `castOnDeath` |
| Rally recast at % strength | `rally` | `rallyRecast` |
| Opening leap + untargetable | tick 1, before acting | `openingLeap`, `openingUntargetableSeconds` |
| Shell shield (permanent, refilled per attack, capped) | `prepare`, attack | `startShieldPercent`, `attackShieldPercent` |
| Cannot be healed | `Damage.Heal` | `noHeal` |
| Rocket form after N attacks | attack | `rocketAfter`, `rocketCount`, `rocketDamage` |
| Dash behind target / Blink next to target | `Ability` (logs `Dash`) | effect `Dash` / `Blink` |
| Steal stats (permanent) | `Ability` (logs `Steal`) | effect `Steal`: `amount` %, `stats` |
| Growing pierce | `Ability.hit` | Damage `growth` + target `PierceLine` |
| Waves with a bonus per wave in a row | `sim.pending`, resolved after timers | Damage `waves`, `waveInterval`, `waveBonus` (logs `Area`) |
| Shield from % max Health, burst on break / expiry | `Damage.GrantShield` / `land` / `ExpireShields` | Shield `healthPercent`, `burstDamage`, `burstRadius`, `burstType` |
| Overheal becomes a shield | `Damage.Heal` returns the overheal | Heal `overhealShield` |
| Status for N attacks | `Statuses.CountAttack` | Status `attacks` |
| Stun scaled by recent damage | `Targeting.RecentDamage` (5 s window per source) | Status `stepDamage`, `stepDuration`, `maxDuration`, `durationPercent` |
| DoT jumps on death | death pass | DoT `jumps` |
| Only after a kill / recast on kill | `Ability.Cast` | effect `onKill`, ability `recastOnKill` |
| Tether (damage share), Untargetable, Taunt | `Damage.Deal`, `Targeting`, act phase | statuses `Tether` (amount %), `Untargetable`, `Taunt` |
| New target kinds | `Targeting.Select` | `EnemiesWithin`, `AroundTarget`, `DensestEnemyArea`, `PierceLine`, `Cone` (`radius`), `TopDamageAlly` |


## R7 primitives (built 2026-12-13)
The other 21 champions, in three batches. Each primitive once in the engine, tested in `tests/roster_r7.luau`.
| Primitive | Where | Data |
|---|---|---|
| Armor + MR per adjacent ally (follows the board every tick) | `expirePhase` | passive `adjacentAllyResist`, `adjacentAllyMax` |
| Traps (armed after a delay, catch the first enemy on the hex, linger) | `sim.traps`, resolved after pending | effect `Trap`: `amount`, `damageType`, `duration` (root), `delay`, `linger` |
| Reflect basic-attack damage (magic, never reflected again) | `Damage.Deal` | status `Reflect` (amount %) |
| Swap places | `Ability` (logs `Swap`) | effect `Swap` |
| Damage link between enemies (true damage, never linked again) | `Damage.Deal` | status `Link` (amount %, shared key per cast) |
| Duel (+% to the partner, -% to anyone else; reward if the partner dies) | `Damage.Deal`, death pass | effect `Duel`: `amount`, `penalty`, `duration`, `winHealPercent`, `winAttackDamage` |
| Mana steal, given to the ally closest to casting | `Ability` (logs `Steal` stat Mana) | effect `ManaSteal` |
| Death ward (1 Health, untargetable 1 s, heal %) | `Damage.land` / `Damage.Execute` | status `DeathWard` (amount = heal %) |
| Execute below % + permanent Health for the roster unit | `Damage.Execute`, `Grow` event -> `MatchManager.applyGrowth` -> `Roster.bonusHealth` -> `Placement.bonusHealth` | effect `Execute` (`amount` %, `growHealth`) |
| Armor / MR pierce | `Damage.Deal(..., armorPen)` | Damage `armorPen` |
| Every Nth attack splashes the enemy nearest the target | `resolveAttack` | passive `splashEvery`, `splashDamage` |
| Heal from % of max Health | `Ability` Heal | Heal `healthPercent` |
| Target kinds | `Targeting.Select` / `Ability.Targets` | `FarthestEnemy`, `TargetAndNearest` (count, anchored), `RandomEnemy`, `StrongestEnemies` (count), `Previous` |
| Summons (count grows per cast; no survivors for player damage) | `Ability.Spawn` (logs `Spawn` with a UnitInfo) | effect `Summon`: `counts`, `summon` (name, hp, ad, armor, mr, attackSpeed, range) |
| Draining DoT heals its source; a victim that dies under it rises as a Thrall | `resolveDots`, death pass `raiseThrall` | DoT `healPercent`, `convertPercent` |
| Banish (out of the fight, back with damage + execute) | `Ability.TakeOut` / `BringBack` (logs `Out` / `Return`), `resolveTimers` | effect `Banish`: `amount`, `damageType`, `duration`, `executeBelow` |
| Pilot seat (ally behind climbs in; eject + wreck knock-back and stun) | `prepare` `boardPilot`, death pass `eject` | champion `pilot`: `healthPercent`, `classes` (omnivamp, damageAmp, critChance, manaRegen, attackDamagePercent per pilot star), `wreckStun` |
| Max Health for a while | `Ability.GrowMaxHealth` / `ShrinkMaxHealth` (logs `MaxHp`) | status `HealthPercent` |
| Heal from Health lost | `Damage.land` | status `DamageHeal` |
| Crowd-control immunity while the source lives (stun, root, taunt, displacements) | `Ability.Shrugs` | status `CcImmune`, target `RowAllies` |
| Throw an ally (else self) onto the densest group; blast centred on the group | `Ability` Throw | effect `Throw`: `traits`, `amount`, `damageType`, `duration` |
| Channels: waves stop when the caster dies / leaves; interruptible ones also on an enemy stun or swap | `Ability.Channelling`, `Ability.Interrupt` | ability `channel`, `interruptible` |
| Damage falloff after the first target; PierceLine reach | `Ability.hit`, `Targeting` | Damage `falloff`, PierceLine `radius` |
| Damage amp, omnivamp | `Damage.Deal` | mods `damageAmp`, `omnivamp` |
| Ability cycle (each cast the next phase, then it loops; SpellCast name "Ability: Phase") | `Ability.Phase` | ability `cycle` (list of `name` + `effects`) |
| Copy an enemy cast (Echo), with a fallback if none comes | `sim.echoes`, heard at the end of `Ability.Cast`, run out in `ResolvePending` | effect `Echo`: `duration`, `range`, `strength`, `fallback` |
| Ability hit that crits on its own | `Ability.hit` | Damage `canCrit` |
| Partner strike (Blade Brothers) | `Ability.hit` -> `allyStrike` | Damage `allyStrike` (champion id), `allyStrikePercent` |
| Delayed zone (lands later on the zone fixed at cast; a channel's is dropped if the channel broke) | `sim.pending` with `zone` (logs `Zone`) | effect `Delayed`: `delay`, `effects`; targets `ZoneEnemies` / `ZoneAllies` |
| Burn by % of max Health per second | `Ability` DoT | DoT `healthPercent` |
| Extra mana on a team rally | `rally` | passive `rallyManaBonus` |

## R7 items (built 2026-12-13): all 36
Each item is `Mods` keys implemented once (`Engine/Mods.luau` "Items" block), tested in `tests/items_r7.luau`. Crowd control goes through
`Engine/Control.luau` (immunity, interrupts, displacement, first-CC hook). Hooks live where they act:
`Damage.Deal` (parry, marks, far / zero-resist bonuses, ability / guard / sanctuary reductions, shield pierce, hit-by-ability, crit hooks,
Health thresholds: dive, heartbreak, rescue), `Damage.land` (Undying / last beat), `resolveAttack` (dodge, crit immunity, Void Marks, water jet,
chain), `resolveCast` (Book, mana share, charges, echo casts -> `sim.recasts`), death pass (`deathItems`: retribution, kill reward, vengeance),
`prepare` (`fightStartItems`: Fickle Heart from stream "fickle<id>", Sanctuary Stone -> `sim.sanctuaries`), `resolveTimers` (sanctuary heal, surfacing).

## R7 origins (built 2026-12-13)
| Origin | Fight (Engine) | Match (`Match/Origins`) |
|---|---|---|
| Selini | members `seliniBase` + per level (Enlightenment) or per gold (Prosperity) from `Setup.sides` | path from stream "selini"; XP or gold for takedowns after player combats |
| Phaisa | members attack speed; tier `roles` mutations (Tank Health / resists, Fighter omnivamp, Assassin crit + true damage, Caster AP + MR shred) | Vyolith after 2 player combats at (4); Queen in the special slot at (5), level 9+ |
| Coregons | members omnivamp; team `soulEcho` (Lost Souls); (5) mana regen, execute, enemy mana tax | none |
| Hexagon | the Invention fires the side's modules at 8 s (and 16 s) (`CombatSimulator.MODULES`) | a module offer per breakpoint reached; modules kept |
| Najmi | (4) members +15% damage | star dust after player combats; 3-prototype offers, save for a better tier |
| Nature | plant Health, members regenerate (6) | plants synced to the board (`syncPlants`) |
| Omnilium / Blade Brothers / Hexa | team + Les amp and resists / Lunis takedowns give Sola mana / pilot seat | none |
Special units (`champions.json` "specials", `Data.specials`): Stonebark (taunts neighbours, death stun), Blossom (never acts, blooms AD / AP
for Nature allies), Protector (rages when a Nature ally dies), Vyolith (interval cast, BestLine charge, Health per level), Phaisa Queen
(CC immune, cleave, acid every 3rd attack on the DensestEnemyAreas).

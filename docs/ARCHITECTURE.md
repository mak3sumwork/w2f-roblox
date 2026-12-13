# W2F Roblox — Architecture

## The one-picture version

```
 Client (each player)                         Server (one Roblox server = one match, up to 8 seats)
 ───────────────────                          ─────────────────────────────────────────────────────
 Input (click / drag)                          Server/Net/CommandRouter
   └─ Commands.Send({t="buy", slot=3}) ──────►   validate (type, range, phase, owner, rate limit)
                                                   └─ Shared/Match/MatchManager:TryBuy(player, 3)
                                                        ├─ rejected → {t="error", code="NotEnoughGold"}
                                                        └─ accepted → events → Server/Net/Broadcaster
 Client/State/Store  ◄──── private state (gold, shop, bench) to owner only
                     ◄──── public state (boards, HP, levels, traits) to everyone
 Client/Board/BoardView (draws hexes, units, bench)

 Combat phase:                                 MatchManager → for each pairing:
                                                 Shared/Engine/CombatSimulator.Simulate(...) → CombatLog
 Client/Combat/Replayer ◄──── combat log ──────  (whole fight computed instantly, then sent)
   plays events on a clock: Move → tween,
   Attack → windup anim + projectile, Damage → number popup, Death → fade
```

The server computes the whole fight in a few milliseconds, sends the log, and every client plays it back over ~20 s.
That is exactly the C++ model, and it fits Roblox well: one cheap computation, one message per fight, and no unit replication through `workspace`.

## Folder → DataModel (Rojo `default.project.json`)

| Folder | DataModel | Runs on | May use Roblox APIs? |
|---|---|---|---|
| `src/Shared/Engine` | `ReplicatedStorage.Shared.Engine` | server (client may read types/data) | **No** |
| `src/Shared/Match` | `ReplicatedStorage.Shared.Match` | server | **No** |
| `src/Shared/Data` | `ReplicatedStorage.Shared.Data` | both | **No** |
| `src/Shared/Protocol` | `ReplicatedStorage.Shared.Protocol` | both | **No** |
| `src/Server` | `ServerScriptService.Server` | server | yes |
| `src/Client` | `StarterPlayer.StarterPlayerScripts.Client` | client | yes |
| `src/Assets` | `ReplicatedStorage.Assets` | both | — (models) |

> `Shared/Match` sits in ReplicatedStorage so Lune and the server can share paths. Clients *can* read that code, which is fine:
> knowing the rules is not cheating. Secrets (none planned) would go in `ServerStorage`.

## Modules

### Shared/Engine (port of C++ `src/` combat part)
| Module | Job | C++ origin |
|---|---|---|
| `Types.luau` | every data shape (UnitDef, Ability, Effect, CombatEvent, CombatLog …) | `Types.h`, `Unit.h`, `Combat.h` |
| `Fixed.luau` | integer helpers: `PercentOf`, `MulDiv`, `Clamp`, seconds→ticks | scattered |
| `Rng.luau` | seeded RNG with named streams, pure Luau | `Rng.h` |
| `Hex.luau` | odd-r ↔ axial, distance, neighbours, BFS path with fixed direction order | `Hex.h/.cpp` |
| `Unit.luau` | combat unit: stats, star scaling, statuses, shields | `Unit.h` |
| `Statuses.luau` | status types and stacking | part of `Combat.cpp` |
| `Ability.luau` | effect primitives: Damage, Shield, Status, DoT, Heal, Teleport, Displace, Mana, Summon | `Ability.cpp` |
| `Targeting.luau` | Self, CurrentTarget, LowestHpEnemy, AllEnemies, Area… | `Ability.cpp` |
| `Hooks.luau` | OnBasicAttack, EveryNthAttack, OnDeath, OnAllyDeath… | `CombatSimulator.cpp` |
| `Traits.luau` | count distinct champions, pick highest breakpoint, apply scopes | `Trait.cpp` |
| `Items.luau` | stats, recipes, item hooks | `Item.cpp` |
| `CombatSimulator.luau` | the tick loop (expire → act → resolve), overtime, end of fight | `CombatSimulator.cpp` |
| `CombatLog.luau` | event constructors + checksum + `Validate(log)` replay check | `CombatEventSink.cpp` |

### Shared/Match (port of C++ match/economy part)
| Module | Job | C++ origin |
|---|---|---|
| `Config.luau` | every number of the rules (timers, income, XP table, shop odds, damage) | `Config.h` |
| `SharedPool.luau` | finite champion pool + `VerifyPoolIntegrity` | `SharedChampionPool.cpp` |
| `Shop.luau` | rolls with level odds, reroll, buy, tier fallback | `ShopManager.cpp` |
| `Roster.luau` | bench + board, star-ups, placement, board = level | `UnitRoster.cpp` |
| `PlayerState.luau` | gold, XP, level, HP, streak, items bag | `PlayerState.cpp` |
| `MatchManager.luau` | phases, pairings, PvE rounds, damage, elimination; emits events to a listener | `MatchManager.cpp` |
| `Bot.luau` | AI seats (economy + buy + place + equip) | `AIBotController.cpp` |
| `Pve.luau` | monster encounters + drops | `Pve.cpp` |

`MatchManager` is driven by `Tick()` calls and `Try*` methods, and reports through a **listener** table
(`OnUnitBought`, `OnPhaseChanged`, `OnFightResolved` …). It knows nothing about Roblox. Server glue implements the listener.

### Shared/Story (story mode, ROADMAP R11)
| Module | Job |
|---|---|
| `Data/*.luau` | chapters, missions, enemy boards, dialogue (format in `docs/design/STORY_MODE.md`) |
| `StoryMatch.luau` | one player vs a list of fixed enemy boards; reuses `PlayerState`, `Roster`, `Shop` (with its own small pool or a fixed shop) and `CombatSimulator`; same listener style as `MatchManager` |
| `Stars.luau` | checks a mission's 3 optional goals from the match events |

Design `MatchManager` so the round loop (planning → combat → resolution) is reusable: StoryMatch only swaps *who you fight* and *what the shop offers*.
Don't fork the rules.

### Server (Roblox glue)
| Module | Job |
|---|---|
| `Main.server.luau` | boot: no avatars, create `ReplicatedStorage.Remotes` (Command, Message), start the lobby |
| `Lobby.luau` | seats players (join order; extras watch as seat 0), runs one `Session` per match on Heartbeat, sends its messages, restarts 15 s after a match |
| `Shared/Protocol/Session.luau` | the server loop, pure and tested in Lune: tick accumulator (30/s), bots, rate limit + validate + `Try*`, ready votes, leave -> bot |
| `Shared/Protocol/Feed.luau` + `Views.luau` | match events -> messages; who may see what (the privacy rule) |
| `Persistence.luau` | DataStore profile (wins, top-4s, LP, owned cosmetics); later |
| `Matchmaking.luau` | queue place → `TeleportService` reserved server per match (R10) |
| `StoryRunner.luau` | runs a `StoryMatch` for one player; saves progress through `Persistence` (R11) |

### Client
| Module | Job |
|---|---|
| `Main.client.luau` | boot, connect remotes, build UI |
| `App.luau` | holds the last server state, renders the HUD (players, trait rows, shop cards, bag, coach hint, round banners, end screen), wires the board, drag-drop and replayer together |
| `Info.luau` | the info panel: champion / item / trait details in the design docs' words (`Data.texts`), item combine preview, Sell / take-off buttons |
| `Look.luau` | presentation data only: trait colours (a spell takes its caster's first trait colour) and each unit's art slots (`Look.UNITS`, from `docs/units/<unit>.md`) |
| `Board/Arena.luau` | builds the 3D hex arena (7×8) + bench slots per side, tints spots, picks the spot under a ray (ground plane + `HexLayout`) |
| `Board/UnitModel.luau` | a unit: its art from `Assets/Units` (scaled, feet on the ground, AnimationController) or the placeholder (cost-coloured body + head); team disc, pixel-sized billboard, one Highlight (hit flash > cast glow > tint), `Animate(idle/walk/attack/cast)` |
| `Board/BoardView.luau` | your board + bench as unit models, kept per unit id; always where the last state put them |
| `Board/DragDrop.luau` | mouse/touch drag and tap: green/red hex highlight, sell on the shop bar, sends `move` / `sell`; shows a *preview*, not a result |
| `Combat/Replayer.luau` | plays a `CombatLog` on a clock (`Shared/Protocol/ReplayTiming` cues): lunges + attack animation, bolts, channel glow + cast animation timed to the cast tick, bursts / beams / rings, DoT tints, shields, heals, smoke on death, banners |
| `Combat/Vfx.luau` | the shared VFX set built from Roblox's own particle textures (nothing uploaded): Projectile, Burst, Ring, Beam, Sparkle, Channel, Puff |
| `UI/Dialogue.luau` | story text boxes with portraits, skip / next (R11) |
| `Camera.luau` | fixed angled camera over the viewer's side (A from +z, B from -z: away fights turn the view 180°) |

UI: start with plain Instances built in code (fast to iterate with Claude Code). Move to a UI library (React-lua / Fusion via Wally) only if the
UI code gets painful — that is a recorded decision, not a default.

## Protocol
The wire format (commands, messages, views, sizes) lives in **`docs/PROTOCOL.md`** and `src/Shared/Protocol/`. Full state snapshots per change
(at most one per server frame); switch to deltas only if measured bandwidth says so.

## Combat log → visuals (the presentation contract)

Copy the C++ Phase B contract: an `Attack` / `SpellCast` event's tick is the moment of **impact**; the event carries `windup` (and `flight`
for projectiles), so the client starts the animation `windup (+ flight)` ticks earlier. `SpellCast` carries `shape` + `size` + centre so the
client can draw the area. DoTs carry a `visual` (Burn / Poison / Bleed / Drain). None of this changes the fight.

The replayer runs its own clock (`tick = (now - fightStart) * 30`) and processes every event whose tick ≤ current tick. If the client lags,
it skips animations but never skips state (HP / deaths), so the end of the replay always matches the log.

## Roblox constraints we design around
* One Roblox server per match. 8 seats; the lobby fills empty seats with bots so a match can start with 1 human.
* Remote rate limits exist per client; our commands are tiny and human-speed, so add a simple token bucket (e.g. 20 commands/s) and drop extras.
* `RunService.Heartbeat` is not exactly 30 Hz: use an accumulator (`acc += dt; while acc >= 1/30 do Tick() acc -= 1/30 end`) on the server.
  This is the only place real time enters the game.
* Mobile players are a big part of Roblox: every control must work with touch (tap-to-select + tap-to-place in addition to drag).

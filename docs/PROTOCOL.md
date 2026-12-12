# W2F Roblox — Protocol (v1)

The wire format between the client and the server. The code is `src/Shared/Protocol/init.luau` (types, `Validate`, `Apply`,
`WireProblem`), `Protocol/Views.luau` (what each player may see) and `Protocol/Feed.luau` (which message goes to whom).
All of it is pure Luau and tested in Lune (`lune run tests protocol`).

## Transport
* Two `RemoteEvent`s in `ReplicatedStorage.Remotes`, created by the server at start: `Command` (client -> server) and
  `Message` (server -> client). Reliable only; no `RemoteFunction`, no `UnreliableRemoteEvent`.
* Every message is one table with a string field `t`.
* **Wire-safe tables only** (`Protocol.WireProblem` checks it in tests): a table is an array (keys 1..n, no holes) or a
  dictionary with string keys; values are finite numbers, strings, booleans or such tables. Roblox silently turns number
  dictionary keys into strings, cuts arrays at the first `nil` and refuses mixed tables, so anything else arrives broken.

## Client -> server: commands

| `t` | fields | match action |
|---|---|---|
| `buy` | `slot` 1..64 | `TryBuy` (shop slot, 1-based) |
| `reroll` | — | `TryReroll` |
| `buy_xp` | — | `TryBuyXp` |
| `sell` | `unit` (roster unit id) | `TrySell` |
| `move` | `unit`, `location` `"Bench"` / `"Board"`, `x`, `y` (0..63; bench: `x` = slot, `y` = 0) | `TryMove` (swaps) |
| `equip` | `unit`, `item` (item id from the bag) | `TryEquip` |
| `unequip` | `unit`, `slot` (1-based item slot) | `TryUnequip` |
| `combine` | `a`, `b` (two item ids in the bag) | `TryCombineItems` |
| `lock_shop` | `locked` boolean | `TrySetShopLock` |
| `ready` | — | server: when every human still alive is ready, Planning ends early |
| `sync` | — | server: sends `welcome` + a full `state` again |

* `Protocol.Validate(raw)` returns a **fresh** table or a refusal: `NotATable` (not a table, or has a metatable),
  `UnknownCommand`, `BadField` (missing, extra, wrong type, not an integer, out of the sanity bounds). Bounds are sanity only:
  the match still checks phase, ownership, gold and real limits, and a refused action changes nothing.
* The server answers a refusal (validation or match) with `refused`; an accepted command gets no direct answer, the new
  `state` is the answer. The client never predicts a result (e.g. the shop changes only when the server says so).
* Rate limit: token bucket per player (`Protocol/RateLimiter`), 20 at once, 20 per second. Extra commands are dropped
  silently (no answer, so a flood cannot make the server talk).

## Server -> client: messages

| `t` | fields | sent to |
|---|---|---|
| `welcome` | `version`, `seat` (0 = spectator), `rules` (RulesView) | the joining player, and on `sync` |
| `state` | `match` (MatchView), `you` (PrivateView, absent for spectators and eliminated players' empty seats) | every client, after any change (at most once per server frame) |
| `combat` | `round`, `fight` (FightView), `log` (CombatLog) | the fight's participants only: `home`, and `away` unless PvE or ghost |
| `refused` | `command` (the `t`), `code` (a `MatchManager.Result` or a refusal) | the sender |
| `notice` | `notice` = `Damaged {amount, health}` / `Eliminated {seat, placement}` / `Drop {gold, champion, item}` / `LevelUp {level}` / `StarUp {champion, star}` | `Eliminated` to everyone, the rest to the player concerned |
| `match_over` | `winner` (seat), `placement` (yours, 0 for spectators) | everyone |

### Views (the privacy rule)
* **PrivateView** (owner only): `seat, gold, level, xp, xpToNext, shop {champion ids, 0 = empty}, shopLocked, bench {UnitView}, bag {item ids}`.
* **PlayerView** (everyone): `seat, name, health, level, streak, alive, placement, board {UnitView}, traits {name, count, tier}`.
* **MatchView**: `round, stage, inStage, phase, phaseTicks, ticksLeft, winner, players {PlayerView}, fights {FightView}`.
  The client counts `ticksLeft` down itself (30 per second) from when the state arrived.
* **UnitView**: `id, champion, star, x, y, items`. Board coordinates are the owner's own (y = 3 is the front row).
* **FightView**: `home, away (0 = PvE), ghost, pve, encounter`.
* **CombatLog**: the engine's log unchanged (arena coordinates: home rows 0..3, away mirrored into rows 4..7). The away
  player's client flips it, `(x, y) -> (6 - x, 7 - y)`, to see its own units at the bottom.

## Sizes (measured 2026-12-12, one bot match, seed 1234, JSON as a stand-in for Roblox's encoding)
* Combat log: median 58 KB, largest 112 KB (1,235 events) over 116 fights. Sent once per fight to two players. Fine for R3;
  if Studio shows a visible delay at the start of Combat, pack events into a `buffer` (keys are repeated in every event).
* `state`: a few KB (8 players x up to ~10 board units).

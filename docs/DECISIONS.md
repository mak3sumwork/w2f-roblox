# Decisions log

One line per decision: date — decision — why. Newest at the bottom. Claude Code adds to this whenever something is chosen that a future
session would otherwise have to re-think.

* 2026-12-12 — Port W2F to Luau instead of connecting Roblox to the C++ server — Roblox game servers can't host our C++ binary, and
  calling an external server over HttpService for every action would be slow, rate-limited and a second thing to host and pay for.
* 2026-12-12 — Keep the C++ architecture (server-authoritative, pure-function fights, replayable combat log, data-driven content) — it's
  what made W2F testable, and it fits Roblox's server/client model.
* 2026-12-12 — Engine is pure Luau tested with Lune — so Claude Code can run and verify the rules without Studio.
* 2026-12-12 — Own RNG (xoshiro128** via bit32), not Roblox `Random` — must run in Lune too and be reproducible from a seed.
* 2026-12-12 — Fights won't match the C++ fights bit-for-bit — different RNG; we compare winners, lengths and balance instead.
* 2026-12-12 — MVP = 13 champions (1–3 cost), 4 traits, 16 items, no Mother Nature / gods / augments — finish a fun full match first.
* 2026-12-12 — Tests use `require("@self/...")` in `tests/init.luau` — in Lune an `init` file acts as the directory itself, so `./x` resolves beside `tests`.
* 2026-12-12 — Tools installed via Rokit from the pinned `rokit.toml` (rojo 7.7.1, wally 0.3.2, lune 0.11.2, selene 0.33.0, StyLua 2.6.0, luau-lsp 1.70.1).

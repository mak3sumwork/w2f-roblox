# W2F Roblox

A port of the W2F auto battler to Roblox, written in Luau and synced into Studio with Rojo.
The original C++ game and design docs live in [mak3sumwork/w2f](https://github.com/mak3sumwork/w2f).

Status: R1 (engine core) done, next R2 (match rules) — see `docs/ROADMAP.md`. Project rules and conventions are in `CLAUDE.md`.

## Quick start
```
rokit install          # pinned toolchain
./check.sh             # tests, lint, format, types, build
lune run tools/sim_fight   # watch a fight as text
rojo serve             # then connect Studio's Rojo plugin and press Play
```

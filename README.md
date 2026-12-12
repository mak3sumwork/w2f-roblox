# W2F Roblox

A port of the W2F auto battler to Roblox, written in Luau and synced into Studio with Rojo.
The original C++ game and design docs live in [mak3sumwork/w2f](https://github.com/mak3sumwork/w2f).

Status: R0–R3 done (engine, match rules, server, 2D debug client playable in Studio); next R4 (real board & replay), then the full W2F game vs bots before multiplayer and story — see the phase table in `docs/ROADMAP.md`. Project rules and conventions are in `CLAUDE.md`.

## Quick start
```
rokit install          # pinned toolchain
./check.sh             # tests, lint, format, types, build
lune run tools/sim_fight   # watch a fight as text
rojo serve             # then connect Studio's Rojo plugin and press Play
```

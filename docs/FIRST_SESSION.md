> **⚠️ OLD (tagged 2026-12-17).** Roblox was stopped (account banned over splash art). This file is kept for history only and is NOT the current plan. Start at `~/W2F/START_HERE.md`.

# Starting the project (for the user)

## One-time setup on the Mac
1. Install **Roblox Studio**.
2. Install **Rokit** (toolchain manager; instructions on its GitHub page: `github.com/rojo-rbx/rokit`).
3. Put both repos in one folder:
   ```
   mkdir -p ~/dev && cd ~/dev
   git clone https://github.com/mak3sumwork/w2f
   mkdir w2f-roblox && cd w2f-roblox && git init
   ```
4. Copy this doc pack into `~/dev/w2f-roblox` (`CLAUDE.md` at the top, the rest in `docs/`).
5. In Studio, install the **Rojo** plugin (Creator Store, or `rojo plugin install` once Rojo is installed).
6. Create a new empty Baseplate place in Studio and save it (e.g. `~/dev/w2f-roblox/W2F.rbxl`; add `*.rbxl` to `.gitignore` if you
   don't want it in git).

## First prompt to Claude Code (in `~/dev/w2f-roblox`)
> Read CLAUDE.md and every file in docs/. Then do ROADMAP phase R0. Show me the commands I need to run myself (rokit install, rojo serve,
> connecting Studio) and stop when the R0 exit check is ready for me to test.

## Prompts for the next sessions
* "Continue the roadmap: next item of R1. Tests first. Update CLAUDE.md Status + Locked Mechanics when done."
* "Pick the 13 MVP champions with me: list the 1–3 cost champions from ../w2f/server/data/champions.json whose abilities only use Damage /
  Shield / Heal / Status / DoT with the Mana trigger. Don't choose for me."
* "Compare our simulator to ../w2f/server/docs/sample_fights: same boards, 50 seeds, winner + fight length table."

## How a playtest session works
* Terminal: `rojo serve` (leave it running). Studio: Rojo plugin → Connect. Press **Play**.
* Claude Code edits files → Rojo pushes them into Studio live. Stop and re-Play to test.
* When something looks wrong, tell Claude Code *what you did and what you saw* (and paste the Output window errors). It cannot see Studio.

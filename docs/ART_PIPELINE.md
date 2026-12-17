> **⚠️ OLD (tagged 2026-12-17).** Roblox was stopped (account banned over splash art). This file is kept for history only and is NOT the current plan. Start at `~/W2F/START_HERE.md`.

# W2F art pipeline

Dec 12, 2026 · @mehmet (fitted to the repo's architecture the same day)

## Tools

One tool per job. Units and their spells only; other VFX comes later.

| Job | Tool |
| --- | --- |
| Unit design sheet | Midjourney |
| 3D model, rig, basic animations | Meshy (Roblox bridge) |
| Ability cast animations | Roblox Studio Animation Editor |
| Unit and spell VFX | Roblox ParticleEmitter, Beam, Trail |
| Custom spell sounds | ElevenLabs Sound Effects |
| Generic sounds (hits, footsteps) | Roblox Creator Store audio |
| Splash art | Midjourney |
| Backup if Meshy model is bad | Tripo |
| Cleanup (decimate, rescale, fix) | Blender (Claude Code can drive it through the Blender MCP) |

## Before the first unit (do once)

1. **Pick ONE owner for every uploaded asset** (animations, sounds, images, meshes): a Roblox group is best. An animation only plays in a game owned
   by the same account or group that uploaded it. Upload under the wrong owner and it silently stops loading when the game moves.
   **Decided 2026-12-13 (user): the user's personal account** (docs/DECISIONS.md). The game must stay owned by that account too.
2. **Check the licences for commercial use:** Meshy (the free tier is CC BY: attribution required; paid = yours), Midjourney (paid plan), ElevenLabs
   (plan must allow commercial use). Do it before making 35 units, not after.
3. Check the 6 old UE5 models (`~/dev/w2f/server/docs/models/SM_Champion_*.glb`) against the style below before redoing them in Meshy.
   (One of them still has an old file name: that name never ships.)

## Unit models

Goal: a simple low-poly stylized model, about 5k triangles, rigged and in Studio.

1. In Midjourney, make ONE image: front view, T-pose, plain white background, flat lighting, low-poly stylized look.
2. Never use a splash art as the model input. Never make 4 separate views; they won't match.
3. Upload the image to Meshy, then Image to 3D.
4. Remesh to about 5k triangles. Roblox rejects rigged models that are too heavy.
5. Auto-rig in Meshy.
6. Send to Roblox with the Meshy Roblox bridge (GLB).
7. If the result is bad, try the same image in Tripo, then reduce triangles before import.
8. Use the same style words in every design sheet prompt so all units match.

**Into the repo (nothing may exist only inside Studio, see CLAUDE.md "MCP safety"):**

9. Save the source `.glb` in `assets/units/<unit>/` (and the Midjourney image next to it).
10. In Studio: remove the `Humanoid` if the bridge added one and use an `AnimationController` + `Animator` instead (board units never have a
    Humanoid). Anchored, `CanCollide` off, `CanQuery` off.
11. Save the model as `src/Assets/Units/<Unit>.rbxm` so Rojo owns it. Claude Code can do steps 10-11 through the Studio MCP.

**Rig pilot findings (2026-12-13, stand-in R15 rig):**
* New R15 rigs come with `AnimationConstraint` joints (+ `BallSocketConstraint`s), not `Motor6D`s; from Feb 18, 2027 every R15 rig does.
  `UnitModel` treats both as animated joints (only the root is anchored). Never write code that looks only for `Motor6D`.
* A rig made in Studio carries the `Animate` LocalScript and its `Animation` values: `UnitModel` strips every script from art. Remove it
  from the saved `.rbxm` anyway.
* Roblox-owned animations (the default R15 set) play in any game: fine for testing, but every real unit's animations go under the owner.
* Testing a replay through the MCP: `execute_luau` cannot keep a `RenderStepped` connection alive; call `Replayer:Step()` in its own loop.

Budget: both boards are on screen in a fight, about 20 units at once, on a phone. Keep the 5k triangles and few textures.

## Animations

Presets for movement, your own work for ability casts.

| Animation | How |
| --- | --- |
| Idle | Meshy preset |
| Walk | Meshy preset |
| Basic attack | Meshy preset |
| Ability cast | Roblox Animation Editor, by hand |
| Death (optional) | Meshy preset or simple fall in Animation Editor |

1. Keep ability casts short: 0.5 to 1 second.
2. Publish each animation to Roblox (under the ONE owner) to get its animation ID.
3. Paste the IDs into the unit's file (`docs/units/<unit>.md`). Claude Code wires them up; the replayer plays them with `Animator:LoadAnimation()`.
4. Make one cast pose per unit first. Polish later.
5. Meshy's auto-rig probably gives every humanoid unit the same skeleton. If the Alesk pilot confirms it, one idle / walk / attack set can serve
   every humanoid unit. Monsters and non-humanoid units (Gloop, Spitter, Boulder) need their own rig or simple tweens.

## VFX for units and spells

VFX sells the ability more than the animation does. A simple swing plus good particles looks great.

| Effect | Roblox object | Use for |
| --- | --- | --- |
| Bursts, sparks, fire, smoke | ParticleEmitter | Spell impact, cast start |
| Beams, lasers, chains | Beam | Targeted spells between units |
| Weapon and projectile streaks | Trail | Slashes, flying projectiles |
| Glow on hit or buff | Highlight | Damage flash, shield, buff |
| Light flash | PointLight | Big spell impacts |

1. Every spell gets 3 parts: cast effect on the caster, travel effect (if it flies), impact effect on the target.
2. Give each trait or element one color set (e.g. ice = white and light blue) so spells read instantly.
3. The shared set is code: `src/Client/Combat/Vfx.luau` (built 2026-12-13, Roblox's own particle textures, nothing uploaded). A spell that needs its
   own effect gets a model in `src/Assets/Vfx/<Spell>.rbxm` (Rojo puts it in ReplicatedStorage). Clone it, play it, destroy it after.
4. Use `ParticleEmitter:Emit(n)` for one-shot bursts instead of leaving emitters on.
5. VFX run on the client only. They come from the combat log (see below); they never decide anything.
6. Keep particle counts low: about 20 units on screen, several casting at once, on a phone.
7. Start from a small shared set (projectile + trail, area ring + burst, beam, shield bubble, heal sparkle, hit flash, death fade) recoloured per
   element; give a unit its own custom effect only when the shared ones can't sell its spell.

## Spell sounds

ElevenLabs for custom spell sounds, Roblox's free library for everything generic.

1. In ElevenLabs Sound Effects, describe the sound: e.g. "short magical ice shatter, fantasy game spell".
2. Keep spell sounds short, under about 1.5 seconds.
3. Make a cast sound and an impact sound per spell.
4. Check your ElevenLabs plan allows commercial use before you ship.
5. Get hits, footsteps and basic swings from the Roblox Creator Store audio.
6. Upload your own sounds to Roblox (under the ONE owner). They go through moderation, then you get a sound ID.
7. Paste the IDs into the unit's file; the replayer plays them with the cast and impact.
8. Vary pitch slightly (`PlaybackSpeed` 0.9 to 1.1) so repeated casts don't sound robotic.

## Splash art

Done last, after the unit's model exists, so the splash matches the model.

1. Write the prompt from your own lore for the unit.
2. Use the design sheet as a reference image (Midjourney Edit model, up to 4 references) so the splash shows the same character.
3. Pick your best 2 or 3 splashes and reuse them as style references for every unit. All splashes must look like one game.
4. Don't prompt with other games' names. Build your own style.
5. Fix wrong hands, weapons and signature details with inpainting.

## One ability, start to finish (how it works in this game)

The server never plays an ability live. It **simulates the whole fight instantly** and sends each fighter the **combat log**: every attack, move,
cast, hit, heal and death with the tick it happens on (30 ticks per second). The client **replays** that log. So an ability is not a script: its
rules are data in the engine (`tools/data_src/champions.json`, ROSTER_V2), and its look is data in the unit's file. One replayer plays every unit.

1. The log says: on tick T, caster X casts spell S on targets Y (a `SpellCast` event), and the hits follow as `Damage` / `Heal` / `Status` events.
2. Because the client has the whole log in advance, it starts the cast animation early, so the animation's **cast moment** lands exactly on tick T.
3. At the cast moment: cast VFX + cast sound on the caster.
4. If it flies: the projectile travels with its Trail for the log's flight time.
5. On each hit event: impact VFX + impact sound on the target, the damage number, the HP bar.
6. The damage was already decided by the server's simulation. Visuals never decide anything, and a slow client skips effects, never results.

## Order of work (fits ROADMAP)

- [x] R4: real 3D board and a readable replay, with grey placeholder units (built 2026-12-13, user playtest open)
- [x] R5: every first-batch ability works in the engine (still placeholders) (2026-12-13)
- [x] R6: code side ready for art (2026-12-13): art slot per unit (`Client/Look.luau` `UNITS` -> `Assets/Units/<Model>`, placeholder fallback),
      idle / walk / attack / cast hooks, cast moment lands on the cast tick, shared VFX set in trait colours.
- [x] R6: the path proved with a stand-in rig (2026-12-13, nothing uploaded): an R15 rig from `Players:CreateHumanoidModelFromDescription` in
      `Assets.Units`, Roblox's own idle / tool-slash / wave animations as Alesk's idle / attack / cast, a real fight log. Seen in Studio:
      the rig is scaled to the placeholder height with its feet on the hex, idle loops, the attack starts at each windup (0.2 s before
      the hit), the cast starts at the channel and is skipped in so a 0.6 s cast moment lands on the cast tick. Findings below.
- [ ] R6: Alesk end to end: design sheet, Meshy model, rig, presets, cast animation, VFX and sound, all wired through the replayer
- [ ] R6: write down every problem from Alesk and fix this process
- [ ] R6: roll out to the first 14 units, then splash art for them
- [ ] R7: the rest of the roster, same process

## Unit spec file

One file per unit: `docs/units/<unit>.md`. It holds **only the look** (art IDs and visual decisions). Cost, traits, role and what the ability does
live in `docs/design/ROSTER_V2.md` and the champion data; don't copy them here (two copies drift apart). Fields marked (you) are yours; (CC) are
Claude Code's.

```markdown
# <Unit name>

Rules: see docs/design/ROSTER_V2.md (<Unit name>). Lore: 2-3 lines (you).

## Look (you)
- Style words used in Midjourney prompt:
- Main colors:
- Design sheet: done / not done
- Model: not started / in Meshy / in Studio / in repo (src/Assets/Units/<Unit>.rbxm)
- Triangle count:

## Animations (you upload under the one owner, paste IDs)
- Idle: rbxassetid://
- Walk: rbxassetid://
- Attack: rbxassetid://
- Ability cast: rbxassetid://
- Cast moment (seconds into cast animation):

## VFX (you describe, CC builds)
- Element color set:
- Cast effect:
- Travel effect:
- Impact effect:
- Objects: (ParticleEmitter / Beam / Trail / Highlight / PointLight)

## Sounds (you upload under the one owner, paste IDs)
- Cast: rbxassetid://
- Impact: rbxassetid://
- Attack hit: rbxassetid://

## Splash art (you)
- Status: not started / done
- File:

## Code status (CC)
- [ ] Model saved as .rbxm in src/Assets (Humanoid removed, AnimationController)
- [ ] VFX built (src/Assets/Vfx)
- [ ] Animations, VFX and sounds hooked into the replayer data
- [ ] Tested in Studio (CC through the MCP, then you)

## Notes / problems
-
```

Prompt for Claude Code: "Read docs/units/alesk.md and do everything under Code status that isn't checked. Don't change fields marked (you)."
Claude Code copies the IDs into `src/Client/Look.luau` (`UNITS.<Name>`: model, yaw, idle, walk, attack, cast, castMoment, sounds); that table is
what the game reads, the unit file is where you write.

## Later

Not part of this pass:

- Shop and reroll VFX
- UI and menu sounds
- Music
- Board and arena effects

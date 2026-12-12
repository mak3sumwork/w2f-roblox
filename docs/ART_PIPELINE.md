# W2F art pipeline

Dec 12, 2026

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
2. Publish each animation to Roblox to get its animation ID.
3. Play it from the ability script with `Animator:LoadAnimation()`.
4. Make one cast pose per unit first. Polish later.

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
3. Store each spell's VFX as a model in ReplicatedStorage. Clone it, play it, destroy it after.
4. Use `ParticleEmitter:Emit(n)` for one-shot bursts instead of leaving emitters on.
5. Run VFX on the client. The server only says which spell fired, where and on whom.
6. Keep particle counts low. Eight units casting at once must not lag.

## Spell sounds

ElevenLabs for custom spell sounds, Roblox's free library for everything generic.

1. In ElevenLabs Sound Effects, describe the sound: e.g. "short magical ice shatter, fantasy game spell".
2. Keep spell sounds short, under about 1.5 seconds.
3. Make a cast sound and an impact sound per spell.
4. Check your ElevenLabs plan allows commercial use before you ship.
5. Get hits, footsteps and basic swings from the Roblox Creator Store audio.
6. Upload your own sounds to Roblox. They go through moderation, then you get a sound ID.
7. Play the sound in the same ability script as the animation and VFX.
8. Vary pitch slightly (`PlaybackSpeed` 0.9 to 1.1) so repeated casts don't sound robotic.

## Splash art

Done last, after the unit's model exists, so the splash matches the model.

1. Write the prompt from your own lore for the unit.
2. Use the design sheet as a reference image (Midjourney Edit model, up to 4 references) so the splash shows the same character.
3. Pick your best 2 or 3 splashes and reuse them as style references for every unit. All splashes must look like one game.
4. Don't prompt with Riot or TFT names. Build your own style.
5. Fix wrong hands, weapons and signature details with inpainting.

## One ability, start to finish

One ability = animation + VFX + sound, fired together from one script.

1. Server decides the ability fires and tells clients: caster, target, spell name.
2. Client plays the cast animation on the caster.
3. At the cast moment, client plays the cast VFX and cast sound.
4. If it flies, client moves the projectile with its Trail.
5. On hit, client plays the impact VFX and impact sound on the target.
6. Server applies damage. Visuals never decide damage.

## Order of work

- [ ] Finish game logic and multiplayer with grey placeholder blocks
- [ ] Alesk end to end: design sheet, Meshy model, rig, presets, one ability with VFX and sound
- [ ] Write down every problem from Alesk and fix the process
- [ ] Roll out to 8 to 10 launch units
- [ ] Splash art for launch units
- [ ] Add the rest of the units after launch

## Later

Not part of this pass:

- Shop and reroll VFX
- UI and menu sounds
- Music
- Board and arena effects

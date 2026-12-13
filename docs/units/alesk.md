# Alesk

Rules: see docs/design/ROSTER_V2.md (Alesk). Lore: 2-3 lines (you).

## Look (you)
- Style words used in Midjourney prompt:
- Main colors:
- Design sheet: not done
- Model: not started
- Triangle count:

## Animations (you upload under your personal account, paste IDs)
- Idle: rbxassetid://
- Walk: rbxassetid://
- Attack: rbxassetid://
- Ability cast: rbxassetid://
- Cast moment (seconds into cast animation):

## VFX (you describe, CC builds)
- Element color set: Helios gold (shared set, `Look.TRAIT_COLOR.Helios`) until you choose one
- Cast effect:
- Travel effect:
- Impact effect:
- Objects: (ParticleEmitter / Beam / Trail / Highlight / PointLight)

## Sounds (you upload under your personal account, paste IDs)
- Cast: rbxassetid://
- Impact: rbxassetid://
- Attack hit: rbxassetid://

## Splash art (you)
- Status: not started
- File:

## Code status (CC)
- [ ] Model saved as .rbxm in src/Assets/Units (Humanoid removed, AnimationController)
- [ ] `Look.UNITS.Alesk` filled from this file (model, yaw, animation ids, cast moment, sounds)
- [ ] VFX: shared set (done); own effect only if the shared one can't sell Solar Aegis
- [ ] Sounds hooked into the replayer (cast / impact / attack hit)
- [ ] Tested in Studio (CC through the MCP, then you)

## Notes / problems
- 2026-12-13: the model path is proved with a stand-in R15 rig + Roblox's default animations (see ART_PIPELINE "Rig pilot findings").
  Waiting for the real model.

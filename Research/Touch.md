# Holding, letting go and listening

These are proposed tuning choices and review criteria for a quiet water playground. Numerical targets below are design goals. They have no status as results or perceptual thresholds.

## A gesture with weight

1. Give an immediate cue when the pointer can lift a body, then change the cue on press. In a pile, prefer the visible top layer. Remember where the pointer landed in the object's local frame so an edge grab pulls that edge. A compliant constraint with a force limit lets the body resist and turn. [Box2D's mouse joint](https://box2d.org/documentation/group__mouse__joint.html) exposes stiffness, damping and force as independent controls. For a first pass, try near-critical damping and a lower peak acceleration on heavier objects.
2. Keep the system cursor responsive. If the derived throw vector chatters, apply speed-sensitive smoothing to that signal. The [1€ filter](https://gery.casiez.net/publications/CHI2012-casiez.pdf) increases its bandwidth as motion speeds up. Estimate velocity over a short window of timestamped samples, include the release position and decay the estimate through a pause. Preserve the simulated object's momentum if the attachment already transfers it. Adding a second full pointer velocity would launch the object twice.
3. On a wet pickup, separate the object's shadow from its base, trail the disturbed water, and let the last drip land where gravity carries it. At release, schedule the main ripple and sound at water entry. The interval in flight tells the player how high the lift was.
4. Respect trackpad momentum. [AppKit describes a separate stream of inertial scroll events](https://developer.apple.com/documentation/appkit/nsevent/momentumphase). Avoid adding full artificial inertia to an already coasting gesture. Reproject the pointer with the current displayed camera. Clear a held body and stale flick history if focus is lost. Provide a way to mute and a way to rediscover controls, following [Apple's game guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-games/).

## One sound per cause

- **Water.** [Zheng and James, Harmonic Fluids](https://research.cs.cornell.edu/HarmonicFluids/) connect fluid motion to the resonance of entrained bubbles. A compact approximation can use a short filtered contact transient, a scattering of decaying oscillators and a quieter delayed hiss. Larger bubbles have lower resonances. Tie event density and the range of bubble sizes to the impact. Scatter onsets within the simulation tick, as in [Appendix B of the paper](https://www.cs.columbia.edu/cg/pdfs/1375314239-harmonicfluids.pdf). A gentle leaf can make a ripple with barely a sound. This approximation omits the paper's acoustic transfer solver.
- **Solids.** [Zheng and James, Toward High-Quality Modal Contact Sound](https://www.cs.cornell.edu/projects/Sound/mc/) describe spurious noises caused by unstable contact forces. For a lightweight approximation excite a small bank of damped partials once per new closing impact. Vary the frequencies by material and scale, and the excitation by relative normal speed and mass. Shorten the ring underwater. Sliding can feed a quieter texture from tangential motion. Silence resting contacts.
- **Distance.** Pan the direct sound modestly toward its projected position. A quiet, broader delayed return can suggest the bank. Crossfade a diffuse rain bed over several seconds while sparse nearby rain impacts remain distinct. Avoid firing a full volume splash for every visible raindrop. Follow [Apple's audio guidance](https://developer.apple.com/design/human-interface-guidelines/playing-audio) by respecting the user's system volume and other audio.
- **Continuity.** [Apple's signal generator](https://developer.apple.com/documentation/avfaudio/building-a-signal-generator.md) illustrates real-time DSP with parameter ramps. Preallocate the voice pool, keep file access, allocation and locks out of the render callback, and ramp level changes including mute. Use the same generator in the native build and the recorded demo for a repeatable comparison.

## Repeatable review

| Trial | What to check |
| --- | --- |
| Press near the left edge of a still object | No center snap. The next rendered frame acknowledges pickup. |
| Sweep, release, then repeat with a 200 ms stop | The flick carries forward. The held release has almost no horizontal launch. |
| Replay one timestamped gesture at 30, 60 and 120 Hz display cadence | Compare release direction and distance at 0.5 s. Aim for under 5% distance variation in open water. Keep the input timestamps and physics step fixed. |
| Release above water near the left and right edges | In offline capture compare entry frame to sound onset within one frame. Each near channel should have higher direct energy. This cannot measure physical device latency. |
| Leave two objects touching for five seconds | Listen for repeated taps. A settled pair should generate zero fresh impact events. |
| Start a downpour, stir, mute, unmute, then leave the app mid-drag | Check for clicks, stuck notes or a stuck hold. Check the recorded peak stays below digital full scale and sample values remain finite. |

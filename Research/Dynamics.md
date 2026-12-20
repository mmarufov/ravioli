# What should a hand in the water feel like?

These are design proposals and test criteria. The starting checkout had no simulator to measure. Values below are tuning targets.

## A disturbance should travel, reflect and fade

Start with a height grid and vertical velocity. Update every velocity from the same old height field, then advance height. Drive both the material normal and floating objects from that field. Change neighbor weights symmetrically across a shared edge so that a bank can reflect waves without introducing a persistent source. Fade outgoing waves at open boundaries. [Müller's water tutorial](https://matthias-research.github.io/pages/tenMinutePhysics/20-heightFieldWater.pdf) illustrates the basic method.

For the standard five-point, centered wave scheme use the [two-dimensional stability limit from Langtangen and Linge](https://hplgit.github.io/fdm-book/doc/pub/wave/html/slides_wave-solarized.html). With maximum propagation speed c and cell spacings dx and dy, keep `(c dt/dx)^2 + (c dt/dy)^2 < 1`. On square cells, 0.50 cells per step on each axis gives a sum of 0.50. Doubling grid resolution requires a smaller time step at the same world speed. Separate checks are needed for stiff contacts, advection or extra forces.

## Let the water push back

[Chentanez and Müller, sections 2.1 to 2.4](https://matthias-research.github.io/pages/publications/hfFluid.pdf), couple fluid and solids, sample relative velocity and trace fast bodies across cells. A smaller implementation could use the following compromises.

* Sweep the pointer's segment, spacing samples by at most half a brush radius. Divide the total impulse among samples. A depression with a compensating rim keeps repeated touches from emptying or filling the basin. Normalize both lobes again near clipped boundaries.
* Track local horizontal flow separately so a circular stroke can transport floating material even after its visible waves fade. Sample the flow at both ends of a leaf to turn it in shear. A moving object should push water ahead and leave a trough behind, with strength tied to immersion and speed relative to the water.
* A single height cannot describe detached spray. Spawn a small ballistic droplet burst on hard entry and a weaker secondary disturbance on reentry. Keep a finite particle budget and suppress recursive splashes.
* For a quiet discovery, let neighboring petals drift into small rafts. [Vella and Mahadevan](https://people.maths.ox.ac.uk/vella/Vella2005.pdf) explain how floating bodies interact through surface deformation. A weak, short-range attraction between compatible floaters would approximate the effect. Damp contact and let currents pull the raft apart. Its range would be artistic at pond scale.

## Let go cleanly

Keep the initial grab offset. Try a force-limited, near-critically damped spring at the contact point. For frequency f, angular frequency w = 2πf and damping ratio z, start with stiffness `m w²` and damping `2 m z w` using effective mass m. [Catto's soft constraints](https://box2d.org/files/ErinCatto_SoftConstraints_GDC2011.pdf) give the derivation. A lower f gives heavier objects more lag. Release the body's integrated velocity. Decay old input estimates while holding still to avoid a delayed throw.

Use [Fiedler's fixed-step accumulator](https://gafferongames.com/post/fix_your_timestep/) with bounded catch-up after a stall. For a CPU grid rendered with Metal, rotate buffers and recycle only after GPU completion as in [Apple's synchronization example](https://developer.apple.com/documentation/metal/synchronizing-cpu-and-gpu-work). A deeper queue can add input lag. Measure gesture response separately from GPU duration.

## Reproducible probes

1. With wind and rain off, record the signed mean height, peak amplitude and RMS slope before a tap, at impact and after settling. Compare arrival times at equal axial and diagonal distances. Square waves indicate grid dispersion.
2. Repeat a tap next to a bank. Compare reflected energy to an open edge. Track mean level over 1,000 taps, including corners.
3. Replay one timestamped drag at 30, 60 and 120 presentations per second. Compare release velocities and final positions at the same simulation tick. Repeat after a 250 ms stall. Check for dropped input and nonfinite state.
4. Flick and release, then flick, hold still for half a second and release. Measure residual speed. Compare shallow versus hard entry by splash count and wave energy. Capture the first frame in which each input visibly changes the scene.
5. Place two floats just apart. Wait, stir in a circle and reverse. Observe whether contacts settle, whether trajectories reverse with the current and whether a moving float disturbs a stationary neighbor. Re-run with water coupling disabled to isolate its contribution.

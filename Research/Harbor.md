# After Rain Harbor · December 17, 2026

These are historical results from December 17, 2026. Pond refers to the earlier After Rain build. This source snapshot contains Harbor only. The earlier builds, comparison footage and raw measurements are unavailable here.

## What changed

You can pilot a tug with a rechargeable boost, gather ducks with its horn, draw a loop to hatch a duck, fling a ball, play bells and switch between three camera angles. The tug pushes leaves and floating toys. A bell rings after a hit. A ball can bounce off a bank or be intercepted in midair. The three optional games use those controls. Quiet mode removes the toys and returns to the overhead pond.

The tug, ducks, ball, bells, ring, stars and shore use procedurally built triangle meshes. The Metal renderer depth-tests the objects, uses four samples per pixel in the main pass, renders a sun shadow map and renders a mirrored camera into a half-resolution texture. Water normals distort that reflection. Tilt, pointer picking, lift height, shadows and the reflected camera share the pond's coordinate system. The camera uses an orthographic projection.

The simulation advances at 120 Hz. The tug uses thrust and a rudder, loses lateral speed against the current and samples wave height across the hull. The pointer holds a local offset on each toy. A short history estimates launch speed. The preview simulates flight against a copy of nearby obstacles. For a held aim, the controller solves for an initial velocity given a desired range and the ball's current height. Splash scoring still uses the actual first contact. The bell score uses a fixed sequence of pitches independent of panning. Each new verse extends the previous one by one note.

## Functional checks

- The scripted run collected 7 stars in 682 ticks. Each of two simulated toss games scored 3 rings in 3 throws, including one immediately after Star run. The six initial splashes matched their predicted positions in those scenarios. A stationary placement did not score. A separate aimed throw scored.
- The bell test completed all three verses, checked incorrect-note replay, keyboard-equivalent taps, a fresh melody and restoration of the four original toys. Audio tests checked the four pitches and stereo responses. The live output graph rendered while muted.
- A loop hatched one duck. A horn drew a duck from 0.778 to 0.162 pond heights away. The motor reached 0.557 pond heights per second under normal thrust and 0.965 with boost in the acceleration test. Ball release speeds agreed within 0.000001 across 30, 60 and 120 Hz pointer input. A 30-second, 12-toy simulation passed position, velocity, lift and wave bounds.
- The muted AppKit test delivered events through a real window, including steering, grabbing a raised toy, launching, aiming, scoring, playing bells, selecting activities, resetting and returning to Quiet. Independent interaction with the normal release window also advanced the score, registered a miss and replayed an incorrect bell sequence.
- Review of the first renders led to an adjusted duck pose, clearer cabin windows, softer reflections, denser shoreline planting and four-sample edge antialiasing. The initial toss location was close enough to the tug to deflect a good throw. The first ring was moved toward the middle of the pond.

## Cost on this Mac

Apple M5 Pro, Swift 6.4.4, optimized arm64 build. The offscreen replay used identical input, rain and dusk schedules, each release's default camera, one command buffer at a time and a 1440 × 900 target. Three runs per release, 600 frames per run, dropping the first 30 each time, gave 1,710 measurements per release. Times are in milliseconds.

| Offscreen measure | Pond median | Harbor median | Pond p95 | Harbor p95 |
| --- | ---: | ---: | ---: | ---: |
| CPU through submission | 0.123 | 0.161 | 0.151 | 0.303 |
| GPU | 0.637 | 1.510 | 1.569 | 2.990 |
| Start to completion | 0.969 | 1.899 | 1.893 | 3.390 |

Neither offscreen run exceeded 16.67 ms in the retained samples. This excludes display scheduling, AppKit controls, audio export and video encoding. The 3D pass costs additional GPU time. The leaf's release speed was 0.798 pond heights per second in both replays. Its displacement between frames 83 and 112 was 203.56 pixels at the old camera's scale in both simulations.

The live comparison sent the same circular water stroke through each 2336 × 1460 window. The harness requested 60 draws per second. Both median draw intervals were 16.67 ms. The respective p95 intervals were 17.00 and 16.90 ms. Time to first draw was 620 ms for Pond and 978 ms for Harbor in that pair. Median event dispatch to GPU completion went from 4.58 to 6.50 ms. Median event dispatch to display presentation went from 36.51 to 40.68 ms across 182 sampled events per build. There were fewer usable presentation callbacks overall in the Pond trial. These single-window runs include desktop scheduling and background workloads. They do not measure physical mouse latency or establish performance on other hardware.

## Replays and limits

Harbor’s scripted demo completes all three games, followed by lanterns at dusk. The replay draws the same AppKit controls as the window with fades disabled. See the [capture instructions](../README.md#capture-a-playthrough) to run it.

Water uses a height field. Floating objects use simplified contact shapes. Reflections have reduced resolution. Leaves and fish still use the pond's earlier rendering paths. The ring is a landing target, so a ball cannot physically bounce off its rim. The preview cannot know future steering or currents. Scores are session-only. There is no cloud sync. The app is ad hoc signed for local use and has no notarization ticket.

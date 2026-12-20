# After Rain Harbor

Sound the tugboat’s horn and the rubber ducks come swimming. Draw a loop around one and another hatches.

![A red toy tug and two yellow ducks sending ripples across a sunlit pond as koi swim beneath them](docs/harbor.jpg)

A little pond for **macOS**, built in Swift and Metal. Race through seven stars, play a tune on floating bells, or tuck the toys away and feed the koi. The game runs locally and keeps your best scores until you quit.

## Launch the boat

You’ll need an **Apple silicon Mac running macOS 15 or later** and Xcode with the macOS SDK and Swift compiler available in Terminal.

```sh
git clone https://github.com/mmarufov/after-rain-harbor.git
cd after-rain-harbor
./build.sh
open "After Rain Harbor.app"
```

The artwork ships with the source. The build script signs the app locally, and Metal compiles the shaders at launch. The app is ad hoc signed and has no Apple notarization ticket.

**First lap** · Press **G** and click the first gold star. The tug turns toward it. Click the next star as soon as it appears and hold **Shift** on the straights. Ease off to let the boost recharge.

## From daylight to dusk

| Pond toss · J | Bell song · E | Free play · A |
| :--- | :--- | :--- |
| ![A striped beach ball in flight beside a red and white landing ring](docs/pond-toss.jpg) | ![A glowing ripple marks the green bell in a row of four colored buoys](docs/bell-song.jpg) | ![Three lanterns illuminate a blue spiral drawn in the water at dusk](docs/lanterns.jpg) |
| Flick the ball or hold it still, aim and release. Land the first splash inside each of three rings. | Listen, then tap the bells or press **1–4** from left to right. The phrase grows from three notes to five. | Press **D** for dusk. Place lanterns with **L**, then draw a circle in open water to hear them answer. |

Press **H** to pause a challenge and open the field guide. **Return** replays a finished challenge, **Esc** cancels a gesture or leaves an activity, and **Space** resets the pond.

<details>
<summary><strong>Explore the pond</strong> · steering, toys, weather and camera</summary>

Move the pointer to the bottom edge for the toolbar. Placement shortcuts act at the pointer.

| Control | What happens |
| --- | --- |
| ↑ ↓ / ← → | Drive forward or reverse / turn the tug |
| Option-click in Free play | Steer toward a destination |
| B or tap the tug | Sound the horn to call the ducks |
| 1 / 2 / 3 / 4 in Free play | Add a duck, ball or bell, or recall the tug |
| Drag and release | Toss a toy or move a lily pad, blossom, leaf or lantern |
| T | Switch between Quiet and Free play |
| Tap open water or press F | Feed the koi |
| Drag through water | Stir a current |
| Right-drag or S | Skip a stone |
| P / L | Scatter petals / float a lantern |
| R / D / M | Toggle rain, dusk or sound |
| C / scroll or pinch / Shift-drag / 0 | Change angle, zoom, pan while zoomed or return to the wide view |
| Control-Command-F / Command-Q | Toggle full screen / quit |

The pond holds up to 12 toys. Adding one at the limit replaces the oldest available toy other than the tug.

</details>

## How a throw works

Hold the ball still in Pond toss and a crosshair appears. When it turns green, the game predicts a hit. A duck can still get in the way.

1. [Harbor.swift](Sources/Harbor.swift) calculates a launch velocity from the ball’s height and the distance to the pointer. For a flick, it measures the ball’s recent motion instead.
2. The preview runs the flight and collision code on a copy of the toys. The live pond keeps moving, so a change of course can spoil a perfect throw.
3. [Play.swift](Sources/Play.swift) scores the actual first splash. The ring marks a target and has no solid rim.

Underneath the toys, [Pond.swift](Sources/Pond.swift) advances a 360 × 200 wave grid at 120 simulation steps per second. [Metal](Sources/Water.metal) bends the view of the fish and pebbles through that moving surface. The [toy meshes](Sources/Models.swift) are built at startup and the [sounds](Sources/Audio.swift) are synthesized in real time.

## Check the simulation

```sh
Tests/check.sh
Tests/window.sh
```

The first command runs physics, audio, koi, garden, tug and challenge tests. The second requires a logged-in Mac desktop. It opens a muted test window, sends input through AppKit, checks presented frames and closes the window.

## Capture a playthrough

The screenshots above come from the game’s [scripted tour](Sources/HarborTour.swift). With FFmpeg installed, run this from the repository root after building.

```sh
Tools/film.sh "After Rain Harbor.app" .context/tmp/movie harbor 2400
```

The replay renders 40 seconds at 1440 × 900 and 60 fps, with the game’s controls and stereo mix. Open `.context/tmp/movie/film.mp4` or browse the still frames alongside it.

## Art and field notes

The pond bed and forest reflections use [Poly Haven’s CC0 materials](Research/Rendering.md#material-sources). The [plant atlas](Tools/botany.py) and [app icon](Tools/icon.py) come from code. To regenerate the art, run `Tools/assets.sh` with `uv` installed and internet access. This rewrites the bundled artwork.

[Observing real ponds](Research/Field.md) · [Water and motion](Research/Dynamics.md) · [Touch and sound](Research/Touch.md) · [Harbor test notes](Research/Harbor.md)

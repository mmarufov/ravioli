# Reading a pond in motion

I sampled the original recordings with FFmpeg. The times below are seconds from the start of each clip. The frames served as references only. They are outside the application and the release assets.

## Five shots to reproduce in play

1. **Move a ripple across the edge of a reflection.** In Ruurd Zeinstra's [Koi carp in Chinese pond](https://commons.wikimedia.org/wiki/File:Koi_carp_in_Chinese_pond.webm), 10.413 to 12.015, a koi's wake pulls bright wedges out of the reflected cloud. Much of the same ring vanishes against deep blue. At 16.019 and 16.820, small parallel arcs appear first near the fish and then along the distant edge of the cloud. A successful ripple samples widely separated values in the reflection. Look for an uneven circumference, an expanding front and intact reflected shapes away from the disturbance.

2. **Watch the light on the bed after a stroke.** In Peacelovedeathmetal2's [Caustic Shallow Water](https://commons.wikimedia.org/wiki/File:Caustic_Shallow_Water.webm), 0.000, 0.501, 1.001 and 1.502, a small dark speck remains visible in the upper right while narrow golden strands pull apart around it. Wide oblique bands cross much finer bundles of lines. Only a few intersections flare. Check that a gesture changes local light concentration, that bright strands have shaded neighbors and that the floor retains its own color and detail. The beach is useful for optics, not a color target for every pond.

3. **Freeze a rain burst.** In Secretlondon's [Puddles of rain](https://commons.wikimedia.org/wiki/File:Puddles_of_rain.webm), 0.003 to 0.303, an isolated ring at the left loses its center dimple as its outer rim spreads. The darker right side breaks into short, high-contrast fragments. Check at quarter speed for different impact ages, a brief bright or dark center, widening fronts, intersections and fading. Then stop the rain and watch the last fronts travel.

4. **Look at an object crossing the surface.** In The Nature Box's [Koi carp in a park](https://commons.wikimedia.org/wiki/File:Koi_carp_in_a_park.webm), 2.506 to 3.507, a narrow dark crescent appears at the mouth, curves around the rising head and detaches into a widening ripple. The body bends and its submerged end almost disappears. Check for a tight, changing contact line, a wave left at the crossing and detail loss with immersion.

5. **Track separate layers.** In Grendelkhan's [Hakone Gardens pond](https://commons.wikimedia.org/wiki/File:Trachemys_scripta_elegans_in_koi_pond_at_Hakone_Gardens.webm), 1.501 to 4.504, small white flecks stretch past the shell and leave gaps. At 13.513 and 15.015, a pale koi passes beneath the crisp turtle, strongly blurred and ochre. Drag through loose material. Look for deflection, a residual gap and slower drifting after release. Compare the contrast of a floating object with one below it.

## Two checks on the visual judgments

- The four beach frames above were area-resampled to 768 × 432 and converted to 8-bit gray. Median values were 141, 141, 141 and 142. Only 4.08% to 4.31% of pixels exceeded their frame median by more than 50 codes. The upper tail changed position while the midtones stayed consistent. Check for localized sparkle and stable overall exposure.
- In the first ten native 608 × 1080 rain frames, the mean absolute difference between horizontal neighbors in two 200 × 200 crops at (0, 220) and (300, 220) was 1.75 and 3.96 gray codes respectively. This measures visible texture, including the background and compression. It cannot establish a difference in rainfall. Review the same disturbance across different background tones.

These measurements describe particular exposures. Use them to choose comparisons, not as universal physical constants.

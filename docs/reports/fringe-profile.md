# Forehead and mouth at five metres

**Tier 2 Characters remains open.** In the [previous pass](temple-transition.md) the silver fringe made a dark wedge. In profile the lips and chin nearly lined up. These are matched Godot captures against 3bc69b4. The street videos informed the review and stay outside the project.

## Hairline

In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.4,15.3) the fringe sweeps across the forehead. The dark cut in [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) has a much less distinct central tip. An independent review compared three central columns with three columns six pixels either side. The centre sat **0.9–2.0 pixels higher** in four reference frames. In the simulation it hung **2.23 / 2.40 pixels lower** on Laptop / Medium, now **1.42 / 0.93** lower. These are rough local halfway crossings using brightness on video and red minus blue in the game. Cut, camera angle, compression and head size differ. Keep some central peak on this cut.

![Fringe trials on Laptop then Medium](../screenshots/realism/fringe-profile-forelock-zoom.png)

The four columns show the original, a small lift, a displaced tip and the final uneven sweep. The displaced tip replaced the wedge with a shelf. The chosen cut lifts the middle, leaves a lower section toward the part and lets skin show between the shortest tips as the hair thins.

| Nine camera positions, Laptop / Medium | Centre depth (px) | Columns near tip | Largest step (px) |
|---|---:|---:|---:|
| Original | 7.29 / 7.29 | 8 / 7 | 5 / 5 |
| Lift only | 5.29 / 5.13 | 7 / 5 | 4 / 4 |
| Displaced | 5.75 / 5.63 | 12 / 12 | 5 / 8 |
| Final | 3.33 / 3.58 | 2 / 1 | 4 / 4 |

For the game check, pan by one output pixel per frame. Track the forehead at x = 803 minus frame index. Average first skin crossings at red minus blue levels 16, 20, 24 and 28. Use the wider nine-pixel flank spacing available here. Count columns within one pixel of the lowest tip in the central 19. Report median depth and count. Fail on any missing edge or step over six pixels, including the rejected Medium trial.

![Frontal pan, original above revised for each preset](../screenshots/realism/fringe-profile-sweep-zoom.png)

In the extra lit Medium pan, change only the camera yaw by −0.7 rad. The aligned 23×17 region at (803 − frame index, 444) has a frame-to-frame luma RMS of 1.93 → 1.85 levels out of 255. Peak change across a 3×3 square is 6.07 → 6.09 levels. No continuous band is visible where the scalp tint ends. A pale upright tip still catches light.

![Oblique pan, original above revised](../screenshots/realism/fringe-profile-angle-zoom.png)

## Mouth profile

In [MOT17-09 around 6.5 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=6.4,7.1) the outline retreats about four pixels below the upper lip. Speech and head pitch affect the outline. For a neutral shape, the project's MakeHuman hm08 source puts both lips about 6.5 mm ahead of the chin at the sampled heights on a 230 mm head. Use part of this relief. Move the tissue behind both lips together and keep the contact line and beard attached.

The first trial filled in the hollow below the lip on two canonical heads. It failed the existing clearance test. Starting the rise higher and limiting it by chin and lower lip projection restored the hollow with the same thresholds. Across the ten capture identities and 128 seeds on one adult body, minimum hollow depth went from 0.78 mm through −1.12 mm in the failed trial to 0.71 mm. The steepest lower lip turn rose from 45.45° to 45.73°. Minimum nose clearance stayed above 9.3 mm.

The 61-year-old walker's upper and lower lips now lead the chin by 4.12 and 2.44 mm, up from 1.81 and 0.13 mm. At five metres that gives a small but visible change. The profile offset between mouth and chin rose from 0.17 to 0.74 px on Laptop and 0.24 to 0.72 px on Medium. Use the nine pan frames. Track the subpixel red minus blue midpoint across x = 816–828 minus frame index, varying the threshold by ±3 levels. Take medians across thresholds and frames per row. Compare mean edge position in rows 483–488 with 492–494.

![Profile pan, original above revised on Laptop then Medium](../screenshots/realism/fringe-profile-mouth-zoom.png)

## Other residents and motion

Five faces in direct sun retain a median iris contrast of 14.2%. The darkest columns move two and three pixels between left and right gaze, with zero change between closed eyes. The resting lip dip changes from 38.0 to 36.7 levels on the frontal control and stays at 47.8 on the oblique view. In shade the eyes remain very dark. Tied hair still looks like a solid strip during the turn.

![Five residents in sun, shade and profile, original above revised](../screenshots/realism/fringe-profile-controls-zoom.png)

![Walking turn, original above revised](../screenshots/realism/fringe-profile-turn-zoom.png)

![Gaze and closure, original above revised](../screenshots/realism/fringe-profile-gaze-zoom.png)

## On the street

For the [same replay and 18 capture commands](temple-transition.md#street-replay), use Laptop in suburb 7 at 17:15. Hold the resident after 122 ticks at 1.49 m/s with the short cut on his silver palette. Aim at the eye pivot from five metres at 0, −0.7, −1.5 and −2.27 radians relative to his glance. Draw 16 times per mesh. Time, illumination and reconstruction can settle between draws.

![Front, oblique, profile and rear, original above revised](../screenshots/realism/fringe-profile-native-zoom.png)

![Native scale, original at left](../screenshots/realism/fringe-profile-street.png)

One detailed rig and 19 crowd residents were submitted in all eight shots. With the nine-pixel flank spacing and local halfway crossing, frontal depth fell from 5.64 to 3.48 pixels. An independent review found no new jump during the turn. The strongest remaining cue is the regular banding above a nearly straight nape. The six-pixel repeat explains 20.37 → 20.40% of local rear variation in the street replay, versus roughly 6–11% on several rear views in MOT17-09. The controlled rear pans hold at 14.80% on Laptop and 14.82 → 14.76% on Medium. A trial changing the shader noise pushed these to 17.08 and 16.88%, so it was dropped. Test varying the length and overlap of the lower locks next.

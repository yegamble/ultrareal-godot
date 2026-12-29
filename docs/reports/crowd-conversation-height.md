# Following a partner at five metres

![The same resident from the front, oblique view and side](../screenshots/realism/crowd-conversation-height-street.png)

Read down the rows for the detailed rig, previous shared model and revised shared model. This is a staged speaking turn at 17:15 in clear weather on Laptop in suburb 7. The 61-year-old resident wears a ponytail. Both builds use the same location, identity, angle, tick 49 and target 31 cm above eye level and 1.3 m away. The surrounding simulation had 22 visible residents before and 20 after in the first two columns. A house obscured the first profile camera. Recapturing both builds from the opposite side gave 20 visible residents on each. Both profile processes wrote complete 1600 × 900 images and logged shutdown but lingered for over two minutes. I terminated those isolated processes. The profile is visual evidence only. Switching models after 12 FSR2 frames can leave history. The isolated portraits below start in a fresh viewport.

## What breaks the illusion?

In [MOT17-09 at 3.83–5.17 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.83,5.17) the shorter walker lifts and turns toward a companion, then looks ahead while the companion turns out. The projected eye heights differ by roughly 50 pixels over 139 pixels horizontally at 4.2 s. Perspective and depth prevent reading a neck angle from this. In [MOT17-02 at 10–12.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10,12.83), one walker turns from profile to three-quarter view as another keeps facing away. I brightened the second sequence locally to see into shadow. Neither clip establishes who is talking or where either person is looking precisely.

![Two speaking beats with level heads, full tilt and partial tilt](../screenshots/realism/crowd-conversation-height-turns.png)

This pair has a 16.2 cm difference in eye height across 1.34 m. The first row shows the previous level heads. In the second both heads take the full angle. In the third the eyes lead and each neck takes a different share. Read across at ticks 105 and 212. A two-person PeopleSystem replay forces both onto the shared tier for comparison. Both eye anchors are five metres from the camera. Production rig slots stay unchanged.

An independent review caught the remaining stare. Although the two inclinations no longer mirror one another, the pair hold the same two encoded angles for 303 of the last 344 ticks. Both pupils have returned to the centre step in these two images. Briefly breaking eye contact on one side is a better next motion test than another increase in tilt.

![Separate pupil and neck checks](../screenshots/realism/crowd-conversation-height-focus.png)

At a narrower field of view, the first two columns move only the pupils up and down. The last two move only the neck. These enlarged diagnostic heads reveal the angular forehead cut and soft, painted lids.

## Five-metre checks across the cast

All panels below use the original row order of detailed, previous shared and revised shared. Crops come from 1600 × 900 at 42° vertical field of view. Each eye anchor sits on a five-metre radius. The five target heights differ from the resident by +23, −33, +42, −38 and 0 cm at a horizontal distance of 1.25 m. The first four views hold tick 132 at 60 Hz. Disabling direct sunlight tests shade.

![Medium front](../screenshots/realism/crowd-conversation-height-front.png)
![Laptop profile](../screenshots/realism/crowd-conversation-height-side.png)
![Laptop oblique](../screenshots/realism/crowd-conversation-height-oblique.png)
![Laptop opposite side in shade](../screenshots/realism/crowd-conversation-height-shade.png)

The second group on Medium includes older faces and glasses at tick 70. The last Medium view holds a silent beat with all targets level at tick 269. The darkest eyes disappear into the sockets in shade. The simpler collars and chin shapes still change abruptly across tiers.

![Second cast](../screenshots/realism/crowd-conversation-height-age.png)
![Level silent control](../screenshots/realism/crowd-conversation-height-rest.png)

## Hair at the cheek

In [MOT17-09 at 13.1–14.03 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.1,14.03), the broad sweep at the temple breaks up toward the shoulder. On the fourth shared profile a bright strip ran beside the ear almost to the jaw. The new lock flattens and tapers. The tip reflects less light and takes on some cheek colour. Most of the measured change came from shape.

![Unpaired profile control for the lock](../screenshots/realism/crowd-conversation-height-tip.png)
![Long hair across five colours in profile](../screenshots/realism/crowd-conversation-height-dye.png)
![Long hair across five colours at an angle](../screenshots/realism/crowd-conversation-height-long.png)

The first panel repeats an unpaired beat to hold head angle constant. The last two deliberately give everyone long hair in different colours. The grey lock still cuts across the cheek like a ribbon and the front edge reads as a helmet. [Measurements and limits](../../BENCHMARKS.md#crowd-conversation-height--2026-12-29) keep Tier 2 Characters open.

## Silver hair and facial depth in the shared model

![Front, three-quarter and profile crops of five versions of the same speaking turn](../screenshots/realism/crowd-conversation-height-crown.png)

Read from the top. The first row repeats the original PR at c2b5bdf. Each following row is a separate shader trial. The resident, pose, camera distance and lighting are fixed. This time the camera starts at the profile, then moves to the three-quarter view and front. The scene is live around the paused subject, so nearby residents and background details can change. The first and last shots had 20 and 24 shared residents respectively.

In [MOT17-09 at 3.6–4.4 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=3.6,4.4) short grey hair separates into irregular groups along a part. In [MOT17-02 at 10–12.83 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10,12.83) light breaks across the curls above a darker nape. In the game a pair of repeating waves produced the same chevron across the whole crown. The new highlights follow the hair coordinates and fade as the locks become too small to resolve.

- Row two lost the stamp but also the texture. Row three recovered texture with dark patches over the ear.
- Row four narrowed the patches. It left two parallel streaks near the part. The new nose shadow gave the midface more depth but outlined it too sharply in shade.
- Row five curves the sweep, widens the partial shadow beside the nose and fades it into the eye sockets. On the first shaded face, the pixel at (69,42) in a 112 × 126 crop went from luma 63 to 43 in row four and back to 50 in row five.

![Matching front, oblique, profile and shaded views on five different people](../screenshots/realism/crowd-conversation-height-silver.png)

Each pair shows the PR before and after this follow-up. The five residents deliberately have silver dyes, including a receding cut on the right. Each eye anchor is five metres away. The first pair uses Medium, the next three Laptop, all with FSR2 at 1600 × 900 and 42° vertical field of view. The last pair removes direct sun. The darkest eye sockets remain hard to read. Shared meshes are forced for inspection. The normal five-metre view favours the detailed rig while slots are available.

![Paired stills at the start and end of a turn](../screenshots/realism/crowd-conversation-height-silver-turn.png)

The first two rows compare the held pose, the last two the same cast twelve ticks later. At 60 Hz the torso turns 0.009 radians per tick while speech continues. [Measurements](../../BENCHMARKS.md#silver-hair-and-crowd-submission--2026-12-29) include paused variation and movement. The rigid forehead outline, narrow ponytail and simple facial planes still give the models away.

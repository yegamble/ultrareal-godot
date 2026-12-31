# How far the eyes turn during a conversation

Tier 2 Characters remains open. In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.4,11.8) a passer turns towards the camera with shoulders still angled. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.2,6.2) two walkers look aside and return at different times. In both, the face can redirect attention with little change to the silhouette. The clips do not resolve precise eye angles. The measurements below are from Godot.

![Original, revised, then level target at five metres](../screenshots/realism/crowd-level-gaze.png)

The first two rows compare 016ac62 and the revision looking towards someone 33 cm lower at 1.25 m. The bottom row changes only the original target to level. Run `people_street_profile.gd` with `--fixed-fps 60 --disable-render-loop` and `<directory> suburb:7 Laptop hold-lid`. Each row shows front, 43° and profile at draw 17, enlarged 2×. The camera is five metres away, 42° vertical FOV, 1600×900. Background and exposure may drift.

With a level target the crown-to-eye gap fell from 31.5 to 26 px. Head pitch accounted for much of the apparent skull height. Previously the neck took nearly the entire vertical turn. Across five people facing a 14.8° change in partner elevation straight ahead, pupils moved at most 0.061° relative to a level control. They now turn 1.26–1.30° up or 2.58–2.63° down at ticks 124 and 131 with the speech phase held at 0.45.

A first split left too little downward travel during the speaker's sideways glance. The neck now takes over during the first hand gesture. Over 24,000 poses per version (five people, two headings, five heights and 480 ticks at 60 Hz), peak error against the intended ray including the aside went from 1.09° to 3.31° in that trial, then to 0.53°. The regression checks the break and return at 30 and 60 Hz.

At street tick 131 the blue vest resident's head pitched down 14.88° instead of 17.33°. His pupils pointed 1.06° down relative to his head instead of 1.21° up. The crown-to-eye gap reached 30 px. All 65 eye samples passed the existing colour and contrast checks, including repeats with the sample windows shifted one and two rows up. Both heights of the clipped hair stayed visible in 13/13 profiles. The fixed temple seam measure worsened from 0.51% to 3.60% against a 5% limit. Recheck it through a turn.

![Laptop morning sun, original above revised](../screenshots/realism/crowd-level-gaze-sun.png)

An equal 0.045 radian allowance in both directions reduced the upward eye corner contrast from 23.0% to 12.7% in sun. Limiting the upward allowance to 0.022 recovered 20.2% against an 18% floor. The Medium backlit walk retained 19.8% hair contrast. The independent review found a less tucked chin, but the frontal eyes still look square and fixed.

## Linux cost

The change adds scalar math for nearby conversation partners. No mesh, shader or population changes. A headless Godot 4.5.2 test advanced five detailed and 123 shared talking poses at 60 Hz. Across four separate runs per revision (480 ticks each), median wall time per tick rose from 0.735 to 0.800 ms. Alternating both solvers within one process gave 1.056 → 0.978 ms per tick and 1.058 → 0.979 ms of main thread CPU, medians of 24 blocks of 240 ticks. The revision was faster in 13 of 24 pairs. No consistent speed difference. This measures poses only on a Linux VM. The captures used Vulkan llvmpipe. Mac performance and the earlier 255.7 ms hitch remain unverified.

# Trouser folds during walking

[Matched walk, previous version on the left](../screenshots/realism/trouser-folds.mp4) · [Linux costs](../../BENCHMARKS.md#trouser-folds--2026-12-23)

Compare frames at 5.4 and 6.2 seconds in both recordings. In [MOT17-09](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=5.4,6.2) diagonal creases fan across the brown trousers below the blue shirt as the walker steps forward. The fabric below the knee hangs relatively straight before bunching over the shoe. In [MOT17-02](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=5.4,6.2) the light trousers below the purple coat keep a much smoother outline as the legs cross. The second camera is too distant for individual crease depths.

At 5804c4d the upper thigh was nearly smooth while a repeating sine wave rippled down the shin. Near meshes now use the existing rings to form diagonal folds at the upper thigh, behind the knee and over the shoe. Width and appearance seed influence the folds. The material darkens recesses using the existing vertex shading channel. These shapes follow the bones and do not yet relax with changing fabric tension.

Replay the [walk](walking-fingers.md#verification) with canonical male seed 87, bottom colour #766350, 640×360, vertical field of view 30°. Aim at the walker's position plus (0, 0.5, 0) m from offset (0.58, 0.25, 1.85) m. Sample ticks 60 through 132 every three ticks at 60 Hz. At tick 81 take Pillow L row means in the upper thigh region x=264…281 and y=65…115. The range increased from 13.6 to 29.6 out of 255. This checks visible contrast in one view. The footage gives no absolute brightness target. The ankle silhouette still has a small angular notch.

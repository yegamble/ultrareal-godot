# Fringe direction and chin lighting at five metres

![Walking under street lighting](../screenshots/realism/crowd-parting-street.png)

The top row shows the detailed rig, the middle row shows the previous crowd and the bottom row shows this revision. The [street replay](crowd-ponytail.md) holds the camera and pose fixed. The grey fringe is shallower in the frontal shot. The chin still lacks the small shadow just below the lip.

In [MOT17-09 at 4.0 and 5.8–6.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4,6.2) the grey fringe sweeps across the forehead, with a short break near one temple. [At 14.9–15.2 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.9,15.3) the outline is much smoother. In [MOT17-02 at 12.9–13.2 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9,13.3) the lower face turns in shade. The chin remains distinct from the neck but there is little fine detail. These clips show differences in silhouette and lighting. They do not resolve exact root positions or give a calibrated distance.

![Controlled part changes on two cuts](../screenshots/realism/crowd-parting-parts.png)

At the same five metres with a narrower field of view, the first pair shows short hair, the second curls. Each pair changes only the seed for a fixed expression, dye and template. Previously the two copies were identical. Four columns of roots now follow the side chosen by the detailed model. In the first trial, tied hair still hung as far across the forehead as loose hair. Pulling it back to 45% of the displacement leaves a shallower line and keeps the ear clear.

![Medium in sun](../screenshots/realism/crowd-parting-front.png)
![Laptop in shade](../screenshots/realism/crowd-parting-shade.png)
![Reversed sun](../screenshots/realism/crowd-parting-reverse.png)
![Laptop profile](../screenshots/realism/crowd-parting-side.png)
![Rear view](../screenshots/realism/crowd-parting-rear.png)

Look at the fourth forehead and the first chin. The fall changes sides in both front and oblique views. The chin catches more light under the mouth. Fitting the centre normal further made the lip contrast exceed the existing check, so this version retains part of the original slope. Reversing the light softens the diagonal across the jaw. With the light on the other side the edge remains steep. The repeated V and solid texture are still obvious on paused heads.

The following pairs show the earlier crowd above the revision. The two walking strips sample alternate ticks of a glance. [Measurements and Linux timings](../../BENCHMARKS.md#crowd-parting--2026-12-29)

![Turning](../screenshots/realism/crowd-parting-motion.png)
![Turning in profile](../screenshots/realism/crowd-parting-profile.png)
![Older residents](../screenshots/realism/crowd-parting-age.png)
![Distance check at 22 metres](../screenshots/realism/crowd-parting-far.png)

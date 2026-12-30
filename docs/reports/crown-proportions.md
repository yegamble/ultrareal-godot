# Crown proportions at five metres

![Paused street walker from the front, three quarters and profile. Original above, revised below.](../screenshots/realism/crown-proportions-native-zoom.png)

[Native size](../screenshots/realism/crown-proportions-native.png). All images are Godot crops. Enlargements use nearest neighbours. The baseline is a5ce2e3.

## How quickly the skull narrows

In [MOT17-09 at 16.7 and 16.9 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=16.7,16.9), a close cut follows a broad arc across the top of the head. [MOT17-02 at 10.5 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=10.5,10.7) shows a shallow curve with a bright rim in backlight. The light on the balding head in [MOT17-13 at 19.5–19.65 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=19.5,19.65) breaks up towards the sides. Blur and the wall behind it obscure the outline.

Measure the drop from the top at 30% of head width to either side of centre. The two frames from MOT17-09 gave about 6–7% of head width and MOT17-02 about 7%. Different angles, focal lengths, hair and lighting limit the comparison. These are visual cues from a few frames. The neutral hm08 head also kept about 73% of its breadth at nine tenths of head height, measured against its width at 65%.

![Five residents in Medium. Original, narrow trial, broad trial and final, from top to bottom.](../screenshots/realism/crown-proportions-age-zoom.png)

[Native size](../screenshots/realism/crown-proportions-age.png) · [Another five residents](../screenshots/realism/crown-proportions-med-zoom.png). The first row shows the original, the next two rows show the narrow and broad trials, and the last row shows the selected revision.

All ten original heads kept 66.9% of their width at 90% height, measured against the nearest ring at 66%. The upper section now widens gradually above 70%, according to each head's depth relative to its expected growth. The first trial barely changed the outline. The widest exceeded the 75% test limit at the deep end of the adult range. The final ten retain 70.4–74.0%. At 96% height the range went from a uniform 44.1% to 48.0–52.0%. The front and back radii, lower face and crown tip stay put. The change eases in from age 12 to 18.

The three exposed crowns in Medium now drop 10.4%, 9.7% and 11.2% of head width at the 30% offset, down from 11.0%, 12.1% and 12.0%. The short cut in the middle of the second group changed from 12.4% to 9.9% in Medium and 11.9% to 9.6% in [Laptop shade](../screenshots/realism/crown-proportions-shade-zoom.png). The drop is still steeper than in the clips.

## A pale line in shade

![Three Laptop residents in shade. Standard FSR2, then two native resolution diagnostics.](../screenshots/realism/crown-proportions-shade-light-zoom.png)

The last two rows are diagnostic renders with the same pose, preset and lighting, first at full resolution without anti-aliasing, then with native TAA. On the right, 22 of 24 columns brighten between two and three pixels inside the scalp in FSR2. Neither native render shows that rise in any sampled column. The broader pale band survives. The median luma difference between strips 5.5–10.5% and 15–20% of head width inside the arc is +8.9 levels in FSR2 and +7.7 and +8.3 at native resolution, on a scale of 0–255. Real backlighting can give a stronger edge. Its uniformity in shade still draws attention here. Rendering settings are unchanged.

A feedback trial added 0.14 roughness above the forehead. The difference fell only to +8.5 and the ripple remained in all 24 columns. Even a diagnostic with zero specular response at the top left +8.2. Neither material was adopted.

## What changes on the street

The street replay holds the same 61-year-old walker from suburb seed 7 at tick 122 of a 60 Hz walk at 1.49 m/s. The camera sits five metres from the eye-height pivot with a 42° vertical field of view. Each angle uses four blocks of 16 draws, original then revised twice then original again. The [full order](../screenshots/realism/crown-proportions-paired-zoom.png) reads across each row, front first, then three quarters and profile.

The frontal drop at 37% of width averaged 19.8%, 18.9%, 18.5% and 19.0% over the last six draws of each block. The two originals differ by more than the average change between meshes. The cast shows the change more reliably than the street. The two repeated revised holds also differ, even with the walker paused.

![Same rear angle with forced detail levels. Original near and crowd on the left, revised near and crowd on the right.](../screenshots/realism/crown-proportions-tiers-zoom.png)

The rear view deliberately forces the crowd renderer to five metres. It uses a short silver cut on an adult at the top of the head depth range, with the actual shared crowd template and scale. A visible gap remains between the two models. The top rises 14 pixels on switching to the crowd in both revisions. Luma standard deviation in a 10×10 patch inside the hair drops from 9.6 to 0.3 levels in the revised pair. The ordinary street replay kept the near model throughout. The forced comparison exaggerates what a distant switch would show.

![Laptop in morning sun. Near model above, crowd model below.](../screenshots/realism/crown-proportions-range.png)

The follow-up uses clear 09:00 light, Laptop's 75° gameplay field of view and a flat test surface. Each group shows 5, 18, 22 and 25 m from camera to feet. Left to right, the groups show a straight walk, the same step with a glance and a settled idle. These are forced comparisons at the preset's real distances. They do not show an automatic switch. The crowd hair receives light but has little internal texture. The head centre rises 75 mm during the glance, of which 74.7 mm also appears at the hips. This projects to 2.0 pixels at 22 m. The idle difference is only 7 mm or 0.2 pixels. At tick 122, 71.8 mm of the hip difference comes from gait height. The near pose lowers the pelvis before heel strike. The shared template also has 14 mm less height from hip to hair tip. The lower shoe is already 21 mm above the ground on that step. Lowering the entire body by 72 mm would drive it through the floor.

[Direct light, shade and side light](../screenshots/realism/crown-proportions-controls-zoom.png) · [Walking turn](../screenshots/realism/crown-proportions-turn-zoom.png) · [Two-second glance](../screenshots/realism/crown-proportions-mature-zoom.png) · [Gaze and blinks](../screenshots/realism/crown-proportions-gaze-zoom.png) · [Linux measurements](../../BENCHMARKS.md#crown-proportions--2026-12-28).

Independent review still found molded silver locks, a pale band in shade and a conspicuously even shoulder line. The eyes soften during the turn. The five-metre character goal remains open.

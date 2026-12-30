# How light breaks across a hairline

In [MOT17-09 at 14.83 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=14.83,15.1), a dark crown has a broad highlight and a softer temple. In [MOT17-02 at 15.17 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=15.16,15.3) the same area falls into shade. At comparable head size, two 14 × 4 crops had 7.1% and 4.0% variation across the sweep. A deep groove in the Medium render put the same measure at 11.1%. The revision reads 5.6%. Different light, focus, hair and compression limit that comparison.

Measure a row of rounded BT.601 luma. Subtract the absolute difference between the two ends from the sum of absolute changes between neighbours. Divide by the number of steps and the mean luma. Take the median over four rows. A smooth falloff scores zero. The check also needs a highlight so a blank surface fails.

## The rejected versions

![Tied hair, loose blond and curls across five Medium renders](../screenshots/realism/crowd-comb-trials.png)

At 1600 × 900 and 42° vertical field of view, run `res://devtools/people_five_metres.gd` with `--fixed-fps 60 --disable-render-loop` and `-- <output> residents Medium check-lid check-tied`. Keep all five residents. The regression uses 20 × 4 windows starting at (561,311) and (1016,316). Highlight is the interior peak above the row mean, relative to that mean.

| Top to bottom | Tied variation | Tied highlight | Loose blond variation |
|---|---:|---:|---:|
| Main 3b08660 | 10.6% | 30.3% | 4.8% |
| Reduce pigment contrast | 8.4% | 26.0% | 4.8% |
| Soften each lock | 4.6% | 14.3% | 4.8% |
| Spread the highlights on both cuts | 4.9% | 19.8% | 0.9% |
| Keep warm hair distinct | 4.9% | 19.8% | 4.8% |

The dark-hair check caught the original grooves. The loose-hair check caught the loss of blond texture in row four. Changing ribbon normals alone moved one of 80 values by one level. For dark tied hair the chosen material spreads the coarse noise over 26 groups instead of 48 and halves its contrast. Pale hair keeps 48 groups. Fine strands still follow their parent locks. The shared crowd shader and geometry stay unchanged.

![Five residents before and after in Medium light and Laptop shade](../screenshots/realism/crowd-comb-cast.png)

## Motion and the street

![Laptop camera steps 0, 4 and 8, previous above revised](../screenshots/realism/crowd-comb-pan.png)

Use `residents Laptop pan`. Track the window one pixel left per frame over all nine frames. Median variation fell from 15.8% to 7.8%. Mean absolute change between aligned frames fell from 0.87 to 0.66 luma levels. The separate temple error barely moved, from 1.834 to 1.836 RMS.

![Five-metre turn sampled at ticks 6, 12, 18 and 24](../screenshots/realism/crowd-comb-turn.png)

The weakest moving iris held at 13.3% in `residents Medium turn`. The existing Laptop shade, lid and socket checks also passed.

![Front, three-quarter and profile views of the grey walker. Original, overly broad trial and final](../screenshots/realism/crowd-comb-walk.png)

The [80-year-old walker](crowd-neck-profile.md) wears loose silver hair. Replay suburb 7 on Laptop at 17:15. Stage her 1.28 m/s walk at tick 102 with 34 active residents, one detailed and 19 shared in view. Keep the same pose and camera at 5 m in three fresh processes. The background doors vary. In the frontal 20 × 4 patch at (789,439), variation measured 7.4%, 1.2% and 4.2% after 12 draws. At eight draws it was 7.3%, 1.1% and 3.8%. A material swap within a single playthrough left FSR2 history from the trial even after restoring the original. Those frames were excluded from this plate.

![Tied hair in sun, previous above revised](../screenshots/realism/crowd-comb-angle-f.png)
![Shaded three-quarter view on Laptop](../screenshots/realism/crowd-comb-angle-o.png)
![Profiles at frames 24, 30 and 36 with previous above revised in each pair](../screenshots/realism/crowd-comb-profile.png)

These stress views put the same tied cut and hoodie on five different builds. Hold tick 132 through frame 24, then advance the speaking pose for 12 ticks while rotating the rig 0.009 radians per frame. The warmest swatch is deliberately bright. A first trial erased too much copper detail. In the first profile, median variation over 37 frames at (35,18) went from 6.4% to 1.7%. Keeping warm hair on its original pattern restored 6.4%. A further test failed for the darkest copper tint. The final cutoff excludes that tint and leaves all five pictured colours on their tested paths. An independent review favoured the final grey and dark sweeps. The pointed ends, rigid ear contours and hard edge at the temple still look artificial. See the [Linux measurements](../../BENCHMARKS.md#tied-and-silver-hair--2026-12-30).

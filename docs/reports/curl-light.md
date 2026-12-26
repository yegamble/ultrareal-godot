# How curls catch light at five metres

The dark marks above the brow looked like holes when the walker turned. In [MOT17-09 at 4.4, 6.5 and 8.1 seconds](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4,8.2) and [MOT17-02 at 12.9 seconds](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=12.9) narrow troughs kept some reflected light. The strongest local dips were 42%, 33%, 24% and 30%. Lighting, hairstyle and camera processing differ. Those four samples illustrate the effect, without setting a target for every curl.

![Original above revised. Front, three-quarter and two profiles](../screenshots/realism/curl-light-native.png)

[Inspect the same pixels at 3×](../screenshots/realism/curl-light-zoom.png)

## Separate the causes

Disabling cast shadows kept the three-quarter trough at 65%. Using a flat unlit material left only a 10% dip there. Adjusting just the scalp lowered the Laptop group peak to 40% but left the three-quarter peak at 62%. Adjusting just the eight forehead locks brought that second peak to 33% while leaving the first at 75%.

Combine the two at mesh build time. Let thin locks keep more of their own tilt than the roots. In profile the deepest grooves persisted even when all 15 locks were softened. Keeping the eight-lock change and extending the scalp transition higher on the crown helped both profiles. The silhouette, cutout, shader and animation weights stay intact.

## Reproduce

Use the [satchel walk and camera](satchel-arm.md#camera-and-limitations) with tick 93 for the three-quarter pose. For the group use [the resident preview](eye-lighting.md#reproduce) on Laptop. At each origin search a 29×18 pixel window of the 1600×900 PNG. Take three 2×3 mean display lumas centred three pixels apart. Divide the middle by the dimmer flank and subtract from one. Record both the original peak location and the new maximum anywhere in the window. Origins for the street samples in order are (592,139), (159,113), (522,146) and (510,210).

| Shot | Window origin | Old peak patch origin | Old peak | Same patch now | New peak |
|---|---|---|---|---|---|
| Laptop group | 344,301 | 366,310 | 75.3% | 26.3% | 28.4% |
| Front 87 | 783,298 | 803,300 | 33.9% | 26.5% | 29.9% |
| Three-quarter 93 | 784,313 | 801,323 | 64.9% | 22.3% | 27.3% |
| Profile 74 | 780,313 | 803,316 | 66.1% | 40.5% | 44.3% |
| Profile 93 | 780,310 | 784,323 | 68.6% | 32.1% | 48.3% |

[Daylight](../screenshots/realism/curl-light-cast.png) and [shade and side lighting](../screenshots/realism/curl-light-shade.png) show Laptop and Medium pairs with the old build above each revision. [Medium turn](../screenshots/realism/curl-light-turn.png) shows ticks 6, 12, 18 and 24. [Street check](../screenshots/realism/curl-light-street.png) uses the live neighbourhood at five metres. Each live frame has one near walker and 21 crowd models in view. Timing varies between runs.

The two profiles still show deep grooves, the shaded ear merges into the hair and the white curls turn abruptly blue behind the ear. Review the transition around the temple and nape next. The eyes and the smooth face still read as synthetic at this distance.

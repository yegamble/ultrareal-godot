# Light behind the ear at five metres

In the original Medium shot, the lower edge of white hair turned blue as sharply as a change of material. The shaded ear almost disappeared into the cheek. On [MOT17-02 at 7.2 and 12.9 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=7.2,13) grey curls darken considerably but retain their hue. In [MOT17-09 at 4.4, 6.5 and 8.1 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=4.4,8.2) the hair and exposed ear pick up warm light from the storefront. Hair pigment, white balance and light differ across the clips.

![Medium daylight and side light. Original above revised, nearest neighbour enlargement](../screenshots/realism/nape-zoom.png)

[Native pixels](../screenshots/realism/nape-native.png) · [Front, three-quarter and two profiles](../screenshots/realism/nape-poses.png) · [Laptop and Medium groups](../screenshots/realism/nape-cast.png) · [Turn](../screenshots/realism/nape-turn.png)

## Measure the colour shift

Average the displayed RGB values in each 3×3 patch. Compute 100 × (blue − red) / (red + green + blue) and subtract the lit patch value from the shaded one. Keep luma as a second check so a washed-out result is easy to spot. Coordinates are zero-based pixel centres. Run the [five-metre preview](eye-lighting.md#reproduce) at 1600×900 with `curls Medium` and `curls Medium side` to print both measures.

| View | Lit → sheltered | Shift in percentage points | Lit / sheltered luma |
|---|---|---|---|
| 02, 7.2 s | (411,206) → (406,215) | −0.2 | 105 / 62 |
| 02, 12.9 s | (604,203) → (600,218) | −0.6 | 114 / 70 |
| 09, 4.4 s | (603,141) → (590,151) | −8.3 | 166 / 83 |
| 09, 6.5 s | (166,119) → (153,129) | −4.2 | 125 / 69 |
| 09, 8.1 s | (536,151) → (526,160) | +1.0 | 108 / 83 |
| Medium | (1244,286) → (1267,306) | +14.0 → +2.8 | 200 / 79 → 200 / 112 |
| Medium side | (1263,287) → (1230,302) | +10.3 → +8.9 | 152 / 97 → 158 / 98 |

Turning off cast shadows still gave +14.0 points. A constant grey material gave +13.2. Use the existing scattering and backlight paths for pale fibres and let the scalp influence their colour near the roots. An independent review flagged softened blond hair in the first version. Restricting the effect to grey and white restored every pixel in the 17×10 Laptop patch at (1020,312). Luma standard deviation went from 11.0 to 8.1 and back to 11.0.

In side light, average luma at (1243,317) on the ear rose from 81 to 93. The cheek at (1251,315) stayed at 74. A contact shadow alone left the ear at 81. A stronger transmission setting outlined the ear. Check both ears, especially the bald resident in the Laptop group.

## Check the street view

![Original left and revised right in suburb 7 at 08:15, Laptop](../screenshots/realism/nape-street.png)

The same walker paused at slightly different steps, five metres from a 42° camera at 0.7 radians to the heading. Both runs showed one near rig and 21 crowd residents. Use the matched preview above for pixel differences.

A separate capture that swapped hair colours, cut cameras and rendered at zero delta produced bright speckles on the head. In the rectangle from (782,409) to (817,450), 8 pixels in the original and 14 in the revision exceeded at least seven neighbours by more than 35 luma levels. Both counts were zero with a fresh scene, the original hair colour, one angle and a 1/60 s render step. The cause is still open.

White hair is still cool under side lighting. The front-facing eyes and mouth look painted on the flatter areas of the face. Tier 2 Characters remains open.

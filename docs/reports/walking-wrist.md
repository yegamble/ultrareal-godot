# Free hands during a stride

![Four quarter-second samples with the earlier wrist above and the revised one below](../screenshots/realism/wrist.jpg)

[Street observations](hand-motion.md#street-observations) distinguish an expressive free hand from a hand held near a bag in MOT17-09 (5.23–5.6 s), and show a hand tracking the strap within roughly three pixels in MOT17-02 (7–7.85 s). These are qualitative constraints on which hand can move independently. They do not give a 3D wrist angle.

In d535505, a relaxed walking wrist followed a fixed function of elbow bend. Now the hand trails the swing using the difference between target and smoothed upper-arm pitch, capped at 0.12 radians and eased through stops. The existing elbow bend remains. The effect is most visible in the fingertips in columns one and three. Finger spacing still looks rigid and this test does not measure skin contact with trousers.

The two rows use the male preset, seed 88 outdoors moving at 1.35 m/s along +Z, 60 Hz, zero-based ticks 60, 75, 90 and 105. The camera follows the left wrist minus 4 cm vertically from a (0.68, 0.02, 0.16) m offset, 30° vertical field of view, 640 × 360 before cropping.

The separate test_free_wrist_follow_through checks both sides in four carrying styles at 30, 60 and 120 Hz. At 60 Hz the free pair moved about ±6.4° and ±5.5° relative to the original bend. Peak variation across rates was about one degree. Supported hands stayed within 0.0001 rad of the original and all offsets settled below 0.001 rad within a second of stopping. These are animation limits. [Frame measurements](../../BENCHMARKS.md#walking-wrists--2026-12-23).

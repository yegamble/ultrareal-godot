# Speaking through a beard at five metres

Tier 2 Characters stays open. [MOT17-09 at 17.20–17.40 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=17.2,17.4) shows a gradual transition into short fibres as a head turns. An earphone cord partly obscures the jaw. The denser beard in [MOT17-13 at 20.28–20.64 s](https://motchallenge.net/sequenceVideos/MOT17-13-DPM-raw.mp4#t=20.28,20.64) reads as one mass. That head spans about 20 pixels, too few for a brightness target.

Each pair shows 9034627 above the revision. The camera is five metres from the eyes with a 42° vertical field of view. Coordinates below refer to the 1600×900 source frames.

![Suburb 7, front, three-quarter and profile](../screenshots/realism/crowd-beard-street.png)

Laptop at 17:15, suburb 7. We paused a staged conversation at tick 132 and swapped one mesh and material. Each view settled for 12 draws with 21 other models. Background and temporal reconstruction can vary. Only this street replay disabled LLVM optimisation.

In profile the mean largest one-row drop into the beard fell from 16.5 to 11.6 (Pillow L, x780–789, y458–478). The first crossing below 125 moved down 1.9 pixels. Obliquely the lip cleared both adjacent rows by over ten levels in five of nine columns, up from zero (encoded Rec.709, x795–803, y475). Frontally it rose from six to seven (x804–812).

![Medium sun, Laptop shade, Laptop sun and Laptop profile](../screenshots/realism/crowd-beard-views.png)

An independent review found little difference at native size in the first trials. The sideburn looked painted. One full cut now curves lower, and the shader lets more skin through dark roots and tips. In shade, mean peak drop across the blue vest’s beard went from 10.38 to 8.54 to 7.46 after widening the transition (x538–550, from y448 through two rows past the first crossing below 37, ending by y467).

![Two speakers over 25 frames, every sixth tick shown](../screenshots/realism/crowd-beard-turn.png)

The shaded mouth still loses detail, and the edge near the ear remains sharp. Use `people_five_metres.gd` with `residents Laptop moustache`. Both sides failed on main. Tip-to-lip ratios rose from 0.395 and 0.537 to 0.626 and 0.756. The close beard replay found zero exposed pixels.

## Linux cost

Godot 4.5.2 on an EPYC VM with four CPUs of quota and llvmpipe. Five detailed models and 123 shared residents, identical draw and primitive counts (Laptop sun 35 and 974,985, Medium shade 15 and 324,995). Median draw plus readback in milliseconds, baseline → revision.

| Runs | Laptop | Medium |
| --- | --- | --- |
| Both launch orders, 10 draws after 4 warm-ups each | 1508 → 1729 | 1654 → 1505 |
| Both orders, 20 draws after 10 warm-ups each | 1455 → 1534 | — |
| Same session, swap five detailed models | 1644 → 1522 | — |

The last run held the shared crowd fixed, warmed both versions, then measured eight draws per block after two settling frames in ABBA BAAB order. One initial Laptop draw took 23.36 s. A Laptop regression remains possible. No reliable speed gain or real Mac measurements. The historical 255.7 ms hitch remains open.

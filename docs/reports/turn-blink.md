# Eyes during a change of attention

[Quarter-speed comparison](../screenshots/realism/turn-blink.mp4) of 417e16d and the revision, seed 442, same passing target, ticks 112–155 at 60 Hz. Watch ticks 125–131. The original eyes stayed wide as the pupils traversed the sockets and the neck reversed. The revised lids close briefly, then reopen while the head is still moving.

In [MOT17-02 at 11.3 s](https://motchallenge.net/sequenceVideos/MOT17-02-DPM-raw.mp4#t=11.3,12.3), the visible eye region changes as the pedestrian turns from profile. In [MOT17-09 at 13.6 s](https://motchallenge.net/sequenceVideos/MOT17-09-DPM-raw.mp4#t=13.6,14.6), the passing pedestrian maintains a steadier gaze. Neither clip resolves blink timing. The turn threshold and duration are authored.

When an outdoor waiting resident stops tracking a passer, a large change in direction can trigger a blink. The threshold and duration vary by resident. Reacquiring a subject does not cut the blink short. A one-second cooldown limits repeated triggers. The existing spontaneous blink clock remains independent, so adjacent blinks can still occur.

- For this release, closure above 1% lasted 167/167/175 ms at 30/60/120 Hz. All three reached full closure. A small glance added no blink. Head yaw and pupil offsets matched the baseline in all 44 rendered pairs.
- Near rigs use a third component of the existing speech uniform. The jaw stays still on blink-only updates. The distant crowd has no turn blink.
- [Linux measurements](../../BENCHMARKS.md#turn-blink--2026-12-24).

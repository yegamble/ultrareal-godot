# Progress

Only verified facts go here, newest first.

## 2026-12-30

- [When a conversation ends](docs/reports/crowd-eye-bounce.md#when-a-conversation-ends). Idle and working crowds reuse settled poses after releasing a glance. Both 128-person Linux captures matched the previous revision exactly. The flight test records the slowest frame's process and physics intervals. The Laptop walk still missed its p99 target in a separate trace.

- [Downward gaze outside a café](docs/reports/crowd-eye-bounce.md). The lowered eyes of the person in blue are easier to distinguish under the brow. The street effect is small in front and clearer at an angle. The mouth still disappears into the moustache during speech.

- [Hair behind the ear](docs/reports/crowd-nape-shadow.md). In the five-metre Laptop profile, 1 of 90 pixels stayed nearly black, down from 81. Seated poses skip the ankle reach calculation while the seat supports the pelvis. The V behind the ear and dark eyes in oblique views still stand out.

- [Scalp lighting in shade](docs/reports/crowd-crown-ripple.md). Over 37 walking frames the median bright ridge fell from 2.86 to 0.75 luma levels at five metres. The dark patch behind the ear and heavy eye sockets still need work. The Linux walk trace now isolates the longest pedestrian physics callback.
- [Silver beards at five metres](docs/reports/crowd-silver-beard.md). Shaping the shell brought the light and colour edges within half a pixel on the held profile. The same ridge still repeats across three scalps in shade. Mixed-distance collider scans cost less, with no confirmed fix for the 255.7 ms hitch.
- [Light under the chin](docs/reports/crowd-throat-contour.md). The throat changes angle more gradually on ten heads. Seeing skin between short beard fibres shrank a dark patch from 57 to 37 of 195 pixels at five metres. The silver beard still cuts sharply across the cheek. Walk traces now name the slowest message callback. The 255.7 ms hitch remains open.
- [Blinks on a turn](docs/reports/crowd-closing-lids.md). The 32 timing cases now pass, including 11 turns that missed full closure. At five metres the filtered iris fades earlier, though brief blinks in shade still look like squints. The jaw and neck meet abruptly in profile.
- [Tied hair and clothing](docs/reports/crowd-tail-motion.md). The tip rises 13–15 mm during a nod, down from 55 mm. The sampled T-shirts, jackets and hoods stay clear through conversation poses. A rigid arc is still visible while walking. The Linux walk now retains debris counts on the slowest ticks.
- [Tied and silver hair](docs/reports/crowd-combed-hair.md). At five metres the dark sweep kept a broad highlight through a nine-frame Laptop pan. The grey street replay needed finer locks. A separate render check protects the adjacent blond cut. The ends still look stiff in profile.

- [Brows and moving eyes](docs/reports/crowd-orbital-light.md). A softer shadow follows the older walker’s brow. On a younger walker the weakest iris contrast in a turn rose from 6.8% to 13.3%. [Linux traces](BENCHMARKS.md#brows-and-moving-eyes--2026-12-30) kept all 128 people in the stress case. Both optional minute tests exceeded 100 ms.

- [Gaze and nape at five metres](docs/reports/crowd-neck-profile.md). The 80-year-old walking replay went from +6.78° to −1.18° of head elevation. Thinning hair lies closer to the neck. A dark wedge remains behind the ear. [Both minute traces passed](BENCHMARKS.md#head-pitch-and-nape--2026-12-30) with 128 submitted throughout the crowd run. Earlier stalls remain unexplained.

- [Standing foot placement](BENCHMARKS.md#standing-foot-placement--2026-12-30). Idle residents no longer sample floor heights to rank possible steps. The mixed pose comparison matched on all 50,400 updates. Four stills and 37 turn frames were byte-identical. Both High walks can now run under one Linux trace.

## 2026-12-29

- [Sparse roots above the temple](docs/reports/crowd-crown-shade.md). The receding cut now darkens gradually towards the remaining hair in shade. The forehead and crown stay clear. [Linux timings](BENCHMARKS.md#sparse-roots--2026-12-29) keep 128 figures.

- [Grey hair and eyebrows](docs/reports/crowd-grey-fringe.md). A finer sweep removed the grooves but failed both side-light checks. The revised cut keeps short tufts behind the ear and the brow leaves a strip of skin above the lid. The smooth crown and wedge at the nape still stand out. [Linux measurements](BENCHMARKS.md#short-grey-hair--2026-12-29) include all 128 residents.

- [Speaking faces at five metres](docs/reports/crowd-speaking-lips.md). A first trial nearly erased the lip opening under a moustache. The revision keeps it visible and reduces the largest jump in the Laptop profile pan from 23 to 13 luma levels. [Linux timing](BENCHMARKS.md#speaking-at-five-metres--2026-12-29) shows savings for seated and reclining people. The heavy eye shadows, pointed grey fringe and historical hitch remain open.

- [Hair over the hood](docs/reports/crowd-shoulder-light.md). The sharpest two-pixel drop in the blond lock fell from 22–24 to 11–15 luma levels through a turn. Both eyelid trials lost contrast in shade. The existing eye shader stays in place. [Linux costs](BENCHMARKS.md#light-over-the-hood--2026-12-29). The lower locks still bunch together.

- [Nape and upper lids](docs/reports/crowd-nape-and-lids.md). The pale spot behind the ear disappeared in 13 turn samples. A second cut removed the spike left by the first. Both walking eye checks passed after narrowing the lid curve. A [second pass](docs/reports/crowd-nape-and-lids.md#how-hair-falls-over-a-hood) cleared the hood in 26 sampled poses. The blond tips still shade abruptly and one eye socket stays dark. [Direct interpolation](BENCHMARKS.md#hood-contact-and-snapshot-interpolation--2026-12-29) matched 983,040 more samples and reduced typical moving scans by about 13 µs. [Linux replay and IPC timing](BENCHMARKS.md#hair-roots-and-pose-preparation--2026-12-29) matched 414,720 pose input pairs. The isolated IPC High walk exceeded 60 ms for people. The historical hitch remains open.

- [Hair at the jaw](docs/reports/crowd-jaw-locks.md). The copper tip cleared the chin in all 13 turn samples. A second pass rounded a straight ledge below the ear. [Linux replays](BENCHMARKS.md#hair-at-the-cheek-and-rig-updates--2026-12-29) matched 15,120 rig poses with fewer writes during hand release. Deep eye shadows, blunt tips and the long hitch remain open.

- [Long hair over the shoulders](docs/reports/crowd-shoulder-locks.md). The silver profile went from 20 background pixels between coat and tips to zero. The rear view caught a hard bend in the blond cut. Staggering the locks helped, but the shaded ends still merge. Both new tests failed on the previous version. All 181 focused tests and three resident preview modes passed. [Linux timings](BENCHMARKS.md#long-hair-at-the-shoulders--2026-12-29) include five detailed and 123 shared figures. Tier 2 Characters remains open.

- [Temple shadows and eyelids at five metres](docs/reports/crowd-temple-shadows.md). The swept blond roots lost the black diagonal. In sun, two of five detailed faces still had six and eight dark rows. Tied and short cuts separate at both temples. All 18 shared and six detailed preview configurations passed on software Vulkan. The [Linux measurements](BENCHMARKS.md#temple-and-eyelid-shadows--2026-12-29) include 128 speakers and separate walk traces. One staged street capture warned of leaked objects at exit. Tier 2 Characters remains open.

- [Silver hair in a paused conversation](docs/reports/crowd-conversation-height.md#silver-hair-and-facial-depth-in-the-shared-model). The crown reads less like stamped waves and the bridge picks up shadow in diffuse light. The forehead edge is still solid. The shared renderer now skips unchanged template uploads and traces the longest CPU write separately.
- [Eye height during a conversation](docs/reports/crowd-conversation-height.md). Shared heads follow a taller or shorter partner. A cheek lock now tapers, but the forehead edge stays sharp and the pair hold their gaze too long.
- [Speaking turns at five metres](docs/reports/crowd-speaking-jaw.md). Shared faces open at the chin as the hands gesture. Partners look toward one another but still miss each other’s eye height.
- [Eyes, mouth and hair part at five metres](docs/reports/crowd-gaze-and-part.md). The crown now follows the fringe. Brows carry more of the resting expression into the shared model. The jaw hardly responds to the mouth.
- [Crowd jaw, ears and temples](docs/reports/crowd-temples-jaw.md). The light follows the curve below each cheek. Hair above the ear follows the part and pulls back when tied. The jaw still looks angular in profile.
- [Hair roots, shoulders and lip profiles](docs/reports/crowd-hairline-shoulders.md). The sleeve meets the shirt on a slope, the hairline reveals some scalp and the upper lip projects in profile. The temple curve and ears still repeat.
- [Crowd posture, long hair and fingers](docs/reports/crowd-temple-edge.md). Shoulders follow the forward bend into the neck. Long hair spreads over the back and the raised hand has separate fingertips. A dotted line at the temple persists briefly when the model changes.
- [Forehead sweep and lip shadow](docs/reports/crowd-lip-shadow.md). Short hair follows a wider arc across the forehead. A short shadow now separates the lower lip and chin. The curl still forms a sharp peak on one side.
- [Fringe direction and chin lighting](docs/reports/crowd-parting.md). The hair now falls to the same side as on the detailed resident. Tied cuts pull back further. The chin catches more light in front, though the hollow below the lip still disappears.
- [Resting mouths at five metres](docs/reports/crowd-expression.md). The shared head now uses each resident's resting lip lift and left–right bias. The lower lid responds to smiles. The corners still seal on every expression.
- [Ponytails and nose lighting](docs/reports/crowd-ponytail.md). The shared heads retain more of the tied length and clear a raised hood. The nose tip catches more light during a glance. The hair still comes to one angular end.

## 2026-12-28

- [Fringe contact at five metres](docs/reports/crowd-hair-roots.md). Six close profiles now show continuous hair against the forehead. Two sunlit cheeks turn more gradually towards the light. The tied ends still bend into the jacket.

- [Hair above the ears](docs/reports/crowd-temple.md). The sideburns now turn down in front of a broader ear rim on the shared heads. A hard edge between hair and skin remains visible in sunlight.

- [Eyelids and cheeks in motion and shade](docs/reports/crowd-orbit.md). Shared faces use the authored brow and cheek surface directions. The hard lower lid softens. Hair still catches the light as a solid cap on more distant walkers.

- [Facial hair across detail levels](docs/reports/crowd-facial-hair.md). The crowd keeps the same stubble level or beard cut. Dark beards still lose definition in shade and the shared jaw lacks beard volume.

- [Long hair at the ear](docs/reports/crowd-hair-at-ear.md). Both partings clear the outer ear during a glance. The loose ends still taper too abruptly on some shoulders.

- [Cheeks in backlight](docs/reports/crowd-cheek-light.md). The side of the face now responds to low rear sun. The line across the jaw is still too straight and the ear loses its lower fold.

- [Crowd necklines](docs/reports/crowd-collars.md). Shirts, knits and outer layers now follow the base of the neck on all four templates. The open jackets still lack separate flaps and facial hair disappears at the change of detail.

- [Crowd nose and lips](docs/reports/crowd-relief.md). The nose tip now lines up across both levels on all four templates. The lip corners taper, but the chin and facial hair still change at the transition.

- [Crowd eyes and glances](docs/reports/crowd-lids.md). Tapered lids separate the moving iris from the brow. Fewer shaded eye pixels collapse to black, but the face still flattens across the nose.

- [Curls on shared crowd heads](docs/reports/crowd-hairline.md). Hair now keeps its width above the temples and extends past the brow on the profile replay. The edge of the fringe is still angular and the eyes stay soft.

- [Rounder crowd heads](docs/reports/crowd-crown.md). Moving two existing rows softened the sharp corners on exposed crowns. The fourth head still looks narrow in shade and several short cuts look solid.

- [Glasses through a change of detail](docs/reports/crowd-eyewear.md). Round and rectangular frames keep their finish and track the face during a glance. In profile the crowd frame still sits flush against the cheek.

- [Shadow beneath the chin](docs/reports/crowd-jaw.md). The throat now darkens just below the jaw and catches light again near the collar. In profile the chin still changes shape, and the second walker loses his glasses.

- [Heads at five metres](docs/reports/crowd-head.md). The crowd keeps ears and receding hair through a change of detail. Silver hair breaks into shorter locks, and the near eyelids turn up at the outer corners. The eyes, jaw and hoodie still change at the switch.

- [Crowd heel strike](docs/reports/crowd-step.md). Walkers roll over the toes and lift them before heel contact. The head stays closer to the near rig through the change of detail. The face and hair still change abruptly.

## 2026-12-27

- [Crown proportions](docs/reports/crown-proportions.md). Adult heads now vary in breadth above the temples. The difference is clearer in the controlled views than on the street. The shaded scalp still has a pale band.

- [Nape and temples](docs/reports/nape-taper.md). Curved the lower neck, raised the rear binding of hoodies and softened short dark roots on older residents. The upper nape still looks straight and the sideburn ends in a point.

- [Short dark hair](docs/reports/short-dark-locks.md). Reduced repeated highlights and checked the temple separately from the crown. The fringe still has a triangular edge and the neck looks straight from the side.

- [Eye shadow and cheek colour](docs/reports/cheek-colour.md). Shaded eyes retain more lid colour, cheek flush varies by resident and rigid head rows share their skinning data. At five metres several eyes still look round and the white-haired profile loses contrast.

- [Facial hair beside the mouth](docs/reports/curved-stubble.md). Curving the stubble line restored light to both cheeks under diffuse light. In profile the upper lip still looks drawn. Skin tone across the cheek remains too uniform.

- [Black hair at five metres](docs/reports/dark-hair-reflections.md). Dark cuts retain visible locks without the blue sheen seen in trials. The angled fringe, shaded ponytail and iris still need work.

- [Forehead and temple](docs/reports/forehead-and-temple-transition.md). The centre of a receding fringe now thins across several rows. Reusing torso weights saved 1.36–1.61 ms per detailed build. Dark eyes and smooth cheeks remain visible at five metres.

- [Silver hair and glances](docs/reports/silver-hair-and-glances.md). Shorter highlights interrupt the parallel streaks above the ear. The five-person capture keeps the tracked jaw clear for two seconds. The stiff front hairline and uniform cheek still stand out.

- [Mouth corners at five metres](docs/reports/mouth-and-limb-weights.md). The relaxed side of the mouth fades towards the cheek, and the open mouth retains more shadow in profile. Arm and leg rings share skinning weights during construction. The staged two-second glance still brings another walker through the jaw.

- [Cheek and lower lid](docs/reports/cheek-and-lower-lid.md). The mature cheek now recedes towards the ear. The lower lid recovers more light in the controlled pan. The street result varies with render order. Linux reports now show individual intervals between CPU counter readings.

- [Hair behind the ear](docs/reports/ear-and-sideburn.md). The short locks follow the ear more closely. The profile diagonal fell from about 4 to 2.2 px on both presets. The cheek still reads as a smooth plane. Rig assignment can finish earlier after the last incumbent is checked.

- [Hood, temple and nape](docs/reports/temple-and-shoulder.md). At five metres the hood follows the shoulder and the overhang in profile fell to 1 px on both Linux presets. The temple change is small and the nape still looks straight. The crowd update skips an expired eye hold. Linux slow frame traces now isolate the visibility interval.

- [Short crown at five metres](docs/reports/short-crown-profile.md). The level profile span fell from 21 to 11 px in both presets and the rear span fell from 20 to 12 px. Both street replay orders support the change. The nape still ends in a dark straight edge.

- [Receding fringe and profile eye](docs/reports/fringe-and-profile.md). The lowest tip fell 4.92 px below its flanks, down from 6.00 on Laptop and 5.96 on Medium. The profile eye widened slightly. Silver hair still shows parallel tracks on the street. Crowd walking reused an existing distance calculation and preserved pose outputs in paired tests.

- [Silver temples and eye corners](docs/reports/temple-and-lash.md). Peak eye isolation fell from 46.4% to 40.4% in the Medium frontal pan. The temple groove weakened on both controlled pans. In the street a repeated comparison favoured the revision but the line remained visible. Walk traces now separate viewer, queued work, horizon, interior lighting and stats.

- [Chin and brow light](docs/reports/chin-and-brow.md). The steepest two rows of the frontal chin shadow carried 100% of the change on both presets. They now carry 66.7% on Laptop and 82.0% on Medium. The brighter outer lid varies with the brow. The silver resident’s eyes still look round and small.

- [Silver hair and shaded eyes](docs/reports/silver-iris.md). A nine-pixel horizontal groove disappeared on both presets. The weakest moving iris contrast rose from 12.1% to 13.0%. Two of six supplemental minute traces missed the 100 ms target, including the control.

- [Short hair at the neck](docs/reports/nape-and-throat.md). The hair-to-skin transition widened from 0.90 to 1.29 px on Laptop and 0.83 to 1.59 px on Medium. The strongest bend beneath the chin dropped from a median 86.8° to 45.8° across ten heads.

- [Hairline and profile at five metres](docs/reports/fringe-profile.md). The central tip dropped 7.29 px below the flanks, now 3.33 on Laptop and 3.58 on Medium. A broader mouth profile preserves the hollow above the chin. Rear hair still shows an even rhythm.

- [Short cuts and moving eyes at five metres](docs/reports/temple-transition.md). Visible sideburn depth on the grey walker fell from 6.53 to 2.32 px on Laptop and from 6.86 to 2.14 px on Medium. Shaded eyes still have twice as many very dark pixels as the video samples.

- [Silver crowns and open eyes at five metres](docs/reports/crown-margin.md). Coarse rear contrast fell from 13.0 to 10.43% on Laptop and 14.3 to 11.45% on Medium. The deepest fixed lid shadow in shade fell from 65.4 to 56.5%.

- [Tapered roots and the underside of the nose](docs/reports/root-tip.md). The strongest aligned neckline step fell from 18 to 6 levels on Medium, 9 to 6 on Laptop. The walk trace now separates test bookkeeping and building phases. The historical 255.7 ms pause remains unresolved.

- [Nape light and resting lips](docs/reports/nape-rest.md). Light short cuts now darken below the crown. Extra shelter fades out on dark colours. Some walkers show a broader contact shadow between the lips that narrows as they turn.

- [Short hair and lower eyelids at five metres](docs/reports/forelock-lids.md). The short fringe now tapers on the way to receding temples. Open eyes in shade regain light below the iris. The largest hairline step fell from nine to six pixels on Laptop and ten to five on Medium. Sampling visibility on each resident reduced CPU time in the [isolated scan](BENCHMARKS.md#forelock-and-lower-eyelids--2026-12-27).

- [Short hair in light and shade](docs/reports/short-highlights.md). Highlights break sooner along short locks. The near rig sets their length on each change of owner. Crowd meshes, colours and counts stay unchanged.

- [Brows and short hair at five metres](docs/reports/brow-fringe.md). The inner brows follow the moving eye sockets. Short locks lie closer to the scalp and vary in width. The street replay includes both profiles.

- [Ear folds in profile](docs/reports/ear-bowl.md). The bright rim stays visible around a darker recess. Walk traces now split time outside individual updates into setup, loop overhead and final accounting.

- [Eye centres and grey hair](docs/reports/shaded-eyes.md). Shaded eyes have a softer edge and keep their side glances. Short grey hair follows the curve behind the ear.

- [Legs that follow measured human gait](docs/reports/people-joint-limits.md#step-2-legs-that-walk-like-the-measured-ones). Near people and the player land on the heel, roll over the foot and push off the toes as healthy adults do, and jump with the whole body. The sweep now records 17 kinds of error, down from 56: elbows and the shoulder in distress. The crowd keeps its older walk, so the hips drop 4 to 7 cm in one frame as a walker joins it, and the handoff test fails. Checked by headless tests only, not on screen.

## 2026-12-26

- [Joint limits of people](docs/reports/people-joint-limits.md). A validator now checks poses against measured human joint ranges and speeds. The sweep records 56 kinds of error in today's poses, mainly ankles in every gait, folded elbows and the legs in a jump. The animation is unchanged.

- [Looking aside on a walk](docs/reports/glance-cheeks.md). Some walkers briefly relax one cheek. Closed lips have less red contrast, and a new five-metre replay checks the seam on Laptop and Medium.

- [Nose and eye corners at five metres](docs/reports/nasal-bridge.md). Older faces have more depth between the eyes and softer lash shadows in the corners. Checked a moving camera, a walking glance and three views in the suburb.

- [Ageing temples and cheeks](docs/reports/ageing-temples.md). Shorter tufts wrap around the ear, the grey hairline curves towards the crown and the upper cheek catches more light on older faces.

- [Mouth contrast in profile](docs/reports/profile-lips.md). The lip crease remains visible in low sun during a five-metre camera pan. The Linux walk tracer separates delays during and between observations.

- [Curly temples and ear light](docs/reports/curly-temple.md). Paused street profiles have shorter curls in front of the ear. All 128 walkers kept identical pose and colour data in paired submission tests.

- [Jaw shadow and resident scans](docs/reports/jaw-shadow.md). The outer jaw now separates from the neck in profile. Visibility and capsule scans traverse residents directly in arrival order.

- [Lower eyelids and late frames](docs/reports/lower-lid-light.md). A walking glance leaves a softer shadow on skin. The trace retains timing thread delays for peaks outside the detailed frame list.

- [Temple shadows and mesh cost](docs/reports/temple-light.md). The square patch between the outer eye and ear now fades into skin. Check a side-lit face with `residents Medium side check-temple`. The head builder reserves triangle indices once per strip.

- [Tied hair in profile and from behind](docs/reports/tied-hair-flow.md). Two tapered locks break up the outline below the tie. The highlight follows the curve through a turn. The main tip still looks blunt.

- [Cheek lighting and pose cost](docs/reports/cheek-light-falloff.md). The shadow below the eye now turns gradually toward the jaw. Two profiles still have a hard edge near the temple. The pose solver reuses arm and breathing measurements.

- [Damaged walls](docs/screenshots/damage/README.md). Bricks drop out and crack along the joints, render falls off its brickwork, boards snap to the studs and concrete spalls to aggregate and bars. On bare timber at 80 % damage the share of wall turning pale fell from 48.4 to 4.8 %. No reference photo of broken timber or concrete yet.

- [Tied hair at five metres](docs/reports/tied-roots.md). The roots now sweep down toward the heavy temple as in the lit street clip. The tail still looks solid and the cheek lighting changes abruptly below the eyes.

- [Gaze at five metres](docs/reports/gaze-contrast.md). With the head still, the dark centre now moves across both eyes. A narrower closed lash hides the gaze. Tied hair still looks sculpted, and in shade the eye sockets are too dark.

- [Mouth shape in motion](docs/reports/lip-crease.md). Lip corners now rise or fall independently of the centre and the beard follows. On Medium the centre of the blue shirt’s lip crease gained contrast while both ends softened. Eye shadows still form a matching pair of bars, especially on the second walker.

- [Pale hair and ear light](docs/reports/nape-light.md). The blue shift behind the ear dropped from 14.0 to 2.8 points in sunlight. Side light still looks cool. Examine the dark bars across the eyes and flat mouth in the front view.

- [Light between curls](docs/reports/curl-light.md). At five metres the strongest narrow dark gap dropped from 75% to 28% on the Laptop group and from 65% to 27% on the turning walker. Two profiles remain at 44% and 48%. Inspect the sharp blue edge on white hair behind the ear.

- [Softer light on the cheeks](docs/reports/cheek-light.md). The largest two-pixel step fell from 27–34% to 20–24% in four paused views. The real street examples ranged from 5–12%. Inspect the pointed dark gaps between curls next.

- [The satchel swings clear of the thigh](docs/reports/satchel-arm.md). The moving sleeve and bag no longer intersect in the sampled stride. Next inspect the hard cheek shadow in profile and the unassigned time in nearby pose updates.

- [Crown shape and mouth height](docs/reports/crown-silhouette.md) lowered the near-level width of the turning haircut from 61–64% to 29–38%. Lip height now varies with the face, and the beard follows. Next inspect shaded eyes and the straight arm beside the satchel through a stride.

- [Eyes in motion and short curls](docs/reports/eye-lighting.md) retained three to five pixels of dark eye detail through four sampled turn frames and removed the white stripe across the silver temple. Shaded sockets still look too dark, and the mouths look similar at rest.

- [Curls and satchel clearance](docs/reports/curly-fringe.md) softened the forehead edge from 1.44 to 2.39 pixels. The hand crossed the trousers in 60 of 336 sampled poses before and none after. The sleeve still clips the bag.

- [Authored facial relief](docs/reports/authored-orbit.md) reduced average brow projection from 10.05 to 5.51 mm across ten faces. The lit eye remains distinct in the tracking pan. The live street replay exposes blunt curls, stiff shoulders and possible hand contact with the thigh.

- [Shaded eyes and loose hair](docs/reports/lid-shadows.md) broaden the eye shadow and taper loose ends through a glance. The side-view speech replay again retains the lip shadow. Next check the soft lit iris, especially during walking, and the smooth cheeks.

- [Hair contact](docs/reports/temple-contact.md) softened the seam in front of the ear and filtered short beard fibres. The profile brightness drop fell from 64.51% to 14.75%. Next check dark eye shapes in shade and loss of detail during glances.

- [Complete walk intervals](BENCHMARKS.md#complete-walk-intervals) include the last frame and separate the longest crowd frame from the peak people update. Five full-density stress runs and five Laptop walks covered 86,012 frames. Two runs exceeded 100 ms. Sharing viewer distances cut the cost of a 100-chunk range check by 35%.

- [Temples and pupils](docs/reports/temples.md) soften sideburn roots and the eye corners. Direct packing preserved crowd template data. Next check long hair crossing the ear and the regular outline of beards.

- [Resident portraits](docs/reports/resident-portraits.md) round the short crown, separate fringe tips, shade the upper lid and fit the neck binding. Reusing neutral head radii preserved the sampled meshes. Next check the temple outline and the bearded walker’s pupils during turns.

- [Paused faces](docs/reports/five-metres-faces.md) separate the lids from the brows and vary nose length and hair roots. Native distance sorting preserved candidate order. A follow-up narrowed the nose shadow, staggered the swept locks and reduced motion-compensated luma change by 11%. Next check the bright Laptop eye, hard crown edges and soft mouths.

- [Five-metre posture](docs/reports/five-metres-posture.md) separates head inclination from shoulder height, varies facial landmarks and follows cut-specific hair roots. Both paused casts retained their draw and primitive counts. The hair mass and forward expressions still look stylized.
- [Five-metre variation](docs/reports/five-metre-variation.md) adds tapered hair, resting expressions and layered outfits. Reusing triangle normals and skin weights preserved all 48 sampled meshes byte for byte. Check side-lit curls, shared head carriage and crowd transitions next.
- [Five-metre models](docs/reports/five-metres.md) changed orbital and nose relief, jaw, hair, shoulders and trouser cut. Next check stiff hair edges and similar expressions.
- [Walking gaze](docs/reports/crowd-eyes.md) now leads spontaneous head turns in both tiers. The crowd eye still lacks a distinct lid. The peak client frame caught a 22.047 ms tick send with nine futex wait samples. Trace native lock timing next.

## 2026-12-25

- [Crowd shoulders](docs/reports/crowd-follow.md) now turn with larger glances. Check independent eye movement and shoulder settling on release.
- [Crowd glances](docs/reports/crowd-glance.md) added independent head turns and staggered their onset. The eyes still travel with the head. Check how the shoulders follow a longer glance.
- [Crowd faces](docs/reports/crowd-face.md) restored nose and mouth contrast during a walk. Fixed gaze and similarity within each body template still stand out.
- [Crowd transfer](docs/reports/crowd-transfer.md) added mid-stance weight shifts without moving the crowd root. Check rigid shoulders and blank faces next.
- [Beard shadow](docs/reports/beard-shadow.md) restored variation beneath the chin. Check the jaw silhouette in profile and across beard colours next.
- [Speech teeth](docs/reports/speech-teeth.md) reduced the grey band during spread vowels. Check the dark jaw and the lip silhouette at oblique angles next.
- [Beard edge](docs/reports/beard-edge.md) reduced the largest upper edge jump from 7 px to 3 px. Check dark jaw shading and teeth next.
- [Beard speech](docs/reports/beard-speech.md) kept the moustache attached through rounding. Check serrated beard edges and grey teeth next.
- [Mouth stability](docs/reports/mouth-stability.md) halved the largest one-pixel dip in profile speech. Check frontal teeth and beard coverage.
- [Speech rounding](docs/reports/speech-rounding.md) moves both lips with the head. Check temporal speckling around the opening and beard overlap next.
- [Lower lip turn](docs/reports/lower-lip-turn.md) reduced the median peak turn from 47° to 36° across 64 profiles. Check speech next.
- [Chin profile](docs/reports/chin-profile.md) distributes the sharp 55° corner across existing mesh rings. The lower lip still looks pointed.
- [Ear attachment](docs/reports/ear-lobe.md) rounds the lower rim and softens its shadow. Walking poses skip the unused seated pelvis blend at zero sitting weight.
- [Cheek profile](docs/reports/cheek-profile.md) reduced fine horizontal shading variation by 17% over ten profile frames. The lower ear still has a sharp outline.
- [Sleeve checks](docs/reports/sleeve-checks.md) follow the arm to the cuff. Two previously missing bands land within 3 px of chest bands in profile.
- [Jacket release](docs/reports/jacket-settle.md) retains 47.7% of a full release after 100 ms at 30, 60 and 120 Hz.

- [Jacket motion](docs/reports/jacket-motion.md) moves each lower panel with its own hip. Full isolated flex opened that side by 6–7 pixels and left the opposite edge fixed.

- [Open jackets](docs/reports/jacket-walk.md) taper at the waist and flare toward the hem. The sampled waist opening dropped from 52 to 22 pixels on seed 11.

- [Neckline](docs/reports/neckline.md) now wraps continuously at the side. The near contact shadow measured 20–21 red-channel levels across four views.

- [Jaw shading](docs/reports/jaw-light.md) softened the under-chin band. The largest adjacent normal change fell from 66.39° to 26.05° across four rigs.

- [Short crown](docs/reports/short-crown.md) varies the top of the haircut by 5.10–6.64 mm across three sampled residents with unchanged mesh counts.

- [Short hair](docs/reports/sideburn.md) now tapers across two root columns by each ear. The maximum sampled height difference fell from 10.87% to 1.55% of head height.

- [Cheek shading](docs/reports/cheek-seam.md) removed the angular wrap from 62 near and 10 crowd triangles. The largest brightness step in the sampled cheek patch fell from 9 to 4.

- [Shoulder curve](docs/reports/strap-curve.md) reduced the largest sampled backpack bend from 59.55° to 33.14° with unchanged mesh counts.

- [Backpack straps](docs/reports/strap-rest.md) follow the shirt with hands down. Maximum sampled depth fell from 61.79 to 16.80 mm.

- [Turn reach](docs/reports/turn-reach.md) eliminated 37 unreachable leg solves across 240 sharp turns on the tested adult rig. Lowest pelvis rose from 0.119 to 0.676 m.

- [Turn approach](docs/reports/turn-approach.md) reduced peak horizontal ankle speed entering contact from 3.40 to 1.47 m/s in a five-speed sweep. The trailing leg still reaches its limit on some sharp turns.

## 2026-12-24

- [Turning heel](docs/reports/turn-contact.md) stays within 0.023 mm of first contact across 38 flat-ground test strikes. Crowd traces now separate CPU buffer writes from transform preparation.

- [Heel contact](docs/reports/heel-contact.md) now precedes flat plant during walking. The walk trace separates bone and material work within near rig updates.

- [Forefoot release](docs/reports/toe-release.md) removes the level toe during early swing. The walk trace now separates solving both legs from later hand and bag adjustments.

- [Trouser hems](docs/reports/trouser-cuffs.md) retain their cut through the last ankle ring. The wide cut sits 31 mm lower behind the heel at reference height.

- [Footwear](docs/reports/footwear.md) now distinguishes low leather shoes from trainers. Both brown shades share a crowd colour. The 60-second walk passed.

- [Blink trails](docs/reports/blink-trails.md) fell 42% by peak isolated contrast. Residual speckling remains. A 71.860 ms people physics interval coincided with a 74.751 ms sampler gap.

- [Lid motion](docs/reports/lid-motion.md) raises the lower lid during closure and softens the upper fold. A new render check measures the lash line. Speckling during rapid closure remains visible.

- [Turn blink](docs/reports/turn-blink.md) closes the eyes briefly on a large gaze release. The first Linux walk failed the people guard, the repeat passed and the historical hitch remains open.

- [Lip profiles](docs/reports/lip-profile.md) vary by seed. The closed mouth softens at the corners during the turn. Independent corner motion remains open.

- [Stationary sampling](BENCHMARKS.md#stationary-samples--2026-12-24) reduced median visibility cost in three crowd mixes. All-moving p95 increased. The 255.672 ms hitch remains open.

- [Shoulder hair](docs/reports/shoulder-hair.md) has a narrower edge above the shirt with matching draw counts. The ends can still intersect clothing.

- [Loose hair ends](docs/reports/hair-ends.md) now taper diagonally across the shoulder. All 44 draw and primitive counts matched. The 65.145 ms peak frame spent 34.176 ms in visibility. The historical hitch remains open.

- [Hair against the cheek](docs/reports/cheek-fall.md) removed the background wedge in the last 11 glance frames. Physics traces now name the systems in each tick. Settled props no longer participate in terrain readiness scans. The historical hitch remains open.

- [Cheek contours](docs/reports/cheek-contour.md) vary with age and appearance seed. The opening profile has a softer shadow under the cheekbone at the same geometry budget.

- [Jaw seam](docs/reports/jaw-locks.md) dropped from 3,695 measured edge crossings to zero in 704 poses. Linux traces now group wait sites by callback interval. The original 255.672 ms stall has no phase samples.

- [Ear folds](docs/reports/ear-folds.md) use existing vertices to shape the exposed inner ear. The walk benchmark now records individual physics callback intervals and the gaps between them.

- [Ear clearance](docs/reports/ear-clearance.md) reduced long-hair intersections with the ear rims from 118 to zero across 16 seeds. A walk overlapping software rendering recorded physics-heavy stalls above 250 ms.

- [Long hair](docs/reports/fringe.md) now varies from a full fringe to an open forehead. The median hairline brightness step dropped from 47 to 28 in the matched glance.

- [Temple locks](docs/reports/temple-locks.md) move with the lower hair as a waiting pedestrian turns. The longer end moved 19.92 mm relative to the head and the tucked end 3.90 mm.

- [Looking away](docs/reports/glance-release.md) now lets the eyes lead when an outdoor passer disappears. The 60 Hz close-up reduced the first return step from 8.31° to 0.23°.

- [Corner glances](docs/reports/corner-glances.md) let a waiting pedestrian notice a second passer when the nearest is hidden. Both render versions submitted the same draw and primitive counts in 28 pairs.

- [Passing sightlines](docs/reports/sightlines.md) prevented all 13 sampled through-wall looks and allowed a glance when the walker emerged.

- [Passing glances](docs/reports/passby.md) track approaching pedestrians and cars during outdoor waits. Terrain changes away from the fleet now skip vehicle refits. The 255.672 ms pause remains open.

- [Longer waits](docs/reports/waiting-variation.md) allow a free elbow to relax during a sustained lean. The two test poses varied by 20–22° within one hold.

- [Waiting arms](docs/reports/waiting-arms.md) now bend independently as weight settles. The two free wrists moved 68–79 mm in depth relative to the chest.

- [Waiting pedestrians](docs/reports/idle-stance.md) shift onto one leg and pause. In two matched poses the hips shifted 53–55 mm over 1.13 seconds with planted shoes.

- [Residential entrances](docs/reports/postboxes.md) use three deterministic household postboxes and a stacked rental unit. All twelve matched views retained draw counts.

## 2026-12-23

- [Window daylight](docs/reports/window-daylight.md) now falls off near the recessed frame. The rental shade edge measured 19% darker than its center. Shop and zero-daylight control images matched exactly.

- [Satchel timing](docs/reports/satchel-timing.md) now allows the hand to reach the panel before lift. The previous 103–127 mm of lift at 100 ms is now zero across three adult fixtures.

- [A hand steadies the satchel](docs/reports/satchel-guide.md) during seated entry. Nine sampled hand gaps were 1.29–1.65 mm. The first lift still precedes the reach.

- [Seated satchels](docs/reports/seated-satchel.md) clear sampled arm and leg surfaces in all 180 poses across three adult fixtures. The bag still moves without a guiding hand.

- [Seated elbow width](docs/reports/seated-elbows.md) now retains at least 86% of rest diameter across the sampled poses, up from 65%. The inside bend next to the bag remains sharp.

- [Seated hands](docs/reports/seated-hands.md) reach the lap independently. All eight sampled palms came within 7.4 mm of the thigh. Added about 9 µs per nearby seated pose in the Linux microbenchmark.

- [Linux walk tracing](BENCHMARKS.md#hitch-investigation--2026-12-23) now counts main-thread faults and cgroup throttles. Near timings cover movement setup, partner search, contacts and audio. The historical 255.672 ms stall did not recur.

- [Pose-driven trouser folds](docs/reports/fabric-motion.md) respond separately to each leg during walking, bending and sitting. All 49 matched frames retained their draw and geometry counts.

- [Trouser folds](docs/reports/trouser-folds.md) now concentrate at the thigh, knee and ankle. The 25 matched frames retained their geometry and draw counts.

- [Thumb webs](docs/reports/thumb-web.md) connect all ten tips to the wrists on five body types. Walker 88 uses 14 fewer vertices and 10 fewer triangles.

- [Long sleeves](docs/reports/sleeve-edge.md) now gather above a turned edge using the existing geometry. Knit cuffs fit closer than the outer sleeve in the walking replay.

- [Wrist skin and cuffs](docs/reports/wrist-skin.md) now meet along matching weighted edges. The near walker uses 56 fewer triangles.

- [Continuous skin at the knuckles](docs/reports/knuckles.md) removed the overlapping finger bases and saved 38 vertices per near walker.

- [Rounded fingertips](docs/reports/fingertips.md) on both hands. The walking close-up retains 7,041 vertices and 13,890 triangles.

- [Independent inner fingers](docs/reports/inner-fingers.md) on both hands. The skinned middle and ring fingertips travel 13.92 and 14.47 mm at 60 Hz in the walking replay.

- Building unload now retires pending work without blocking. [Worker stress and extended walks](BENCHMARKS.md#building-unload--2026-12-23) separate this fix from the unresolved 255.672 ms frame. The two-minute walk had no busy unloads.

- [Walking fingers](docs/reports/walking-fingers.md) curl 12–18 mm in palm space while supported hands stay steady. [Five traced walks](BENCHMARKS.md#walking-fingers--2026-12-23) passed. The historical 255.7 ms stall remains open.

- [Walking wrists](docs/reports/walking-wrist.md) follow free arm swings while supported hands keep the original bend. [Linux trace](BENCHMARKS.md#walking-wrists--2026-12-23) separates nearby pose updates from rig writes.

- [Domestic curtains](docs/reports/drapes.md) now gather around offset ties. The front opening widens by 30 pixels toward the ties at unchanged draw counts. Crowd processing reached 42.539 ms during the Linux Laptop walk.

- [Six entrance comparisons](docs/reports/entrances.md) show three panel layouts and clearer relief at unchanged draw counts. The Linux Laptop walk peaked at 63.692 ms with 2.524 ms of crowd work in that frame.

- [Matched backpack views](docs/reports/pack-pocket.md) show a raised zip pocket and closer strap fit. The widest strip of background visible through the free strap fell from 13 to 5 pixels. The near pack gains 98 vertices.

- [Hair replay](docs/reports/hair-motion.md) shows ponytail and loose ends moving through strides, a glance and a stop. [Linux traces](BENCHMARKS.md#hair-and-frame-tracing--2026-12-23) found host scheduling delays near some short pauses. Seven walks passed without reproducing the historical 255.7 ms frame.

- [Collar clearance](docs/reports/strap-grip.md#collar-clearance) eliminated the pink wedges in the reverse replay. The outer curtain crossed the collar rim in 80 of 80 poses before and none afterward. The ends of the hair still move together.

- [Matched backpack views](docs/reports/strap-grip.md#following-the-jacket) show a smoother shoulder and chest. The peak lower bend fell from 57° to 19° over eight seconds. The raised collar still intersects the hair.

- [Backpack close-up](docs/reports/strap-grip.md) shows the webbing following the supporting hand. A reused collision capsule now starts on its owner, fixing a reproduced 10 m position error. [Frame traces](BENCHMARKS.md#strap-grip-and-frame-timing--2026-12-23) separate whole-frame and crowd peaks. The historical 255.7 ms stall remains open.

- [The speaker opens a hand as the listener reaches for a pack](docs/reports/hand-motion.md). The original index finger crossed the shirt by 15 mm. The revised hand stayed 6 mm clear in the matched replay. Four crowd captures still match byte for byte.
- [The standing pair](docs/reports/crowd-stance.md) shifts about 4% of body height in 1.13 seconds, keeps both feet planted and varies hand motion by speaking turn and luggage. All 128 walkers stayed present in [stress tests](BENCHMARKS.md#crowd-and-stance--2026-12-23). The long profile's median crowd time fell from 2.09 to 1.70 ms. Occasional long updates remain under investigation.
- [Matched views of a conversation](docs/reports/attention.md) show the eyes moving ahead of the head and the listener lifting their brows before nodding. Both native and IPC clinic arrivals verified that the patient and clinician target each other. A one-slot test now keeps one skeleton when the nearer speaker changes. Both revised [Laptop walks](BENCHMARKS.md#conversation-gaze--2026-12-23) passed on Linux. Dense crowds still hitch.
- [The earlier conversation replay](docs/reports/conversation.md) compares matched close-ups with two street recordings. The jaw, lips and beard move with speaking turns. In 300 paired frames neither character opened their mouth over the other. The gap along the beard disappeared in the checked profile.
- [CPU checks](BENCHMARKS.md#conversation--2026-12-23) put two talking rigs at 0.062 ms per update at the median, up from 0.059 ms. Reading recent positions first cut the isolated median lookup for 37 people from 0.055 to 0.024 ms. Long updates still occur on the full route.
- [Four matched portrait views and two street recordings](docs/reports/facial-profiles.md) show why the lower face looked stiff. In two sunlit faces the ratio of nose to mouth brightness changed from 0.50 and 0.58 to 1.00 and 1.20. Four video frames spanned 0.86–1.80. The six nearby characters still use 86,746 triangles in this check. This earlier pass still left the mouth fixed during speech.
- In the [sharp-turn check](docs/reports/pedestrians-and-homes.md#turning-away-from-the-car), a raised heel can now pivot around the ball after load transfers. At 60 Hz, large mismatches between shoe angle and body heading fell from 48 to 29 across 543 sampled positions. Some sharp turns still look awkward.
- [Clinic contact shadows](docs/reports/pedestrians-and-homes.md#why-the-walker-looked-like-he-was-floating) darkened the pavement under the leading shoe by 11% and under the front tyre by 23% in a matched pair, with 581 draw calls in both views. The native and IPC arrivals still pass.
- [Street footage and matching views](docs/reports/pedestrians-and-homes.md) compare the people with two MOT17 sequences and show the same three houses in suburb 7. The [walk comparison](docs/screenshots/realism/walk-comparison.mp4) shows the change in arm motion, clothing silhouettes and carried bags. Near characters now use 14.8% fewer triangles in the six-person check.
- Two residents talking nearby turn to one another and take turns gesturing. Walking poses recover planted feet on large late updates. The game still uses the latest reported position, so a jump in world space remains possible.
- Across 45 occupied home and rental plans, six major features give 38 combinations, up from 35. Including four smaller façade details gives 44. The building sample uses fewer instances and triangles, with 41 additional groups. All five isolated frame-time checks passed. [CPU costs](BENCHMARKS.md) include 2.268 ms at p99 for people on Laptop, up from 1.965 ms. The slowest people update was 29.869 ms.

- [Street life](docs/reports/street-life.md) follows a resident from the road to a parked car, through the front entrance and into a private conversation. The sample week in suburb 7 included 15 driving trips to work, 49 to shops, six to the clinic and five to the café. Each count represents a round trip.
- [Measured houses](docs/reports/house-plans.md) and the [clinic comparison](docs/reports/venue-plan.md) show the revised layouts. The patient now walks 5.28 m from the waiting seat to the consultation spot, down from 11.60 m. The clinical route was checked in both directions. Existing worlds keep their original floor plans.
- The [benchmarks](BENCHMARKS.md) include the geometry costs of the new roofs, glazing, porches, branch sprays and car bodies, plus a headless Laptop walk with 37 visible people at peak. Mac performance remains unverified.

## 2026-12-22
- [Neighbourhood review](docs/reports/neighbourhood-realism.md) on `feat/render-reality-checks`. Suburb 7 contains 34 owner homes, 11 rentals, two vacant and two abandoned properties, three offices, two shops, a café, a school and a clinic. Staff and visitors follow schedules and use real doors, seats and standing positions. New legs include local shopping, leisure and clinic visits. Buildings show use-specific finishes, entries, furnishings and disrepair.
- Parked cars are generated by the settlement core, with curb clearance, vehicle-specific paint, wheels, glass, trim, lights and two collision boxes each. Physical contact is fitted to the terrain and refreshed on edits. The 30 cars in suburb 7 share three models.
- Broadleaf crowns taper through their forks and use staggered sprays with varied orientation. The compact rendering path preserves the visible faces at Low through High. A coarse overview supplies terrain relief outside the live chunks. Laptop is selectable in Settings and the walk benchmark. The Apple Silicon IPC executable cross-compiled on Linux. Metal performance remains unverified.
- The full Go suites ran with and without the race detector. Later road, population and terrain changes received focused checks in both modes. The broad Godot run had 274 passes, one failure and no skips. The failed pause test passed after correcting terrain cancellation. A new High walk run failed under concurrent load, then passed alongside Laptop in isolation. The broad run and focused reruns together cover all 278 current Godot tests with a pass for each. The full suite was not repeated on the final revision. See [acceptance](ACCEPTANCE.md) for the rechecks and remaining device coverage.

## 2026-12-17

- [Phase 8.4 country map](docs/reports/geography.md) on `feat/region-geography`.
  On Small City seed 7 the native Godot map displayed two countries, six provinces
  and 20 planned sites. The 32 km Region map on seed 42 displayed four countries,
  twelve provinces and 60 sites over IPC. A separate 2048 m fixture regenerated the same grid,
  profiles and IDs when the native core reopened the IPC save.
- Wide terrain surveys now visit strips that fit the erosion cache. The 32 km
  regression fixture rebuilt 360 regions, down from 864, with the same 32-entry
  cache. Sampled seam and edge columns matched scalar queries bit for bit.

## 2026-12-14
- [R2 road trial](docs/reports/region-roads.md) connected three occupied frontages and an outside approach on seeds 7 and 42. Independent checks verified each road profile and six directed sidewalk walks per seed. The Jolt player completed 4.051 km and 8.926 km return trips over both IPC and native after corrections to a lamp and two kerbs. [CI](https://github.com/yegamble/ultrareal-godot/actions/runs/49191858249) passed on `d3966b2`. Forward+ captures show all three junctions and two seam crossings on seed 7. The trial is memory-only. Matched High frame times remain unverified on this software renderer.

## 2026-12-13
- [R1 site selection](docs/reports/region-sites.md) on `998b763` returned eight alternatives each for seeds 7, 42, 73, 2026 and a held-back unsigned seed. Independent enumeration matched all 1,490 integer fields. The reviewer measured 14.13 s cold and 84.325 ms warm medians on four CPUs. The existing suburb launched and rendered over native and IPC. [CI](https://github.com/yegamble/ultrareal-godot/actions/runs/49156011155) passed on Go 1.26.12. A separate water check flagged seeds 7 and 73 for future harbour review. The selector has no gameplay entry point.
- [Regional design survey](docs/region/survey.md) on `13ceae0`: sampled four seeds with production terrain. Three hand-picked seed 7 sites lie in the same connected dry component at 16 m spacing. The 14 listed existing Go tests passed. This survey preceded site selection. Road feasibility and regional renders remain UNVERIFIED.
- At High on an M2, the seed 7 journey recorded 23 views including the town greenbelt, suburban frontage, city outskirts and rain shadow. This exposed a gap in distant woodland colour and apparently detached leaves on the pass. The terrain now estimates woodland colour beyond streamed trees. The middle-distance tree mesh retains the supporting forks. Two subsequent Metal checks passed for five broadleaf species at both elevations.
- Exterior cladding lines up across breakable panels. House trim varies by building and apartment bands follow their floor slabs. Tests cover orientation, eave clearance and component ownership. On Highland Crossing, front walks meet existing paving across chunk boundaries. A shared mask controls the paving, planting beds and grass.
- Rock faces use the same material coordinates on near and distant ground. Tests cover diagonal ridges, dry grass colour ahead of the dunes and exclusion of woodland tint from settled and alpine ground. See [measurements](BENCHMARKS.md#highland-crossing-on-apple-m2).
- Highland Crossing now marks pedestrian routes at clear junctions. Rural edge lines turn to dashes near the settlements. Wear on the asphalt follows the same bends as the map. A delayed overview can still populate the map and distant terrain after the initial wait ends.
- The mid-rise blocks gained rooftop air handlers, vents and projecting window shades. Headless tests verified that each fitting follows its support through damage. Clear weather adds more haze in the valley than at higher elevations.
- The first successful High capture of this pass covered 18 stops in one world. It showed a grass strip in the desert. A generated-tile regression now checks the dry verge at x = 2560 m and the forest approach at x = −2600 m. See [Highland Crossing](ACCEPTANCE.md#highland-crossing) for the checks and outstanding limits.

## 2026-12-12
- Highland Crossing is available in Create world. Seed 7 has 50 town buildings, 71 suburban homes and 132 city buildings, including 104 mid-rises. The footway route between x = −2750 m and x = 3100 m measures 5,877 m. An engine test opened one world, moved the viewer through seven locations and matched ground samples to the overview at each stop.
- The crossing's seed 7 pass is at 85.7 m. A sampled summit at (1976, −676) reaches 637.3 m. The road corridor's steepest sampled natural grade was 4.70%. Twenty western forest chunks had 1,879 trees, compared with 713 on valley ground before settlement clearing and zero in the eastern dunes. See [measurements](BENCHMARKS.md#highland-crossing-on-apple-m2).
- All 30 mid-rise designs tested from three through eight storeys carried their own weight in the simulation with and without interiors. Residents use adjacent flights and a central aisle. Fixed downward-facing lane markings and kerbs, and stop lines that clipped into sloping roads.
- High crown cost on the M2 measured 0.747× on the walk and 0.494× in the forest against `2b85abd`. Against `13ceae0` the ratios were 1.057× and 0.811×. See [measurements and excluded runs](BENCHMARKS.md#high-crown-comparisons-on-metal-2026-12-12).
- PR #47 added curved upper leaf clusters at LOD0, cooler broadleaf tints and shared canopy lighting at the distance switch. The largest high-detail tree uses 4,988 of 5,000 triangles. All 36 vegetation tests passed. Both Metal comparisons passed for the five broadleaf species. See [C10](docs/reports/veg-leafy.md#c10-crown-tops-and-forest-shade-2026-12-12) for measured colour changes and remaining visual gaps.
- The A/B profiler waits for streaming and local builds, warms up all configurations, rotates the first measurement and checks system load every round. It rejects late scene changes and counts PROPS-only updates separately when the same bodies are present. All nine unattended tests passed.
- PR #47 fixed the normal and ambient occlusion data for distant trees. Both comparisons passed for all five crown-shaded species at eye level and 35°. Beech and alder eye-level coverage rose from 0.71 and 0.76 of LOD1 to 0.99 and 1.03 on the first comparison. Close trees now keep both crossed leaf cards over exposed limbs. See [the measurements and remaining outliers](docs/reports/veg-leafy.md#c9-matching-the-lod-switch-2026-12-12).
- The A/B profiler now reports undrawn iterations and load at both ends. It fails an incomplete comparison. All six unattended tests and all 35 vegetation tests passed.
- Raised the minimum Go version to 1.26.12 after CI flagged the runner's standard library. The local scan with `govulncheck@v1.10.0` reported no vulnerabilities.

## 2026-12-03
- Vegetation step 5 part C, completion round (`fix/veg-crown-shading`, docs/reports/veg-leafy.md C8): the crown sky fill is an environment property (`ur_foliage_fill`: game 0, specimen scene 0.2), crown up-lean 0.45 -> 0.2, crown AO ^0.8, transmission x0.6 and AO floor 0.25 on crown-shaded quads. In-world crowns darker than the review round (forest_edge shaded p10 29.4 -> 18.3, broadleaf_close p50 63.6 -> 39.3); specimen shaded sides dark green, not black; headless shaded / lit 0.33-0.47, backlit 0.45-0.65. Impostor gains retuned and re-rendered: impostor / LOD1 luma at eye level 0.97-1.17 for oak, birch, beech, alder, tropical, inside the 0.85-1.2 band but within the +-0.15 run-to-run offset of the unchanged controls; beech 1.24 at 35 degrees; cover FAIL for beech 0.71 and alder 0.76 by lodcmp's metric. Captures retaken. GPU cost not measured (no quiet machine in 45 min). Still short of the references: lit tops yellow-green, forest undersides lit green.

## 2026-12-02
- Vegetation step 5 part C, crown shading (`fix/veg-crown-shading`, docs/reports/veg-leafy.md Part C): leaf-cluster quads shaded by the crown (crown-ellipsoid normals, depth AO, matte, no normal map), bent / tilted / varied masses, inner masses fill the centre, real-size leaf cells, deeper blue-green tints, darker stand interior. Headless at High: shading ratio 0.10-0.25 (13ceae0 0.35-0.90), centre-third fill 0.70-0.97. GPU cost and the retuned impostor match not verified (machine contended).
- Vegetation step 5 part B, leaf-cluster crowns (`fix/veg-crown-masses`, docs/reports/veg-leafy.md Part B): every foliage mass is a few large intersecting quads of a dense leaf-cluster scan (new `leaf_clusters` atlas, CC0, 2.0 MiB): High draws 3 per mass, Ultra 5; no crown cores at any LOD; masses fill the crown shell (jittered probes) and limbs branch progressively so they disappear into foliage; outward quads one-sided (far half of the shell culled per view), quads dissolve edge-on. At High: core first-hit share 0.00 (2b85abd 0.10-0.41), crown fill 0.78-0.93 (0.43-0.72), visible wood 0.12-0.36 (0.39-0.72). In-process cost vs 2b85abd's crowns: walk x0.823, forest x0.593. Winter line-up bare with twigs (beech / palm recolour verified).
- Vegetation step 5, branching and clustered crowns (`feat/veg-leafy`, docs/reports/veg-leafy.md): broadleaf trees fork into heavy limbs (pipe-model radii) and carry 10-19 distinct foliage clusters with sky between them (outline concavity 0.20-0.40 vs 0.12-0.20); open-grown oak low and wide (0.78-1.0 H), tropical umbrella lower; per-cluster cores instead of one hull (core first-hit share 0.12-0.28 vs 0.51-0.71 at full density); new CC0 dense beech-type leaf clusters (ambientCG LeafSet001) and palm fronds (Poly Haven island_tree_01), 2.50 MiB. In-process cost against main's crowns: walk x1.016 (FAIL, inside noise), forest x0.997. At High the thinned clusters show their cores as dark round lumps (FAIL against "core never seen"). Headless CPU specimen renderer and crown metrics (`tests/veg_render.gd`, `devtools/veg_render_cpu.gd`); `scenario_run` `-crowns` A/B and `shots=`; impostor cache key covers atlas pixels.
- Vegetation step 4, far trees (`feat/veg-far`, docs/reports/veg-far.md): the grey far forest was the impostors' shading (specular frosting on flat crossed quads, constant AO), not the bake; impostors are now one camera-facing quad with two baked elevation frames, baked from LOD1 with normal + crown AO, lit like the cards (impostor / LOD1 luma 0.83-1.22 per tree species, was 1.09-1.69 and grey), cached with the meshes (bake 1.2-1.9 s -> 17-21 ms). Crown-core lattice removed (holes from noise; lattice metric 1.20 -> 1.01-1.07), lobed crowns, dark birch twigs, shaded limbs and core undersides, mottled horizon canopy. High walk vegetation share 41.9 % vs main 42.9 % (medians of 3 pairs), forest 47.1 / 45.9 % vs main 48.6 / 48.7 % (pre-#43 47.3 %). Fixed a first-start crash (signal 11 in threaded mesh generation; generation is serial now, first start 1.6 s once per generator change). Automated Godot runs log to a temporary file and isolated saves.
- Vegetation step 3, crowns (`feat/veg-crowns`, docs/reports/veg-crowns.md): one parametric Weber-Penn style skeleton generator; all 12 core trees and shrubs have their own habit (beech, alder, tropical, palm, juniper, dwarf willow, tropical shrub no longer borrow the oak / hazel mesh), 4 shape variants each (spruce: closed-forest variants with a clear lower trunk when crowded in its chunk); crowns filled on their shell, clumped for broadleaf, over a leafy core, AO from the depth in the crown (also dimming the sun); matte leaves (sunlit crowns no longer frost white); one impostor atlas and MultiMesh per chunk for every species; mesh cache (startup 212-224 ms on main, 232-250 ms cached, ~1 s first start). Crown coverage from the side: spruce 0.68 -> 0.99, birch 0.75 -> 0.97. GPU at High: walk vegetation share 45.5 -> 43.0 % (cost -10 %, High draws half of the LOD0 crown cards via the new `veg_crown` setting, Ultra all); forest at crown height 47.3 -> 49.5 % (+9 %, FAIL). Fixed: mid-range shadow hulls were 0.1 m poles on main.
- Ground, meadow and light under trees (`feat/veg-ground`, docs/reports/veg-ground.md): natural grass ground is a continuous knee-high meadow of photo-scanned grass clumps (Poly Haven Grass Medium 01) with daisy and yellow-flower drifts (ambientCG FlowerSet001, Poly Haven dandelion / celandine), mown lawn strips are short turf, stands of trees have leaf / needle litter with ferns and herbs (all CC0, 6.0 MiB, `tools/veg_textures/build_ground.py`). A canopy raster built on the client from the core's plant list (no protocol change) selects forest floor, occludes the sky ambient on the ground, grass, trunks and lower crowns under a stand, keeps grass in settlement yards, colours far forested ground and the land beyond the loaded range. Far meadow colour is derived from the grass cards. High walk: ground 9.6 -> 9.9 ms (inside the noise), walk 14.5 vs 14.8 FPS (clean pair), draw calls unchanged, texture memory +10 MB. Closer to the references, not there: forest interior still light, no distant relief, grass thinner beyond 30 m.
- In-flight debris (`fix/inflight-debris`, docs/reports/inflight-debris.md): a save, quit or autosave during a collapse stores every moving piece's pose and velocity (DebrisMoving event, MOVING section, protocol version 2, settlement delta format 3); the reloaded client spawns those pieces there with that velocity. Saving 1.5 s into the collapse (PR #37's reproduction, 53-55 pieces in flight): 120 of 120 save/quit runs over both transports with identical component states at load and every piece resumed at its reported pose; IPC autosave 30 of 30 after a test fix. The core's autosave asks the client first (SaveRequest, 10 s grace); SaveResult, SaveRequest and Bye are delivered after everything queued before them. Older saves load with their unposed pieces dropped in place without damage (core tests; not run end to end in the game).
- Vegetation realism step 1 (`feat/veg-realism-1`, docs/reports/veg-realism-1.md): trees keep their seeded procedural skeletons but are dressed with photo-scanned CC0 foliage and bark (Poly Haven fir / pine twigs, oak and pine bark; ambientCG oak and birch leaf sets), derived offline by `tools/veg_textures/build.py` into 10 MiB of DXT DDS with coverage-preserving alpha mips and hexagonal card outlines; leaves and needles at real size (oak 8.5-12.5 cm), bark UVs in metres, pine has its own generator; colours passed as Color (the grey trunks were a linear/sRGB mix-up); bark + foliage in one surface, one shader variant per part, one MultiMesh per mesh group and cell, near shadows from the LOD1 mesh and mid-range shadows from an opaque crown hull. Vegetation share of the High walk frame 54 % -> 49 % (median of interleaved runs on a loaded machine), walk 14.0 / 15.6 -> 19.3 / 17.3 FPS, draw calls 4,450 -> 2,340. Still sparser and more layered than the reference; ground and under-canopy light unchanged; forest scenario cost not measured.

## 2026-12-01
- Destruction-reload flake (`fix/reload-flake`, docs/reports/reload-flake.md): reproduced locally (5 failing of 250 executions, IPC and native; CI: PRs #35, #36). Cause: the test saved while the collapse was still going on: it waited only for pieces from the first StructuralUpdates while 7-31 more detach later (102 traced runs), pieces still moving at the save (17 of 102) have no rest pose, fall again after the reload and damage the house in the second session (traced; deterministic when saving 1.5 s into the collapse). The core's save and load were exact; no ordering bug. The test now waits for the whole collapse: after the test fix 321 of 322 executions passed (the one failure was the foundation case below), after both fixes 96 of 96. Core: a foundation wrecked by impact damage stays in place instead of detaching; before, it brought down the whole house and its 52.7 t body kept a debris pile awake for 120 s (traced once).
- Frame rate at High (`perf/high-preset`, docs/reports/perf-high-preset.md): the walk benchmark follows a walkway loop from the core (GetRoute) with rendered residents and props, counts only drawn frames (macOS skips rendering occluded windows; those iterations had been counted) and times main-loop phases and every per-frame system. Measured on the M2 MacBook Air with a quiet CPU: High 13-16 FPS, GPU-bound (vegetation ~50 % of the GPU frame, shadows ~45 %, post ~21 %), Medium 18-23, Low 53-103; 60 FPS at High is not reached. Fixed: a GPU readback on every first per-instance building write (lit-window updates stalled 32-46 ms) and grass tiles on the main thread; main-thread process p99 at High 62-79 -> 9-13 ms. CI guards the walk at High on both transports.
- Game stability (`fix/game-stability`, docs/reports/game-stability.md): worker jobs only touch snapshots/plain data (ThreadGuard, source check, native streaming stress test with an engine-error logger); the native crash's "Caller thread ... /root" line is Godot's crash handler on the faulting worker, the crash itself did not reproduce in 49 runs; debris timers on physics time/state (no mid-air freezes); destruction burst handler 112 -> 12 ms at Ultra (budgeted, cap-aware spawning); `test_sim_frametime` fails real main-thread stalls but excuses a descheduled process (heartbeat proof); destruction-reload flake root-caused to queued chunk data overwriting newer StructuralUpdates (client side) and fixed; saves isolated for tests/tools with a leak check; exported builds degrade to IPC when the native library is missing (CI-verified on 5 platforms); lightning flash and thunder come from the same core strike; vegetation and water chunk meshes are built on workers (Ultra fast-flight apply p99 17-45 -> 9-10 ms, measured on a loaded machine); night ambient floor and room-light cube shadows (moonless garden no longer pure black, no light through walls; look not judged on a calibrated display); the game sends Obstacles (player + large props) and residents step around the player on both transports (`test_obstacles`); load-screen text for migratable saves and tech_era marks match the core.
- Core wave 3 (`feat/core-wave3`): idle stream workers no longer wake on every viewer update (6.85 -> 0.14 idle wakeups per update); vegetation placement cache and cheaper candidates, output byte-identical (fly-through lap 1977 -> 526 us vegetation CPU per chunk); residents step around or wait for the player and other client-reported bodies (new Obstacles message; sent by the game since `fix/game-stability`); walkable route query on the walkway network (GetRoute / Route); `tech_era` values without their own content reported as unsupported; ceilings and gable roofs fail progressively in sections (gen_version 4, gen 3 saves migrate with their damage); a StructuralUpdate no longer overtakes an older queued frame of its chunk (the likely cause of the client's 0 -> 1 after reload flake, unverified on the client); kill / reload persistence soak in CI and nightly. Report: `docs/reports/core-wave3.md`.
- People on screen (`feat/game-people-visuals`): the core's residents render as procedural rigged humans generated from NpcIdentity (age/sex/build/height proportions, skin, hair styles, clothing, glasses, beards) on a 21-bone Skeleton3D, animated procedurally per activity (walk with world-planted feet and IK - measured 0.0 mm stance slide -, idle, sit, sleep, work, talk, distressed), interpolated from the 5 Hz batches, placed on terrain / storey floors / stairs / seats / beds, near rigs + shader-animated crowd MultiMesh, kinematic capsules (player and thrown props collide; people stop / stumble), footsteps through the audio system, occupancy for lit windows; the player's third-person body uses the same system. Not photoreal (report §5). Report: `docs/reports/game-people-visuals.md`.
- Packaging and release (`build/packaging-release-bench`, PR #20): `tools/package.sh` builds a self-contained package per platform (exported game + `ultrareal-sim` + native library where the runner can build it; macOS universal, ad-hoc signed). The release workflow packages and smoke-tests every platform from its archive in an empty environment on both transports: PASS on Linux x86_64/arm64, Windows x86_64/arm64 (first runtime verification on Windows and Linux arm64, headless) and macOS; tag `v0.1.0-rc.1` produced a draft pre-release (run 46675188374). Locally the exported macOS app passed the milestone flow windowed and headless, native and IPC, also under Rosetta. CI: docs-only skip, staticcheck, govulncheck, non-race job, SHA-pinned actions, nightly soak/fuzz/exit-loop. Report: `docs/reports/packaging-release-bench.md`.
- Core follow-ups (`feat/core-followups`, PR #19; `feat/core-followups-2`): chunks are re-issued only on real change and as partial updates with just the changed sections (a destruction burst 1.81 MB -> 0.16 MB); duplicate / late reports are harmless no-ops; detached components can be destroyed; door open/closed state persists (event 9); `ultrareal-sim` closes gracefully so Bye is never lost; generation-version migration with a pinned-legacy state (1 -> 2, 2 -> 3 registered); Overview message for the map (graded heightmap, water, roads, footprints); batched terrain sampling (bit-identical, vegetation only ~4-14 % faster); population selection via a spatial reach index (10^5 residents: tick 0.6 ms) and walk-over transitions instead of teleports after clock/weather jumps; NPCs follow terrain edits; water surfaces for sea, lakes and rivers (WATER section, GenVersion 3); verification-1 core findings: plausible collapses (no roof resting on frames/partitions), config knobs with real effects or flagged `unsupported`, per-quantity EnvControl overrides, tightened test assertions. Report: `docs/reports/core-followups.md`.
- Game on the real core (`feat/game-sim-client`): `game/sim_client` (codec byte-exact with every golden vector, IPC and native transports with crash detection, ordered worker-thread decode, budgeted drain) and `game/world` (terrain, roads, buildings as batched MultiMeshes with static collision, interiors, doors, destruction -> Jolt debris -> DebrisSettled, props, street furniture with night lights, vegetation, environment, floating origin). The main menu's Create/Load open the game scene; save, save-as, load, reset, snapshots and quit (Shutdown/Bye) go through the core. Milestone flow executed for real in two processes (`tools/run_milestone.sh`): collapse a house, push a prop, dig, save, quit, relaunch, load -> identical states, debris poses, prop pose, terrain. 30 new Godot tests run on both transports in CI. Report: `docs/reports/game-sim-client.md`.
- Population (`feat/core-pop`): `core/pop` generates a household of 1-5 residents per house from the seed (ages, occupations, carers, appearance, names), builds a pedestrian graph from the settlement (sidewalks, junction crossings, turning circles, front paths, park benches, an off-map portal) and indoor routes through doors and stairs, and gives everyone a weather-, daylight- and weekday-aware day plan (sleep, home, work/school off the map, errands, leisure walks, visits). Any person's state at any time is a closed-form function (far tier); people near the viewer are simulated individually with keep-right avoidance, capped nearest first, and pushed as NpcIdentity / NpcPlace / NpcBatch. A home destroyed through core/structure displaces its household (persisted); save/reload resumes the same scene. Report: `docs/reports/core-pop.md`.
- Core integration (`feat/core-integration`): one engine with persistence (core/store, all four persistence modes, autosave, snapshots, corruption reporting, crash-safe saves), settlement (graded terrain, buildings with interiors, road meshes, street furniture, props, spawn on a sidewalk), world-state events (damage/collapse solved by core/structure, debris poses, moved/spawned/removed props, terrain edits, vegetation) stored as sparse per-chunk deltas and restored byte-identically; the native library and `ultrareal-sim` serve the same engine (headless Godot proof streams a real world over both). GenVersion 2 (settlement randomness via core/seed). Found and fixed: two stream scheduler bugs that dropped re-issues of changed chunks, `ultrareal-sim` dying from SIGPIPE when Godot drops its stderr pipe. Report: `docs/reports/core-integration.md`.
- Vegetation and environment (`feat/core-veg-env`): `core/veg` places trees, shrubs, ground cover and reeds per chunk deterministically (seamless spacing across borders, forest stands/glades/riparian strips, climate/altitude species mix, settlement clearing, LOD prefixes with stable indices, destroyed-plant deltas); `core/env` runs the calendar, sun position, seasons and a seeded weather process with wetness/snow pack, overrides and persistence. Both wired into `ultrareal-sim` (VEGETATION sections, species in WorldInfo, EnvState pushes). Report: `docs/reports/core-veg-env.md`.
- Core engine (`feat/core-engine`): seed, coords, proto (all messages, golden vectors in `core/proto/testdata`, fuzzed), deterministic eroded terrain with LOD 0-3 tiles and edits, prioritized streaming with backpressure, `sim.Engine`, `ultrareal-sim` IPC process, `tools/build.sh`. A client opens a world, moves a viewer and receives terrain chunks over TCP (end-to-end tests: in-process server and built binary). Report: `docs/reports/core-engine.md`.
- Environment inspected: Apple M2 (8 cores, 24 GB, Metal), macOS, Godot 4.5.2 stable, Go 1.26.2 (cgo), clang 21, cmake 4.3; no scons, ninja or Blender; ~5 GB free disk (constraint on assets and benchmarks).
- Repository created with architecture contract, wire protocol v1, agent rules, CI (go vet/test -race, six-target cross-build), protected `main`. First CI run green.
- Wave 1 started on five feature branches (see `TASKS.md`). Nothing playable yet.

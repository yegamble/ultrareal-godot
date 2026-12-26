# A visit to the clinic on lot 35

Originally, the patient and staff member sat side by side in the front room for the full 27-minute appointment. Their seats were 0.90 m apart and faced the same direction. In the revised suburb 7, **all seven sampled visits** included a wait at the front, a walk into a separate room, a face-to-face conversation and a return to the front before leaving.

![Two ground floors with the patient walk and earlier detour](img/clinic-plan-comparison.svg)

The first route into the consultation room followed the path back to the entrance hall. On day 120 the patient walked 11.60 m from the waiting seat. Taking the shared doorway reduces that to 5.28 m, including the step off the seat. The [route planner](../../core/pop/adjoining.go) checks the diagonal and two paths parallel to the walls against furniture. It keeps the hall route if the shortcut is blocked. The 22 cm clearance on each side is a pedestrian approximation. The plan omits the porch and rear yard of the historical office, fixtures and windows.

## Compare the route from the street

[Dr. William Davies Hutchings’ office](https://www.loc.gov/item/in0028/) in Madison, Indiana, was a small two-storey professional building associated with a residence. The [1971 measured plan, HABS IN-81, sheet 2](https://www.loc.gov/resource/hhh.in0028.sheet/?sp=2) shows how a building of this scale could separate public and private activity. This is a historical example. It supplies no evidence of modern clinical standards or appointment procedures.

| Feature | Hutchings office | Generated clinic |
|---|---|---|
| Main building | 5.51 × 10.36 m | 8.80 × 9.40 m excluding the garage |
| Arrival | Front door directly into a roughly 5.0 × 4.8 m waiting room with front and side windows | 1.00 m entrance into a 2.10 × 8.80 m stair hall, then a 0.85 m door into a 2.85 × 4.65 m living room with one window |
| Privacy | A door separates waiting from the rear surgery, which has its own outside exit | A 0.90 m door separates the front waiting area from the original kitchen, now used for consultations. The rear exit opens off the hall |
| Upstairs | Two rooms labelled for patients | Four domestic bedrooms and a bathroom. Scheduled visits stay downstairs |

The [population model](../../core/pop/clinic.go) looks for space clear of furniture in a second ground-floor room. If there is room for two people, they stand 1.2 m apart facing each other. The staff member stays there during the shift. In a building without a suitable space, the visit retains the one-room layout. The [frontage](../../game/world/building_frontage.gd) identifies a clinic. In the ground-floor conversion, drawers and supply shelves replace the rendered cooker and fridge. Their original collision boxes and mass are preserved. The sink, original worktops and room arrangement remain. Nearby walkers now open and close the door. There is no treatment simulation or medical equipment.

![The clinician and visitor facing each other after the final step](../screenshots/realism/consultation.jpg)

The first paused capture held the patient in mid-step. Over 110 capture frames only 0.14 seconds elapsed in the animation. Letting the turn finish before pausing produced two planted feet. In the repeated view, ankle height above the expected standing height was within 5 mm. The [live arrival test](../../game/tests/test_vehicle_traffic.gd) checks both feet after 1.8 seconds at normal speed.

## Measurement

The [full-resolution drawing](https://tile.loc.gov/storage-services/master/pnp/habshaer/in/in0000/in0028/sheet/00002a.tif) gives exterior dimensions of 18 ft 1 in by 34 ft. The waiting room spans use the 10 ft scale bar, before subtracting the fireplace. The simulation check used real terrain, `world.DefaultConfig("suburb", 7)` and the [connected layout](house-plans.md). In the population model, building 31 is lot 35. On calendar days 120–126, all seven visits used seat 1 for three minutes at arrival and one minute before departure. I chose these durations to leave time for both indoor walks within the original 27-minute slot. Consultations lasted 22.85–22.89 minutes in room 2 at positions 12 and 13. Six visitors drove and one walked. The [automated check](../../core/pop/clinic_test.go) samples both walks and checks the patient's room, the clinician's shift, separation and facing during the consultation.

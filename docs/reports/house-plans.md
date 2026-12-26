# How people enter and move through a house

In the original suburb 7, every front door opened into a hall. Moving from the living room to the adjacent kitchen meant going through the hall in all 45 homes. In two measured California bungalows the front door opens into a room spanning the façade, with a door straight into the kitchen. With `connected_rooms` enabled, all 45 generated kitchens now connect directly to the living room and 16 front doors open into that room.

![Same-scale plans of a Coronado bungalow and the original and revised homes on lot 41](img/house-plan-comparison.svg)

The front is at the bottom. The diagram shows only the adjoining edge of each garage. Lot 41 had the smallest total room area excluding the garage in the original sample, 55.2 m². Its 7.35 m long passage became a 2.25 m deep lobby serving the bedroom and bath. The kitchen gained two side windows. The garage now opens into the living room.

## Dimensions at the same scale

| Width along the façade × depth, metres | Coronado C | Coronado D | Lot 41 original | Lot 41 revised |
|---|---:|---:|---:|---:|
| Exterior excluding garage | 7.3 × 6.8 | 7.3 × 6.1 | 8.2 × 7.8 | 8.2 × 7.8 |
| Living room | 7.1 × 3.2 | 7.0 × 2.8 | 3.2 × 4.2 | 7.8 × 3.0 |
| Kitchen | 2.4 × 3.2 | 2.3 × 3.0 | 3.2 × 3.1 | 2.6 × 4.2 |
| Bedroom | 2.7 × 3.2 | 2.9 × 3.0 | 3.1 × 4.8 | 2.9 × 4.2 |
| Bath | 1.8 × 2.2 | 1.6 × 2.0 | 3.1 × 2.5 | 2.1 × 1.9 |

Both bungalows have front windows flanking a roughly 0.9 m entrance and a rear kitchen exit. Their kitchen-to-living openings measure about 0.65 m. Lot 41 keeps its 0.95 m entrance and 0.90 m rear exit, adds a 0.90 m kitchen doorway and places living room windows on both sides of the entrance. Its separate lobby gives bathroom access without crossing the kitchen or bedroom. In both bungalows those rooms have their own doors to the bath.

## What changed across suburb 7

| Measured feature | Original | Connected rooms |
|---|---:|---:|
| Kitchens without a window | 5 of 45 | 0 of 45 |
| Bedrooms without a window, including primary bedrooms | 1 of 117 | 0 of 125 |
| Single-storey homes entered through the living room | 0 of 24 | 16 of 24 |
| Single-storey homes with living room windows flanking the front door | 0 of 24 | 6 of 24 |
| Single-storey homes with a rear kitchen exit | 16 of 24 | 18 of 24 |
| Median single-storey living room area | 17.3 m² | 19.2 m² |
| Median single-storey bathroom area | 9.9 m² | 6.3 m² |
| Median single-storey kitchen area | 14.0 m² | 15.7 m² |

The two historic units come from the same development. Their 6.8–7.6 m² kitchens are less than half the revised median, and neither has a separate hall. The generated plans still repeat a full-depth hall in 18 of 24 single-storey homes. Window counts alone cannot establish daylight levels.

## Movement through the rooms

The floor plan alone missed a problem. People still took the hall whenever both rooms had a door to it. On four generated hillside settlements, the [adjoining room test](../../core/pop/paths_test.go) found 1,056 directed routes for which a direct doorway was clear and shortened the walk. They saved a mean of 7.30 m compared with the original path via the common hall. Each pair is checked in both directions at 12 cm intervals. The count includes possible routes between indoor positions, regardless of daily activity. The [clinic](venue-plan.md) shows one trip in detail.

New worlds default to **Connected rooms**. Choose **Classic hall** to compare the older layout. Saved configurations that predate the setting retain the older floor plans.

## Sources and method

* The Library of Congress holds the Historic American Buildings Survey sheets for Heilman Villas in Coronado, [CA-2341-C, 718 Orange Avenue](https://www.loc.gov/resource/hhh.ca2074.sheet/) and [CA-2341-D, Seventh Street](https://www.loc.gov/resource/hhh.ca2075.sheet/). Both plans use ¼ inch per foot. The [C](https://tile.loc.gov/storage-services/master/pnp/habshaer/ca/ca2000/ca2074/sheet/00001a.tif) and [D](https://tile.loc.gov/storage-services/master/pnp/habshaer/ca/ca2000/ca2075/sheet/00001a.tif) scans have 400 pixels per inch, so 100 pixels represent 0.3048 m. Room spans run between wall faces before cabinetry. Allow roughly 0.05–0.10 m for the drawing, linework and jambs. Room uses are inferred from fixtures, doors and the section. The Idaho [ID-57](https://www.loc.gov/resource/hhh.id0072.sheet/) and [ID-60](https://www.loc.gov/resource/hhh.id0075.sheet/) elevations also show grouped windows beside the entrance. Neither supplies a floor plan.
* The comparison used `world.DefaultConfig("suburb", 7)` with `ConnectedRooms` false and true, real terrain, `settlement.New` and `pop.Factory`. Filtering the [census](../../core/pop/venues.go) to owner and rental roles kept the same 45 building IDs, lots and exterior masses in both runs. Measurements use [room rectangles](../../core/settle/house.go), door spans `B - A`, pairs of rooms sharing a [door](../../core/settle/house_open.go) and windows assigned to each room. Door widths describe wall openings before trim. The [layout tests](../../core/settle/house_test.go) cover other seeds.

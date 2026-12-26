package pop

import (
	"math"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/settle"
	"ultrareal/core/world"
)

// Sex of a person (wire values).
type Sex uint8

const (
	Female Sex = iota
	Male
)

// Occupation is what a person does on a weekday (wire values).
type Occupation uint8

const (
	OccChild      Occupation = iota // under school age: accompanies a carer
	OccPupil                        // pupil at a local or off-map school
	OccCommuter                     // commutes to a local or off-map job
	OccRemote                       // works from home
	OccHomemaker                    // at home, errands, carer
	OccRetired                      // retired
	OccNotWorking                   // looking for work / not working
	OccStudent                      // university off the map
)

// OccupationNames lists the wire names of Occupation values.
var OccupationNames = []string{"young_child", "pupil", "commuter", "works_from_home", "homemaker", "retired", "not_working", "student"}

// Person is the compact, schedule-relevant record of one resident. It is
// a pure function of (seed, home building) and is rebuilt when a world
// opens; nothing about residents is persisted.
type Person struct {
	destination anchor // assigned seat at work or school, otherwise the portal
	ID          world.EntityID
	Household   int32 // index into Census households
	Member      uint8 // index within the household
	Age         uint8
	Sex         Sex
	Occ         Occupation
	Carer       int8    // household member this person accompanies (young children), -1 none
	Speed       float32 // preferred walking speed, m/s
	Wake        float32 // usual wake-up time, hours after midnight
	Bed         float32 // usual bedtime, hours after midnight (may exceed 24)
}

// Household is the people living in one house.
type Household struct {
	ID       world.EntityID
	Building int32 // plan building index
	First    int32 // index of the first member in Census people
	N        uint8
	Couple   bool     // members 0 and 1 are a couple
	Friends  [2]int32 // households they visit (-1 none)
	family   uint16   // family name index
}

// memberSpec is a generated member before census indexing.
type memberSpec struct {
	age uint8
	sex Sex
	occ Occupation
}

// householdRand returns the stream for household decisions of building id.
func householdRand(s uint64, bid world.EntityID, sub int64) seed.Rand {
	return seed.New(seed.Derive(s, seed.Characters, int64(bid), sub))
}

// bedrooms counts the bedrooms of a house.
func bedrooms(b *settle.Building) int {
	n := 0
	for _, r := range b.Rooms {
		if r.Type == settle.RoomBedroom || r.Type == settle.RoomMaster {
			n++
		}
	}
	return n
}

// genHousehold generates the members of the household living in b: 1-5
// people (more with population density and bedrooms), a plausible mix of
// singles, couples, families, single parents, flatmates and
// multi-generation homes, with ages and occupations.
func genHousehold(s uint64, b *settle.Building, density float64) (members []memberSpec, couple bool) {
	r := householdRand(s, b.ID, 0)
	beds := max(1, bedrooms(b))
	capacity := min(5, beds+1)
	mean := 1.3 + 2.1*clamp(density, 0, 1)
	n := int(math.Round(mean + 0.9*r.Norm()))
	n = max(1, min(capacity, n))
	adultAge := func(lo, hi float64) uint8 { return uint8(r.Range(lo, hi)) }
	occFor := func(age uint8) Occupation {
		switch {
		case age < 5:
			return OccChild
		case age < 18:
			return OccPupil
		case age < 23:
			u := r.Float64()
			switch {
			case u < 0.55:
				return OccStudent
			case u < 0.9:
				return OccCommuter
			}
			return OccNotWorking
		case age < 67:
			u := r.Float64()
			switch {
			case u < 0.68:
				return OccCommuter
			case u < 0.80:
				return OccRemote
			case u < 0.90:
				return OccHomemaker
			}
			return OccNotWorking
		}
		return OccRetired
	}
	randSex := func() Sex {
		if r.Bool(0.5) {
			return Male
		}
		return Female
	}
	add := func(age uint8, sex Sex) {
		members = append(members, memberSpec{age: age, sex: sex, occ: occFor(age)})
	}
	addCouple := func(lo, hi float64) uint8 {
		a := adultAge(lo, hi)
		s1 := randSex()
		s2 := 1 - s1
		if r.Bool(0.08) {
			s2 = s1
		}
		add(a, s1)
		add(uint8(clamp(float64(a)+r.Range(-5, 5), 18, 95)), s2)
		return a
	}
	addKids := func(parentAge uint8, k int) {
		maxAge := min(17, int(parentAge)-20)
		for range k {
			add(uint8(r.IntN(max(1, maxAge+1))), randSex())
		}
	}
	switch {
	case n == 1:
		u := r.Float64()
		switch {
		case u < 0.4:
			add(adultAge(22, 45), randSex())
		case u < 0.7:
			add(adultAge(45, 67), randSex())
		default:
			add(adultAge(67, 90), randSex())
		}
	case n == 2:
		u := r.Float64()
		switch {
		case u < 0.5:
			addCouple(24, 66)
			couple = true
		case u < 0.7:
			addCouple(66, 88)
			couple = true
		case u < 0.85:
			p := adultAge(24, 52)
			add(p, randSex())
			addKids(p, 1)
		default:
			add(adultAge(20, 36), randSex())
			add(adultAge(20, 36), randSex())
		}
	default:
		u := r.Float64()
		switch {
		case u < 0.75 || n < 4 && u < 0.9:
			p := addCouple(27, 52)
			couple = true
			addKids(p, n-2)
		case u < 0.9:
			p := adultAge(25, 52)
			add(p, randSex())
			addKids(p, n-1)
		default:
			p := addCouple(30, 50)
			couple = true
			addKids(p, n-3)
			add(adultAge(68, 92), randSex())
		}
	}
	// Somebody stays home with young children.
	hasToddler := false
	for _, m := range members {
		hasToddler = hasToddler || m.age < 5
	}
	if hasToddler {
		carer := -1
		for i, m := range members {
			if m.age >= 18 && (m.occ == OccHomemaker || m.occ == OccRemote || m.occ == OccNotWorking || m.occ == OccRetired) {
				carer = i
				break
			}
		}
		if carer < 0 {
			carer = 0
			if couple {
				carer = 1
			}
			members[carer].occ = OccHomemaker
		}
	}
	return members, couple
}

// personTraits fills speed and chronotype from the person's own stream.
func personTraits(s uint64, p *Person) {
	r := seed.New(seed.Derive(s, seed.Characters, int64(p.ID), 1))
	age := float64(p.Age)
	var v float64
	switch {
	case age < 5:
		v = 1.0 // follows the carer anyway
	case age < 10:
		v = 1.15 + 0.08*r.Norm()
	case age < 16:
		v = 1.30 + 0.08*r.Norm()
	case age < 65:
		v = 1.38 + 0.10*r.Norm()
		if p.Sex == Male {
			v += 0.04
		}
	case age < 75:
		v = 1.20 + 0.08*r.Norm()
	default:
		v = 1.00 + 0.08*r.Norm()
	}
	p.Speed = float32(clamp(v, 0.8, 1.65))
	var wake, bed float64
	switch {
	case age < 13:
		wake, bed = 7.0+0.25*r.Norm(), 20.3+0.4*r.Norm()
	case age < 18:
		wake, bed = 6.9+0.2*r.Norm(), 22.3+0.5*r.Norm()
	case p.Occ == OccRetired:
		wake, bed = 7.2+0.6*r.Norm(), 22.0+0.6*r.Norm()
	default:
		wake, bed = 6.6+0.5*r.Norm(), 22.9+0.6*r.Norm()
	}
	p.Wake = float32(clamp(wake, 5.5, 8.5))
	p.Bed = float32(clamp(bed, 19.5, 25.0))
}

// ---------------------------------------------------------------- identity

// Wire enums of appearance fields.
const (
	hairBlack uint8 = iota
	hairDarkBrown
	hairBrown
	hairLightBrown
	hairBlond
	hairRed
	hairGrey
	hairWhite
)

const (
	styleShort uint8 = iota
	styleMedium
	styleLong
	styleBald
	stylePonytail
	styleCurly
)

var givenFemale = []string{"Ada", "Alice", "Amara", "Ana", "Beatrice", "Chloe", "Clara", "Daria", "Elena", "Emma",
	"Eva", "Fatima", "Grace", "Hana", "Ines", "Iris", "Julia", "Keiko", "Laila", "Lena", "Lucia", "Maya", "Mei",
	"Nadia", "Nora", "Olivia", "Priya", "Rosa", "Ruth", "Sara", "Sofia", "Talia", "Vera", "Yara", "Zoe"}

var givenMale = []string{"Aaron", "Adam", "Ahmed", "Alex", "Arjun", "Ben", "Carlos", "Daniel", "David", "Elias",
	"Ethan", "Felix", "Gabriel", "Hugo", "Ivan", "Jack", "Jonas", "Kenji", "Leo", "Liam", "Luca", "Marco", "Mateo",
	"Noah", "Omar", "Oscar", "Paul", "Rafael", "Samuel", "Theo", "Tomas", "Victor", "Wei", "Yusuf", "Zane"}

var familyNames = []string{"Abbott", "Alvarez", "Bauer", "Bennett", "Brook", "Carter", "Chen", "Costa", "Dalton",
	"Diaz", "Ellis", "Fischer", "Foster", "Garcia", "Hale", "Hayes", "Ito", "Jensen", "Kaur", "Khan", "Larsen",
	"Lopez", "Meyer", "Moreau", "Nakamura", "Novak", "Okafor", "Patel", "Quinn", "Reyes", "Rossi", "Santos",
	"Schmidt", "Silva", "Tanaka", "Turner", "Vance", "Walsh", "Weber", "Young"}

var (
	formalTops   = [][3]uint8{{32, 44, 74}, {60, 60, 66}, {230, 230, 226}, {120, 140, 170}, {40, 40, 44}, {150, 40, 50}}
	casualTops   = [][3]uint8{{200, 60, 50}, {60, 120, 190}, {70, 150, 90}, {230, 190, 60}, {240, 240, 236}, {90, 70, 140}, {200, 120, 60}, {30, 30, 34}}
	bottomColors = [][3]uint8{{30, 40, 70}, {40, 40, 44}, {90, 80, 70}, {150, 130, 100}, {60, 70, 90}, {20, 20, 22}}
)

func pick[T any](r *seed.Rand, xs []T) T { return xs[r.IntN(len(xs))] }

// growth returns height as a fraction of adult height at a child's age.
func growth(age float64) float64 {
	t := [...]float64{0.30, 0.45, 0.51, 0.56, 0.60, 0.64, 0.68, 0.72, 0.75, 0.78, 0.81, 0.84, 0.87, 0.91, 0.94, 0.97, 0.98, 0.99, 1}
	if age >= 18 {
		return 1
	}
	i := int(age)
	return t[i] + (t[i+1]-t[i])*(age-float64(i))
}

// identity generates the full identity of person p (pure function of the
// seed and the person's household and member index).
func identity(s uint64, p *Person, h *Household, homeID world.EntityID, members []Person) proto.NpcPerson {
	r := seed.New(seed.Derive(s, seed.Characters, int64(p.ID), 2))
	hr := householdRand(s, h.ID, 3) // shared by the household (ancestry)
	age := float64(p.Age)
	out := proto.NpcPerson{ID: uint64(p.ID), Household: uint64(h.ID), Home: uint64(homeID),
		AppearanceSeed: seed.Derive(s, seed.Characters, int64(p.ID), 4),
		Sex:            uint8(p.Sex), Age: p.Age, Occupation: uint8(p.Occ)}
	// Skin tone: household ancestry, partners may differ, small individual variation.
	tones := [...]float64{35, 75, 115, 165, 215}
	w := [...]float64{0.25, 0.3, 0.2, 0.15, 0.1}
	toneOf := func(rr *seed.Rand) float64 {
		u, acc := rr.Float64(), 0.0
		for i, wi := range w {
			acc += wi
			if u < acc {
				return tones[i]
			}
		}
		return tones[len(tones)-1]
	}
	base := toneOf(&hr)
	if p.Member == 1 && h.Couple && r.Bool(0.3) {
		base = toneOf(&r)
	}
	skin := clamp(base+12*r.Norm(), 0, 255)
	out.Skin = uint8(skin)
	// Height and build.
	adult := 1.64 + 0.065*r.Norm()
	if p.Sex == Male {
		adult = 1.77 + 0.07*r.Norm()
	}
	height := adult * growth(age)
	if age > 70 {
		height -= 0.02 * (age - 70) / 10
	}
	out.HeightM = float32(clamp(height, 0.5, 2.1))
	build := 128 + 32*r.Norm()
	switch {
	case age < 18:
		build = 105 + 22*r.Norm()
	case age > 40 && age < 75:
		build += 12
	}
	out.Build = uint8(clamp(build, 0, 255))
	// Hair.
	switch {
	case age >= 75 && r.Bool(0.5):
		out.HairColor = hairWhite
	case age >= 50 && r.Bool((age-48)/35):
		out.HairColor = hairGrey
	case skin > 140:
		out.HairColor = pick(&r, []uint8{hairBlack, hairBlack, hairBlack, hairDarkBrown})
	default:
		out.HairColor = pick(&r, []uint8{hairBlack, hairDarkBrown, hairDarkBrown, hairBrown, hairBrown, hairLightBrown, hairBlond, hairBlond, hairRed})
	}
	if p.Sex == Male {
		switch {
		case age > 30 && r.Bool((age-25)/90):
			out.HairStyle = styleBald
		default:
			out.HairStyle = pick(&r, []uint8{styleShort, styleShort, styleShort, styleMedium, styleCurly})
		}
		if age >= 18 && r.Bool(0.25) {
			out.Flags |= 2 // beard
		}
	} else {
		out.HairStyle = pick(&r, []uint8{styleLong, styleLong, styleMedium, styleMedium, stylePonytail, styleShort, styleCurly})
	}
	if r.Bool(0.08 + age/160) {
		out.Flags |= 1 // glasses
	}
	// Clothes.
	if p.Occ == OccCommuter || p.Occ == OccRemote && r.Bool(0.3) {
		out.Top = pick(&r, formalTops)
	} else {
		out.Top = pick(&r, casualTops)
	}
	out.Bottom = pick(&r, bottomColors)
	// Name: household family name (flatmates keep their own).
	fam := int(h.family)
	if !h.Couple && p.Age >= 18 && p.Member > 0 && !hasChildOf(members, p) {
		fam = r.IntN(len(familyNames))
	}
	given := givenFemale
	if p.Sex == Male {
		given = givenMale
	}
	out.Name = given[r.IntN(len(given))] + " " + familyNames[fam]
	return out
}

// hasChildOf reports whether adult p shares the home with children (then
// p is a parent or grandparent and shares the family name).
func hasChildOf(members []Person, p *Person) bool {
	for i := range members {
		if members[i].Age < 18 {
			return true
		}
	}
	return false
}

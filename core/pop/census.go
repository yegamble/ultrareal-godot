package pop

import (
	"cmp"
	"math"
	"slices"
	"strconv"

	"ultrareal/core/proto"
	"ultrareal/core/seed"
	"ultrareal/core/settle"
	"ultrareal/core/world"
)

// Census is the resident table of a world: one household per occupied
// dwelling, generated from (seed, building id). It is immutable after
// construction.
type Census struct {
	seed       uint64
	blds       []*settle.Building
	households []Household
	people     []Person
	byID       map[world.EntityID]int32
	byBuilding []int32 // household index per plan building, -1 without a household
	roles      []string
	mixed      bool
	unreached  int // houses without a walkable entrance (left vacant)
}

// newCensus generates the households of occupied homes whose entrance is on
// the walkway graph.
func newCensus(cfg world.Config, plan *settle.Plan, g *Graph, mixed bool) *Census {
	c := &Census{seed: cfg.Seed, blds: plan.Buildings(), byID: map[world.EntityID]int32{}}
	c.roles = make([]string, len(c.blds))
	c.mixed = mixed
	if mixed {
		c.assignRoles(plan, g)
	}
	c.byBuilding = make([]int32, len(c.blds))
	for bi, b := range c.blds {
		c.byBuilding[bi] = -1
		if g.door[bi] < 0 {
			c.unreached++
			c.roles[bi] = vacant
			continue
		}
		if !residential(c.roles[bi]) {
			continue
		}
		specs, couple := genHousehold(cfg.Seed, b, cfg.PopulationDensity)
		hi := int32(len(c.households))
		hr := householdRand(cfg.Seed, b.ID, 1)
		h := Household{ID: seed.ID(cfg.Seed, seed.Characters, int64(b.ID)), Building: int32(bi), First: int32(len(c.people)),
			N: uint8(len(specs)), Couple: couple, Friends: [2]int32{-1, -1}, family: uint16(hr.IntN(len(familyNames)))}
		carer := int8(-1)
		for m, sp := range specs {
			if sp.age >= 18 && (sp.occ == OccHomemaker || sp.occ == OccRemote || sp.occ == OccNotWorking || sp.occ == OccRetired) && carer < 0 {
				carer = int8(m)
			}
		}
		for m, sp := range specs {
			p := Person{ID: seed.ID(cfg.Seed, seed.Characters, int64(b.ID), int64(m)), Household: hi, Member: uint8(m),
				Age: sp.age, Sex: sp.sex, Occ: sp.occ, Carer: -1}
			if sp.age < 5 {
				p.Carer = carer
			}
			personTraits(cfg.Seed, &p)
			c.byID[p.ID] = int32(len(c.people))
			c.people = append(c.people, p)
		}
		c.households = append(c.households, h)
		c.byBuilding[bi] = hi
	}
	// Young children walk at their carer's pace.
	for i := range c.people {
		p := &c.people[i]
		if p.Carer >= 0 {
			p.Speed = c.people[c.households[p.Household].First+int32(p.Carer)].Speed
		}
	}
	// Friends: two of the eight nearest households.
	type cand struct {
		h int32
		d float64
	}
	var cs []cand
	for hi := range c.households {
		h := &c.households[hi]
		o := c.blds[h.Building].Origin
		cs = cs[:0]
		for hj := range c.households {
			if hj == hi {
				continue
			}
			q := c.blds[c.households[hj].Building].Origin
			cs = append(cs, cand{int32(hj), math.Hypot(q[0]-o[0], q[2]-o[2])})
		}
		slices.SortFunc(cs, func(a, b cand) int { return cmp.Or(cmp.Compare(a.d, b.d), cmp.Compare(a.h, b.h)) })
		cs = cs[:min(len(cs), 8)]
		r := householdRand(cfg.Seed, c.blds[h.Building].ID, 2)
		for k := range h.Friends {
			if len(cs) == 0 {
				break
			}
			j := r.IntN(len(cs))
			h.Friends[k] = cs[j].h
			cs = slices.Delete(cs, j, j+1)
		}
	}
	return c
}

// Residents returns the number of residents.
func (c *Census) Residents() int { return len(c.people) }

// Households returns the number of households.
func (c *Census) Households() int { return len(c.households) }

// Person returns resident i (0 <= i < Residents()).
func (c *Census) Person(i int) Person { return c.people[i] }

// Index returns the resident index of id.
func (c *Census) Index(id world.EntityID) (int, bool) {
	i, ok := c.byID[id]
	return int(i), ok
}

// Household returns household i.
func (c *Census) Household(i int) Household { return c.households[i] }

// Identity regenerates the full identity (appearance, name) of resident i.
func (c *Census) Identity(i int) proto.NpcPerson {
	p := &c.people[i]
	h := &c.households[p.Household]
	return identity(c.seed, p, h, c.blds[h.Building].ID, c.people[h.First:h.First+int32(h.N)])
}

// summary is WorldInfo.info_json.population.
type summary struct {
	Residents      int               `json:"residents"`
	Households     int               `json:"households"`
	BuildingRoles  map[string]string `json:"building_roles,omitempty"`
	VacantHouses   int               `json:"vacant_houses"`
	AgeBands       map[string]int    `json:"age_bands"`
	Occupations    map[string]int    `json:"occupations"`
	HouseholdSizes [6]int            `json:"household_sizes"` // index = size
	MaxActive      int               `json:"max_active"`
	Activities     []string          `json:"activities"`
	Purposes       []string          `json:"purposes"`
	OccupationEnum []string          `json:"occupation_names"`
	Portal         *[3]float64       `json:"portal"`
	WalkwayNodes   int               `json:"walkway_nodes"`
	WalkwayEdges   int               `json:"walkway_edges"`
}

func (c *Census) summary(g *Graph, maxActive int) summary {
	s := summary{Residents: len(c.people), Households: len(c.households), BuildingRoles: make(map[string]string),
		AgeBands: map[string]int{"0-4": 0, "5-17": 0, "18-34": 0, "35-64": 0, "65+": 0}, Occupations: map[string]int{},
		MaxActive: maxActive, Activities: ActivityNames, Purposes: PurposeNames, OccupationEnum: OccupationNames,
		WalkwayNodes: g.NodeCount(), WalkwayEdges: g.EdgeCount()}
	for bi, role := range c.roles {
		if role == vacant || role == abandoned {
			s.VacantHouses++
		}
		if role != owner {
			s.BuildingRoles[strconv.FormatUint(uint64(c.blds[bi].ID), 10)] = role
		}
	}
	for _, n := range OccupationNames {
		s.Occupations[n] = 0
	}
	for _, p := range c.people {
		switch {
		case p.Age < 5:
			s.AgeBands["0-4"]++
		case p.Age < 18:
			s.AgeBands["5-17"]++
		case p.Age < 35:
			s.AgeBands["18-34"]++
		case p.Age < 65:
			s.AgeBands["35-64"]++
		default:
			s.AgeBands["65+"]++
		}
		s.Occupations[OccupationNames[p.Occ]]++
	}
	for _, h := range c.households {
		s.HouseholdSizes[min(int(h.N), 5)]++
	}
	if g.portal >= 0 {
		p := [3]float64(g.pos[g.portal])
		s.Portal = &p
	}
	return s
}

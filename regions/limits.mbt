// `crates/sketch/src/profiles.rs`: its tolerances and limits (lengths in mm).

///|
const MERGE_TOL : Double = 1.0e-6

///|
/// How far apart curve ends may be and still join into one corner of a profile.
/// Two ends within it join only when each is the other's unique nearest end, so a
/// third end as near leaves the gap open.
pub const ENDPOINT_JOIN_TOL : Double = MERGE_TOL * 100.0

///|
/// How far apart two curves' pieces must be to search them separately: well past
/// every tolerance the search uses (end joins at `ENDPOINT_JOIN_TOL`, crossings
/// next to an end within `100 * tol` = 1e-3, node merging at `tol`).
const ISLAND_MARGIN : Double = 2.0e-3

///|
/// How far apart the ends of a line and an arc, or of two arcs, may be and still
/// join when each end lies on the other curve. Where a curve meets an arc
/// tangentially, a point held on both by "point on curve" constraints is only fixed
/// to about `sqrt(2 * radius * residual)` along the tangent: the solver's 1e-9 mm
/// residual leaves the two ends up to 2.2e-4 mm apart on a 25 mm arc (#14256). Half
/// of `ISLAND_MARGIN`, so joined curves share an island.
const TANGENT_JOIN_TOL : Double = ISLAND_MARGIN * 0.5

///|
/// How near an end must lie to another curve's line or circle to count as on it for
/// `TANGENT_JOIN_TOL`: well above the solver's residual, well below any visible gap.
const ON_CARRIER_TOL : Double = MERGE_TOL * 0.1

///|
/// How far apart (radians) the tangents of two curves leaving a corner may be and
/// still count as one direction, so that their curvature says which turns first.
/// Curves the solver holds tangent differ by about 1e-7 there.
pub const TANGENT_ANGLE_TOL : Double = 1.0e-6

///|
/// Pieces one group of touching curves may be cut into before its profile search
/// stops.
pub const MAX_PROFILE_EDGES : Int32 = 50000

///|
/// A loop bounded in part by a chorded curve's chords, under this area (mm2) and
/// thinner on average (2 x area / perimeter) than the chords' tolerance, is a
/// sliver of the chord fit, not a region of the drawing (see `trace_faces`).
const SLIVER_AREA : Double = 1.0e-3

///|
const SLIVER_WIDTH : Double = 1.5e-3

///|
/// A lobe of a traced loop (a stretch back to the node it left) thinner on average
/// than this (2 x area / perimeter) has no width the solid can hold: its two sides
/// lie within the kernel's intersection tolerance (2e-5 mm), so a face bounded by
/// the loop has two coincident edges there and the kernel's check refuses it. An
/// imported outline that folds back on itself for a few micrometres leaves such a
/// lobe (#22630).
const LOBE_WIDTH : Double = 2.0e-5

///|
/// Chord tolerance of the polylines free-form curves take part in the profile graph
/// as.
const SAMPLE_TOL : Double = 1.0e-3

///|
/// How far from the polyline's junction the exact curve may be moved to meet it: the
/// chords stray from the curve by up to `SAMPLE_TOL`.
const JUNCTION_TOL : Double = 2.0 * SAMPLE_TOL

///|
/// The chord error of the polylines `Region2Geom::contains` tests a point against:
/// `RegionOutline` samples at the same, so it answers as the region does.
const CONTAINS_TOL : Double = 1.0e-3

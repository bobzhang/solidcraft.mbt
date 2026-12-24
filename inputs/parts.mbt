// The parts features are made of, with the expressions each has. Ported from the types
// that derive `Walk` in `crates/doc/src`: `document.rs`, `frame.rs`, `frame_corners.rs`,
// `frame_plate.rs`, `gusset.rs`, `joint_plate.rs`, `end_cap.rs` and `end_plate.rs`; and
// from the walks written by hand in `walk.rs`. The order is the original's: it says which
// name an input has.

///|
let none : Shape = Object([])

///|
let extent : Shape = Object([
  length("distance", "Distance"),
  may_length("distance2", "Distance 2"),
  may_length("start_offset", "Start offset"),
  may_angle("taper", "Taper angle"),
  may_angle("taper2", "Taper angle 2"),
  may_length("to_offset", "To offset"),
  may_length("to_offset2", "To offset 2"),
  may("to_ref", Geometry),
  may("from_ref", Geometry),
  may("to2_ref", Geometry),
])

///|
let thin_wall : Shape = Object([
  length("thickness", "Thickness"),
  may_length("thickness2", "Thickness 2"),
])

///|
let axis : Shape = Tagged("type", [
  ("sketch_line", none),
  ("sketch_axis", none),
  ("world", none),
  ("line", Object([must("origin", Point)])),
  ("model", Object([must("geo", Geometry)])),
  ("construction", none),
])

///|
let fillet_style : Shape = Tagged("type", [
  ("constant", none),
  ("chord", none),
  ("two_distance", Object([length("distance2", "Distance 2")])),
  ("curvature", none),
  ("variable", Object([length("radius2", "End radius"), empty("mid", Mid)])),
  (
    "spline",
    Object([must("radii", Many("Control radius", "End radius", Length))]),
  ),
])

///|
let hole_kind : Shape = Tagged("type", [
  ("simple", none),
  ("drilled", Object([angle("tip_angle", "Tip angle")])),
  (
    "counterbore",
    Object([
      length("cb_diameter", "Counterbore diameter"),
      length("cb_depth", "Counterbore depth"),
      may_angle("tip_angle", "Tip angle"),
      may_length("bridge", "Bridge layer"),
    ]),
  ),
  (
    "countersink",
    Object([
      length("cs_diameter", "Countersink diameter"),
      angle("cs_angle", "Countersink angle"),
      may_angle("tip_angle", "Tip angle"),
      may_length("head_clearance", "Head clearance"),
    ]),
  ),
])

///|
let hole_seat : Shape = Tagged("type", [
  (
    "counterbore",
    Object([
      length("cb_diameter", "Far counterbore diameter"),
      length("cb_depth", "Far counterbore depth"),
    ]),
  ),
  (
    "countersink",
    Object([
      length("cs_diameter", "Far countersink diameter"),
      angle("cs_angle", "Far countersink angle"),
    ]),
  ),
])

///|
let hole_reference : Shape = Object([
  length("distance", "Reference distance"),
  may("circle", Object([length("x", "Offset X"), length("y", "Offset Y")])),
])

///|
let thread_runout : Shape = Named([
  ("standard", None),
  ("short", None),
  ("length", Some(Object([length("length", "Runout")]))),
])

///|
let thread_limit : Shape = Named([
  ("face", Some(Nothing)),
  ("plane", Some(Plane)),
])

///|
let extend_to : Shape = Named([
  ("plane", Some(Plane)),
  ("face", Some(Nothing)),
  ("body", Some(Nothing)),
  ("bounds", None),
  ("each_other", None),
])

///|
/// Where a rectangular pattern's row ends.
let pattern_end : Shape = Object([
  must("target", Geometry),
  length("offset", "Offset from"),
])

///|
let pattern : Shape = Tagged("type", [
  (
    "rectangular",
    Object([
      number("count1", "Quantity"),
      length("spacing1", "Spacing"),
      may_number("count2", "Quantity 2"),
      may_length("spacing2", "Spacing 2"),
      may("reference1", pattern_end),
      may("reference2", pattern_end),
      may_length("extent1", "Extent"),
      may_length("extent2", "Extent 2"),
      empty("spacing_list1", Many("Spacing list", "Spacing list", Length)),
      empty("spacing_list2", Many("Spacing list 2", "Spacing list 2", Length)),
    ]),
  ),
  (
    "circular",
    Object([
      must("origin", Point),
      number("count", "Quantity"),
      angle("angle", "Total angle"),
      may("axis_ref", Geometry),
    ]),
  ),
  (
    "path",
    Object([
      number("count", "Quantity"),
      length("spacing", "Distance"),
      may_length("start", "Start point"),
      may_number("start_fraction", "Start point (0 to 1)"),
    ]),
  ),
])

///|
let joint_origin : Shape = Object([must("snap", Snap)])

///|
let combine_constraint : Shape = Object([
  must("target", joint_origin),
  must("tool", joint_origin),
  may_length("offset", "Placement offset"),
  may_angle("angle", "Placement angle"),
])

///|
/// One side of an Align.
let align_frame : Shape = Tagged("type", [
  ("origin", Object([must("origin", joint_origin)])),
  ("sketch_point", none),
  ("sketch_curve", none),
])

///|
/// The curves a surface network has one way.
let network_curve : Shape = Object([may_number("strength", "Tangent strength")])

///|
let distances : Shape = Each(["X distance", "Y distance", "Z distance"], Length)

///|
/// A component's move in a captured position.
let captured_move : Shape = Object([
  or("translate", distances, ["0", "0", "0"]),
  may("origin", Point),
  may_angle("angle", "Angle"),
])

///|
let scale_about : Shape = Tagged("type", [
  ("centre", none),
  ("pick", Object([must("at", Geometry)])),
])

///|
let axis_def : Shape = Tagged("type", [
  ("through_face", Object([must("face", Geometry)])),
  ("normal_to_face", Object([must("face", Geometry), must("point", Geometry)])),
  ("two_planes", Object([must("a", Geometry), must("b", Geometry)])),
  ("two_points", Object([must("a", Geometry), must("b", Geometry)])),
  ("edge", Object([must("edge", Geometry)])),
])

///|
/// A point along a path has no expressions but how far along it is, whatever the path is.
let point_def : Shape = Tagged("type", [
  ("at", Object([must("point", Geometry)])),
  ("two_edges", Object([must("a", Geometry), must("b", Geometry)])),
  (
    "three_planes",
    Object([must("a", Geometry), must("b", Geometry), must("c", Geometry)]),
  ),
  ("center", Object([must("of", Geometry)])),
  ("edge_and_plane", Object([must("edge", Geometry), must("plane", Geometry)])),
  ("along_path", Object([number("t", "Distance (0 to 1)")])),
  ("average", Object([must("points", List(Geometry))])),
])

///|
/// A line of a frame, by its feature.
let frame_line : Shape = Closed(["feature", "line"], [])

///|
let gusset_support : Shape = Closed([], [
  must("plane", Plane),
  may("member", frame_line),
])

///|
let plate_joint : Shape = Closed([], [
  must("plane", Plane),
  must(
    "members",
    List(Closed([], [must("member", frame_line), may_length("reach", "Reach")])),
  ),
])

///|
let end_cap_end : Shape = Closed([], [
  must("plane", Plane),
  must("member", frame_line),
])

///|
let end_plate_end : Shape = Closed(["number"], [
  must("plane", Plane),
  must("member", frame_line),
])

///|
/// The labels say bottom where the fields say top: the original turned them round.
let end_plate : Shape = Closed([], [
  length("x0", "X0"),
  length("x1", "X1"),
  length("y0", "Y0"),
  length("y1", "Y1"),
  length("thickness", "Thickness"),
  may_length("hole", "Hole Diameter"),
  may_length("edge_limit", "Hole Edge Limit"),
  must(
    "chamfer",
    Closed([], [
      length("corner", "Corner Chamfer"),
      length("top", "Bottom Chamfer"),
      length("bottom", "Top Chamfer"),
      length("hole_top", "Hole Bottom Chamfer"),
      length("hole_bottom", "Hole Top Chamfer"),
    ]),
  ),
])

///|
let end_plate_hole : Shape = Closed(["vertical"], [
  length("x", "Hole X"),
  length("y", "Hole Y"),
])

///|
let face_plate : Shape = Closed([], [
  must("plate", end_plate),
  length("slot", "Slot"),
])

///|
let mating : Shape = Closed([], [
  may_length("hole", "Hole Diameter"),
  length("slot", "Slot"),
  length("hole_top", "Hole Top Chamfer"),
  length("hole_bottom", "Hole Bottom Chamfer"),
])

///|
let member_profile : Shape = Tagged("source", [
  ("library", Object([must("profile", Profile)])),
  ("sketch", none),
])

///|
let trim_target : Shape = Tagged("type", [
  ("member", none),
  ("plane", Object([must("plane", Plane)])),
  ("point", Object([must("point", Geometry)])),
  ("line", Object([must("line", Geometry)])),
  ("surface", Object([must("surface", Geometry)])),
  ("body", none),
])

///|
let plate_shape : Shape = Tagged("shape", [
  (
    "rectangle",
    Closed(["shape"], [length("width", "Width"), length("height", "Height")]),
  ),
  ("round", Closed(["shape"], [length("diameter", "Diameter")])),
])

///|
let plate_holes : Shape = Tagged("pattern", [
  // With no fields of its own it takes any, as `serde` has it.
  ("none", none),
  (
    "rectangle",
    Closed(["pattern"], [
      length("diameter", "Hole Diameter"),
      length("pitch_x", "Horizontal Pitch"),
      length("pitch_y", "Vertical Pitch"),
    ]),
  ),
  (
    "circle",
    Closed(["pattern", "count"], [
      length("diameter", "Hole Diameter"),
      length("pitch_diameter", "Bolt Circle Diameter"),
      angle("angle", "Bolt Pattern Angle"),
    ]),
  ),
])

///|
/// An edge of a flange with values of its own.
let flange_edge : Shape = Closed(["point"], [
  may_angle("angle", "Edge angle"),
  may_length("height", "Edge height"),
  list("segments", flange_segment),
])

///|
let flange_segment : Shape = Closed(["from", "to", "flip"], [
  may_angle("angle", "Segment angle"),
  may_length("height", "Segment height"),
  may(
    "relief",
    Closed(["shape"], [
      may_length("width", "Segment relief width"),
      may_length("depth", "Segment relief depth"),
    ]),
  ),
])

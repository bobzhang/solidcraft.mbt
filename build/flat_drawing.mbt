// What a drawing of a sheet metal body's flat pattern holds: `FlatDrawing` of
// crates/engine/src/cmd/sheet.rs and `flat_matches_body` of
// crates/doc/src/sheet_surface_convert.rs.

///|
/// What is machined into the sheet and not through it.
pub(all) struct FlatPocket {
  region : @values.Region2
  /// From where to where in the thickness: 0 is the face away from the reader.
  z0 : Double
  z1 : Double
}

///|
/// The flat pattern of a sheet metal body, seen from the sheet's surface.
pub(all) struct FlatDrawing {
  sheet : @sheetmetal.FlatDrawing
  pockets : Array[FlatPocket]
  /// The name of its rule.
  rule : String
  /// How the rule wants angles read: "bend" or "included".
  angle_display : String
  /// Whether the body lies flat already.
  unfolded : Bool
  /// The letters cut into it, each with its counters.
  labels : Array[@values.Region2]
  /// What the body has and nothing above tells of: a drawing without it is not the part.
  left_out : Array[String]
}

///|
/// The flat drawing of the body `name`, or why there is none.
pub fn Model::flat_drawing(
  self : Model,
  name : String,
) -> Result[FlatDrawing, String] {
  try self.run.flat_drawing(self.own_bodies(), name) catch {
    e => Err(e.message())
  } noraise {
    drawing => Ok(drawing)
  }
}

///|
fn Run::flat_drawing(
  self : Run,
  bodies : ArrayView[Body],
  name : String,
) -> FlatDrawing raise Failure {
  guard bodies.iter().find_first(b => b.name == name) is Some(body) else {
    raise Invalid("unknown body `\{name}`")
  }
  guard body.shape.metal is Some(metal) else { raise no_sheet(Some(name)) }
  if body.not_final.get(0) is Some(why) {
    raise NotCovered(
      "the flat pattern of `\{name}`, which is not final: \{why}",
    )
  }
  if metal.altered is Some(feature) {
    raise Invalid(
      "not supported yet: the flat pattern of `\{name}` can't include \{feature}, which changed the body after its sheet metal features, so the flat pattern, DXF and bend table would not match the part; remove or suppress \{feature}, or make that shape with sheet metal features",
    )
  }
  if metal.lost is Some(why) {
    raise NotCovered("the flat pattern of `\{name}`: \{why}")
  }
  if metal.sheet.is_crossed() {
    raise NotCovered(
      "the flat pattern of `\{name}`, a sheet that runs into itself",
    )
  }
  let (sheet, bored) = metal.opened_flat(name)
  let pockets = []
  let left_out = []
  if parsed(() => metal.sheet.is_order_open(sheet)) {
    left_out.push(
      "which of the loose pieces of `\{name}`, as large as each other, comes first: they may lie the other way round",
    )
  }
  if !metal.pockets.is_empty() {
    let mut left = parsed(() => metal.sheet.body(feature="F0")).body
    let mut taken = 0.0
    for i, p in metal.pockets {
      guard boolean_brep(left, p.tool.at(metal.chart(p.panel)).brep, Cut)
        is Some((rest, _)) else {
        raise NotCovered("a pocket that takes a whole sheet")
      }
      // (a bore along a panel shows on no face of the flat)
      if !bored.contains(i) && !(p.turn is Along) {
        taken += weight(left) - weight(rest)
      }
      left = rest
    }
    let t = sheet.thickness
    for f in parsed(() => metal.sheet.floors(left)) {
      taken -= f.volume()
      pockets.push({
        region: f.region,
        z0: if f.far {
          0.0
        } else {
          t - f.depth
        },
        z1: if f.far {
          f.depth
        } else {
          t
        },
      })
    }
    if metal.pockets.any(p => p.turn is Along) {
      left_out.push(
        "the holes drilled along a panel of `\{name}` into its rim, to be drilled after cutting",
      )
    }
    if taken.abs() > 1.0e-6 {
      left_out.push(
        "a countersink or another recess in `\{name}` without a flat floor over all of it",
      )
    }
  }
  {
    sheet,
    pockets,
    rule: metal.rule,
    angle_display: rule_text(
      self.document.sheet_rule(Some(metal.rule)),
      "angle_display",
    ),
    unfolded: metal.sheet.is_unfolded(),
    labels: metal.labels,
    left_out,
  }
}

///|
const MAX_TEXT_CURVES : Int32 = 20_000

///|
const MAX_LABELS : Int32 = 1000

///|
/// The letters `f` cuts, where it is an extruded cut from a sketch with text: the sketch's plane
/// and the regions of the cut that are letters, with their counters (`cut_letters` of
/// crates/doc/src/eval_more.rs).
fn Run::cut_letters(
  self : Run,
  f : Feature,
) -> (@values.Plane, Array[@values.Region2])? {
  guard f.kind == "extrude" && f.text("operation", "new_body") == "cut" else {
    return None
  }
  if f.fields.get("extent") is Some(Object(extent)) &&
    (field(extent, "taper") is Some(_) || field(extent, "taper2") is Some(_)) {
    return None
  }
  let ss = self.profile_sketch(f) catch { _ => return None }
  let text = []
  for i, c in ss.sketch.curves {
    if c.link is Some(id) && ss.link(id) is Some(link) && link.kind == "text" {
      text.append(ss.sketch.exact_pieces(i))
    }
  }
  if text.is_empty() || text.length() > MAX_TEXT_CURVES {
    return None
  }
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let regions = @regions.merge_regions(
    select_profiles(ss, Pick::read(Some(picked), 0), []),
  ) catch {
    _ => return None
  }
  let boxes = text.map(c => @profile.Seg2Geom::bounds(c))
  let letters = []
  for r in regions {
    if letters.length() >= MAX_LABELS {
      break
    }
    let b = @profile.Region2Geom::bounds(r)
    let near = []
    for i, c in text {
      let a = boxes[i]
      if a.min.x - 0.01 <= b.max.x &&
        b.min.x <= a.max.x + 0.01 &&
        a.min.y - 0.01 <= b.max.y &&
        b.min.y <= a.max.y + 0.01 {
        near.push(c)
      }
    }
    if loop_lies_on(r.outer, near) {
      letters.push(r)
    }
  }
  if letters.is_empty() {
    None
  } else {
    Some((ss.plane, letters))
  }
}

///|
/// Whether every piece of `l` lies on one of `curves`, its ends and its middle.
fn loop_lies_on(l : @values.Loop2, curves : Array[@values.Seg2]) -> Bool {
  let near = (p : @values.Vec2) => {
    curves.any(c => @profile.Seg2Geom::distance_to(c, p) <= 1.0e-4)
  }
  !l.segs.is_empty() &&
  l.segs.all(g => {
    near(@profile.Seg2Geom::start(g)) &&
    near(@profile.Seg2Geom::mid(g)) &&
    near(@profile.Seg2Geom::end(g))
  })
}

///|
/// The axes of the bends of the sheet metal body `name` as it is folded, in the body's own frame,
/// or why they can't be told.
pub fn Model::bend_axes(
  self : Model,
  name : String,
) -> Result[Array[@sheetmetal.BendAxis], String] {
  guard self.own_bodies().iter().find_first(b => b.name == name)
    is Some({ shape: { metal: Some(metal), .. }, .. }) else {
    return Err(no_sheet(Some(name)).message())
  }
  Ok(metal.sheet.bend_axes()) catch {
    e => Err(metal_failure(e).message())
  }
}

///|
/// What made the bends and the cut-outs of the flat pattern of the sheet metal body `name`.
pub fn Model::flat_makers(
  self : Model,
  name : String,
) -> Result[@sheetmetal.FlatMakers, String] {
  guard self.own_bodies().iter().find_first(b => b.name == name)
    is Some({ shape: { metal: Some(metal), .. }, .. }) else {
    return Err(no_sheet(Some(name)).message())
  }
  Ok(metal.sheet.flat_makers()) catch {
    e => Err(metal_failure(e).message())
  }
}

///|
/// The openings the cones of this sheet's countersinks leave in the face they narrow to, each its
/// pocket's number, its panel, its centre in the panel's chart and its radius: wider than the bore
/// where a countersink is deeper than the sheet.
fn Metal::cone_openings(
  self : Metal,
  name : String,
) -> Array[(Int32, Int32, @values.Vec2, Double)] raise Failure {
  let t = self.sheet.rule().thickness
  let out = []
  // Every cone in a panel: the way it narrows, its centre, and its radius at the wider face.
  let cones : Array[(Int32, Bool, @values.Vec2, Double)] = []
  for i, p in self.pockets {
    for face in p.tool.brep.faces {
      guard face.surface is Cone(frame~, radius_at_origin~, half_angle~) else {
        continue
      }
      let axis = frame.x_axis.cross(frame.y_axis)
      if axis.z.abs() < 1.0 - 1.0e-12 {
        continue
      }
      let slope = @det.tan(half_angle) * (if axis.z > 0.0 { 1.0 } else { -1.0 })
      let radius = (z : Double) => {
        radius_at_origin + (z - frame.origin.z) * slope
      }
      let up = slope < 0.0
      let narrow = if up { t } else { 0.0 }
      let mut low = @double.infinity
      let mut high = @double.neg_infinity
      for l in face.loops {
        guard l is Edges(edges~) else { continue }
        for e in edges {
          let ends = p.tool.brep.edges[e.edge].vertices
          for v in [ends.0, ends.1] {
            let z = p.tool.brep.vertices[v].point.z
            low = fmin(low, z)
            high = fmax(high, z)
          }
        }
      }
      let center = @values.vec2(frame.origin.x, frame.origin.y)
      let wide = radius(if up { fmax(low, 0.0) } else { fmin(high, t) })
      for other in cones {
        let (panel, way, at, r) = other
        if panel == p.panel && way != up && at.dist(center) < r + wide {
          raise NotCovered(
            "the flat pattern of `\{name}`, countersunk from both sides at one place",
          )
        }
      }
      cones.push((p.panel, up, center, wide))
      if low <= narrow + 1.0e-9 &&
        high >= narrow - 1.0e-9 &&
        radius(narrow) > 1.0e-9 {
        out.push((i, p.panel, center, radius(narrow)))
      }
    }
  }
  out
}

///|
/// The flat pattern of this sheet with what its pockets open from face to face cut out of it: the
/// cones of countersinks, and the bores that touch a bend's start or an edge, which the sheet itself
/// doesn't keep. Also the numbers of the pockets that are such bores.
fn Metal::opened_flat(
  self : Metal,
  name : String,
) -> (@sheetmetal.FlatDrawing, Array[Int32]) raise Failure {
  let closed = parsed(() => self.sheet.flat_drawing())
  if self.pockets.is_empty() {
    return (closed, [])
  }
  let t = closed.thickness
  let area = (d : @sheetmetal.FlatDrawing) => {
    d.regions
    .iter()
    .fold(init=0.0, (sum, r) => sum + @profile.Region2Geom::area(r))
  }
  let cones = self.cone_openings(name)
  let openings = cones.map(o => (o.1, o.2, o.3))
  let bored = []
  let whole = parsed(() => self.sheet.body(feature="F0")).body
  for i, p in self.pockets {
    if p.turn is Along {
      continue
    }
    let tool = p.tool.brep
    let depths = tool.vertices.map(v => v.point.z)
    if cones.iter().any(o => o.0 == i) ||
      !depths.any(z => z <= 1.0e-9) ||
      !depths.any(z => z >= t - 1.0e-9) {
      continue
    }
    let chart = self.chart(p.panel)
    guard boolean_brep(whole, p.tool.at(chart).brep, Intersect)
      is Some((chip, _)) &&
      chart.inverse() is Some(back) else {
      continue
    }
    let depths = chip.vertices.map(v => back.point(v.point).z)
    if !depths.any(z => z <= 1.0e-9) || !depths.any(z => z >= t - 1.0e-9) {
      continue
    }
    // It goes through. A plain bore takes as much as its circle takes of the flat.
    let bores = tool.faces.filter_map(f => {
      match f.surface {
        Cylinder(frame~, radius~) =>
          if frame.x_axis.cross(frame.y_axis).z.abs() >= 1.0 - 1.0e-12 {
            Some((@values.vec2(frame.origin.x, frame.origin.y), radius))
          } else {
            None
          }
        _ => None
      }
    })
    if bores.get(0) is Some((center, radius)) &&
      bores.all(b => {
        b.0.dist(center) <= 1.0e-9 && (b.1 - radius).abs() <= 1.0e-9
      }) {
      let one = [(p.panel, center, radius)]
      let cut = parsed(() => self.sheet.opened(closed, one))
      let taken = (area(closed) - area(cut)) * t
      if (taken - weight(chip)).abs() <= 1.0e-9 * weight(whole) {
        openings.push(one[0])
        bored.push(i)
        continue
      }
    }
    raise NotCovered(
      "the flat pattern of `\{name}`: a cut through it that its outline hasn't, as one that just touches a bend or an edge",
    )
  }
  (parsed(() => self.sheet.opened(closed, openings)), bored)
}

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
  let sheet = parsed(() => metal.sheet.flat_drawing())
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
    for p in metal.pockets {
      guard boolean_brep(left, p.tool.at(metal.chart(p.panel)).brep, Cut)
        is Some((rest, _)) else {
        raise NotCovered("a pocket that takes a whole sheet")
      }
      taken += weight(left) - weight(rest)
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

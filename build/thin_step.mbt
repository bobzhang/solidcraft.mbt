// Thin extrudes: walls along sketch curves instead of the profiles. Ported from `ThinWall` of
// `crates/doc/src/document.rs`; `thin_distances`, `thin_curves`, `thin_wall_paths`,
// `thin_regions_closed` and `drafted_closed_wall` of `crates/doc/src/eval.rs`; `ThinWallRoles` of
// `crates/doc/src/lineage.rs`; and `find_offset` of `crates/doc/src/config_certificates.rs`.

///|
/// A thin extrude's wall, worked out.
priv struct ThinWall {
  /// The curves it follows.
  curves : Array[String]
  /// How far it reaches inside and outside of them.
  inside : Double
  outside : Double
  regions : Array[@values.Region2]
  /// Which regions are the wall of one closed chain.
  closed : Array[Bool]
  /// The free-form pieces of its outline, each with the curve it is an offset of and its side,
  /// true for the left.
  owners : Array[(@values.Seg2, Int32, Bool)]
}

///|
fn Run::thin_wall(
  self : Run,
  fields : Map[String, Json],
  ss : Solved,
  pick : Pick,
  notes : Array[String],
) -> ThinWall raise Failure {
  guard fields.get("curves") is Some(curves) && texts(curves) is Some(curves) else {
    raise Invalid("damaged design: a thin wall has no list of curves")
  }
  if curves.is_empty() || curves.length() > 1000 {
    raise Invalid("a thin extrude needs 1…1000 sketch curves")
  }
  guard expression_in(fields, "thickness") is Some(thickness) else {
    raise Invalid("damaged design: a thin wall has no `thickness`")
  }
  let t = self.document.val(thickness, Length)
  let (inside, outside) = match field(fields, "side") {
    None | Some(String("center")) => (t / 2.0, t / 2.0)
    Some(String("inside")) => (t, 0.0)
    Some(String("outside")) => (0.0, t)
    Some(String("two_sides")) => {
      guard expression_in(fields, "thickness2") is Some(e) else {
        raise Invalid("a two-sided thin wall needs `thickness2`")
      }
      (t, self.document.val(e, Length))
    }
    Some(other) =>
      raise Invalid("damaged design: `side` is \{other.stringify()}")
  }
  if !(inside >= 0.0 && outside >= 0.0 && inside + outside > 0.0) {
    raise Invalid("the wall thickness must be positive")
  }
  let drawn = () => {
    curves.map(id => {
      guard ss.sketch.curve_index(id) is Some(i) else {
        raise Failure::Unknown("curve `\{id}` of \{ss.name}")
      }
      drawn_pieces(ss.sketch, i)
    })
  }
  let paths = if is_on(fields, "outline") {
    // The pieces of the curves that bound the picked areas.
    let paths = []
    for r in @regions.merge_regions(select_profiles(ss, pick, notes)) {
      for l in r.loops() {
        paths.push(l.segs)
      }
    }
    paths
  } else {
    drawn()
  }
  let made = @thin.thin_wall_regions(paths, inside, outside) catch {
    Invalid(why) => raise Failure::Invalid("thin wall: invalid value: \{why}")
    _ => raise Failure::NotCovered("a thin wall along so many curves")
  }
  let owners = []
  if is_on(fields, "whole_curves") {
    let curves = drawn()
    for m in made {
      for o in @thin.offset_owners(curves, m.region, inside, outside) {
        if o.1 is Some((k, left)) {
          owners.push((o.0, k, left))
        }
      }
    }
  }
  {
    curves,
    inside,
    outside,
    regions: made.map(m => m.region),
    closed: made.map(m => m.closed),
    owners,
  }
}

///|
/// The curve a free-form piece of the outline runs beside, and its side.
fn ThinWall::offset_of(self : ThinWall, piece : @values.Seg2) -> (Int32, Bool)? {
  let back = piece.reversed()
  for o in self.owners {
    if o.0 == piece || o.0 == back {
      return Some((o.1, o.2))
    }
  }
  None
}

///|
/// What a side of the wall is called that lies on no curve: `wall:<curve>:<side>` for each curve
/// it runs beside or whose end it closes.
fn ThinWall::roles(
  self : ThinWall,
  curves : SketchCurves,
  piece : @values.Seg2,
) -> Array[String] {
  let found = curves.find_offset(piece, self)
  if found.is_empty() &&
    self.offset_of(piece) is Some((k, left)) &&
    self.curves.get(k) is Some(id) {
    found.push("wall:\{id}:\{if left { "left" } else { "right" }}")
  }
  found
}

///|
/// The curves of the wall a piece of its outline is an offset of.
fn SketchCurves::find_offset(
  self : SketchCurves,
  piece : @values.Seg2,
  wall : ThinWall,
) -> Array[String] {
  let wanted = (offset : Double, scale : Double) => {
    let tolerance = 1.0e-7 * fmax(scale, 1.0)
    offset.abs() > tolerance &&
    (
      (wall.inside - offset.abs()).abs() <= tolerance ||
      (wall.outside - offset.abs()).abs() <= tolerance
    )
  }
  let tau = @values.TAU
  let roles = []
  for curve in self.segments {
    let (id, _, originals) = curve
    if !wall.curves.contains(id) {
      continue
    }
    let mut side : String? = None
    for original in originals {
      match (original, piece) {
        (Line(a~, b~), Line(a=c, b=d)) => {
          let direction = b - a
          let length = direction.len()
          let scale = fmax(length, (d - c).len())
          if length <= 1.0e-12 {
            continue
          }
          let left_c = direction.cross(c - a) / length
          let left_d = direction.cross(d - a) / length
          if (left_c - left_d).abs() > 1.0e-9 * fmax(scale, 1.0) ||
            !wanted(left_c, scale) {
            continue
          }
          let tc = (c - a).dot(direction) / direction.len2()
          let td = (d - a).dot(direction) / direction.len2()
          if fmax(fmin(tc, td), 0.0) < fmin(fmax(tc, td), 1.0) - 1.0e-9 {
            side = Some(if left_c > 0.0 { "left" } else { "right" })
          }
        }
        (
          Arc(center=oc, radius=or, start=os, sweep=ow),
          Arc(center=gc, radius=gr, start=gs, sweep=gw),
        ) => {
          let scale = fmax(or, gr)
          if oc.dist(gc) > 1.0e-9 * fmax(scale, 1.0) ||
            !wanted(gr - or, scale) ||
            ow == 0.0 ||
            gw == 0.0 {
            continue
          }
          // Drawn counter-clockwise, the curve's left is towards its centre.
          let left = if ow > 0.0 { gr < or } else { gr > or }
          let within = (start : Double, sweep : Double, angle : Double) => {
            let low = if sweep >= 0.0 { start } else { start + sweep }
            rem_euclid(angle - low, tau) <= sweep.abs() + 1.0e-9
          }
          if within(os, ow, gs) ||
            within(os, ow, gs + gw) ||
            within(os, ow, gs + gw / 2.0) ||
            within(gs, gw, os) ||
            within(gs, gw, os + ow / 2.0) ||
            ow.abs() >= tau - 1.0e-9 ||
            gw.abs() >= tau - 1.0e-9 {
            side = Some(if left { "left" } else { "right" })
          }
        }
        _ => ()
      }
      if side is Some(_) {
        break
      }
    }
    if side is None {
      side = wall.closed_end(originals, piece)
    }
    if side is Some(side) {
      roles.push("wall:\{id}:\{side}")
    }
  }
  roles
}

///|
/// Which end of a curve a piece of the outline closes: a straight cut across it, through its end
/// point.
fn ThinWall::closed_end(
  self : ThinWall,
  originals : Array[@values.Seg2],
  piece : @values.Seg2,
) -> String? {
  guard piece is Line(a=c, b=d) else { return None }
  let width = (d - c).len()
  if width <= 1.0e-12 ||
    (width - (self.inside + self.outside)).abs() > 1.0e-7 * fmax(width, 1.0) {
    return None
  }
  let across = (d - c).scale(1.0 / width)
  let closes = (point : @values.Vec2, tangent : @values.Vec2) => {
    let along = (point - c).dot(across)
    tangent.dot(across).abs() <= 1.0e-7 &&
    across.cross(point - c).abs() <= 1.0e-7 * fmax(width, 1.0) &&
    along >= -1.0e-7 &&
    along <= width + 1.0e-7
  }
  for original in originals {
    if closes(original.start(), @geom.seg_start_tangent(original)) {
      return Some("start")
    }
    if closes(original.end(), @geom.seg_end_tangent(original)) {
      return Some("end")
    }
  }
  None
}

///|
/// How far past each end the inner side of a tapered closed wall is built before it is cut out,
/// as a share of the extrude's length (of 1 mm for a shorter one).
const CLOSED_WALL_PAST : Double = 1.0e-3

///|
/// The two parts of a tapered wall of one closed chain, both leaning the way the outline does, so
/// the wall is as thick at the end as at the start: the outline, and the inner side to be cut
/// out of it (`drafted_closed_wall`).
fn closed_wall(
  ss : Solved,
  region : @values.Region2,
  interval : Interval,
  thin : ThinWall,
) -> (Tool, Tool) raise Failure {
  guard region.holes is [hole] else {
    raise NotCovered("a tapered thin wall like this")
  }
  let past = CLOSED_WALL_PAST * fmax(interval.hi - interval.lo, 1.0)
  // The inner side's caps lie outside the wall: they name nothing.
  let inner = {
    ..interval,
    lo: interval.lo - past,
    hi: interval.hi + past,
    caps: ("", ""),
    cap_synonyms: ([], []),
  }
  (
    extruded(ss, { outer: region.outer, holes: [], }, interval, thin~),
    extruded(ss, { outer: hole, holes: [], }, inner, thin~),
  )
}

// Not a port (see error.mbt): the operations. The original's are
// solidcore-ops/src/boolean.rs over solidcore-kernel/src/boolean; this engine is new, and
// is written to give the same faces, edges and vertices.

///|
/// What a boolean gives: the body, `None` when no material is left, and where each of its
/// faces comes from.
#derive(@debug.Debug)
pub(all) struct Result {
  body : @brep.Brep?
  origins : Array[Origin]
  /// What the original may make of these bodies instead, when it is known to differ.
  note : String?
}

///|
/// The union, difference (`a` without `b`) or intersection of two solids. Parts that don't
/// touch are lumps of one body; `lumps` tells them apart.
pub fn boolean(
  a : @brep.Brep,
  b : @brep.Brep,
  op : Op,
) -> Result raise BooleanError {
  let eps = dmax(dmax(a.tolerance, b.tolerance), 2.0e-5)
  if !(eps <= 1.0e-2) {
    raise BadOperand("its tolerance is too coarse to work with")
  }
  if eps > 2.0e-5 {
    return within(a, b, op, eps)
  }
  // two faces a hair apart are one up to a hundred-thousandth, as in the original, and a step
  // from there on; where that is too fine for these bodies, their own tolerance
  let fine = within(a, b, op, FINE) catch { _ => return within(a, b, op, eps) }
  // corners are one within the bodies' own tolerance all the same: an edge shorter than that
  // is there for a step's sake or not at all
  guard fine.body is Some(x) && has_crumb(x, eps) else { return fine }
  let plain = within(a, b, op, eps) catch { _ => return fine }
  if plain.body is Some(y) && y.faces.length() == x.faces.length() {
    plain
  } else {
    fine
  }
}

///|
/// Whether an edge between two vertices is no longer than `eps`.
fn has_crumb(b : @brep.Brep, eps : Double) -> Bool {
  for e in b.edges {
    let (i, j) = e.vertices
    guard i != j &&
      b.vertices.get(i) is Some(v) &&
      b.vertices.get(j) is Some(w) &&
      v.point.dist(w.point) < eps else {
      continue
    }
    let (t0, t1) = e.interval
    let c = Written::{
      curve: e.curve,
      nurbs: e.nurbs,
      interval: e.interval,
      tolerance: e.tolerance,
    }.read() catch {
      _ => continue
    }
    if c.at(0.5 * (t0 + t1)).dist(v.point) < eps {
      return true
    }
  }
  false
}

///|
/// How far apart two faces may be and still be one.
const FINE : Double = 1.0e-5

///|
fn within(
  a : @brep.Brep,
  b : @brep.Brep,
  op : Op,
  eps : Double,
) -> Result raise BooleanError {
  let near = []
  let e = try attempt(a, b, op, eps, near) catch {
    e => e
  } noraise {
    r => return r
  }
  if e is Ambiguous(_) && !near.is_empty() {
    // points that one crossing can't tell apart made two vertices: with one for each such
    // pair, half way, from the start
    for _ in 0..<4 {
      let known = near.length()
      return attempt(a, b, op, eps, near) catch {
        _ => if near.length() == known { break } else { continue }
      }
    }
  }
  if e is BadOperand(_) {
    raise e
  }
  // a body whose own edges touch between their ends: with a corner there
  attempt(a, b, op, eps, [], own=true) catch {
    _ => raise e
  }
}

///|
/// The operation, with vertices at the points `near` from the start; adds to them the points
/// half way between vertices that a crossing can't tell apart.
fn attempt(
  a : @brep.Brep,
  b : @brep.Brep,
  op : Op,
  eps : Double,
  near : Array[@values.Vec3],
  own~ : Bool = false,
) -> Result raise BooleanError {
  let work = Work::new(eps, a.faces.length(), near~)
  for p in near {
    work.vertex(p) |> ignore
  }
  work.read(a, 0)
  work.read(b, 1)
  if own && !work.cut_own_touches() {
    raise Failed("no edges of one body touch")
  }
  work.cut_edges()
  work.mark_touches()
  work.cut_elbows()
  work.cut_leans()
  work.run_seams_on()
  work.share_cuts()
  work.make_pieces()
  let same = work.cut_faces()
  let parts = work.cut_up()
  work.classify(parts, same)
  let sheets = work.keep(parts, op)
  if sheets.is_empty() {
    return { body: None, origins: [], note: work.warning(parts, same, op), }
  }
  let center = work.boxes[0].center()
  let (volume, _) = work.measure(sheets, center)
  let (sheets, touched) = work.merge_faces(work.imprint(sheets))
  work.merge_edges(sheets, touched, op)
  let hulls = work.hulls(sheets)
  if !sheets.iter().any(s => work.faces[s.face].srf is Other(_)) {
    work.check_volume(
      volume,
      hulls.iter().fold(init=0.0, (sum, h) => sum + h.volume),
      sheets,
    )
  }
  let top = work.nest(hulls)
  let (body, origins) = work.emit(hulls, top, op)
  { body: Some(body), origins, note: work.warning(parts, same, op), }
}

///|
/// What the original may make of these bodies instead, when it is known to differ.
fn Work::warning(
  self : Work,
  parts : Array[Part],
  same : Array[(Int32, Int32, Bool)],
  op : Op,
) -> String? {
  if op is Union && self.rests_on_stretch(parts) {
    Some(
      "a flat stretch of a curved wall lies on a flat face; SolidCraft may refuse this join or keep the bodies apart",
    )
  } else if op is Union && self.hangs_by_a_hair(parts) {
    Some(
      "these bodies only just touch, a few millionths of a millimetre deep; whether SolidCraft joins them or keeps them apart can differ",
    )
  } else if !(op is Union) &&
    parts.iter().any(p => p.side is Inside) &&
    self.hangs_by_a_hair(parts) {
    Some(
      "these bodies dip into each other by only a few millionths of a millimetre; SolidCraft may count that as a touch",
    )
  } else if self.nearly_one(same) {
    Some(
      "two round walls here differ by less than the tolerance of \{self.eps} mm and count as one",
    )
  } else if self.nearly_touches() {
    Some(
      "two faces here are off touching by less than the tolerance of \{self.eps} mm and count as touching",
    )
  } else {
    None
  }
}

///|
/// A solid's volume and area, from its edges by quadrature. Raises `NotCovered` for faces
/// other than planes, cylinders, cones, spheres and the walls of extruded splines.
pub fn measure(b : @brep.Brep) -> (Double, Double) raise BooleanError {
  let work = Work::new(dmax(b.tolerance, 2.0e-5), b.faces.length())
  work.read(b, 0)
  for f in work.faces {
    if f.srf is Other(name) {
      raise NotCovered("the measure of a \{name} face")
    }
  }
  work.make_pieces()
  let sheets = work.faces.mapi((i, f) => {
    (
      {
        face: i,
        members: [i],
        forward: f.out,
        loops: work.boundary(f),
        whole: true,
      } : Sheet)
  })
  work.measure(sheets, work.boxes[0].center(), exact=true)
}

///|
/// Which of the points lie in the solid's material. A point within the tolerance of the
/// boundary raises `Ambiguous`.
pub fn contains(
  b : @brep.Brep,
  points : ArrayView[@values.Vec3],
) -> Array[Bool] raise BooleanError {
  let work = Work::new(dmax(b.tolerance, 2.0e-5), b.faces.length())
  work.read(b, 0)
  points.map(p => work.holds(0, p))
}

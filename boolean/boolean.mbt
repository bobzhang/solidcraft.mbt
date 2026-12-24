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
  let near = []
  attempt(a, b, op, eps, near) catch {
    Ambiguous(_) as e if !near.is_empty() => {
      // points that one crossing can't tell apart made two vertices: with one for each such
      // pair, half way, from the start
      for _ in 0..<4 {
        let known = near.length()
        return attempt(a, b, op, eps, near) catch {
          _ => if near.length() == known { break } else { continue }
        }
      }
      raise e
    }
    e => raise e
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
) -> Result raise BooleanError {
  let work = Work::new(eps, a.faces.length(), near~)
  for p in near {
    work.vertex(p) |> ignore
  }
  work.read(a, 0)
  work.read(b, 1)
  work.cut_edges()
  work.mark_touches()
  work.cut_elbows()
  work.run_seams_on()
  work.make_pieces()
  let same = work.cut_faces()
  let parts = work.cut_up()
  work.classify(parts, same)
  let sheets = work.keep(parts, op)
  if sheets.is_empty() {
    return { body: None, origins: [], }
  }
  let center = work.boxes[0].center()
  let (volume, _) = work.measure(sheets, center)
  let (sheets, touched) = work.merge_faces(work.imprint(sheets))
  work.merge_edges(sheets, touched)
  let hulls = work.hulls(sheets)
  if !sheets.iter().any(s => work.faces[s.face].srf is Other(_)) {
    work.check_volume(
      volume,
      hulls.iter().fold(init=0.0, (sum, h) => sum + h.volume),
      sheets,
    )
  }
  let top = work.nest(hulls)
  let (body, origins) = work.emit(hulls, top)
  { body: Some(body), origins, }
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

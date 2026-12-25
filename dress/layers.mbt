// New in this port, not ported: rounds of valleys that end where a flat face beside them meets a
// wall that goes on past it, as at the top of an arm on a post whose foot is a cone. The
// original's blend executives (solidcore-blend) carry the flat face on over the round and stop it
// there; here the body is cut in two along that plane, the round made on the part it is on, with
// three faces at its end, and the other part put back.

///|
/// The body with the valleys `cuts`, all on one side of a flat face at an end where four faces
/// meet, rounded by `blend` on that side alone.
fn blend_in_layer(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a valley that doesn't end at a flat face")
  let draft = Draft::hollow(body)
  let corners = draft.corners()
  let mut top : Int32? = None
  for c in cuts {
    guard c.2 is Round(_) && draft.convex(c.1) == Some(false) else {
      raise no()
    }
    let e = at(draft.edges, c.1)
    let (a, b) = draft.edge_faces(c.1)
    for v in [e.ends.0, e.ends.1] {
      let here = at(corners, v)
      if here.length() == 3 {
        continue
      }
      guard here.length() == 4 else { raise no() }
      let flat : Array[Int32] = []
      for h in here {
        if h.0 != a && h.0 != b && at(draft.faces, h.0).surface is Plane(..) {
          flat.push(h.0)
        }
      }
      guard flat is [f] && (top is None || top == Some(f)) else { raise no() }
      // not where SolidCraft stops it at the wall instead
      let others : Array[Int32] = []
      for h in here {
        if h.0 != a && h.0 != b && !others.contains(h.0) {
          others.push(h.0)
        }
      }
      let stop = Some(draft.valley_stop(c.1, v, others)) catch { _ => None }
      guard stop is None || (stop is Some((_, _, side)) && side == f) else {
        raise no()
      }
      top = Some(f)
    }
  }
  guard top is Some(top) else { raise no() }
  blend_behind(body, cuts, warning, draft, top, blend)
}

///|
/// The body with `cuts`, all of them behind the plane of the flat face `top`, blended by `blend`
/// as if the body ended in that plane, and what is beyond it put back.
fn blend_behind(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  draft : Draft,
  top : Int32,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a blend that doesn't end at a flat face")
  let (o, n) = draft.flat_face(top)
  for c in cuts {
    guard (at(draft.edges, c.1).middle() - o).dot(n) < -1.0e-6 else {
      raise no()
    }
  }
  let (low, high) = parts_at(body, draft, top)
  blend_on_part(cuts, warning, draft, low, high, blend)
}

///|
/// The parts of the body behind and beyond the plane of its flat face `top`.
fn parts_at(
  body : @brep.Brep,
  draft : Draft,
  top : Int32,
) -> ((@brep.Brep, Array[ToolFace]), (@brep.Brep, Array[ToolFace])) raise DressError {
  let (o, n) = draft.flat_face(top)
  let mut size = 0.0
  for v in draft.vertices {
    size = fmax(size, (v.point - o).len())
  }
  // (a wall may bulge past the corners)
  let size = 4.0 * (size + 1.0)
  let all : Array[ToolFace] = Array::makei(body.faces.length(), i => Carried(i))
  let low = cut_behind(body, all, { point: o, normal: n, face: top, }, o, size)
  let high = cut_behind(
    body,
    all,
    { point: o, normal: -n, face: top, },
    o,
    size,
  )
  (low, high)
}

///|
/// `cuts` blended by `blend` on the part `low` of the body alone, the part `high` put back; each
/// with what its faces are to the body.
fn blend_on_part(
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  draft : Draft,
  low : (@brep.Brep, Array[ToolFace]),
  high : (@brep.Brep, Array[ToolFace]),
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a part of a body that a blend runs out of")
  let (low, low_faces) = low
  let (high, high_faces) = high
  let named = (kinds : Array[ToolFace], i : Int32) => {
    match at(kinds, i) {
      Carried(f) | Wall(f) => Operand(f)
      _ => raise too_large()
    }
  }
  let now = Draft::hollow(low)
  let here : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    let middle = at(draft.edges, c.1).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if (e.middle() - middle).len() < 1.0e-9 {
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise no() }
    here.push((c.0, edge, c.2))
  }
  let made = blend(low, here)
  let (whole, from) = combined(made.body, high, Union)
  let faces = from.map(list => {
    match list {
      [(0, i), ..] =>
        match at(made.faces, i) {
          Operand(k) => named(low_faces, k)
          Blend(edge~, pick~) => {
            guard place_of(here, h => h.1 == edge) is Some(k) else {
              raise Broken("a blend without its edge")
            }
            Blend(edge=cuts[k].1, pick~)
          }
          _ => raise no()
        }
      [(1, i), ..] => named(high_faces, i)
      _ => raise Broken("a face of no origin")
    }
  })
  let after = Draft::of(whole)
  let (v, _) = after.measure()
  let (v0, _) = Draft::of(made.body).measure()
  // (there may be several apart)
  let (v1, _) = measure(high)
  guard (v - v0 - v1).abs() <= 1.0e-9 * v else { raise no() }
  after.check_joined()
  whole.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: whole, faces, warning, }
}

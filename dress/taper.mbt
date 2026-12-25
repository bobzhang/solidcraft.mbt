// Ported from crates/kernel-solidcore/src/blend_variable.rs: `taper`, `extension_fits` and
// `end_room`, for an edge with the same room all along, whose round is then one of a constant
// radius. The warning is that of crates/doc/src/eval.rs.

///|
/// `extension_fits`: the segment from `p`, on the border of the flat face `f`, to `q` crosses or
/// touches no border after `p`, and `q` is inside.
fn Draft::extension_fits(
  self : Draft,
  f : Int32,
  p : @values.Vec3,
  q : @values.Vec3,
  tol : Double,
) -> Bool raise DressError {
  let tol = fmax(tol, 4.0e-6)
  let (_, n) = self.flat_face(f)
  let len = (q - p).len()
  guard len.is_finite() && len > tol else { return false }
  let x = unit_of(q - p)
  let y = n.cross(x)
  let mut inside = false
  for l in at(self.faces, f).loops {
    for u in l {
      let e = at(self.edges, u.edge)
      guard e.curve is Line(..) else {
        raise NotCovered("a taper beside a face with a curved edge")
      }
      let a = at(self.vertices, e.ends.0).point - p
      let b = at(self.vertices, e.ends.1).point - p
      let (ax, ay, bx, by) = (a.dot(x), a.dot(y), b.dot(x), b.dot(y))
      if (
          ay.abs() <= tol &&
          by.abs() <= tol &&
          fmax(ax, bx) > tol &&
          fmin(ax, bx) <= len + tol
        ) ||
        (ax > tol && ax <= len + tol && ay.abs() <= tol) ||
        (bx > tol && bx <= len + tol && by.abs() <= tol) {
        return false
      }
      let ay = if ay.abs() <= tol { 0.0 } else { ay }
      let by = if by.abs() <= tol { 0.0 } else { by }
      if (ay > 0.0) != (by > 0.0) {
        let hit = ax - ay * (bx - ax) / (by - ay)
        if hit > tol && hit <= len + tol {
          return false
        }
        if hit > len {
          inside = !inside
        }
      }
    }
  }
  inside
}

///|
/// `fillet`, and where the round of one edge would open a cavity of the body, the round tapered to
/// the room beside the edge (`fit: "taper"`), nine tenths of it, where that is the same all along.
pub fn fillet_tapered(
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Dressed raise DressError {
  let why = try
    fillet(body, picks, radius, face_names~, allow_nearest~, tangent_chain~)
  catch {
    e if e.is_hidden() && body.shells.length() > 1 => e
    e => raise e
  } noraise {
    d => return d
  }
  let draft = Draft::hollow(body)
  let (edges, _) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let edges = if tangent_chain { chain_of(draft, edges) } else { edges }
  guard edges is [(pick, edge)] && at(draft.edges, edge).curve is Line(..) else {
    raise why
  }
  let s = strip_of(draft, pick, edge, Round(1.0), None)
  // `back` for a radius of 1, on either face
  let back = s.back.0
  let (p0, p1) = {
    let e = at(draft.edges, edge)
    (at(draft.vertices, e.ends.0).point, at(draft.vertices, e.ends.1).point)
  }
  let d = unit_of(p1 - p0)
  let sides = [(s.faces.0, s.into.0), (s.faces.1, s.into.1)]
  // `end_room`: only sides square to the edge
  let end_room = (v : Int32, out : @values.Vec3) => {
    let mut room = @double.infinity
    for side in sides {
      let mut found = false
      for l in at(draft.faces, side.0).loops {
        for q in l {
          let e = at(draft.edges, q.edge)
          if q.edge == edge || found || (e.ends.0 != v && e.ends.1 != v) {
            continue
          }
          found = true
          let other = if e.ends.0 == v { e.ends.1 } else { e.ends.0 }
          let leaves = at(draft.vertices, other).point -
            at(draft.vertices, v).point
          guard e.curve is Line(..) && unit_of(leaves).dot(out).abs() <= 1.0e-9 else {
            raise NotCovered("a taper at an edge whose ends aren't square")
          }
          room = fmin(room, leaves.dot(side.1) / back)
        }
      }
      guard found else { raise Broken("an edge without its neighbours") }
    }
    room
  }
  let share = 0.9
  let e = at(draft.edges, edge)
  let radii = [fmin(share * end_room(e.ends.0, -d), radius)]
  // the bounds of the body, for its size
  let mut lo = p0
  let mut hi = p0
  for v in draft.vertices {
    let p = v.point
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let tol = fmax((hi - lo).len() * 1.0e-7, 1.0e-9)
  let fits = (u : Double, r : Double) => {
    let p = p0 + (p1 - p0).scale(u)
    sides[:].all(side => {
      draft.extension_fits(side.0, p, p + side.1.scale(back * r), tol)
    })
  }
  // the control radii, at the averages of three knots in turn
  let spans = 8
  let knot = (i : Int32) => {
    fmin(fmax((i - 3).to_double() / spans.to_double(), 0.0), 1.0)
  }
  for j in 1..<(spans + 2) {
    let u = (knot(j + 1) + knot(j + 2) + knot(j + 3)) / 3.0
    let cap = radius / share
    let room = if fits(u, cap) {
      cap
    } else {
      let mut lo = 0.0
      let mut hi = cap
      while hi - lo > tol {
        let mid = (lo + hi) / 2.0
        if fits(u, mid) {
          lo = mid
        } else {
          hi = mid
        }
      }
      lo
    }
    radii.push(share * room)
  }
  radii.push(fmin(share * end_room(e.ends.1, d), radius))
  let mut least = @double.infinity
  let mut most = 0.0
  for r in radii {
    least = fmin(least, r)
    most = fmax(most, r)
  }
  guard least > 1.0e-6 && most - least <= 2.0e-5 else {
    raise NotCovered("a round that tapers along its edge")
  }
  let low = fmin(at(radii, 0), at(radii, radii.length() - 1))
  let made = fillet(
    body,
    picks,
    at(radii, spans / 2),
    face_names~,
    allow_nearest~,
    tangent_chain~,
  )
  let note = "the radius tapers to the room on 1 of 1 edges, down to \{trimmed_mm(low)} mm"
  let warning = if made.warning == "" {
    note
  } else {
    made.warning + "; " + note
  }
  { ..made, warning, }
}

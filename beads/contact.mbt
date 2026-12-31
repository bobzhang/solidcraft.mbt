// Where two parts meet, or nearly do, along a straight run: an edge of one on a flat face of the
// other in an open corner, or an edge of each side by side with the faces beside them flush.

///|
/// What a contact is.
#derive(Eq)
priv enum Kind {
  InsideCorner
  Flush
}

///|
/// A place between two parts where a weld can run.
priv struct Contact {
  kind : Kind
  /// (part, face), the part 0 or 1. In a corner the face the edge lies against, then the one
  /// rising from the edge; flush faces the first part's first.
  faces : ((Int32, Int32), (Int32, Int32))
  /// (part, edge): the edge lying on the other part; the first part's of two flush ones.
  edge : (Int32, Int32)
  /// The two ends of the run.
  run : (Vec3, Vec3)
  /// The gap at the two ends; negative where the parts overlap.
  gap : (Double, Double)
  /// Off the run into the open space, of length 1.
  air : Vec3
}

///|
/// A flat face's plane: a point of it and its normal out of the part.
priv struct FacePlane {
  point : Vec3
  normal : Vec3
}

///|
fn FacePlane::height(self : FacePlane, p : Vec3) -> Double {
  dot(self.normal, p - self.point)
}

///|
fn FacePlane::foot(self : FacePlane, p : Vec3) -> Vec3 {
  p - self.normal.scale(self.height(p))
}

///|
/// A straight edge between two flat faces, and the way into each from its middle.
priv struct SideEdge {
  edge : Int32
  ends : (Vec3, Vec3)
  faces : Array[(Int32, FacePlane)]
  inward : Array[Vec3]
}

///|
fn between(a : Vec3, b : Vec3, t : Double) -> Vec3 {
  a + (b - a).scale(t)
}

///|
/// How finely two parts are compared.
fn fineness(parts : Array[Part]) -> Double {
  let mut most = 0.0
  for part in parts {
    let size = @tess.body_size(part.brep)
    most = most.max((size * 1.0e-7).max(1.0e-9) * 10.0)
  }
  most
}

///|
fn Part::plane(self : Part, face : Int32) -> FacePlane? raise Refusal {
  if !self.flat(face) {
    return None
  }
  for e in self.edges() {
    if e.0.contains(face) && !e.1.is_empty() {
      return Some({ point: e.1[0], normal: self.normal(face, e.1[0]), })
    }
  }
  None
}

///|
/// The straight edges of a part with two flat faces beside them.
fn Part::side_edges(self : Part, tol : Double) -> Array[SideEdge] raise Refusal {
  let out = []
  for i, e in self.edges() {
    let one = self.brep.edges[i]
    guard e.0 is [f0, f1] && one.uses.length() == 2 else { continue }
    if one.vertices.0 == one.vertices.1 {
      continue
    }
    let ends = (
      self.brep.vertices[one.vertices.0].point,
      self.brep.vertices[one.vertices.1].point,
    )
    if length(ends.1 - ends.0) <= tol ||
      !e.1.iter().all(p => length(p - on_segment(p, ends.0, ends.1)) <= tol) {
      continue
    }
    guard self.plane(f0) is Some(p0) && self.plane(f1) is Some(p1) else {
      continue
    }
    let mid = between(ends.0, ends.1, 0.5)
    guard unit(ends.1 - ends.0) is Some(along) else { continue }
    let into = []
    for f in [(f0, p0), (f1, p1)] {
      guard unit(cross(f.1.normal, along)) is Some(side) else { continue }
      // the side of the edge its face lies on
      let step = (0.01 * length(ends.1 - ends.0)).min(1.0e-3).max(tol)
      let on = (d : Vec3) => {
        self.distances(mid + d.scale(step))[f.0] <= step * 0.1
      }
      if on(side) {
        into.push(side)
      } else if on(-side) {
        into.push(-side)
      }
    }
    if into.length() == 2 {
      out.push({ edge: i, ends, faces: [(f0, p0), (f1, p1)], inward: into, })
    }
  }
  out
}

///|
/// Where the foot of a line on a flat face lies on the face, as shares of the line.
fn Part::runs_on(
  self : Part,
  face : Int32,
  plane : FacePlane,
  ends : (Vec3, Vec3),
  tol : Double,
) -> Array[(Double, Double)] raise Refusal {
  let (a, z) = (plane.foot(ends.0), plane.foot(ends.1))
  let whole = length(z - a)
  guard unit(z - a) is Some(dir) &&
    unit(cross(plane.normal, z - a)) is Some(across) else {
    return []
  }
  let cuts = [0.0, 1.0]
  for i, e in self.edges() {
    if !e.0.contains(face) {
      continue
    }
    let points = self.rim(i)
    for k in 0..<(points.length() - 1) {
      let (p, q) = (points[k], points[k + 1])
      let (u, v) = (dot(across, p - a), dot(across, q - a))
      if (u > 0.0 && v > 0.0) || (u < 0.0 && v < 0.0) || u == v {
        continue
      }
      let t = dot(dir, between(p, q, u / (u - v)) - a) / whole
      if t > 0.0 && t < 1.0 {
        cuts.push(t)
      }
    }
  }
  cuts.sort()
  let runs : Array[(Double, Double)] = []
  for k in 0..<(cuts.length() - 1) {
    let (t0, t1) = (cuts[k], cuts[k + 1])
    if (t1 - t0) * whole <= tol {
      continue
    }
    let mid = between(a, z, 0.5 * (t0 + t1))
    if self.distances(mid)[face] > tol {
      continue
    }
    match runs.last() {
      Some(last) if (t0 - last.1) * whole <= tol =>
        runs[runs.length() - 1] = (last.0, t1)
      _ => runs.push((t0, t1))
    }
  }
  runs
}

///|
/// The edges of `sides`, of part `x`, that lie on flat faces of the other part in an open corner.
fn edges_on_faces(
  sides : Array[SideEdge],
  x : Int32,
  other : Part,
  reach : Double,
  tol : Double,
) -> Array[Contact] raise Refusal {
  let planes = []
  for f in 0..<other.brep.faces.length() {
    if other.plane(f) is Some(p) {
      planes.push((f, p))
    }
  }
  let out = []
  for side in sides {
    for one in planes {
      let (f, plane) = one
      let n = plane.normal
      // the face beside the edge that faces the other part's most lies against it
      let c = if dot(side.faces[0].1.normal, n) <=
        dot(side.faces[1].1.normal, n) {
        0
      } else {
        1
      }
      let (nc, nr) = (side.faces[c].1.normal, side.faces[1 - c].1.normal)
      if dot(nc, n) >= 0.0 || dot(nr, n) <= dot(nc, n) {
        continue
      }
      let (h0, h1) = (plane.height(side.ends.0), plane.height(side.ends.1))
      if (h0 > reach && h1 > reach) || (h0 < -reach && h1 < -reach) {
        continue
      }
      let (rise, into) = (side.inward[1 - c], side.inward[c])
      if dot(rise, nc) >= 0.0 || dot(rise, n) <= 0.0 {
        continue
      }
      for t in other.runs_on(f, plane, side.ends, tol) {
        let run = (
          between(side.ends.0, side.ends.1, t.0),
          between(side.ends.0, side.ends.1, t.1),
        )
        let gap = (plane.height(run.0), plane.height(run.1))
        if gap.0.abs() > reach || gap.1.abs() > reach {
          continue
        }
        guard unit(into - n.scale(dot(into, n))) is Some(away) &&
          unit(rise - away) is Some(air) else {
          continue
        }
        // the face goes on past the edge
        let probe = plane.foot(between(run.0, run.1, 0.5)) -
          away.scale(10.0 * tol)
        if other.distances(probe)[f] > tol {
          continue
        }
        out.push({
          kind: InsideCorner,
          faces: ((1 - x, f), (x, side.faces[1 - c].0)),
          edge: (x, side.edge),
          run,
          gap,
          air,
        })
      }
    }
  }
  out
}

///|
/// The cosine of half a degree: faces turned less are parallel.
const COS_FLUSH = 0.9999619230641713

///|
/// The stretch of `a` that `b` shares, seen from `a`: `a`'s face `i` and `b`'s face `j` across
/// from each other and the other two flush.
fn side_by_side(
  a : SideEdge,
  b : SideEdge,
  i : Int32,
  j : Int32,
  reach : Double,
  tol : Double,
) -> ((Vec3, Vec3), (Double, Double), Vec3)? {
  let (p0, p1) = a.ends
  let whole = length(p1 - p0)
  guard unit(p1 - p0) is Some(dir) else { return None }
  let (q0, q1) = b.ends
  let (s0, s1) = (dot(dir, q0 - p0), dot(dir, q1 - p0))
  if (s1 - s0).abs() <= tol {
    return None
  }
  let (lo, hi) = (s0.min(s1).max(0.0), s0.max(s1).min(whole))
  if hi - lo <= tol {
    return None
  }
  let on_b = (s : Double) => between(q0, q1, (s - s0) / (s1 - s0))
  let on_a = (s : Double) => p0 + dir.scale(s)
  let (fa, ta) = (a.faces[i].1, a.faces[1 - i].1)
  let (fb, tb) = (b.faces[j].1, b.faces[1 - j].1)
  if dot(fa.normal, fb.normal) >= 0.0 || dot(ta.normal, tb.normal) < COS_FLUSH {
    return None
  }
  for s in [lo, hi] {
    if length(on_b(s) - on_a(s)) > reach ||
      ta.height(on_b(s)).abs() > tol ||
      fa.height(on_b(s)).abs() > reach {
      return None
    }
  }
  Some(
    (
      (on_a(lo), on_a(hi)),
      (fa.height(on_b(lo)), fa.height(on_b(hi))),
      ta.normal,
    ),
  )
}

///|
/// What of a run this part leaves open beside it, with the gap at the ends.
fn Part::leaves_open(
  self : Part,
  run : (Vec3, Vec3),
  gap : (Double, Double),
  air : Vec3,
  tol : Double,
) -> Array[((Vec3, Vec3), (Double, Double))] raise Refusal {
  let (p0, p1) = run
  let whole = length(p1 - p0)
  guard unit(p1 - p0) is Some(dir) && unit(air) is Some(air) else { return [] }
  let cuts = [0.0, 1.0]
  for hit in self.hits(p0, dir) {
    let t = hit.distance / whole
    if t > 0.0 && t < 1.0 {
      cuts.push(t)
    }
  }
  cuts.sort()
  let taken = (p : Vec3) => {
    if self.distance(p, 1.0) <= ZONE {
      None
    } else {
      Some(self.inside(p))
    }
  }
  let out : Array[(Double, Double)] = []
  let mut joined = false
  for k in 0..<(cuts.length() - 1) {
    let (t0, t1) = (cuts[k], cuts[k + 1])
    if t1 <= t0 {
      continue
    }
    let mid = between(p0, p1, 0.5 * (t0 + t1))
    let open = match taken(mid) {
      Some(material) => !material
      None => taken(mid + air.scale(2.0 * ZONE)) is Some(false)
    }
    if !open {
      joined = false
      continue
    }
    if joined && out.last() is Some(last) {
      out[out.length() - 1] = (last.0, t1)
    } else {
      out.push((t0, t1))
    }
    joined = true
  }
  let at = (t : Double) => gap.0 + (gap.1 - gap.0) * t
  out
  .filter(t => (t.1 - t.0) * whole > tol)
  .map(t => ((between(p0, p1, t.0), between(p0, p1, t.1)), (at(t.0), at(t.1))))
}

///|
/// What of a corner's run both parts leave open, looked for `reach` off its two faces.
fn open_corner(
  parts : Array[Part],
  c : Contact,
  reach : Double,
  tol : Double,
) -> Array[Contact] raise Refusal {
  let sine = (of : (Int32, Int32)) => {
    parts[of.0].plane(of.1).map(p => dot(c.air, p.normal).abs())
  }
  guard sine(c.faces.0) is Some(base) &&
    sine(c.faces.1) is Some(rising) &&
    base > 1.0e-9 &&
    rising > 1.0e-9 &&
    reach > tol else {
    return [c]
  }
  let overlap = (-c.gap.0.min(c.gap.1)).max(0.0)
  let by = c.air.scale(((reach + overlap) / base).max(reach / rising))
  let mut pieces = [((c.run.0 + by, c.run.1 + by), c.gap)]
  for part in parts {
    let kept = []
    for piece in pieces {
      kept.append(part.leaves_open(piece.0, piece.1, c.air, tol))
    }
    pieces = kept
  }
  pieces.map(p => { ..c, run: (p.0.0 - by, p.0.1 - by), gap: p.1, })
}

///|
/// Every straight run where two parts meet within `reach`: corners first, the first part's edges
/// before the second's, then flush edges.
fn contacts(a : Part, b : Part, reach : Double) -> Array[Contact] raise Refusal {
  let parts = [a, b]
  let tol = fineness(parts)
  let sides = (a.side_edges(tol), b.side_edges(tol))
  let corners : Array[Contact] = []
  for
    found in [
      edges_on_faces(sides.0, 0, b, reach, tol),
      edges_on_faces(sides.1, 1, a, reach, tol),
    ] {
    for c in found {
      // the same two faces found from the other part's edge
      if !corners.iter().any(k => k.faces == (c.faces.1, c.faces.0)) {
        corners.push(c)
      }
    }
  }
  let out = []
  for c in corners {
    out.append(open_corner(parts, c, reach, tol))
  }
  for sa in sides.0 {
    for sb in sides.1 {
      for i in 0..<2 {
        for j in 0..<2 {
          if side_by_side(sa, sb, i, j, reach, tol) is Some((run, gap, air)) &&
            side_by_side(sb, sa, j, i, reach, tol) is Some(_) {
            out.push({
              kind: Flush,
              faces: ((0, sa.faces[1 - i].0), (1, sb.faces[1 - j].0)),
              edge: (0, sa.edge),
              run,
              gap,
              air,
            })
          }
        }
      }
    }
  }
  out
}

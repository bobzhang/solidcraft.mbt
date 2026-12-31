// Whether a Form's body runs through itself where it meets another: the solids that come of it would
// be wrong. After `find_non_adjacent_crossing` of
// `solidcore/crates/solidcore-kernel/src/query/self_intersection.rs`, with triangles instead of
// curves of intersection.

///|
/// How far a triangle may be from its face, mm, and how far one has to reach through another.
const CROSSING_CHORD : Double = 0.02

///|
const CROSSING_DEPTH : Double = 0.06

///|
/// The most pairs of triangles that are looked at.
const CROSSING_PAIRS : Int32 = 4000000

///|
/// A box along the axes, by its lowest and its highest corner.
priv struct Box {
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
fn Box::apart(self : Box, other : Box) -> Bool {
  self.hi.x < other.lo.x ||
  other.hi.x < self.lo.x ||
  self.hi.y < other.lo.y ||
  other.hi.y < self.lo.y ||
  self.hi.z < other.lo.z ||
  other.hi.z < self.lo.z
}

///|
fn box_of(points : Array[@values.Vec3]) -> Box {
  let mut lo = points[0]
  let mut hi = points[0]
  for p in points {
    lo = @values.vec3(
      @cmp.minimum(lo.x, p.x),
      @cmp.minimum(lo.y, p.y),
      @cmp.minimum(lo.z, p.z),
    )
    hi = @values.vec3(
      @cmp.maximum(hi.x, p.x),
      @cmp.maximum(hi.y, p.y),
      @cmp.maximum(hi.z, p.z),
    )
  }
  { lo, hi, }
}

///|
/// A triangle of face `face`, with its normal and its box.
priv struct Facet {
  face : Int32
  corners : Array[@values.Vec3]
  normal : @values.Vec3
  bounds : Box
}

///|
/// Two faces of `body` that share no edge and cross, and where, as far as that is in one of the boxes
/// `near` (each by its lowest and its highest corner), or anywhere. A crossing less than 0.06 mm deep
/// is not seen.
pub fn crossing(
  body : @brep.Brep,
  near? : Array[(@values.Vec3, @values.Vec3)],
) -> (Int32, Int32, @values.Vec3)? {
  let near = near.map(l => l.map(b => ({ lo: b.0, hi: b.1, } : Box)))
  let mesh = @tess.tessellate(
    body,
    Tolerance(@mesh.MeshTolerance::chord(CROSSING_CHORD)),
  ) catch {
    _ => return None
  }
  let facets : Array[Facet] = []
  for i, t in mesh.triangles {
    let corners = [
      mesh.positions[t.0],
      mesh.positions[t.1],
      mesh.positions[t.2],
    ]
    let bounds = box_of(corners)
    if near is Some(near) && near.all(b => b.apart(bounds)) {
      continue
    }
    let n = (corners[1] - corners[0]).cross(corners[2] - corners[0])
    guard n.normalized() is Some(normal) else { continue }
    facets.push({ face: mesh.face_of_triangle[i], corners, normal, bounds, })
  }
  let joined : Set[(Int32, Int32)] = Set([])
  for edge in body.edges {
    if edge.uses is [a, b] {
      joined.insert((a.face, b.face))
      joined.insert((b.face, a.face))
    }
  }
  facets.sort_by((a, b) => a.bounds.lo.x.compare(b.bounds.lo.x))
  let mut looked = 0
  for i in 0..<facets.length() {
    let a = facets[i]
    for j = i + 1
        j < facets.length() && facets[j].bounds.lo.x <= a.bounds.hi.x
        j = j + 1 {
      let b = facets[j]
      if a.face == b.face || a.bounds.apart(b.bounds) {
        continue
      }
      looked += 1
      if looked > CROSSING_PAIRS {
        return None
      }
      if joined.contains((a.face, b.face)) ||
        a.normal.dot(b.normal).abs() > 0.98 {
        continue
      }
      let at = match a.pierces(b) {
        None => b.pierces(a)
        at => at
      }
      if at is Some(at) {
        return if a.face < b.face {
          Some((a.face, b.face, at))
        } else {
          Some((b.face, a.face, at))
        }
      }
    }
  }
  None
}

///|
/// The sentence for a closed Form that crosses itself.
pub fn crossing_note(body : @brep.Brep) -> String? {
  if body.regions.length() < 2 {
    return None
  }
  match crossing(body) {
    Some((a, b, at)) =>
      Some(
        "the Form crosses itself: its faces \{a} and \{b} cross near (\{thousandths(at.x)}, \{thousandths(at.y)}, \{thousandths(at.z)}), so its volume is not that of one simple solid",
      )
    None => None
  }
}

///|
fn thousandths(x : Double) -> String {
  ((x * 1000.0).round() / 1000.0).to_string()
}

///|
/// Where a side of the triangle goes through the inside of `other`, and well out of it on both ends.
fn Facet::pierces(self : Facet, other : Facet) -> @values.Vec3? {
  let c = other.corners
  let heights = self.corners.map(p => (p - c[0]).dot(other.normal))
  for i in 0..<3 {
    let (h, k) = (heights[i], heights[(i + 1) % 3])
    if h * k >= 0.0 || h.abs() < CROSSING_DEPTH || k.abs() < CROSSING_DEPTH {
      continue
    }
    let (p, q) = (self.corners[i], self.corners[(i + 1) % 3])
    let at = p + (q - p).scale(h / (h - k))
    let inside = (0)
      .until(3)
      .all(n => {
        let (s, e) = (c[n], c[(n + 1) % 3])
        (e - s).cross(at - s).dot(other.normal) > 0.0
      })
    if inside {
      return Some(at)
    }
  }
  None
}

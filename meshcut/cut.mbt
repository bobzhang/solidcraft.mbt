// Where a plane crosses a mesh, as the lines, arcs and circles its solid would show there. Ported
// from `section_with_faces` and what it calls in `crates/doc/src/project.rs`.

///|
/// How far two neighbouring triangles may turn and still be one round surface: a coarse round
/// turns by up to about 35 degrees, a chamfer by 45.
const SMOOTH_TURN : Double = 40.0

///|
/// How far a mesh written for CAD strays from its part, as a share of its size.
const STRAY : Double = 2.0e-4

///|
/// A mesh that is cut, by one plane or many.
struct Cutter {
  points : Array[Vec3]
  triangles : Array[(Int32, Int32, Int32)]
  shades : Array[(Vec3, Vec3, Vec3)]
  /// The place of each point on a grid of a ten millionth of the size: points of one place are one.
  keys : Array[(Int64, Int64, Int64)]
  spots : Array[Int32]
  size : Double
}

///|
pub fn Cutter::new(body : @trimesh.Body) -> Cutter {
  let (low, high) = body.bounds()
  let size = fmax(high.dist(low), 1.0e-9)
  let q = size * 1.0e-7
  let at = (x : Double) => (x / q).round().to_int64()
  let keys = body.points.map(p => (at(p.x), at(p.y), at(p.z)))
  let known : Map[(Int64, Int64, Int64), Int32] = Map([])
  let spots = keys.map(k => {
    match known.get(k) {
      Some(i) => i
      None => {
        let i = known.length()
        known[k] = i
        i
      }
    }
  })
  {
    points: body.points,
    triangles: body.triangles,
    shades: body.shades,
    keys,
    spots,
    size,
  }
}

///|
/// The direction of a surface at a corner: none known yet, one, or several.
priv enum Way {
  Unknown
  One(Vec3)
  Several
}

///|
fn Way::with_(self : Way, n : Vec3) -> Way {
  match self {
    Unknown => One(n)
    One(o) => if o.dot(n) < 1.0 - 1.0e-6 { Several } else { self }
    Several => self
  }
}

///|
fn Way::only(self : Way) -> Vec3? {
  if self is One(n) {
    Some(n)
  } else {
    None
  }
}

///|
/// The segments where the plane crosses the triangles, the crossings that lie on the surface
/// itself, and the furthest that the surface strays from a crossed side.
fn Cutter::segments(
  self : Cutter,
  plane : Plane,
) -> (Array[(Vec2, Vec2)], Array[Vec2], Double) {
  let size = self.size
  let heights = self.points.map(p => plane.height(p))
  // A corner on the plane is on one side for every triangle there: below it where the mesh lies on
  // or above the plane, else above.
  let snap = size * 1.0e-9
  let mut zero_above = false
  for t in self.triangles {
    if heights[t.0] < -snap || heights[t.1] < -snap || heights[t.2] < -snap {
      zero_above = true
      break
    }
  }
  let above = heights.map(h => {
    if h.abs() <= snap {
      zero_above
    } else {
      h > 0.0
    }
  })
  let ends = Array::make(self.points.length(), false)
  let crossed = []
  for i, t in self.triangles {
    if above[t.0] != above[t.1] || above[t.1] != above[t.2] {
      crossed.push(i)
      for k in [t.0, t.1, t.2] {
        ends[self.spots[k]] = true
      }
    }
  }
  if crossed.is_empty() {
    return ([], [], 0.0)
  }
  let around = []
  for i, t in self.triangles {
    if ends[self.spots[t.0]] || ends[self.spots[t.1]] || ends[self.spots[t.2]] {
      around.push(i)
    }
  }
  // Triangles without shading are flat each: the surface they stand for turns from one to the next
  // where they do by little, and its directions are theirs, by their angles at each corner.
  let flat = self.shades.is_empty()
  let smoothed = if flat { self.smoothed(around) } else { None }
  let normals : Array[(Vec3?, Vec3?, Vec3?)] = around.mapi((n, i) => {
    match smoothed {
      Some(all) => {
        let s = all[n]
        (s.0.normalized(), s.1.normalized(), s.2.normalized())
      }
      None => {
        let (a, b, c) = self.triangles[i]
        let own = (self.points[b] - self.points[a])
          .cross(self.points[c] - self.points[a])
          .normalized()
          .unwrap_or({ x: 0.0, y: 0.0, z: 1.0, })
        if flat {
          (Some(own), Some(own), Some(own))
        } else {
          let one = (v : Vec3) => {
            let v = v.normalized().unwrap_or(own)
            let d = v.dot(own)
            if d > 0.0 {
              Some(v)
            } else if d < 0.0 {
              Some(-v)
            } else {
              Some(own)
            }
          }
          let s = self.shades[i]
          (one(s.0), one(s.1), one(s.2))
        }
      }
    }
  })
  // The surface's direction at each corner, and at the ends of each side by the triangles beside it:
  // a corner on the rim of a round has none of its own.
  let ways : Map[Int32, Way] = Map([])
  let side_ways : Map[(Int32, Int32), (Way, Way)] = Map([])
  for n, i in around {
    let t = self.triangles[i]
    let ids : FixedArray[Int32] = [
      self.spots[t.0],
      self.spots[t.1],
      self.spots[t.2],
    ]
    let own : FixedArray[Vec3?] = [normals[n].0, normals[n].1, normals[n].2]
    for k in 0..<3 {
      if own[k] is Some(v) {
        ways[ids[k]] = ways.get_or_default(ids[k], Unknown).with_(v)
      }
      if smoothed is Some(_) {
        let j = (k + 1) % 3
        if (own[k], own[j]) is (Some(a), Some(b)) {
          let back = ids[j] < ids[k]
          let side = if back { (ids[j], ids[k]) } else { (ids[k], ids[j]) }
          let (first, second) = if back { (b, a) } else { (a, b) }
          let old = side_ways.get_or_default(side, (Unknown, Unknown))
          side_ways[side] = (old.0.with_(first), old.1.with_(second))
        }
      }
    }
  }
  let exact = []
  let mut sag = 0.0
  let crossing = (i : Int32, j : Int32) => {
    if above[i] == above[j] {
      return None
    }
    // The same way round for both triangles of a side.
    let (i, j) = if self.keys[i].compare(self.keys[j]) <= 0 {
      (i, j)
    } else {
      (j, i)
    }
    let (a, b) = (self.points[i], self.points[j])
    let (ha, hb) = (heights[i], heights[j])
    for end in [(a, ha), (b, hb)] {
      if end.1.abs() <= snap {
        exact.push(plane.to_local(end.0))
        return Some(end.0)
      }
    }
    let straight = a.lerp(b, ha / (ha - hb))
    let (si, sj) = (self.spots[i], self.spots[j])
    let side = if si < sj { (si, sj) } else { (sj, si) }
    let (na, nb) = match side_ways.get(side) {
      Some((x, y)) =>
        if si < sj {
          (x.only(), y.only())
        } else {
          (y.only(), x.only())
        }
      None =>
        (ways.get(si).bind(w => w.only()), ways.get(sj).bind(w => w.only()))
    }
    // Along a ruling the side lies on the surface.
    if (na, nb) is (Some(x), Some(y)) && x.dot(y) > 1.0 - 1.0e-12 {
      exact.push(plane.to_local(straight))
      return Some(straight)
    }
    // Else the surface runs over the side as a cubic, as long as an arc with these directions.
    let d = b - a
    let l = match (na, nb) {
      (Some(x), Some(y)) => {
        let half = 0.5 * @det.acos(fmax(fmin(x.dot(y), 1.0), -1.0))
        if half > 1.0e-9 {
          d.len() * half / @det.sin(half)
        } else {
          d.len()
        }
      }
      _ => d.len()
    }
    let tangent = (n : Vec3?) => {
      match n {
        Some(n) =>
          match (d - n.scale(d.dot(n))).normalized() {
            Some(t) => t.scale(l)
            None => d
          }
        None => d
      }
    }
    let (ta, tb) = (tangent(na), tangent(nb))
    let on = (t : Double) => {
      let (t2, t3) = (t * t, t * t * t)
      a.scale(2.0 * t3 - 3.0 * t2 + 1.0) +
      ta.scale(t3 - 2.0 * t2 + t) +
      b.scale(-2.0 * t3 + 3.0 * t2) +
      tb.scale(t3 - t2)
    }
    // Further off than a mesh made for CAD strays it is a guess: a scan's noise, say.
    let bow = on(0.5).dist(a.lerp(b, 0.5))
    if flat && bow > size * STRAY {
      return Some(straight)
    }
    sag = fmax(sag, bow)
    let mut lo = 0.0
    let mut hi = 1.0
    for _ in 0..<60 {
      let mid = 0.5 * (lo + hi)
      if (plane.height(on(mid)) > 0.0) == (ha > 0.0) {
        lo = mid
      } else {
        hi = mid
      }
    }
    Some(on(0.5 * (lo + hi)))
  }
  let segments = []
  for i in crossed {
    let t = self.triangles[i]
    let found = []
    // In this order as SolidCraft shows a mesh: of crossings that are almost one point the first
    // counts.
    for side in [(t.2, t.0), (t.0, t.1), (t.1, t.2)] {
      if crossing(side.0, side.1) is Some(p) {
        found.push(p)
      }
    }
    if found is [a, b] {
      let (a, b) = (plane.to_local(a), plane.to_local(b))
      if a.dist(b) > size * 1.0e-9 {
        segments.push((a, b))
      }
    }
  }
  (segments, exact, sag)
}

///|
/// The directions of the surface at the corners of these triangles, which are all there are around
/// the corners that are asked about.
fn Cutter::smoothed(
  self : Cutter,
  around : Array[Int32],
) -> Array[(Vec3, Vec3, Vec3)]? {
  let points = []
  let triangles = []
  for i in around {
    let t = self.triangles[i]
    let base = points.length().reinterpret_as_uint()
    points.push(self.points[t.0])
    points.push(self.points[t.1])
    points.push(self.points[t.2])
    triangles.push((base, base + 1, base + 2))
  }
  Some(
    @mesh.Mesh::new(positions=points, triangles~).crease_corner_normals(
      degrees(SMOOTH_TURN),
    ),
  ) catch {
    _ => None
  }
}

///|
/// The curves where the plane crosses the mesh; none where it only touches it.
pub fn Cutter::section(self : Cutter, plane : Plane) -> Array[Curve] {
  let size = self.size
  let flat = self.shades.is_empty()
  let (segments, exact, sag) = self.segments(plane)
  let refined = (v : Array[Curve]) => refine_rounds(v, exact, size)
  let loose = refined(fit_segments(segments, size, false, size * 2.0e-3, flat))
  // Curves that follow the section closely are taken when they aren't more than the loose ones: as
  // closely as the mesh follows its part.
  let near = if flat {
    fmax(fmin(sag, size * STRAY), size * 1.0e-5)
  } else {
    size * 1.0e-5
  }
  let close = refined(fit_segments(segments, size, true, near, flat))
  // Fewer curves can still be wrong, as one arc over short walls beside a small round: a crossing
  // off all of them shows it.
  let strays = (v : Array[Curve]) => {
    exact.iter().any(p => !v.iter().any(g => g.distance(p) <= size * 1.0e-4))
  }
  let checkable = exact.length().to_int64() * close.length().to_int64() <=
    4_000_000L
  let (fitted, within) = if close.length() <= loose.length() ||
    (checkable && strays(loose) && !strays(close)) {
    (close, near)
  } else {
    (loose, size * 2.0e-3)
  }
  if flat {
    stitch_ends(join_rounds_nearest(fitted, within), 3.0 * within)
  } else {
    join_rounds(fitted, size * 1.0e-5)
  }
}

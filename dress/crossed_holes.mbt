// New in this port, not ported: holes that cut into each other. Each is turned about an axis of
// its own, and what is left of its faces and of its circles still says what it was whole.

///|
/// What is left of one wall of a hole: its two ends, the upper first, as far from the axis and as
/// far out along it, and its faces.
priv struct WallLeft {
  mut top : (Double, Double)
  mut low : (Double, Double)
  /// The cone's slope, or 0, and how wide it is at the height of the holes' mouths.
  shape : (Double, Double)
  faces : Array[Int32]
}

///|
/// The holes that together make up the pocket `faces`, sunk in the flat face `first` and perhaps
/// coming out of `other`, all square to that; or None where it isn't made of such.
fn Draft::crossed_holes(
  self : Draft,
  faces : Array[Int32],
  first : Int32,
  other : Int32?,
) -> Array[TurnedHole]? raise DressError {
  let (o, out) = self.flat_face(first)
  let slack = 1.0e-8
  let height = (p : @values.Vec3) => (p - o).dot(out)
  let floor = match other {
    Some(f) => {
      let (p, n) = self.flat_face(f)
      guard (n + out).len() < 1.0e-9 else { return None }
      Some(height(p))
    }
    None => None
  }
  let steps : Array[(Int32, Double)] = []
  let axes : Array[(@values.Vec3, Array[WallLeft])] = []
  for f in faces {
    let face = at(self.faces, f)
    let (center, axis, shape) = match face.surface {
      Plane(..) => {
        let (p, n) = self.flat_face(f)
        guard (n - out).len() < 1.0e-9 else { return None }
        steps.push((f, height(p)))
        continue
      }
      Cylinder(frame~, radius~) => {
        guard !face.forward else { return None }
        (frame.origin, frame.x_axis.cross(frame.y_axis), (0.0, radius))
      }
      _ => {
        guard face.round_shape() is Some(Slope(center~, axis~, radius~, slope~)) else {
          return None
        }
        let slope = if axis.dot(out) > 0.0 { slope } else { -slope }
        (center, axis, (slope, radius - slope * height(center)))
      }
    }
    guard axis.cross(out).len() < 1.0e-9 else { return None }
    let foot = center - out.scale(height(center))
    // its circles about the axis
    let mut top : (Double, Double)? = None
    let mut low : (Double, Double)? = None
    for l in face.loops {
      for q in l {
        guard at(self.edges, q.edge).curve is Circle(frame~, radius~) else {
          continue
        }
        let z = height(frame.origin)
        guard frame.x_axis.cross(frame.y_axis).cross(out).len() < 1.0e-9 &&
          (frame.origin - foot - out.scale(z)).len() < slack &&
          (shape.1 + shape.0 * z - radius).abs() < slack else {
          continue
        }
        if top is None || (top is Some((_, t)) && z > t) {
          top = Some((radius, z))
        }
        if low is None || (low is Some((_, t)) && z < t) {
          low = Some((radius, z))
        }
      }
    }
    guard top is Some(top) && low is Some(low) else { return None }
    let i = match place_of(axes, a => (a.0 - foot).len() < slack) {
      Some(i) => i
      None => {
        axes.push((foot, []))
        axes.length() - 1
      }
    }
    let walls = axes[i].1
    match
      place_of(walls, w => {
        (w.shape.0 - shape.0).abs() < 1.0e-9 &&
        (w.shape.1 - shape.1).abs() < slack
      }) {
      Some(k) => {
        // another piece of the same wall
        let w = walls[k]
        w.faces.push(f)
        if top.1 > w.top.1 {
          w.top = top
        }
        if low.1 < w.low.1 {
          w.low = low
        }
      }
      None => walls.push({ top, low, shape, faces: [f], })
    }
  }
  guard axes.length() > 1 else { return None }
  let used : Array[Int32] = []
  let holes : Array[TurnedHole] = []
  // the flat face that a wall ends at, where that is
  let step_at = (w : WallLeft, z : Double) => {
    let mut found : Int32? = None
    for s in steps {
      if (s.1 - z).abs() < slack {
        for f in w.faces {
          if self.border(f, s.0) {
            found = Some(s.0)
          }
        }
      }
    }
    found
  }
  for a in axes {
    let (origin, walls) = a
    walls.sort_by((v, w) => w.top.1.compare(v.top.1))
    guard at(walls, 0).top.1.abs() < slack else { return None }
    let points = [(at(walls, 0).top.0, 0.0)]
    let along : Array[Int32] = []
    let mut through = false
    for i, w in walls {
      along.push(w.faces[0])
      if w.top.1 - w.low.1 < slack {
        // nothing but its upper end is left: the point of a cone
        guard i + 1 == walls.length() && w.shape.0 > 1.0e-9 else { return None }
        points.push((0.0, -w.shape.1 / w.shape.0))
        break
      }
      points.push(w.low)
      if i + 1 < walls.length() {
        let next = walls[i + 1]
        guard (next.top.1 - w.low.1).abs() < slack else { return None }
        if (next.top.0 - w.low.0).abs() > slack {
          guard next.top.0 < w.low.0 &&
            step_at(w, w.low.1) is Some(s) &&
            step_at(next, w.low.1) == Some(s) else {
            return None
          }
          along.push(s)
          used.push(s)
          points.push(next.top)
        }
      } else if floor is Some(z) && (z - w.low.1).abs() < slack {
        through = true
      } else {
        guard step_at(w, w.low.1) is Some(s) else { return None }
        along.push(s)
        used.push(s)
        points.push((0.0, w.low.1))
      }
    }
    holes.push({
      origin,
      out,
      points,
      faces: along,
      lids: (first, if through { other } else { None }),
      ball: 0.0,
      lip: 0.0,
      seams: along.map(f => (self.seam_way(f, origin, out), false)),
    })
  }
  guard steps.iter().all(s => used.contains(s.0)) else { return None }
  Some(holes)
}

///|
/// Whether a round wall has its axis on its open side.
fn Draft::is_hollow(self : Draft, face : Int32) -> Bool raise DressError {
  let f = at(self.faces, face)
  let (center, axis) = match f.surface {
    Cylinder(frame~, ..) => (frame.origin, frame.x_axis.cross(frame.y_axis))
    _ => {
      guard f.round_shape() is Some(Slope(center~, axis~, ..)) else {
        return false
      }
      (center, axis)
    }
  }
  let ((u0, u1), (v0, v1)) = f.domain
  let (p, su, sv) = surface_at(
    f.nurbs.unwrap_or(f.surface),
    0.5 * (u0 + u1),
    0.5 * (v0 + v1),
  )
  let r = p - center
  let r = r - axis.scale(r.dot(axis))
  (su.cross(sv).dot(r) < 0.0) == f.forward
}

///|
/// The holes that cut into each other, each group with its faces and the flat faces round it.
fn Draft::crossed_groups(
  self : Draft,
) -> Array[(Array[Int32], Array[Int32], Array[TurnedHole])] raise DressError {
  let count = self.faces.length()
  let walls = Array::makei(count, i => {
    at(self.faces, i).loops.length() > 0 && self.is_hollow(i)
  })
  // the flat face between two walls of a hole, or at its end, has a wall rising from it
  let steps = Array::make(count, false)
  let sides = Array::makei(self.edges.length(), e => self.sides_of(e))
  for e, s in sides {
    for w in [(s.0, s.1), (s.1, s.0)] {
      if at(walls, w.0) &&
        at(self.faces, w.1).surface is Plane(..) &&
        self.convex(e) is Some(false) {
        steps[w.1] = true
      }
    }
  }
  let group = Array::makei(count, i => i)
  let mut busy = true
  while busy {
    busy = false
    for s in sides {
      let (a, b) = s
      if (at(walls, a) || steps[a]) &&
        (at(walls, b) || steps[b]) &&
        group[a] != group[b] {
        let (low, high) = (group[a], group[b])
        for i, g in group {
          if g == high {
            group[i] = low
          }
        }
        busy = true
      }
    }
  }
  let found = []
  for g in 0..<count {
    let faces = Array::makei(count, i => i).filter(i => {
      group[i] == g && (walls[i] || steps[i])
    })
    guard faces.length() > 1 else { continue }
    let lids : Array[Int32] = []
    for s in sides {
      if faces.contains(s.0) != faces.contains(s.1) {
        let l = if faces.contains(s.0) { s.1 } else { s.0 }
        if !lids.contains(l) {
          lids.push(l)
        }
      }
    }
    guard lids.iter().all(l => at(self.faces, l).surface is Plane(..)) else {
      continue
    }
    let made = match lids {
      [l] => self.crossed_holes(faces, l, None)
      [l, m] =>
        match self.crossed_holes(faces, l, Some(m)) {
          Some(found) => Some(found)
          None => self.crossed_holes(faces, m, Some(l))
        }
      _ => None
    }
    if made is Some(holes) {
      found.push((faces, lids, holes))
    }
  }
  found
}

///|
/// Said of a body where the wall round a countersink runs over the floor of a step in the hole
/// beside it, and the holes meet above that floor only. In the designs compared the original
/// refused such a shell or its walls ran through each other; it got none of them right.
const WALLS_JOINED_NOTE : String = "SolidCraft refuses walls that meet like this or lets them run through each other; this port joins them"

///|
/// Whether the floor of a step in the holes with the faces `group` meets the cone of another hole
/// inside the body, though the two faces have no edge in common in the holes themselves.
fn Draft::meet_anew(
  self : Draft,
  group : Array[Int32],
  made : @brep.Brep,
  faces : Array[FaceFrom],
) -> Bool raise DressError {
  let result = Draft::reading(made)
  for e in 0..<result.edges.length() {
    let (a, b) = result.sides_of(e)
    guard at(faces, a) is Inner(f) && at(faces, b) is Inner(g) else { continue }
    if group.contains(f) &&
      group.contains(g) &&
      (self.floor_and_cone(f, g) || self.floor_and_cone(g, f)) &&
      !self.border(f, g) {
      return true
    }
  }
  false
}

///|
fn Draft::floor_and_cone(
  self : Draft,
  floor : Int32,
  cone : Int32,
) -> Bool raise DressError {
  at(self.faces, floor).surface is Plane(..) &&
  at(self.faces, cone).round_shape() is Some(Slope(..))
}

///|
/// Whether two faces have an edge in common.
fn Draft::border(self : Draft, f : Int32, g : Int32) -> Bool raise DressError {
  for l in at(self.faces, f).loops {
    for q in l {
      let (a, b) = self.sides_of(q.edge)
      if (a == f && b == g) || (a == g && b == f) {
        return true
      }
    }
  }
  false
}

// New in this port, not ported: blends along whole circles round a turned body where at least one
// of the two faces is curved in the plane through the axis too: a ball or a ring beside a flat
// face, a cylinder, a cone, or another such. In that plane the sides are straight lines and arcs,
// so a round is the circle that touches both, turned: a torus (`ring.mbt` does the same between
// straight sides). The original's engine is solidcore-ops/src/blend.rs over solidcore-blend. Where a
// chamfer ends on an arc was told from the app (pack 455100): its distance from the corner is
// measured straight across, but beside a ring that would cross itself at the axis, which the
// original has as a spline, it ends where the ball does that touches both faces at that distance
// where they are straight.

///|
/// A side of the corner in the plane through the axis: straight, or an arc.
priv struct Flank {
  /// Out of the body, and along the side away from the corner; both at the corner.
  out : @values.Vec3
  into : @values.Vec3
  arc : (@values.Vec3, Double)?
  /// Whether the arc's ring would cross itself at the axis.
  crossing : Bool
}

///|
/// Whether an edge is a circle this file blends.
fn is_meridian(draft : Draft, edge : Int32) -> Bool raise DressError {
  let e = at(draft.edges, edge)
  guard e.curve is Circle(frame~, ..) && e.ends.0 == e.ends.1 else {
    return false
  }
  draft.sides_turn(edge, frame) is Some(true)
}

///|
/// Whether both faces beside a circle are turned about its axis: None where not, else whether one
/// of them is curved both ways.
fn Draft::sides_turn(
  self : Draft,
  edge : Int32,
  frame : @brep.Frame,
) -> Bool? raise DressError {
  let axis = frame.x_axis.cross(frame.y_axis)
  let (a, b) = self.edge_faces(edge)
  let mut curved = false
  for f in [a, b] {
    let (g, both) = match at(self.faces, f).surface {
      Plane(..) => {
        guard self.flat_face(f).1.cross(axis).len() < 1.0e-9 else {
          return None
        }
        continue
      }
      Cylinder(frame~, ..) | Cone(frame~, ..) => (frame, false)
      Torus(frame~, ..) => (frame, true)
      Sphere(frame~, ..) => {
        // a ball has every axis through its middle
        guard (frame.origin - at(self.edges, edge).middle()).len() > 1.0e-6 else {
          return None
        }
        (frame, true)
      }
      _ => {
        guard self.turned_arc(f, frame) is Some(_) else { return None }
        curved = true
        continue
      }
    }
    curved = curved || both
    let to = g.origin - frame.origin
    guard to.cross(axis).len() < 1.0e-6 else { return None }
    if !(at(self.faces, f).surface is Sphere(..)) {
      guard g.x_axis.cross(g.y_axis).cross(axis).len() < 1.0e-9 else {
        return None
      }
    }
  }
  Some(curved)
}

///|
/// The arc in the plane through the axis of a spline face that is one turned about it: a ring
/// that crosses itself has no other record.
fn Draft::turned_arc(
  self : Draft,
  face : Int32,
  frame : @brep.Frame,
) -> (@values.Vec3, Double)? raise DressError {
  let f = at(self.faces, face)
  let (x, axis) = (frame.x_axis, frame.x_axis.cross(frame.y_axis))
  let ((u0, u1), (v0, v1)) = f.domain
  let places : Array[@values.Vec3] = []
  for i in 0..<=8 {
    for j in 0..<=8 {
      let (p, _, _) = surface_at(
        f.nurbs.unwrap_or(f.surface),
        u0 + (u1 - u0) * i.to_double() / 8.0,
        v0 + (v1 - v0) * j.to_double() / 8.0,
      )
      let r = p - frame.origin
      let h = r.dot(axis)
      places.push(x.scale((r - axis.scale(h)).len()) + axis.scale(h))
    }
  }
  // the circle through the two of them furthest apart and the one furthest from their line
  let a = at(places, 0)
  let mut b = a
  for p in places {
    if (p - a).len() > (b - a).len() {
      b = p
    }
  }
  guard (b - a).len() > 1.0e-6 else { return None }
  let along = unit_of(b - a)
  let off = (p : @values.Vec3) => p - a - along.scale((p - a).dot(along))
  let mut c = a
  for p in places {
    if off(p).len() > off(c).len() {
      c = p
    }
  }
  let bow = off(c)
  guard bow.len() > 1.0e-4 * (b - a).len() else { return None }
  let up = unit_of(bow)
  let (s, t) = ((c - a).dot(along), bow.len())
  let half = 0.5 * (b - a).len()
  let high = (s * s + t * t - 2.0 * half * s) / (2.0 * t)
  let middle = a + along.scale(half) + up.scale(high)
  let radius = (half * half + high * high).sqrt()
  for p in places {
    guard ((p - middle).len() - radius).abs() < 1.0e-8 * (1.0 + radius) else {
      return None
    }
  }
  Some((frame.origin + middle, radius))
}

///|
/// The sides of the corner `corner`, in the plane through the axis and `x`.
fn Draft::flank(
  self : Draft,
  face : Int32,
  edge : Int32,
  corner : @values.Vec3,
  frame : @brep.Frame,
  into : @values.Vec3,
) -> Flank raise DressError {
  let x = frame.x_axis
  let out = self.normal_from(face, edge)
  let mut crossing = false
  let arc = match at(self.faces, face).surface {
    Sphere(frame~, radius~) => Some((frame.origin, radius))
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      crossing = major_radius < minor_radius
      let near = frame.origin + x.scale(major_radius)
      let far = frame.origin - x.scale(major_radius)
      let off = (c : @values.Vec3) => ((corner - c).len() - minor_radius).abs()
      Some((if off(near) <= off(far) { near } else { far }, minor_radius))
    }
    Plane(..) | Cylinder(..) | Cone(..) => None
    _ => {
      crossing = true
      self.turned_arc(face, frame)
    }
  }
  if arc is Some((c, r)) {
    guard ((corner - c).len() - r).abs() < 1.0e-6 &&
      out.cross(corner - c).len() < 1.0e-6 * r else {
      raise NotCovered("a wall whose arc doesn't run through its rim")
    }
  }
  { out, into, arc, crossing, }
}

///|
/// The sides of the corner at such a circle, the face it runs along first, and whether it is a
/// valley.
fn Draft::flanks_of(
  self : Draft,
  edge : Int32,
  frame : @brep.Frame,
  corner : @values.Vec3,
) -> (Flank, Flank, Bool) raise DressError {
  let (along, against) = self.edge_faces(edge)
  let s = section_of(
    frame.y_axis,
    self.normal_from(along, edge),
    self.normal_from(against, edge),
    Flat(1.0, 1.0),
  )
  (
    self.flank(along, edge, corner, frame, s.into.0),
    self.flank(against, edge, corner, frame, s.into.1),
    s.concave,
  )
}

///|
/// What the design is told where which side is the first is a matter of the original's rounding.
const EITHER_SIDE_NOTE : String = "both faces beside this edge lean alike, and SolidCraft may take the chamfer's two sizes the other way round; swap the sizes if so"

///|
/// Whether a chamfer of two sizes is round a whole circle about a level axis: its faces' normals at
/// its middle have no height but what the original's rounding leaves, and the original takes the
/// larger even so (`l1 > l0` in `sides_kept_along_chains_tied`). Of 92 designs with such rims that
/// the SolidCraft app built (pack 455400, straight sides), 59 have the order here; no rule of the
/// shape's was found to settle the others.
fn Draft::on_either_side(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  for c in cuts {
    guard c.2 is Flat(g, h) && g != h else { continue }
    let e = at(self.edges, c.1)
    guard e.curve is Circle(..) && e.ends.0 == e.ends.1 else { continue }
    let (a, b) = self.leans(c.1)
    if (a.1 - b.1).abs() <= LEAN_APART {
      return true
    }
  }
  false
}

///|
/// A chamfer by its angle round such a circle: how far from the corner it ends on the other face,
/// `first` the one its distance is along. The angle is against that face where the chamfer ends on
/// it. None where that is the triangle of the corner's.
fn Draft::other_distance(
  self : Draft,
  edge : Int32,
  first : Int32,
  distance : Double,
  angle : Double,
) -> Double? raise DressError {
  let e = at(self.edges, edge)
  let frame = if is_meridian(self, edge) {
    guard e.curve is Circle(frame~, ..) else { return None }
    frame
  } else {
    guard self.sector_caps(edge) is Some(_) && e.sector() is Some({ frame, .. }) else {
      return None
    }
    frame
  }
  let corner = at(self.vertices, e.ends.0).point
  let (a, b, _) = self.flanks_of(edge, frame, corner)
  guard !a.crossing && !b.crossing else { return None }
  let (one, two) = if self.edge_faces(edge).0 == first {
    (a, b)
  } else {
    (b, a)
  }
  let d = frame.y_axis
  let p = one.at_distance(corner, distance, d)
  let back = match one.arc {
    None => -one.into
    Some((c, _)) => unit_of(d.cross(p - c)).scale(-one.sense(corner, c, d))
  }
  let up = unit_of(two.into - back.scale(two.into.dot(back)))
  let ray = back.scale(@det.cos(angle)) + up.scale(@det.sin(angle))
  let mut best : Double? = None
  let try_at = (t : Double) => {
    let q = p + ray.scale(t)
    if t > 0.0 && two.way(corner, q, d) > 0.0 {
      let far = (q - corner).len()
      best = match best {
        Some(old) if old <= far => Some(old)
        _ => Some(far)
      }
    }
  }
  match two.arc {
    None => {
      let den = ray.dot(two.out)
      if den.abs() > 1.0e-9 {
        try_at((corner - p).dot(two.out) / den)
      }
    }
    Some((c, r)) => {
      let rel = p - c
      let h = rel.dot(ray)
      let left = h * h - rel.dot(rel) + r * r
      if left >= 0.0 {
        try_at(-h - left.sqrt())
        try_at(-h + left.sqrt())
      }
    }
  }
  guard best is Some(_) else { raise too_large() }
  best
}

///|
/// Which way round its middle an arc leaves the corner: +1 about `d`, or -1.
fn Flank::sense(
  self : Flank,
  corner : @values.Vec3,
  c : @values.Vec3,
  d : @values.Vec3,
) -> Double {
  if (corner - c).cross(self.into).dot(d) > 0.0 {
    1.0
  } else {
    -1.0
  }
}

///|
/// How far along the side a place on it is from the corner: its length, or the angle round the
/// arc's middle.
fn Flank::way(
  self : Flank,
  corner : @values.Vec3,
  p : @values.Vec3,
  d : @values.Vec3,
) -> Double {
  match self.arc {
    None => (p - corner).dot(self.into)
    Some((c, _)) => {
      let (a, b) = (corner - c, p - c)
      self.sense(corner, c, d) * @det.atan2(a.cross(b).dot(d), a.dot(b))
    }
  }
}

///|
/// The places at the distances `r` off the two flanks, on the side `side` (+1 out of the body) of
/// both, and their feet there, the ones nearest along the sides first: where the distances are one,
/// the middles of balls that touch both.
fn balls_between(
  a : Flank,
  b : Flank,
  corner : @values.Vec3,
  d : @values.Vec3,
  r : (Double, Double),
  side : Double,
) -> Array[(@values.Vec3, @values.Vec3, @values.Vec3)] raise DressError {
  // each flank moved over by the ball's radius: a line, or a circle about the same middle
  let moved = (f : Flank, r : Double) => {
    match f.arc {
      None => (corner + f.out.scale(side * r), None)
      Some((c, w)) => {
        let turned = if (corner - c).dot(f.out) > 0.0 { side } else { -side }
        (c, Some(w + turned * r))
      }
    }
  }
  let (pa, ra) = moved(a, r.0)
  let (pb, rb) = moved(b, r.1)
  let middles : Array[@values.Vec3] = []
  let on_line = (
    p : @values.Vec3,
    way : @values.Vec3,
    c : @values.Vec3,
    w : Double,
  ) => {
    let rel = p - c
    let h = rel.dot(way)
    let left = h * h - rel.dot(rel) + w * w
    if left >= 0.0 && w > 0.0 {
      for t in [-h - left.sqrt(), -h + left.sqrt()] {
        middles.push(p + way.scale(t))
      }
    }
  }
  match (ra, rb) {
    (None, Some(w)) => on_line(pa, a.into, pb, w)
    (Some(w), None) => on_line(pb, b.into, pa, w)
    (Some(v), Some(w)) => {
      let to = pb - pa
      let far = to.len()
      if v > 0.0 && w > 0.0 && far > 1.0e-9 {
        let along = to.scale(1.0 / far)
        let h = 0.5 * (far * far + v * v - w * w) / far
        let left = v * v - h * h
        if left >= 0.0 {
          let up = d.cross(along)
          for s in [left.sqrt(), -left.sqrt()] {
            middles.push(pa + along.scale(h) + up.scale(s))
          }
        }
      }
    }
    (None, None) => raise NotCovered("a rim between straight sides")
  }
  let found : Array[(Double, (@values.Vec3, @values.Vec3, @values.Vec3))] = []
  for o in middles {
    let touch = (f : Flank, r : Double) => {
      match f.arc {
        None => o - f.out.scale(side * r)
        Some((c, w)) => c + unit_of(o - c).scale(w)
      }
    }
    let (p, q) = (touch(a, r.0), touch(b, r.1))
    let (s, t) = (a.way(corner, p, d), b.way(corner, q, d))
    if s > 0.0 && t > 0.0 {
      found.push(((p - corner).len() + (q - corner).len(), (o, p, q)))
    }
  }
  found.sort_by((p, q) => p.0.compare(q.0))
  found.map(f => f.1)
}

///|
/// Where the lines square to both sides at the ends of a chamfer cross, seen from each end: how far
/// the original moves each face to find the chamfer. It refuses one where a face curves tighter
/// than that, along the section or round the axis.
fn check_offsets(
  flanks : Array[Flank],
  ends : Array[@values.Vec3],
  corner : @values.Vec3,
  frame : @brep.Frame,
  side : Double,
) -> Unit raise DressError {
  let normals = flanks.mapi((k, f) => {
    match f.arc {
      None => f.out.scale(side)
      Some((c, r)) => {
        let sense = if (corner - c).dot(f.out) > 0.0 { side } else { -side }
        (ends[k] - c).scale(sense / r)
      }
    }
  })
  let d = frame.y_axis
  let between = at(ends, 1) - at(ends, 0)
  let (m, n) = (at(normals, 0), at(normals, 1))
  let turn = m.cross(n).dot(d)
  guard turn.abs() > 1.0e-9 else { raise too_large() }
  let far = [between.cross(n).dot(d) / turn, between.cross(m).dot(d) / turn]
  for k, f in flanks {
    // (they may cross on the other side, where a face bends away from the corner)
    let (n, by) = if at(far, k) > 0.0 {
      (at(normals, k), at(far, k))
    } else {
      (-at(normals, k), -at(far, k))
    }
    let toward = -n.dot(frame.x_axis)
    let mut room = @double.infinity
    if toward > 1.0e-9 {
      room = (at(ends, k) - frame.origin).dot(frame.x_axis) / toward
    }
    if f.arc is Some((c, r)) && n.dot(c - at(ends, k)) > 0.0 {
      room = fmin(room, r)
    }
    guard by < room * (1.0 + 1.0e-6) else { raise too_large() }
  }
}

///|
/// The place on a flank at the distance `far` from the corner, straight across.
fn Flank::at_distance(
  self : Flank,
  corner : @values.Vec3,
  far : Double,
  d : @values.Vec3,
) -> @values.Vec3 raise DressError {
  match self.arc {
    None => corner + self.into.scale(far)
    Some((c, r)) => {
      guard far < 2.0 * r else { raise too_large() }
      let turn = 2.0 * @det.atan2(far, (4.0 * r * r - far * far).sqrt())
      let turn = turn * self.sense(corner, c, d)
      let u = corner - c
      c + u.scale(@det.cos(turn)) + d.cross(u).scale(@det.sin(turn))
    }
  }
}

///|
/// The parameter of an edge's curve at a place on it.
fn DEdge::parameter_at(
  self : DEdge,
  p : @values.Vec3,
  within : Double,
) -> Double raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let mut t = t0
  let mut best = @double.infinity
  for i in 0..<=64 {
    let s = t0 + (t1 - t0) * i.to_double() / 64.0
    let far = (curve_at(curve, s).0 - p).len()
    if far < best {
      best = far
      t = s
    }
  }
  for _ in 0..<40 {
    let (q, d) = curve_at(curve, t)
    let step = (p - q).dot(d) / d.dot(d)
    t = fmin(fmax(t + step, t0), t1)
    if step.abs() < 1.0e-15 * (t1 - t0) {
      break
    }
  }
  guard (curve_at(curve, t).0 - p).len() < within else {
    raise NotCovered("a wall whose seam doesn't run along it")
  }
  t
}

///|
/// The area's first moment about the axis on the left of a piece of outline from `p` to `q`,
/// straight or round `c`: the integral of half the squared distance `ρ` over the height.
fn outline_moment(
  p : @values.Vec3,
  q : @values.Vec3,
  c : @values.Vec3?,
  d : @values.Vec3,
  height : (@values.Vec3) -> Double,
  far : (@values.Vec3) -> Double,
) -> Double {
  guard c is Some(c) else {
    let (a, b) = (far(p), far(q))
    return (height(q) - height(p)) * (a * a + a * b + b * b) / 6.0
  }
  let (u, v) = (p - c, q - c)
  let turn = @det.atan2(u.cross(v).dot(d), u.dot(v))
  let w = d.cross(u)
  // (Gauss's five places in each of sixteen parts)
  let nodes = [
    (0.0, 0.5688888888888889),
    (0.5384693101056831, 0.47862867049936647),
    (-0.5384693101056831, 0.47862867049936647),
    (0.906179845938664, 0.23692688505618908),
    (-0.906179845938664, 0.23692688505618908),
  ]
  let mut sum = 0.0
  let part = turn / 16.0
  for i in 0..<16 {
    for n in nodes {
      let a = part * (i.to_double() + 0.5 + 0.5 * n.0)
      let (s, k) = (@det.sin(a), @det.cos(a))
      let r = far(c + u.scale(k) + w.scale(s))
      let rise = height(w.scale(k) - u.scale(s)) - height(u.scale(0.0))
      sum += 0.5 * r * r * rise * n.1 * 0.5 * part
    }
  }
  sum
}

///|
/// Where a blend ends on the sides of the corner, and a round's middle.
fn places_across(
  a : Flank,
  b : Flank,
  concave : Bool,
  corner : @values.Vec3,
  frame : @brep.Frame,
  cut : Cut,
) -> (Array[@values.Vec3], @values.Vec3?) raise DressError {
  let y = frame.y_axis
  let side = if concave { 1.0 } else { -1.0 }
  let (points, middle) = match cut {
    Round(r) => {
      guard balls_between(a, b, corner, y, (r, r), side) is [(o, p, q), ..] else {
        raise too_large()
      }
      ([p, q], Some(o))
    }
    Flat(g, h) if a.crossing || b.crossing => {
      // the place over both setbacks where the sides are straight, `u` along the one and `v` along
      // the other
      let c = a.into.dot(b.into)
      let (u, v) = ((g - c * h) / (1.0 - c * c), (h - c * g) / (1.0 - c * c))
      let over = a.into.scale(u) + b.into.scale(v)
      let off = (side * over.dot(a.out), side * over.dot(b.out))
      guard balls_between(a, b, corner, y, off, side) is [(_, p, q), ..] else {
        raise too_large()
      }
      ([p, q], None)
    }
    Flat(g, h) =>
      ([a.at_distance(corner, g, y), b.at_distance(corner, h, y)], None)
  }
  if cut is Flat(_, _) {
    check_offsets([a, b], points, corner, frame, side)
  }
  (points, middle)
}

///|
/// The first moment about the axis of the area between the corner and the blend.
fn moment_between(
  flanks : Array[Flank],
  points : Array[@values.Vec3],
  middle : @values.Vec3?,
  corner : @values.Vec3,
  frame : @brep.Frame,
) -> Double raise DressError {
  let (x, y) = (frame.x_axis, frame.y_axis)
  let axis = x.cross(y)
  let far = (v : @values.Vec3) => (v - frame.origin).dot(x)
  let height = (v : @values.Vec3) => (v - frame.origin).dot(axis)
  let middle_of = (f : Flank) => {
    match f.arc {
      Some((c, _)) => Some(c)
      None => None
    }
  }
  let (p, q) = (at(points, 0), at(points, 1))
  (outline_moment(corner, p, middle_of(at(flanks, 0)), y, height, far) +
  outline_moment(p, q, middle, y, height, far) +
  outline_moment(q, corner, middle_of(at(flanks, 1)), y, height, far)).abs()
}

///|
/// How far the sides bend out of the straight between the corner and the blend.
fn bend_of(
  flanks : Array[Flank],
  points : Array[@values.Vec3],
  corner : @values.Vec3,
) -> Double raise DressError {
  let mut loose = 0.0
  for k, f in flanks {
    if f.arc is Some((_, r)) {
      let half = 0.5 * (at(points, k) - corner).len()
      loose = fmax(loose, r - (r * r - half * half).sqrt())
    }
  }
  loose
}

///|
/// The body with one such circle blended.
fn blend_meridian(
  body : @brep.Brep,
  pick : Int32,
  edge : Int32,
  cut : Cut,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let e = at(draft.edges, edge)
  guard e.curve is Circle(frame~, radius~) else {
    raise NotCovered("a blend of a curve that isn't a circle")
  }
  let (x, y) = (frame.x_axis, frame.y_axis)
  let axis = x.cross(y)
  let corner = at(draft.vertices, e.ends.0).point
  guard (corner - (frame.origin + x.scale(radius))).len() < 1.0e-6 else {
    raise NotCovered("a rim that doesn't start at its frame")
  }
  let (along, against) = draft.edge_faces(edge)
  let faces = [along, against]
  let (a, b, concave) = draft.flanks_of(edge, frame, corner)
  let flanks = [a, b]
  let (points, middle) = places_across(a, b, concave, corner, frame, cut)
  let (p, q) = (at(points, 0), at(points, 1))
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let places : Array[(@values.Vec3, Double)] = []
  let vertices : Array[Int32] = []
  let rims : Array[Int32] = []
  let far = (v : @values.Vec3) => (v - frame.origin).dot(x)
  let height = (v : @values.Vec3) => (v - frame.origin).dot(axis)
  for p in points {
    let center = frame.origin + axis.scale(height(p))
    guard far(p) > 1.0e-6 else { raise too_large() }
    places.push((center, far(p)))
    let v = draft.vertex(p, tolerance)
    vertices.push(v)
    rims.push(draft.edge(circle_edge(center, x, y, far(p), v, tolerance)))
  }
  for k, f in faces {
    draft.back_to_rim(f, edge, at(rims, k), at(vertices, k), at(points, k))
  }
  // round the axis, then across: from the side that makes that point out of the body
  let first : Int32 = if y.cross(q - p).dot(a.out + b.out) > 0.0 {
    0
  } else {
    1
  }
  let last = 1 - first
  let (from, to) = (at(points, first), at(points, last))
  let (control, weight) = match middle {
    Some(o) => {
      guard cut is Round(r) else { raise Broken("a ball without its radius") }
      let toward = unit_of(unit_of(p - o) + unit_of(q - o))
      let weight = toward.dot(p - o) / r
      guard weight > 1.0e-3 else { raise too_large() }
      (o + toward.scale(r / weight), weight)
    }
    None => ((p + q).scale(0.5), 1.0)
  }
  let seam = draft.edge({
    curve: if middle is Some(_) {
      quarter(from, control, to, weight)
    } else {
      Line(start=from, end=to)
    },
    nurbs: None,
    interval: (0.0, 1.0),
    ends: (at(vertices, first), at(vertices, last)),
    tolerance,
  })
  let one = (0.0, 1.0)
  let up = (u : Double) => straight2(one, v2(u, 0.0), v2(u, 1.0))
  let flat = (v : Double) => straight2(one, v2(0.0, v), v2(1.0, v))
  let net_of = (k : Int32) => {
    let (c, r) = at(places, k)
    circle_net(c, x, y, r)
  }
  let net_a = net_of(first)
  let net_b = net_of(last)
  let (surface, net) : (@brep.Surface, Array[Array[@geom.HPoint]]) = match
    (middle, cut) {
    (Some(o), Round(r)) => {
      guard far(o) > 1.0e-6 && far(control) > 1.0e-6 else { raise too_large() }
      let net_c = circle_net(
        frame.origin + axis.scale(height(control)),
        x,
        y,
        far(control),
      )
      (
        Torus(
          frame={
            origin: frame.origin + axis.scale(height(o)),
            x_axis: x,
            y_axis: y,
          },
          major_radius=far(o),
          minor_radius=r,
          tube_start=0.0,
        ),
        net_a.mapi((i, h) => [h, net_c[i].scale(weight), net_b[i]]),
      )
    }
    _ => {
      let rise = height(to) - height(from)
      let grow = far(to) - far(from)
      guard rise.abs() > 1.0e-9 && grow.abs() > 1.0e-9 else {
        raise NotCovered("a chamfer that comes out flat or as a cylinder")
      }
      let (center, wide) = at(places, first)
      (
        Cone(
          frame={ origin: center, x_axis: x, y_axis: y, },
          radius_at_origin=wide,
          half_angle=@det.atan(grow / rise),
        ),
        net_a.mapi((i, h) => [h, net_b[i]]),
      )
    }
  }
  draft.faces.push({
    surface,
    nurbs: Some(
      RationalSpline(
        u_knots=quarter_knots(1.0),
        v_knots=if middle is Some(_) {
          [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
        } else {
          [0.0, 0.0, 1.0, 1.0]
        },
        homogeneous=net,
      ),
    ),
    domain: (one, one),
    loops: [
      [
        { edge: at(rims, first), forward: true, pcurve: flat(0.0), },
        { edge: seam, forward: true, pcurve: up(1.0), },
        { edge: at(rims, last), forward: false, pcurve: flat(1.0), },
        { edge: seam, forward: false, pcurve: up(0.0), },
      ],
    ],
    forward: true,
    from: Blend(edge~, pick~),
  })
  // the ring between the corner and the blend, by Pappus
  let ring = 2.0 * PI * moment_between(flanks, points, middle, corner, frame)
  let expected = if concave { before + ring } else { before - ring }
  let loose = bend_of(flanks, points, corner)
  let round = if cut is Round(r) { r } else { 0.0 }
  let center = middle.unwrap_or(corner)
  draft.check_clear([
    {
      depth: v => {
        let r = v - frame.origin
        let h = r.dot(axis)
        let flat = (r - axis.scale(h)).len()
        let v = x.scale(flat - radius) + axis.scale(h)
        section_depth(v, p - corner, q - corner, center - corner, round, loose)
      },
      size: fmax((p - corner).len(), (q - corner).len()),
      seams: false,
      beside: faces,
    },
  ])
  draft.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs())
}

///|
/// A face beside a rim cut back to the new rim `rim` through its vertex `v` at `p`.
fn Draft::back_to_rim(
  self : Draft,
  f : Int32,
  edge : Int32,
  rim : Int32,
  v : Int32,
  p : @values.Vec3,
) -> Unit raise DressError {
  let face = at(self.faces, f)
  let e = at(self.edges, edge)
  guard place_of(face.loops, l => l.iter().any(q => q.edge == edge))
    is Some(which) else {
    raise Broken("a rim its face doesn't have")
  }
  let ring = at(face.loops, which)
  let loops = face.loops.copy()
  if face.surface is Plane(..) {
    guard ring is [use_] else {
      raise NotCovered("a rim that is part of a longer loop")
    }
    loops[which] = [
      {
        ..use_,
        edge: rim,
        pcurve: plane_pcurve(face.surface, at(self.edges, rim)),
      },
    ]
    check_loops_apart(loops)
    self.faces[f] = { ..face, loops, }
    return
  }
  let count = ring.length()
  guard place_of(ring, q => q.edge == edge) is Some(i) else {
    raise Broken("a rim its wall doesn't have")
  }
  let last = at(ring, (i + count - 1) % count)
  let next = at(ring, (i + 1) % count)
  guard count >= 3 && last.edge == next.edge && last.edge != edge else {
    raise NotCovered("a rim without a seam")
  }
  let seam = at(self.edges, next.edge)
  let size = (at(self.vertices, e.ends.0).point - p).len()
  let (t0, t1) = seam.interval
  let t = seam.parameter_at(p, 1.0e-8 * (1.0 + size)) catch {
    // past the wall's far end
    _ => raise too_large()
  }
  let trimmed = if seam.ends.1 == e.ends.0 {
    { ..seam, interval: (t0, t), ends: (seam.ends.0, v), }
  } else {
    { ..seam, interval: (t, t1), ends: (v, seam.ends.1), }
  }
  guard trimmed.interval.1 - trimmed.interval.0 > 1.0e-7 * (t1 - t0) else {
    raise too_large()
  }
  self.edges[next.edge] = trimmed
  let a = pcurve_at(last.pcurve, t).0
  let b = pcurve_at(next.pcurve, t).0
  loops[which] = ring.mapi((k, q) => {
    if k == i {
      let (a, b) = if q.forward { (a, b) } else { (b, a) }
      { ..q, edge: rim, pcurve: straight2((0.0, 1.0), a, b), }
    } else {
      q
    }
  })
  for k, q in at(loops, which) {
    if q.edge == next.edge {
      at(loops, which)[k] = { ..q, pcurve: recut(q.pcurve, trimmed.interval), }
    }
  }
  check_loops_apart(loops)
  self.faces[f] = { ..face, loops, }
}

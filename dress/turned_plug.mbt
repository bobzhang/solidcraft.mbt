// New in this port, not ported: drilled, countersunk and stepped holes as solids turned about their
// axis, as they are and grown by a shell's wall. Walls meet at an edge, but round the point of a
// drill the wall is a ball's, as in tip_ball.mbt.

///|
/// A hole turned about the axis through `origin`, a point of the face it is sunk in, whose way out
/// is `out`.
priv struct TurnedHole {
  origin : @values.Vec3
  out : @values.Vec3
  /// Its outline from that face on: how far from the axis, and how far out along it (so below 0).
  points : Array[(Double, Double)]
  /// The body's face between each two of those points.
  faces : Array[Int32]
  /// The flat face it starts in, and the one it comes out of, if it goes through.
  lids : (Int32, Int32?)
  /// The radius of the ball it ends in, or 0.
  ball : Double
  /// The radius its mouth is rounded with, or 0.
  lip : Double
  /// Where round the axis each face is closed, and whether the circle it begins at lies in pieces
  /// between that and where the face before is.
  seams : Array[(@values.Vec3?, Bool)]
}

///|
/// The holes turned about one axis that a drill's cone or a ball ends or widens, each from the
/// flat face it is sunk in on.
fn Draft::turned_holes(self : Draft) -> Array[TurnedHole] raise DressError {
  let found : Array[TurnedHole] = []
  for e in 0..<self.edges.length() {
    let (a, b) = self.sides_of(e)
    guard a != b &&
      at(self.edges, e).curve is Circle(..) &&
      (self.convex(e) is Some(true) || self.is_lip(a) || self.is_lip(b)) else {
      continue
    }
    for first in [a, b] {
      guard at(self.faces, first).surface is Plane(..) else { continue }
      if self.turned_hole(first, e) is Some(hole) {
        found.push(hole)
      }
    }
  }
  // the steps on the way down begin holes of their own, and a hole right through has two mouths
  let whole : Array[TurnedHole] = []
  for i, h in found {
    let mut part = false
    for k, o in found {
      if k != i &&
        h.faces.iter().all(f => o.faces.contains(f)) &&
        (h.faces.length() < o.faces.length() || k < i) {
        part = true
      }
    }
    if part {
      continue
    }
    whole.push(h)
  }
  whole
}

///|
/// All of a whole circle between two faces, about the axis through `center`: the edge itself, or
/// its pieces where the faces' seams don't meet.
fn Draft::hoop_pieces(
  self : Draft,
  edge : Int32,
  center : @values.Vec3,
  axis : @values.Vec3,
) -> (Hoop, Array[Int32])? raise DressError {
  if self.hoop(edge, center, axis) is Some(h) {
    return Some((h, [edge]))
  }
  guard at(self.edges, edge).curve is Circle(frame~, radius~) else {
    return None
  }
  let slack = 1.0e-9 * (1.0 + radius)
  let r = frame.origin - center
  let up = r.dot(axis)
  guard (r - axis.scale(up)).len() < slack &&
    frame.x_axis.cross(frame.y_axis).cross(axis).len() < 1.0e-9 else {
    return None
  }
  let (a, b) = self.sides_of(edge)
  let pieces : Array[Int32] = []
  let mut round = 0.0
  for i, e in self.edges {
    let (c, d) = self.sides_of(i)
    if ((a == c && b == d) || (a == d && b == c)) &&
      e.curve is Circle(frame=other, radius=s) &&
      (other.origin - frame.origin).len() < slack &&
      (s - radius).abs() < slack {
      pieces.push(i)
      let curve = e.nurbs.unwrap_or(e.curve)
      let (from, to) = e.interval
      let mut last = curve_at(curve, from).0 - other.origin
      for k in 1..<=8 {
        let t = from + (to - from) * k.to_double() / 8.0
        let here = curve_at(curve, t).0 - other.origin
        round += @det.atan2(last.cross(here).len(), last.dot(here))
        last = here
      }
    }
  }
  guard (round - @values.TAU).abs() < 1.0e-9 else { return None }
  Some(({ up, radius, }, pieces))
}

///|
/// The way from the axis to where a face turned about it is closed, if it is.
fn Draft::seam_way(
  self : Draft,
  face : Int32,
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3? raise DressError {
  for i, e in self.edges {
    let (a, b) = self.sides_of(i)
    guard a == face && b == face else { continue }
    for v in [e.ends.0, e.ends.1] {
      let d = at(self.vertices, v).point - origin
      let d = d - axis.scale(d.dot(axis))
      if d.len() > 1.0e-6 {
        return Some(d.scale(1.0 / d.len()))
      }
    }
  }
  None
}

///|
fn Draft::is_lip(self : Draft, face : Int32) -> Bool raise DressError {
  at(self.faces, face).round_shape() is Some(Ring(..))
}

///|
/// The hole that leaves the flat face `first` at the circle `mouth`, or None where its faces are
/// anything but turned about the one axis.
fn Draft::turned_hole(
  self : Draft,
  first : Int32,
  mouth : Int32,
) -> TurnedHole? raise DressError {
  guard at(self.edges, mouth).curve is Circle(frame~, radius~) else {
    return None
  }
  let (_, out) = self.flat_face(first)
  guard self.hoop_pieces(mouth, frame.origin, out) is Some((_, pieces)) &&
    at(self.faces, first).loops
    .iter()
    .any(l => {
      l.length() == pieces.length() &&
      l.iter().all(q => pieces.contains(q.edge))
    }) else {
    return None
  }
  let origin = frame.origin
  // the material is outside the circle, not inside it (a round body's own wall)
  for l in at(self.faces, first).loops {
    for q in l {
      if q.edge == mouth {
        let e = at(self.edges, mouth)
        let (p, along) = curve_at(e.nurbs.unwrap_or(e.curve), e.interval.0)
        let turn = (p - origin).cross(along).dot(out)
        let goes = q.forward == at(self.faces, first).forward
        guard (turn < 0.0) == goes else { return None }
      }
    }
  }
  let points = [(radius, 0.0)]
  let along : Array[Int32] = []
  let seams : Array[(@values.Vec3?, Bool)] = []
  let mut lip = 0.0
  let mut edge = mouth
  let mut face = first
  let slack = 1.0e-9 * (1.0 + radius)
  while true {
    guard self.hoop_pieces(edge, origin, out) is Some((_, pieces)) else {
      return None
    }
    let (a, b) = self.sides_of(edge)
    let next = if a == face { b } else { a }
    guard next != face && next != first && !along.contains(next) else {
      return None
    }
    let rims : Array[Int32] = []
    let f = at(self.faces, next)
    for l in f.loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        if a != b && !pieces.contains(q.edge) {
          rims.push(q.edge)
        }
      }
    }
    // all that is left has to be the one next circle
    let one = match rims {
      [rim, ..] =>
        self.hoop_pieces(rim, origin, out) is Some((_, pieces)) &&
        rims.iter().all(q => pieces.contains(q))
      _ => true
    }
    let round = match f.surface {
      Plane(..) => {
        let (_, n) = self.flat_face(next)
        guard n.cross(out).len() < 1.0e-9 else { return None }
        // it comes out where a flat face goes on round it, and else that is a step
        if n.dot(out) < 0.0 &&
          self.convex(edge) is Some(true) &&
          !(one && rims is [rim, ..] && self.convex(rim) is Some(false)) {
          return Some({
            origin,
            out,
            points,
            faces: along,
            lids: (first, Some(next)),
            ball: 0.0,
            lip,
            seams,
          })
        }
        true
      }
      Cylinder(frame~, ..) => {
        let axis = frame.x_axis.cross(frame.y_axis)
        let r = frame.origin - origin
        axis.cross(out).len() < 1.0e-9 &&
        (r - out.scale(r.dot(out))).len() < slack
      }
      _ =>
        match f.round_shape() {
          Some(Slope(center~, axis~, ..)) => {
            let r = center - origin
            axis.cross(out).len() < 1.0e-9 &&
            (r - out.scale(r.dot(out))).len() < slack
          }
          // a rounded mouth
          Some(Ring(center~, axis~, major~, minor~)) => {
            let r = center - origin
            lip = minor
            along.is_empty() &&
            axis.cross(out).len() < 1.0e-9 &&
            (r + out.scale(minor)).len() < slack &&
            (major - radius).abs() < slack
          }
          Some(Ball(center~, ..)) => {
            let r = center - origin
            rims.is_empty() && (r - out.scale(r.dot(out))).len() < slack
          }
          _ => false
        }
    }
    guard round && one else { return None }
    face = next
    along.push(face)
    seams.push((self.seam_way(face, origin, out), pieces.length() > 1))
    guard rims is [rim, ..] else {
      // the bottom: flat, the point of a cone, or a ball's lowest
      let (r, z) = at(points, points.length() - 1)
      let mut ball = 0.0
      let end = match f.round_shape() {
        Some(Slope(center~, axis~, radius~, slope~)) => {
          guard slope.abs() > 1.0e-9 else { return None }
          (center - axis.scale(radius / slope) - origin).dot(out)
        }
        Some(Ball(center~, radius~)) => {
          ball = radius
          (center - origin).dot(out) - radius
        }
        _ => {
          guard f.surface is Plane(..) else { return None }
          z
        }
      }
      guard r > slack && end <= z else { return None }
      points.push((0.0, end))
      return Some({
        origin,
        out,
        points,
        faces: along,
        lids: (first, None),
        ball,
        lip,
        seams,
      })
    }
    guard self.hoop_pieces(rim, origin, out) is Some((h, _)) else {
      return None
    }
    points.push((h.radius, h.up))
    edge = rim
  }
  None
}

///|
/// The hole as a solid, its faces `wall` further into the material and its ends `past` outside the
/// faces it is sunk in; and the body's face each of its own is of, -1 for the ends.
fn TurnedHole::solid(
  self : TurnedHole,
  wall : Double,
  past : Double,
) -> (@brep.Brep, Array[Int32], Array[(Double, Double)]) raise DressError {
  let no = () => {
    NotCovered("walls round a turned hole that leave no room for an edge")
  }
  // (the ball at the end goes on its own)
  let n = self.faces.length() - (if self.ball > 0.0 { 1 } else { 0 })
  // each piece of the outline moved out: a point of it and its way on
  let lines : Array[((Double, Double), (Double, Double))] = []
  for k in 0..<n {
    let (r0, z0) = at(self.points, k)
    let (r1, z1) = at(self.points, k + 1)
    let (dr, dz) = (r1 - r0, z1 - z0)
    let run = (dr * dr + dz * dz).sqrt()
    guard run > 1.0e-9 else { raise no() }
    let (dr, dz) = (dr / run, dz / run)
    lines.push(((r0 - dz * wall, z0 + dr * wall), (dr, dz)))
  }
  let level = (k : Int32, z : Double) => {
    let ((r0, z0), (dr, dz)) = at(lines, k)
    guard dz.abs() > 1.0e-9 else { raise no() }
    (r0 + dr * (z - z0) / dz, z)
  }
  let line = (a : (Double, Double), b : (Double, Double)) => {
    let s : @values.Seg2 = Line(a=v2(a.0, a.1), b=v2(b.0, b.1))
    s
  }
  let segs : Array[@values.Seg2] = []
  let of : Array[Int32] = []
  let starts : Array[(Double, Double)] = []
  let add = (s : @values.Seg2, face : Int32, start : (Double, Double)) => {
    segs.push(s)
    of.push(face)
    starts.push(start)
  }
  // (grown, it goes on straight from half a wall outside the face, not wider and wider)
  // a mouth rounded by less than the wall leaves nothing round
  let first = if self.lip > 0.0 { 1 } else { 0 }
  // (a dimple is all ball)
  let dimple = n == 0 && self.ball > 0.0
  guard first < n || dimple else { raise no() }
  let round = self.lip - wall > 1.0e-9
  let mouth = if round {
    (at(self.points, 0).0, -wall)
  } else if dimple {
    let (up, grown) = (
      -0.5 * wall - (at(self.points, 1).1 + self.ball),
      self.ball + wall,
    )
    let across = grown * grown - up * up
    guard across > 1.0e-9 else { raise no() }
    (across.sqrt(), -0.5 * wall)
  } else {
    level(first, 0.5 * wall)
  }
  if past > 0.0 {
    add(line((0.0, past), (mouth.0, past)), -1, (0.0, past))
    add(line((mouth.0, past), mouth), -1, (mouth.0, past))
  } else {
    add(line((0.0, mouth.1), mouth), -1, (0.0, mouth.1))
  }
  let mut here = mouth
  if round {
    let size = self.lip - wall
    add(
      Arc(
        center=v2(mouth.0, -self.lip),
        radius=size,
        start=0.5 * PI,
        sweep=0.5 * PI,
      ),
      at(self.faces, 0),
      here,
    )
    here = (mouth.0 - size, -self.lip)
  }
  for k in first..<n {
    let ((r0, z0), (dr, dz)) = at(lines, k)
    let end = if k + 1 < n {
      let ((r1, z1), (er, ez)) = at(lines, k + 1)
      let turn = dr * ez - dz * er
      guard turn.abs() > 1.0e-9 else { raise no() }
      let s = ((r1 - r0) * ez - (z1 - z0) * er) / turn
      (r0 + dr * s, z0 + dz * s)
    } else if self.ball > 0.0 {
      // to the ball: where the line meets it, the nearer to where it did
      let (r1, z1) = at(self.points, n)
      let grown = self.ball + wall
      let z = z0 - (at(self.points, n + 1).1 + self.ball)
      let b = r0 * dr + z * dz
      let c = r0 * r0 + z * z - grown * grown
      let d = b * b - c
      guard d > -1.0e-9 * grown * grown else { raise no() }
      let d = fmax(d, 0.0).sqrt()
      let was = (r1 - r0) * dr + (z1 - z0) * dz
      let s = if (-b - d - was).abs() < (-b + d - was).abs() {
        -b - d
      } else {
        -b + d
      }
      (r0 + dr * s, z0 + dz * s)
    } else if self.lids.1 is Some(_) {
      let (_, z) = at(self.points, n)
      level(k, z - 0.5 * wall)
    } else if dz.abs() < 1.0e-9 {
      (0.0, z0)
    } else {
      // where the wall leaves the ball round the point
      let (_, z) = at(self.points, n)
      (-dz * wall, z + dr * wall)
    }
    guard (end.0 - here.0) * dr + (end.1 - here.1) * dz > 1.0e-6 &&
      end.0 > -1.0e-12 else {
      raise no()
    }
    add(line(here, end), at(self.faces, k), here)
    here = end
  }
  let last = at(self.points, self.faces.length())
  if self.ball > 0.0 {
    let (center, radius) = (last.1 + self.ball, self.ball + wall)
    let start = @det.atan2(here.1 - center, here.0)
    add(
      Arc(center=v2(0.0, center), radius~, start~, sweep=-0.5 * PI - start),
      at(self.faces, n),
      here,
    )
    here = (0.0, center - radius)
  } else if self.lids.1 is Some(_) {
    if past > 0.0 {
      add(line(here, (here.0, last.1 - past)), -1, here)
      here = (here.0, last.1 - past)
    }
    add(line(here, (0.0, here.1)), -1, here)
    here = (0.0, here.1)
  } else if here.0 > 1.0e-9 {
    guard wall > 0.0 else { raise no() }
    let start = @det.atan2(here.1 - last.1, here.0)
    add(
      Arc(center=v2(0.0, last.1), radius=wall, start~, sweep=-0.5 * PI - start),
      at(self.faces, n - 1),
      here,
    )
    here = (0.0, last.1 - wall)
  }
  starts.push(here)
  // it is cut across where a circle lies in pieces, so that it does here too
  let cuts : Array[Int32] = []
  if wall > 0.0 {
    for i in 1..<segs.length() {
      let z = starts[i].1
      if of[i] != of[i - 1] &&
        place_of(self.faces, f => f == of[i]) is Some(k) &&
        at(self.seams, k).1 &&
        starts[:i].iter().all(q => q.1 >= z - 1.0e-9) &&
        starts[i:].iter().all(q => q.1 <= z + 1.0e-9) {
        cuts.push(i)
      }
    }
  }
  cuts.push(segs.length())
  let mut whole : (@brep.Brep, Array[Int32])? = None
  let mut start = 0
  for end in cuts {
    let part : Array[@values.Seg2] = []
    let faces : Array[Int32] = []
    let (first, top) = at(starts, start)
    let (last, low) = at(starts, end)
    let mut way : @values.Vec3? = None
    if first > 1.0e-9 {
      part.push(line((0.0, top), (first, top)))
      faces.push(-1)
    }
    for i in start..<end {
      part.push(at(segs, i))
      let f = at(of, i)
      faces.push(f)
      if way is None && place_of(self.faces, q => q == f) is Some(k) {
        way = at(self.seams, k).0
      }
    }
    if last > 1.0e-9 {
      part.push(line((last, low), (0.0, low)))
      faces.push(-1)
    }
    part.push(line((0.0, low), (0.0, top)))
    faces.push(-1)
    let made = @primitives.revolve_region(
      {
        origin: self.origin,
        x: way.unwrap_or(@geom.Vec3Geom::any_perp(self.out)),
        y: self.out,
      },
      { outer: { segs: part, }, holes: [], },
      @values.vec2_zero,
      v2(0.0, 1.0),
      @values.TAU,
    ) catch {
      e => raise NotCovered(e.message())
    }
    let from = made.origins.map(o => {
      match o {
        Segment(loop_=0, segments=[k, ..]) => at(faces, k)
        _ => -1
      }
    })
    whole = match whole {
      None => Some((made.brep, from))
      Some((body, old)) => {
        let (next, origins) = combined(body, made.brep, Union)
        Some(
          (
            next,
            origins.map(o => {
              match o {
                [(0, i), ..] => at(old, i)
                [(_, i), ..] => at(from, i)
                [] => -1
              }
            }),
          ),
        )
      }
    }
    start = end
  }
  guard whole is Some(whole) else { raise no() }
  (whole.0, whole.1, starts)
}

///|
/// How wide an outline is at the height `z`, where it reaches that.
fn width_at(outline : Array[(Double, Double)], z : Double) -> Double? {
  let mut wide : Double? = None
  for i in 1..<outline.length() {
    let (r0, z0) = outline[i - 1]
    let (r1, z1) = outline[i]
    if (z0 - z) * (z1 - z) <= 0.0 {
      let r = if z0 == z1 {
        fmax(r0, r1)
      } else {
        r0 + (r1 - r0) * (z - z0) / (z1 - z0)
      }
      wide = Some(fmax(wide.unwrap_or(0.0), r))
    }
  }
  wide
}

///|
/// Walls round two holes side by side that run into each other, by however little, have to meet
/// at an edge of the made body: a crossing only a hair deep is easily missed.
fn walls_meet(
  made : @brep.Brep,
  faces : Array[FaceFrom],
  holes : Array[(TurnedHole, Array[(Double, Double)])],
  opened : Array[Int32],
  wall : Double,
) -> Unit raise DressError {
  let result = Draft::reading(made)
  // the heights between which there is a hollow round a hole
  let span = (h : TurnedHole) => {
    let top = if opened.contains(h.lids.0) { 0.0 } else { -wall }
    let low = match h.lids.1 {
      Some(f) =>
        at(h.points, h.points.length() - 1).1 +
        (if opened.contains(f) { 0.0 } else { wall })
      None => @double.neg_infinity
    }
    (low, top)
  }
  for i, a in holes {
    for b in holes[i + 1:] {
      let (a, outline) = a
      let (b, other) = b
      let way = a.out.dot(b.out)
      guard a.out.cross(b.out).len() < 1.0e-9 else { continue }
      let off = b.origin - a.origin
      let up = off.dot(a.out)
      let apart = (off - a.out.scale(up)).len()
      let there = (z : Double) => (z - up) * way
      let (low, top) = span(a)
      let (l, t) = span(b)
      let heights = [low, top, up + l * way, up + t * way]
      for q in outline {
        heights.push(q.1)
      }
      for q in other {
        heights.push(up + q.1 * way)
      }
      let mut deep = 0.0
      for z in heights {
        if z >= low && z <= top && there(z) >= l && there(z) <= t {
          if width_at(outline, z) is Some(r) &&
            width_at(other, there(z)) is Some(s) {
            deep = fmax(deep, r + s - apart)
          }
        }
      }
      guard deep > 1.0e-9 else { continue }
      let of = (e : Int32, h : TurnedHole) => {
        at(faces, e) is Inner(f) && h.faces.contains(f)
      }
      let mut met = false
      for e in 0..<result.edges.length() {
        let (c, d) = result.sides_of(e)
        if (of(c, a) && of(d, b)) || (of(c, b) && of(d, a)) {
          met = true
          break
        }
      }
      guard met else {
        raise NotCovered(
          "walls round two holes that only just run into each other",
        )
      }
    }
  }
}

// A body's faces as Convert to Sheet Metal and Recognize read them: planes and cylinders, their
// outlines, the edges between them, and which face lies behind which. Ported from `Shape`,
// `face_chart`, `level_of` and the first part of `read_surfaces` of
// crates/doc/src/sheet_surface_convert.rs.

///|
/// A cylindrical face: `inward` when its material lies toward the axis.
priv struct Barrel {
  origin : @values.Vec3
  axis : @values.Vec3
  x : @values.Vec3
  radius : Double
  inward : Bool
}

///|
priv enum Skin {
  Plain(Flank)
  Round(Barrel)
  Taper(Horn)
  /// Why it can't be a panel in the original either.
  Bad(String)
  /// What this port can't read of it.
  Unread(String)
}

///|
/// An edge as a body has it: its two ends, and its circle's centre, axis and turn from the first
/// to the second where it is one.
priv struct Rim {
  a : @values.Vec3
  b : @values.Vec3
  round : (@values.Vec3, @values.Vec3, Double)?
  known : Bool
  /// Points along it from the first end to the second, where it is no line and no circle.
  way : Array[@values.Vec3]
}

///|
priv struct Skins {
  body : @brep.Brep
  skins : Array[Skin]
  rims : Array[Rim]
  /// The two faces each edge lies between, one twice for a face's own seam.
  pairs : Array[(Int32, Int32)?]
  /// Each face's edges to others in the edges' order, with the face beyond.
  beside : Array[Array[(Int32, Int32)]]
  tol : Double
  near : Double
}

///|
fn Rim::of(
  b : @brep.Brep,
  e : @brep.Edge,
  sag : Double,
) -> Rim raise SheetError {
  let a = at(b.vertices, e.vertices.0).point
  let z = at(b.vertices, e.vertices.1).point
  match e.curve {
    Line(..) => { a, b: z, round: None, known: true, way: [], }
    Circle(frame~, ..) => {
      let c = frame.origin
      let axis = frame.x_axis.cross(frame.y_axis)
      let turn = @det.atan2((a - c).cross(z - c).dot(axis), (a - c).dot(z - c))
      let turn = if turn <= 1.0e-9 { turn + TAU } else { turn }
      { a, b: z, round: Some((c, axis, turn)), known: true, way: [], }
    }
    _ =>
      {
        a,
        b: z,
        round: None,
        known: false,
        way: rim_points(e, sag).map(p => p.1),
      }
  }
}

///|
/// The edge's point `s` of the way along it.
fn Rim::point(self : Rim, s : Double) -> @values.Vec3 {
  let n = self.way.length()
  if n >= 2 {
    let at = fmax(0.0, fmin(1.0, s)) * (n - 1).to_double()
    let k = Int32::min(at.floor().to_int(), n - 2)
    return self.way[k].lerp(self.way[k + 1], at - k.to_double())
  }
  match self.round {
    None => self.a.lerp(self.b, s)
    Some((c, axis, turn)) => {
      let d = self.a - c
      let (sin, cos) = @det.sin_cos(turn * s)
      c + d.scale(cos) + axis.cross(d).scale(sin)
    }
  }
}

///|
fn Rim::distance(self : Rim, p : @values.Vec3) -> Double {
  let to_line = (a : @values.Vec3, b : @values.Vec3) => {
    let d = b - a
    let l = d.dot(d)
    let s = if l > 0.0 { fmax(0.0, fmin(1.0, (p - a).dot(d) / l)) } else { 0.0 }
    (a + d.scale(s)).dist(p)
  }
  if self.way.length() >= 2 {
    let mut best = @double.infinity
    for k in 1..<self.way.length() {
      best = fmin(best, to_line(self.way[k - 1], self.way[k]))
    }
    return best
  }
  match self.round {
    None => to_line(self.a, self.b)
    Some((c, axis, turn)) => {
      let d = self.a - c
      let flat = p - c - axis.scale((p - c).dot(axis))
      let to = @det.atan2(d.cross(flat).dot(axis), d.dot(flat))
      let to = if to < 0.0 { to + TAU } else { to }
      if to <= turn {
        self.point(to / turn).dist(p)
      } else {
        fmin(self.a.dist(p), self.b.dist(p))
      }
    }
  }
}

///|
/// The outward normal at a point of the face.
fn Skin::out(self : Skin, p : @values.Vec3) -> @values.Vec3? {
  match self {
    Plain(f) => Some(-f.place.z)
    Round(b) => {
      let off = p - b.origin
      let away = (off - b.axis.scale(off.dot(b.axis)))
        .normalized()
        .unwrap_or(b.axis)
      Some(if b.inward { away } else { -away })
    }
    Taper(c) => Some(c.out(p))
    _ => None
  }
}

///|
/// The body's faces, their material outside them where `outward`.
fn Skins::of(b : @brep.Brep, outward : Bool) -> Skins raise SheetError {
  let size = size_of_body(b)
  guard size.is_finite() && size > 0.0 else {
    raise Refused("the body has no size")
  }
  let ways = facings(b)
  let rims = b.edges.map(e => Rim::of(b, e, fmax(size * 1.0e-4, 1.0e-4)))
  let skins = Array::makei(b.faces.length(), i => {
    let forward = at(ways, i) != outward
    match at(b.faces, i).surface {
      Plane(..) | PlaneThrough(..) =>
        try flank(b, i, forward) catch {
          NotCovered(why) => Unread(why)
          _ => Unread("a plane that can't be read")
        } noraise {
          Some(f) => Plain(f)
          None => Unread("a plane that can't be read")
        }
      Cylinder(frame~, radius~) => {
        let axis = frame.x_axis.cross(frame.y_axis)
        let on : Barrel = {
          origin: frame.origin,
          axis,
          x: frame.x_axis,
          radius,
          inward: true,
        }
        let away = match
          away_as_used(at(b.faces, i), rims, frame.origin, axis) {
          Some(away) => Some(away)
          None => away_by_turn(b, i, p => on.params(p))
        }
        match away {
          Some(away) => Round({ ..on, inward: away == forward, })
          None => Unread("a cylinder that ends in no arc")
        }
      }
      Cone(frame~, radius_at_origin~, half_angle~) => {
        let axis = frame.x_axis.cross(frame.y_axis)
        let apex = frame.origin -
          axis.scale(radius_at_origin / @det.tan(half_angle))
        let on : Horn = {
          apex,
          axis: if half_angle < 0.0 {
            -axis
          } else {
            axis
          },
          half: half_angle.abs(),
          inward: true,
        }
        match away_by_turn(b, i, p => on.params(p)) {
          Some(away) => Taper({ ..on, inward: away == forward, })
          None => Unread("a cone")
        }
      }
      Sphere(..) | Torus(..) | BallPatch(..) =>
        Bad("a sphere or a torus is not developable")
      _ =>
        Bad(
          "not supported yet: a free-form face, whose flat has no closed form (#15743)",
        )
    }
  })
  let pairs = b.edges.map(e => {
    match e.uses {
      [x, y] => Some((x.face, y.face))
      _ => None
    }
  })
  let beside : Array[Array[(Int32, Int32)]] = b.faces.map(_ => [])
  for e, p in pairs {
    guard p is Some((x, y)) else { continue }
    at(beside, x).push((e, y))
    if x != y {
      at(beside, y).push((e, x))
    }
  }
  {
    body: b,
    skins,
    rims,
    pairs,
    beside,
    tol: fmax(size * 1.0e-6, 1.0e-6),
    near: fmax(size * 2.0e-3, 1.0e-3),
  }
}

///|
/// Whether the side a cylindrical face's outline runs round counter-clockwise is the one away
/// from its axis, read at an arc its lower end has. None where it has no such arc.
fn away_as_used(
  face : @brep.Face,
  rims : Array[Rim],
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> Bool? raise SheetError {
  let along = (p : @values.Vec3) => (p - origin).dot(axis)
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      let r = at(rims, u.edge)
      low = fmin(low, fmin(along(r.a), along(r.b)))
      high = fmax(high, fmax(along(r.a), along(r.b)))
    }
  }
  let small = (high - low).abs() * 1.0e-9 + 1.0e-12
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      let r = at(rims, u.edge)
      guard r.round is Some((c, turning, _)) &&
        turning.dot(axis).abs() > 1.0 - 1.0e-9 &&
        along(r.a) - low <= small else {
        continue
      }
      // The face lies along the axis from here, on the outline's left.
      let way = turning.cross(r.a - c)
      let way = if u.forward { way } else { -way }
      return Some(way.cross(axis).dot(r.a - c) > 0.0)
    }
  }
  None
}

///|
/// Halfway along the first edge of the face's outline: `face_point`.
fn Skins::point_of(self : Skins, f : Int32) -> @values.Vec3 raise SheetError {
  for l in at(self.body.faces, f).loops {
    if l is Edges(edges~) && edges.get(0) is Some(u) {
      return at(self.rims, u.edge).point(0.5)
    }
  }
  v3(0.0, 0.0, 0.0)
}

///|
/// The outline of a cylindrical face in the chart of `on`, a cylinder of the same axis: along
/// the axis and the angle round it, unwrapped. None where it isn't bounded by lines along and
/// arcs square across, or closes round.
fn Skins::rolled_out(
  self : Skins,
  f : Int32,
  on : Barrel,
) -> (@values.Region2, Array[(Int32, @values.Vec2, @values.Vec2)])? raise SheetError {
  let y = on.axis.cross(on.x)
  let loops : Array[@values.Loop2] = []
  let uses = []
  for l in at(self.body.faces, f).loops {
    guard l is Edges(edges~) else { return None }
    let mut angle : Double? = None
    let mut first : @values.Vec2? = None
    let segs : Array[@values.Seg2] = []
    for u in edges {
      let rim = at(self.rims, u.edge)
      guard rim.known else { return None }
      let (p, q) = if u.forward { (rim.a, rim.b) } else { (rim.b, rim.a) }
      let x = (p : @values.Vec3) => (p - on.origin).dot(on.axis)
      let from = match angle {
        Some(a) => a
        None => @det.atan2((p - on.origin).dot(y), (p - on.origin).dot(on.x))
      }
      let to = match rim.round {
        None => {
          guard (q - p).cross(on.axis).len() <= 1.0e-6 * (q - p).len() else {
            return None
          }
          from
        }
        Some((_, axis, turn)) => {
          let along = axis.dot(on.axis)
          guard along.abs() > 1.0 - 1.0e-9 else { return None }
          from + (if (along > 0.0) == u.forward { turn } else { -turn })
        }
      }
      let (a, b) = (v2(x(p), from), v2(x(q), to))
      if first is None {
        first = Some(a)
      }
      // The next edge starts exactly where this one ends.
      let a = match segs.last() {
        Some(s) => s.end()
        None => a
      }
      segs.push(Line(a~, b~))
      uses.push((u.edge, a, b))
      angle = Some(to)
    }
    guard first is Some(first) &&
      segs.last() is Some(Line(a~, b~)) &&
      b.dist2(first) <= self.tol * 10.0 else {
      return None
    }
    segs[segs.length() - 1] = Line(a~, b=first)
    loops.push({ segs, })
  }
  guard !loops.is_empty() else { return None }
  let mut outer = 0
  for i, l in loops {
    if l.signed_area().abs() > at(loops, outer).signed_area().abs() {
      outer = i
    }
  }
  let holes = []
  for i, l in loops {
    if i != outer {
      holes.push(l.ccw().run_back())
    }
  }
  Some(({ outer: at(loops, outer).ccw(), holes, }, uses))
}

///|
/// How deep face `g` lies behind face `f` where the two are level, a parallel plane or a cylinder
/// of the same axis, and whether it faces the same way: `level_of`.
fn Skins::level(
  self : Skins,
  f : Int32,
  g : Int32,
) -> (Double, Bool)? raise SheetError {
  match (at(self.skins, f), at(self.skins, g)) {
    (Plain(x), Plain(y)) =>
      if x.place.z.cross(y.place.z).len() <= 1.0e-9 {
        Some(
          (
            (y.place.shift - x.place.shift).dot(x.place.z),
            x.place.z.dot(y.place.z) > 0.0,
          ),
        )
      } else {
        None
      }
    (Round(x), Round(y)) =>
      if one_axis(x, y, self.tol) {
        let deep = x.radius - y.radius
        Some((if x.inward { deep } else { -deep }, x.inward == y.inward))
      } else {
        None
      }
    (Taper(x), Taper(y)) => {
      let off = y.apex - x.apex
      let along = off.dot(x.axis)
      if x.axis.dot(y.axis) >= 1.0 - 1.0e-9 &&
        (x.half - y.half).abs() <= 1.0e-9 &&
        (off - x.axis.scale(along)).len() <= self.tol * 10.0 {
        let deep = along * @det.sin(x.half)
        Some((if x.inward { deep } else { -deep }, x.inward == y.inward))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
fn one_axis(x : Barrel, y : Barrel, tol : Double) -> Bool {
  let off = y.origin - x.origin
  x.axis.cross(y.axis).len() <= 1.0e-9 &&
  (off - x.axis.scale(off.dot(x.axis))).len() <= tol * 10.0
}

///|
/// Face `g`'s outline as it lies on face `f`, level with it.
fn Skins::laid_on(
  self : Skins,
  f : Int32,
  g : Int32,
  own : @values.Region2,
) -> @values.Region2 raise SheetError {
  match (at(self.skins, f), at(self.skins, g)) {
    (Plain(x), Plain(y)) => on_plane(x.place, y)
    (Round(x), Round(y)) => {
      let (r, _, _) = self.wound_chart(g, p => x.params(p), radius=y.radius)
      covering(own, r)
    }
    (Taper(x), Taper(y)) => {
      let on : Horn = { ..x, apex: y.apex, }
      let (r, _, _) = self.wound_chart(g, p => on.params(p))
      let by = (y.apex - x.apex).dot(x.axis) * @det.cos(x.half)
      covering(own, moved_by(r, v2(by, 0.0)))
    }
    _ => raise Broken("faces that are not level")
  }
}

///|
/// An outline round an axis, laid a turn either way where that covers more of `own`.
fn covering(
  own : @values.Region2,
  r : @values.Region2,
) -> @values.Region2 raise SheetError {
  let mut best = (-1.0, r)
  for k in [0.0, -TAU, TAU] {
    let moved = moved_by(r, v2(0.0, k))
    let met = own.area() - area_of(minus([own], [moved]))
    if met > best.0 {
      best = (met, moved)
    }
  }
  best.1
}

///|
fn moved_by(r : @values.Region2, by : @values.Vec2) -> @values.Region2 {
  carried(@geom.rigid2_identity.then_shift(by), r)
}

///|
/// The outline of `g` in the plane `place`, along whose normal it lies.
fn on_plane(place : @geom.Rigid3, g : Flank) -> @values.Region2 {
  let back = place.inverse()
  let o = back.point(g.place.shift)
  let along = (d : @values.Vec3) => v2(d.dot(place.x), d.dot(place.y))
  let (x, y) = (along(g.place.x), along(g.place.y))
  let onto = (p : @values.Vec2) => v2(o.x, o.y) + x.scale(p.x) + y.scale(p.y)
  let turn = @det.atan2(x.y, x.x)
  let over = x.cross2(y) < 0.0
  let seg = (s : @values.Seg2) => charted_seg(s, onto, turn, over)
  let loop_of = (l : @values.Loop2) => {
    ({ segs: l.segs.map(seg), } : @values.Loop2).ccw()
  }
  {
    outer: loop_of(g.region.outer),
    holes: g.region.holes.map(h => loop_of(h).run_back()),
  }
}

///|
/// For each face, the one that faces back at it from inside its material, met first over the
/// most of its area, and how far behind it lies.
fn Skins::behinds(self : Skins) -> Array[(Double, Int32)?] raise SheetError {
  let n = self.skins.length()
  Array::makei(n, f => {
    let found = []
    for g in 0..<n {
      if g != f && self.level(f, g) is Some((depth, false)) && depth > self.tol {
        found.push((depth, g))
      }
    }
    if found.is_empty() {
      return None
    }
    stable_sort(found, (a, b) => a.0.compare(b.0))
    guard self.chart_of(f) is Some(own) else { return None }
    let mut open = [own]
    let mut best = (0.0, 0.0, -1)
    for x in found {
      if best.2 >= 0 && area_of(open) <= best.0 {
        break
      }
      let laid = self.laid_on(f, x.1, own) catch {
        Refused(_) => continue
        why => raise why
      }
      let left = minus(open, [laid])
      let met = area_of(open) - area_of(left)
      if met <= 1.0e-12 * area_of(open) {
        continue
      }
      if met > self.tol * self.tol && met > best.0 {
        best = (met, x.0, x.1)
      }
      open = left
      if open.is_empty() {
        break
      }
    }
    if best.2 >= 0 {
      Some((best.1, best.2))
    } else {
      None
    }
  })
}

///|
/// Whether two faces run on smoothly across edge `e`.
fn Skins::smooth(
  self : Skins,
  e : Int32,
  f : Int32,
  g : Int32,
) -> Bool raise SheetError {
  let m = at(self.rims, e).point(0.5)
  match (at(self.skins, f).out(m), at(self.skins, g).out(m)) {
    (Some(a), Some(b)) => @det.acos(fmax(-1.0, fmin(1.0, a.dot(b)))) <= 1.0e-6
    _ => false
  }
}

///|
/// How far `p` is from a face; none for one that can't be read.
fn Skins::distance(
  self : Skins,
  f : Int32,
  p : @values.Vec3,
) -> Double? raise SheetError {
  match at(self.skins, f) {
    Plain(x) => {
      let q = x.place.inverse().point(p)
      let side = away_from(x.region, v2(q.x, q.y))
      Some((q.z * q.z + side * side).sqrt())
    }
    Round(x) => {
      let off = p - x.origin
      let away = off - x.axis.scale(off.dot(x.axis))
      let q = x.params(p)
      let mut best = @double.infinity
      for u in self.beside[f] {
        best = fmin(best, at(self.rims, u.0).distance(p))
      }
      match (self.chart_of(f) catch { _ => None }) {
        Some(r) =>
          if [0.0, -TAU, TAU].any(k => r.holds(q + v2(0.0, k))) {
            best = fmin(best, (away.len() - x.radius).abs())
          }
        None => {
          // between its ends
          let mut lo = @double.infinity
          let mut hi = @double.neg_infinity
          for u in self.beside[f] {
            for p in [at(self.rims, u.0).a, at(self.rims, u.0).b] {
              lo = fmin(lo, (p - x.origin).dot(x.axis))
              hi = fmax(hi, (p - x.origin).dot(x.axis))
            }
          }
          if q.x >= lo && q.x <= hi {
            best = fmin(best, (away.len() - x.radius).abs())
          }
        }
      }
      Some(best)
    }
    Taper(x) => {
      let mut best = @double.infinity
      for u in self.beside[f] {
        best = fmin(best, at(self.rims, u.0).distance(p))
      }
      let q = x.params(p)
      if (self.chart_of(f) catch { _ => None }) is Some(r) &&
        [0.0, -TAU, TAU].any(k => r.holds(q + v2(0.0, k))) {
        best = fmin(best, x.off(p))
      }
      Some(best)
    }
    _ => None
  }
}

///|
/// The face at a point, the nearest.
fn Skins::face_at(self : Skins, p : @values.Vec3) -> Int32? raise SheetError {
  let mut best : (Double, Int32)? = None
  for f in 0..<self.skins.length() {
    if self.distance(f, p) is Some(d) &&
      d <= self.near &&
      !(best is Some((x, _)) && x <= d) {
      best = Some((d, f))
    }
  }
  best.map(b => b.1)
}

///|
/// Refuses the pick `p` of face `f` on an edge, where rounding would tell which face it is on.
fn Skins::off_edges(
  self : Skins,
  f : Int32,
  p : @values.Vec3,
) -> Unit raise SheetError {
  guard self.distance(f, p) is Some(least) else { return }
  for g in 0..<self.skins.length() {
    if g != f && self.distance(g, p) is Some(d) && d <= least + 1.0e-9 {
      raise NotCovered("a face picked on an edge")
    }
  }
}

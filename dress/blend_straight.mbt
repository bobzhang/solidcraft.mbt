// New in this port, not ported: rounds and chamfers of straight edges between flat faces, built
// directly on the record. The original's blend engine (solidcore-ops/src/blend.rs and
// solidcore-blend) rolls a ball along any edge; here each blended edge becomes one strip, and
// the four ways strips end are written out: at a flat face, at a mitre with one other strip,
// at a ball where three rounds meet. Face order, loop starts, parameters, extents and
// tolerances are those of bodies SolidCraft made.

///|
/// What a blended edge becomes.
priv enum Cut {
  /// A round of this radius.
  Round(Double)
  /// A flat, so far back along the face the edge runs forward on, and along the other.
  Flat(Double, Double)
}

///|
/// How far the blend's own edges and vertices may be off, over the body's tolerance.
const BLEND_TOLERANCE : Double = 4.0

///|
/// How a strip ends.
priv enum End {
  /// At a flat face: the plane through the vertex with this outward normal.
  Face(face~ : Int32)
  /// Square to its edge, on a flat cap of its own, where the edge runs on almost smoothly into
  /// one that isn't blended and the side `shared` of the strip widens there.
  Cap(face~ : Int32, shared~ : Int32)
  /// Mitred with strip `other`.
  Mitre
  /// Where another strip runs on smoothly: one section for both.
  Join
  /// At the ball about this centre.
  Ball(center~ : @values.Vec3)
  /// On its own section, at a turn swept about the side edge there.
  Swept
  /// Beside a chamfer that turns the other way, at a face of their corner's own (ridge_valley.mbt).
  /// `trims`: whether this one's line cuts the third edge back, and not that edge run on.
  Closing(trims~ : Bool)
  /// Where three chamfers' planes meet in a point: that point, and the edges there from sides 0 and
  /// 1's contacts, once made.
  Peak(apex~ : @values.Vec3, edges~ : Array[Int32])
}

///|
/// One blended edge.
priv struct Strip {
  pick : Int32
  edge : Int32
  cut : Cut
  concave : Bool
  /// Along the edge, from its start vertex, a unit vector.
  d : @values.Vec3
  start : @values.Vec3
  length : Double
  /// The faces of sides 0 and 1.
  faces : (Int32, Int32)
  /// Each side's face's outward normal, and the direction in that face away from the edge.
  normals : (@values.Vec3, @values.Vec3)
  into : (@values.Vec3, @values.Vec3)
  /// How far each contact line is from the edge.
  back : (Double, Double)
  /// A round's half-angle cosine: the weight of its arcs' middle control point.
  weight : Double
  /// A round's axis, less the edge: where the ball's centre is for the edge point 0.
  center : @values.Vec3
  /// The turn from side 0's contact to side 1's.
  turn : Double
  /// At each end: how it ends, its section plane's normal, a point of that plane, and how far
  /// along the edge each contact line stops.
  ends : Array[StripEnd]
  /// Whether the strip runs against its edge, as it may in a chain.
  reversed : Bool
  /// Along an arc: the rest of it.
  arc : Arc?
  /// Beside a cylinder: the rest of its section.
  bent : Bent?
  /// Of a round that is smooth to the second order: its section.
  smooth : Smooth?
}

///|
priv struct StripEnd {
  how : End
  normal : @values.Vec3
  point : @values.Vec3
  /// Along the edge: side 0's contact, the edge itself, side 1's contact.
  reach : (Double, Double, Double)
  /// The vertices at sides 0 and 1.
  mut vertices : (Int32, Int32)
  /// The edge across the strip's end, and whether it runs from side 0 to side 1.
  mut edge : Int32
  mut outward : Bool
  /// Where the end isn't square: its curve.
  level : Level?
}

///|
/// The plane of a face, its normal pointing out of the body.
fn Draft::flat_face(
  self : Draft,
  i : Int32,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let f = at(self.faces, i)
  guard f.surface is Plane(origin~, u_axis~, v_axis~) else {
    raise NotCovered("a blend beside a curved face")
  }
  let n = u_axis.cross(v_axis)
  (origin, if f.forward { n } else { -n })
}

///|
/// The two faces of an edge: the one that runs along it (as the shell sees it), then the other.
fn Draft::edge_faces(
  self : Draft,
  edge : Int32,
) -> (Int32, Int32) raise DressError {
  let mut along : Int32? = None
  let mut against : Int32? = None
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        if q.edge == edge {
          if q.forward == f.forward {
            along = Some(i)
          } else {
            against = Some(i)
          }
        }
      }
    }
  }
  guard along is Some(a) && against is Some(b) && a != b else {
    raise NotCovered("an edge without two faces")
  }
  (a, b)
}

///|
/// The section of a blend square to an edge that runs along `d`, between faces with the outward
/// normals `na`, on which the edge runs forward, and `nb`.
fn section_of(
  d : @values.Vec3,
  na : @values.Vec3,
  nb : @values.Vec3,
  cut : Cut,
) -> Slice raise DressError {
  let ma = na.cross(d)
  let mb = d.cross(nb)
  // how the other face leaves the first: below it is a ridge, above it a valley
  let lean = mb.dot(na)
  guard lean.abs() > 1.0e-6 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  let concave = lean > 0.0
  let (n0, n1, m0, m1) = if concave && cut is Round(_) {
    (nb, na, mb, ma)
  } else {
    (na, nb, ma, mb)
  }
  let c = m0.dot(m1)
  let (back, weight, center, turn) = match cut {
    Round(r) => {
      let t = r * ((1.0 + c) / (1.0 - c)).sqrt()
      let out = if concave { r } else { -r }
      let x0 = if concave { -n0 } else { n0 }
      let x1 = if concave { -n1 } else { n1 }
      (
        (t, t),
        (0.5 * (1.0 - c)).sqrt(),
        m0.scale(t) + n0.scale(out),
        @det.atan2(x0.cross(x1).len(), x0.dot(x1)),
      )
    }
    Flat(a, b) => ((a, b), 1.0, v3(0.0, 0.0, 0.0), 0.0)
  }
  { d, concave, normals: (n0, n1), into: (m0, m1), back, weight, center, turn, }
}

///|
/// The strip of one edge. `first`: the face it must have on side 0, where a chain says so.
fn strip_of(
  draft : Draft,
  pick : Int32,
  edge : Int32,
  cut : Cut,
  first : Int32?,
) -> Strip raise DressError {
  let e = at(draft.edges, edge)
  guard e.curve is Line(..) else {
    return arc_strip(draft, pick, edge, cut, first)
  }
  let (along, against) = draft.edge_faces(edge)
  let start = at(draft.vertices, e.ends.0).point
  let end = at(draft.vertices, e.ends.1).point
  let d = unit_of(end - start)
  let (na, axis_a) = draft.beside(along, edge, start, d)
  let (nb, axis_b) = draft.beside(against, edge, start, d)
  let (s, bent) = if axis_a is None && axis_b is None {
    (section_of(d, na, nb, cut), None)
  } else {
    let (s, bent) = bent_section(d, na, nb, axis_a, axis_b, cut)
    (s, Some(bent))
  }
  let faces = if s.concave && cut is Round(_) {
    (against, along)
  } else {
    (along, against)
  }
  let reversed = first is Some(f) && f != faces.0
  let s = if reversed { s.turned() } else { s }
  {
    pick,
    edge,
    cut,
    concave: s.concave,
    d: s.d,
    start: if reversed {
      end
    } else {
      start
    },
    length: (end - start).len(),
    faces: if reversed {
      (faces.1, faces.0)
    } else {
      faces
    },
    normals: s.normals,
    into: s.into,
    back: s.back,
    weight: s.weight,
    center: s.center,
    turn: s.turn,
    ends: [],
    reversed,
    arc: None,
    smooth: None,
    bent: if reversed {
      bent.map(b => { ..b, axes: (b.axes.1, b.axes.0), })
    } else {
      bent
    },
  }
}

///|
/// The strips of the cuts: along a chain all have the same face, or the faces that continue it,
/// on side 0.
fn strips_of(
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Strip] raise DressError {
  let on_vertex : Map[Int32, Array[Int32]] = Map([])
  for k, c in cuts {
    let ends = at(draft.edges, c.1).ends
    for v in [ends.0, ends.1] {
      on_vertex.get_or_init(v, () => []).push(k)
    }
  }
  let strips : Array[Strip?] = cuts.map(_ => None)
  for start, c in cuts {
    if at(strips, start) is Some(_) {
      continue
    }
    strips[start] = Some(strip_of(draft, c.0, c.1, c.2, None))
    let queue = [start]
    let mut next = 0
    while queue.get(next) is Some(k) {
      next += 1
      guard at(strips, k) is Some(s) else { continue }
      let ends = at(draft.edges, s.edge).ends
      for v in [ends.0, ends.1] {
        for j in on_vertex.get(v).unwrap_or([]) {
          let (pick, edge, cut) = at(cuts, j)
          if at(strips, j) is Some(_) ||
            draft.turn_at(s.edge, edge, v) >= CHAIN_ANGLE {
            continue
          }
          let faces = draft.edge_faces(edge)
          let between = shared(s.faces, faces)
          let other = if faces.0 == between { faces.1 } else { faces.0 }
          let first = if s.faces.0 == between { between } else { other }
          strips[j] = Some(strip_of(draft, pick, edge, cut, Some(first)))
          queue.push(j)
        }
      }
    }
  }
  let out : Array[Strip] = []
  for s in strips {
    guard s is Some(s) else { raise Broken("an edge without its strip") }
    out.push(s)
  }
  out
}

///|
/// The edge's vertices in the strip's own order.
fn Strip::vertices(
  self : Strip,
  edges : Array[DEdge],
) -> (Int32, Int32) raise DressError {
  let (a, b) = at(edges, self.edge).ends
  if self.reversed {
    (b, a)
  } else {
    (a, b)
  }
}

///|
/// The point `s` along the strip on side 0's contact, the edge, or side 1's contact.
fn Strip::point(self : Strip, side : Int32, s : Double) -> @values.Vec3 {
  let p = self.start + self.d.scale(s)
  match side {
    0 => p + self.into.0.scale(self.back.0)
    2 => p + self.into.1.scale(self.back.1)
    _ => if self.bent is Some(b) { p + b.mid } else { p }
  }
}

///|
/// How far along the strip each of its three lines meets a plane.
fn Strip::meets(
  self : Strip,
  normal : @values.Vec3,
  point : @values.Vec3,
) -> (Double, Double, Double) raise DressError {
  if self.arc is Some(_) {
    // a chain's arcs end square, at one of their two ends
    let s = if (point - self.start).len() < 1.0e-6 { 0.0 } else { 1.0 }
    return (s, s, s)
  }
  let across = normal.dot(self.d)
  guard across.abs() > 1.0e-6 else {
    raise NotCovered("a blend that ends along a face")
  }
  let s = side => (point - self.point(side, 0.0)).dot(normal) / across
  (s(0), s(1), s(2))
}

///|
/// The corners of the faces round a vertex: for each, the face, the edge that arrives and the
/// one that leaves, by the face's own loop.
fn Draft::corners(
  self : Draft,
) -> Array[Array[(Int32, Int32, Int32)]] raise DressError {
  let out : Array[Array[(Int32, Int32, Int32)]] = self.vertices.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for k, q in l {
        let next = at(l, if k + 1 == l.length() { 0 } else { k + 1 })
        at(out, q.end(self)).push((i, q.edge, next.edge))
      }
    }
  }
  out
}

///|
fn third(all : Array[Int32], a : Int32, b : Int32) -> Int32 raise DressError {
  let mut found : Int32? = None
  for x in all {
    if x != a && x != b {
      guard found is None else {
        raise NotCovered("more than three faces at a corner")
      }
      found = Some(x)
    }
  }
  guard found is Some(x) else {
    raise NotCovered("fewer than three faces at a corner")
  }
  x
}

///|
fn shared(a : (Int32, Int32), b : (Int32, Int32)) -> Int32 raise DressError {
  if a.0 == b.0 || a.0 == b.1 {
    a.0
  } else if a.1 == b.0 || a.1 == b.1 {
    a.1
  } else {
    raise NotCovered("blended edges at a corner without a face between them")
  }
}

///|
fn Strip::side_of(self : Strip, face : Int32) -> Int32 {
  if self.faces.0 == face {
    0
  } else {
    2
  }
}

///|
fn Strip::side_values(
  self : Strip,
  side : Int32,
) -> (@values.Vec3, @values.Vec3, Double) {
  if side == 0 {
    (self.normals.0, self.into.0, self.back.0)
  } else {
    (self.normals.1, self.into.1, self.back.1)
  }
}

///|
/// The point at the given distances past three planes through `v`.
fn planes_meet(
  v : @values.Vec3,
  a : (@values.Vec3, Double),
  b : (@values.Vec3, Double),
  c : (@values.Vec3, Double),
) -> @values.Vec3 raise DressError {
  let bc = b.0.cross(c.0)
  let ca = c.0.cross(a.0)
  let ab = a.0.cross(b.0)
  let det = a.0.dot(bc)
  guard det.abs() > 1.0e-6 else {
    raise NotCovered("a corner too flat to blend")
  }
  v + (bc.scale(a.1) + ca.scale(b.1) + ab.scale(c.1)).scale(1.0 / det)
}

///|
/// The flat face an arc's strip and its neighbour share.
fn between_flat(draft : Draft, a : Strip, b : Strip) -> Int32 raise DressError {
  let arc = if a.arc is Some(_) { a } else { b }
  if at(draft.faces, arc.faces.0).surface is Plane(..) {
    arc.faces.0
  } else {
    arc.faces.1
  }
}

///|
/// The height of an edge over its way past vertex `v`: `c1 x + c2 x^2 + c3 x^3` along `d` at the
/// distance `x` along `along`. After `heights` in `run_on_leaves_the_part` of solidcore-blend's
/// blend_corner/end.rs.
fn Draft::heights(
  self : Draft,
  edge : Int32,
  v : Int32,
  along : @values.Vec3,
  d : @values.Vec3,
) -> (Double, Double, Double) raise DressError {
  let e = at(self.edges, edge)
  let t = {
    let t = e.leaving(v)
    if t.dot(along) < 0.0 {
      -t
    } else {
      t
    }
  }
  let (d1, d2, d3) = match e.curve {
    Line(..) => (t, v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 0.0))
    Circle(frame~, radius~) => {
      let bend = (frame.origin - at(self.vertices, v).point).scale(
        1.0 / (radius * radius),
      )
      (t, bend, t.scale(-bend.dot(bend)))
    }
    _ => {
      // by its own parameter from that end, inside its first piece
      let (a, b) = e.interval
      let curve = e.nurbs.unwrap_or(e.curve)
      let (from, to) = if e.ends.0 == v { (a, b) } else { (b, a) }
      let knots = match curve {
        Spline(knots~, ..) | RationalSpline(knots~, ..) => distinct(knots)
        _ => []
      }
      let mut span = (to - from).abs()
      for k in knots {
        let far = (k - from).abs()
        if far > 1.0e-9 * span && (k - from) * (to - from) > 0.0 {
          span = fmin(span, far)
        }
      }
      let step = 0.01 * span * (if to > from { 1.0 } else { -1.0 })
      let turn = if curve_at(curve, from).1.dot(along) < 0.0 {
        -1.0
      } else {
        1.0
      }
      let rate = (k : Double) => curve_at(curve, from + step * k).1
      let (r0, r1, r2, r3, r4) = (
        rate(0.0),
        rate(1.0),
        rate(2.0),
        rate(3.0),
        rate(4.0),
      )
      let second = (r1.scale(48.0) -
      r0.scale(25.0) -
      r2.scale(36.0) +
      r3.scale(16.0) -
      r4.scale(3.0)).scale(1.0 / (12.0 * step))
      let third = (r0.scale(35.0) -
      r1.scale(104.0) +
      r2.scale(114.0) -
      r3.scale(56.0) +
      r4.scale(11.0)).scale(1.0 / (12.0 * step * step))
      (r0.scale(turn), second, third.scale(turn))
    }
  }
  let x1 = d1.dot(along)
  guard x1 > 0.0 else { raise Broken("an edge that turns back") }
  let (x2, x3) = (d2.dot(along), d3.dot(along))
  let (h1, h2, h3) = (d1.dot(d), d2.dot(d), d3.dot(d))
  let turn = h2 * x1 - h1 * x2
  (
    h1 / x1,
    turn / (2.0 * x1 * x1 * x1),
    ((h3 * x1 - h1 * x3) * x1 - 3.0 * x2 * turn) /
    (6.0 * x1 * x1 * x1 * x1 * x1),
  )
}

///|
/// Whether a blend of `edge`, run on past `v` where `next` continues it almost smoothly, runs
/// out of the part, so that it ends on the wall beyond and not on a cap. `d`: into the face the
/// two share. `run_on_leaves_the_part` and `depth_under_edge_continued` of solidcore-blend's
/// blend_corner/end.rs.
fn Draft::runs_out(
  self : Draft,
  edge : Int32,
  next : Int32,
  v : Int32,
  d : @values.Vec3,
) -> Bool raise DressError {
  let here = at(self.vertices, v).point
  let mut span = @double.infinity
  for e in [edge, next] {
    let ends = at(self.edges, e).ends
    let other = if ends.0 == v { ends.1 } else { ends.0 }
    guard other != v else { return false }
    span = fmin(span, (at(self.vertices, other).point - here).len())
  }
  guard span > 0.0 else { return false }
  let along = -at(self.edges, edge).leaving(v)
  let (e1, e2, e3) = self.heights(edge, v, along, d)
  let (o1, o2, o3) = self.heights(next, v, along, d)
  let first = o1 - e1
  let bend = o2 - e2
  let depth = if first >= 0.0 {
    0.0
  } else if bend > 0.0 {
    let x = fmin(-first / (2.0 * bend), span)
    -first * x - bend * x * x
  } else {
    -first * span
  }
  if depth > self.tolerance {
    return false
  }
  let second = bend * span * span
  if second.abs() > (o3.abs() + e3.abs()) * span * span * span {
    second > self.tolerance
  } else {
    o3 * span * span * span > self.tolerance
  }
}

///|
/// An edge that turns less than this from a blended one runs on from it: 10 degrees, the
/// original's (solidcore-ops/tests/round_ending_at_a_slight_bend.rs).
const SMOOTH_ANGLE : Double = 0.17453292519943295

///|
const CURVED_CORNER : String = "a corner of blends beside a curved face"

///|
/// Whether the wall a strip ends on rises over its edge at `v`: the next edge of its flat face
/// turns back there. `out`: along the strip out of its end.
fn Draft::rises_at(
  self : Draft,
  strip : Strip,
  corners : Array[(Int32, Int32, Int32)],
  flat : Int32,
  v : Int32,
  out : @values.Vec3,
) -> Bool raise DressError {
  let own_face = if flat == 0 { strip.faces.0 } else { strip.faces.1 }
  let mut rises = false
  for c in corners {
    if c.0 == own_face {
      let next = if c.1 == strip.edge { c.2 } else { c.1 }
      let way = at(self.edges, next).leaving(v)
      rises = way.dot(out) < -1.0 + 1.0e-6
    }
  }
  rises
}

///|
/// The end of a straight strip at the vertex `v`, where one of its faces runs on smoothly into the
/// cone `face` that stands on the other, a flat one square to its axis.
fn Draft::end_on_cone(
  self : Draft,
  strip : Strip,
  corners : Array[(Int32, Int32, Int32)],
  face : Int32,
  v : Int32,
  here : Int32,
) -> StripEnd raise DressError {
  let no = () => NotCovered(BESIDE_CURVED)
  guard at(self.faces, face).surface
    is Cone(frame~, radius_at_origin~, half_angle~) else {
    raise no()
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let flat = if strip.normals.0.cross(axis).len() < 1.0e-9 {
    0
  } else if strip.normals.1.cross(axis).len() < 1.0e-9 {
    2
  } else {
    raise no()
  }
  let (_, into, back) = strip.side_values(flat)
  let (wall, down, _) = strip.side_values(2 - flat)
  let vertex = at(self.vertices, v).point
  let r = vertex - frame.origin
  let up = r.dot(axis)
  let out = r - axis.scale(up)
  let slope = @det.sin(half_angle) / @det.cos(half_angle)
  let radius = radius_at_origin + slope * up
  // the flat face beside it touches the cone along its line through the vertex
  let normal = unit_of(unit_of(out) - axis.scale(slope))
  let way = strip.d.scale(if here == 0 { -1.0 } else { 1.0 })
  let past = -out.dot(way)
  guard normal.cross(wall).len() < 1.0e-3 &&
    past > -TOUCH_OFF &&
    past < fmax(1.0e-3 * radius, TOUCH_OFF) &&
    into.dot(out) < 0.0 else {
    raise no()
  }
  // where it doesn't rise the blend would leave the part
  guard self.rises_at(strip, corners, flat, v, way) else { raise no() }
  let grows = slope * down.dot(axis)
  let under = (t : Double, h : Double) => {
    let wide = radius + grows * h
    let side = t * (2.0 * (wide * wide - past * past).sqrt() - t)
    guard t >= 0.0 && side >= 0.0 else { raise too_large() }
    vertex + into.scale(t) - way.scale(from_touch(past, side, wide))
  }
  // (where the blend ends on the flat face)
  let track = (t : Double) => under(t, 0.0)
  let on_flat = (track(back) - strip.start).dot(strip.d)
  let at_vertex = (vertex - strip.start).dot(strip.d)
  {
    how: Face(face~),
    normal: strip.d,
    point: vertex,
    reach: if flat == 0 {
      (on_flat, at_vertex, at_vertex)
    } else {
      (at_vertex, at_vertex, on_flat)
    },
    vertices: (-1, -1),
    edge: -1,
    outward: true,
    level: Some({ flat, track, under: Some(under), grazes: true, close: None, }),
  }
}

///|
/// Works out how strip `k` ends at the vertex `v` at its end `end` (0 start, 1 end).
fn strip_end(
  draft : Draft,
  strips : Array[Strip],
  strip_on : Map[Int32, Int32],
  corners : Array[(Int32, Int32, Int32)],
  k : Int32,
  v : Int32,
  sweep~ : Bool = false,
) -> StripEnd raise DressError {
  guard corners.length() == 3 else {
    raise NotCovered("a blend that ends where other than three faces meet")
  }
  let strip = at(strips, k)
  let faces = corners.map(c => c.0)
  let edges : Array[Int32] = []
  for c in corners {
    for e in [c.1, c.2] {
      if !edges.contains(e) {
        edges.push(e)
      }
    }
  }
  guard edges.length() == 3 else {
    raise NotCovered("a corner whose edges don't pair up")
  }
  let vertex = at(draft.vertices, v).point
  let others : Array[Int32] = []
  for e in edges {
    if e != strip.edge && strip_on.get(e) is Some(j) {
      others.push(j)
    }
  }
  let here = if strip.vertices(draft.edges).0 == v { 0 } else { 1 }
  let (section, _) = strip.section_at(here)
  if strip.bent is Some(_) ||
    others.iter().any(j => strips.get(j) is Some({ bent: Some(_), .. })) {
    // such a strip ends on a flat face, by itself
    guard others.is_empty() &&
      at(draft.faces, third(faces, strip.faces.0, strip.faces.1)).surface
      is Plane(..) else {
      raise NotCovered(CURVED_CORNER)
    }
  }
  let made = (how, normal, point) => {
    how,
    normal,
    point,
    reach: strip.meets(normal, point),
    vertices: (-1, -1),
    edge: -1,
    outward: true,
    level: None,
  }
  // an end that isn't square: against the wall or the blend `plan` gives for a flat face
  let slanted = (
    how : End,
    flat : Int32,
    plan : (@values.Vec3) -> Plan raise DressError,
  ) => {
    let (n, _, back) = strip.side_values(flat)
    let own = strip.plan(flat)
    let wall = plan(n)
    let out = section.d.scale(if here == 0 { -1.0 } else { 1.0 })
    // a wall that rises over the edge, as an earlier round beside this one does, stops the blend
    // sooner the deeper it is
    let out = if draft.rises_at(strip, corners, flat, v, out) {
      -out
    } else {
      out
    }
    let grazing = own.grazing(wall, n, vertex, out)
    let close = if grazing is None { own.closeness(wall, back) } else { None }
    let track = grazing.unwrap_or_else(() => {
      own.crossing(wall, n, vertex, closes=close == Some(0.0))
    })
    let on_flat = (track(back) - strip.start).dot(strip.d)
    let at_vertex = (vertex - strip.start).dot(strip.d)
    let end : StripEnd = {
      how,
      normal: strip.d,
      point: vertex,
      reach: if flat == 0 {
        (on_flat, at_vertex, at_vertex)
      } else {
        (at_vertex, at_vertex, on_flat)
      },
      vertices: (-1, -1),
      edge: -1,
      outward: true,
      level: Some({
        flat,
        track,
        under: None,
        grazes: grazing is Some(_),
        close,
      }),
    }
    end
  }
  match others.length() {
    0 => {
      let face = third(faces, strip.faces.0, strip.faces.1)
      for c in corners {
        if c.0 == face {
          continue
        }
        let next = if c.1 == strip.edge { c.2 } else { c.1 }
        let bend = draft.turn_at(strip.edge, next, v)
        if next == strip.edge || bend >= SMOOTH_ANGLE {
          continue
        }
        let shared = strip.side_of(c.0)
        let (_, into, _) = if shared == 0 {
          (section.normals.0, section.into.0, section.back.0)
        } else {
          (section.normals.1, section.into.1, section.back.1)
        }
        if draft.convex(next) != Some(!strip.concave) ||
          draft.runs_out(strip.edge, next, v, into) {
          // the end on the wall beyond, as at any corner
          continue
        }
        let up = if shared == 0 { section.into.1 } else { section.into.0 }
        let third_edge = edges
          .iter()
          .find_first(e => e != strip.edge && e != next)
        guard strip.bent is None &&
          strip.arc is (None | Some({ apex: None, .. })) &&
          !strip.has_pole() &&
          at(draft.faces, c.0).surface is Plane(..) &&
          third_edge is Some(e) &&
          at(draft.edges, e).curve is Line(..) &&
          at(draft.edges, e).leaving(v).cross(up).len() < 1.0e-9 else {
          raise NotCovered("a blend that ends where its edge runs on smoothly")
        }
        return made(Cap(face~, shared~), section.d, vertex)
      }
      let wall = at(draft.faces, face).surface
      let square = wall is Plane(..) &&
        (
          strip.arc is None ||
          draft.flat_face(face).1.cross(section.d).len() < 1.0e-9
        )
      if wall is Cone(..) && strip.arc is None {
        let end = draft.end_on_cone(strip, corners, face, v, here) catch {
          NotCovered(_) => draft.end_across(strip, corners, face, v)
          e => raise e
        }
        return end
      }
      if strip.arc is None && strip.across_wall(wall) {
        return draft.end_across(strip, corners, face, v)
      }
      if !square {
        // the side whose face the wall stands on
        let axis = match wall {
          Plane(..) => None
          Cylinder(frame~, ..) => Some(frame.x_axis.cross(frame.y_axis))
          _ => raise NotCovered("a blend beside a curved face")
        }
        let flat = match (strip.arc, axis) {
          (Some(arc), _) => arc.flat
          (None, Some(axis)) =>
            if strip.normals.0.cross(axis).len() < 1.0e-9 {
              0
            } else {
              2
            }
          _ => raise Broken("a slanted end of a straight blend")
        }
        return slanted(Face(face~), flat, n => draft.wall_plan(face, n, vertex))
      }
      let (_, n) = draft.flat_face(face)
      guard strip.arc is None ||
        (!strip.has_pole() && n.cross(section.d).len() < 1.0e-9) else {
        raise NotCovered("a blend along an arc that ends at a slanted face")
      }
      made(Face(face~), n, vertex)
    }
    1 => {
      let other = at(strips, at(others, 0))
      let between = shared(strip.faces, other.faces)
      if strip.concave != other.concave {
        let (normal, trims) = draft.closing_plane(strip, other, edges, v)
        return made(Closing(trims~), normal, vertex)
      }
      // two straight edges with a slight turn between them part along a mitre, as at any corner:
      // so the app does; slighter ones than a hundredth of a degree are left: there it takes some
      // of the pieces for one
      let slight = if strip.arc is None && other.arc is None {
        1.7e-4
      } else {
        CHAIN_ANGLE
      }
      if draft.turn_at(strip.edge, other.edge, v) < slight {
        let there = if other.vertices(draft.edges).0 == v { 0 } else { 1 }
        let (next, _) = other.section_at(there)
        let near = (a : @values.Vec3, b : @values.Vec3) => {
          (a - b).len() < 1.0e-9
        }
        guard here != there &&
          near(section.d, next.d) &&
          near(section.normals.0, next.normals.0) &&
          near(section.normals.1, next.normals.1) else {
          raise NotCovered(
            "blends that run on into each other with a slight turn",
          )
        }
        guard (section.back.0 - next.back.0).abs() < 1.0e-9 &&
          (section.back.1 - next.back.1).abs() < 1.0e-9 else {
          raise NotCovered("unlike blends along a chain")
        }
        let apex = match (strip.arc, other.arc) {
          (Some({ apex: Some(_), .. }), Some(_))
          | (Some(_), Some({ apex: Some(_), .. })) =>
            raise NotCovered("a blend larger than one of two arcs side by side")
          (Some({ apex, .. }), None) | (None, Some({ apex, .. })) => apex
          _ => None
        }
        if apex is Some(p) {
          // a straight piece runs on, on the flat face, to the point its neighbour comes to
          let (_, n) = draft.flat_face(between_flat(draft, strip, other))
          return made(Join, unit_of((p - vertex).cross(n)), vertex)
        }
        return made(Join, section.d, vertex)
      }
      if sweep {
        guard edges.iter().find_first(e => e != strip.edge && e != other.edge)
          is Some(side) else {
          raise Broken("a turn without its side edge")
        }
        if draft.sweeps_at(strip, other, side) {
          return made(Swept, section.d, vertex)
        }
      }
      if strip.arc is Some(_) || other.arc is Some(_) {
        let side = strip.side_of(between)
        let far_side = other.side_of(between)
        let (n, _, wide) = strip.side_values(side)
        let (_, down, deep) = strip.side_values(2 - side)
        let (m, _, wide2) = other.side_values(far_side)
        let (_, down2, deep2) = other.side_values(2 - far_side)
        guard at(draft.faces, between).surface is Plane(..) &&
          (n - m).len() < 1.0e-9 &&
          (down - down2).len() < 1.0e-9 &&
          (strip.cut is Round(_)) == (other.cut is Round(_)) &&
          (wide - wide2).abs() < 1.0e-9 &&
          (deep - deep2).abs() < 1.0e-9 else {
          raise NotCovered(
            "two blends of unlike shape at one corner in one step",
          )
        }
        return slanted(Mitre, side, _ => other.plan(far_side))
      }
      // the strips part along the plane through the corner, the point where their contacts on
      // the face between them cross, and the point both reach on the third edge
      let (n, m, t) = strip.side_values(strip.side_of(between))
      let (_, m2, t2) = other.side_values(other.side_of(between))
      let inner = planes_meet(vertex, (m, t), (m2, t2), (n, 0.0))
      let far = if strip.faces.0 == between {
        strip.faces.1
      } else {
        strip.faces.0
      }
      let far2 = if other.faces.0 == between {
        other.faces.1
      } else {
        other.faces.0
      }
      let (nf, mf, tf) = strip.side_values(strip.side_of(far))
      let (nf2, mf2, tf2) = other.side_values(other.side_of(far2))
      let outer = planes_meet(vertex, (mf, tf), (nf, 0.0), (nf2, 0.0))
      let outer2 = planes_meet(vertex, (mf2, tf2), (nf2, 0.0), (nf, 0.0))
      guard (outer - outer2).len() <= 1.0e-9 * (1.0 + t) else {
        raise NotCovered("two blends of unlike shape at one corner in one step")
      }
      let normal = unit_of((inner - vertex).cross(outer - vertex))
      made(Mitre, normal, vertex)
    }
    2 => {
      guard strip.cut is Round(r) else {
        return draft.peak_end(strip, others.map(j => at(strips, j)), v)
      }
      guard strip.smooth is None else {
        raise NotCovered("three smooth rounds at one corner")
      }
      guard strip.arc is None &&
        others.iter().all(j => strips.get(j) is Some({ arc: None, .. })) else {
        raise NotCovered("a corner of three rounds of which one follows an arc")
      }
      let side : Array[(@values.Vec3, Double)] = []
      let out = if strip.concave { r } else { -r }
      for f in faces {
        let (_, n) = draft.flat_face(f)
        side.push((n, out))
      }
      for j in others {
        let o = at(strips, j)
        guard o.cut is Round(q) && q == r && o.concave == strip.concave else {
          raise NotCovered("unlike rounds at one corner")
        }
      }
      let center = planes_meet(vertex, at(side, 0), at(side, 1), at(side, 2))
      made(Ball(center~), strip.d, center)
    }
    _ => raise NotCovered("a corner whose edges don't pair up")
  }
}

///|
/// The volume between the edge and the strip, by the section's area times the length its
/// centroid runs (a prism cut by planes).
fn Strip::volume(self : Strip) -> Double raise DressError {
  if self.ends.iter().any(e => e.how is Peak(..)) {
    return self.peaked_volume()
  }
  for e in self.ends {
    if e.level is Some(level) {
      return self.level_volume(level.flat)
    }
  }
  if self.arc is Some(arc) {
    return self.arc_volume(arc)
  }
  if self.bent is Some(bent) {
    return self.bent_volume(bent)
  }
  let a = self.point(0, 0.0)
  let b = self.point(2, 0.0)
  let p = self.start
  let run = (x : @values.Vec3) => {
    let mut s : Array[Double] = []
    for e in self.ends {
      s = [..s, (e.point - x).dot(e.normal) / e.normal.dot(self.d)]
    }
    at(s, 1) - at(s, 0)
  }
  if self.smooth is Some(smooth) {
    let twice = (a - p).cross(b - p).len()
    let (m, n) = smooth.moments
    let middle = p +
      (a - p).scale(m / smooth.area) +
      (b - p).scale(n / smooth.area)
    return twice * smooth.area * run(middle)
  }
  match self.cut {
    Flat(_, _) => {
      let area = 0.5 * (a - p).cross(b - p).len()
      area * run((a + b + p).scale(1.0 / 3.0))
    }
    Round(r) => {
      let c = p + self.center
      let kite = self.back.0 * r
      let sector = 0.5 * self.turn * r * r
      let toward = unit_of(p - c)
      let half = 0.5 * self.turn
      let kite_at = (r * @det.cos(half) + (p - c).len()) / 3.0
      let sector_at = 2.0 * r * @det.sin(half) / (3.0 * half)
      kite * run(c + toward.scale(kite_at)) -
      sector * run(c + toward.scale(sector_at))
    }
  }
}

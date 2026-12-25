// New in this port, not ported: rounds of valleys that end where two more faces meet their own two,
// as between the chamfered foot of a post and that of an arm on it, under the post's wall and the
// arm's side. SolidCraft's app stops such a round at one of the two, carried on under the other:
// at the one beside the valley's face that lies to the right on the way to the corner, seen from
// outside (its volumes say so, for arms to the left and right and on both their sides, whichever
// of the two was there first). As in layers.mbt the round is made on the part of the body within
// that face; here it is then put into the whole body's own record, which leaves nothing to a cut
// between surfaces that run on into each other.

///|
/// A round made within the face it stops at, and where each of its edges and faces belongs.
priv struct SewnLayer {
  /// The edge that is rounded and its ends: the free one and that where four faces meet.
  crease : Int32
  free : Int32
  corner : Int32
  /// The face the round stops at, the one of the valley's two beside it, the other one, and the
  /// face at the free end.
  side : Int32
  floor : Int32
  wall : Int32
  end : Int32
  made : Draft
  /// Whether it is the valley alone, whose surfaces have parameters of their own.
  alone : Bool
  /// Which face of the whole body each of its faces is part of.
  names : Array[Int32?]
  round : Int32
}

///|
/// The body with each of the valleys `cuts` rounded on its own.
fn blend_sewn_layers(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let first = Draft::of(body)
  let mut now = body
  let mut names : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  for c in cuts {
    let draft = Draft::of(now)
    let edge = draft.edge_like(first, c.1)
    let cut = (c.0, edge, c.2)
    let corners = draft.corners()
    let (v, w) = at(draft.edges, edge).ends
    let ends_apart = at(corners, v).length() != 3 ||
      at(corners, w).length() != 3 ||
      draft.is_end_of_valleys(edge, v) ||
      draft.is_end_of_valleys(edge, w)
    let (next, from) = if ends_apart {
      // the part of the body, or where that doesn't do the valley alone
      let made = draft.sewn(now, cut, blend, alone=false) catch {
        _ => draft.sewn(now, cut, blend, alone=true)
      }
      (made.body, made.faces)
    } else {
      let made = blend(now, [cut])
      (made.body, made.faces)
    }
    names = from.map(f => {
      match f {
        Operand(i) => at(names, i)
        Blend(pick~, ..) => Blend(edge=c.1, pick~)
        _ => raise NotCovered(FOUR_FACES)
      }
    })
    now = next
  }
  { body: now, faces: names, warning, }
}

///|
/// What is behind a flat face, or within a round wall, carried on by `more` past the places `along`.
fn Draft::within_face(
  self : Draft,
  face : Int32,
  along : Array[@values.Vec3],
  more : Double,
) -> @brep.Brep raise DressError {
  let no = () => NotCovered("a valley beside a wall of another kind")
  let f = at(self.faces, face)
  let round = (frame : @brep.Frame, radius : (Double) -> Double) => {
    // the material is within the wall
    let q = at(at(f.loops, 0), 0)
    let n = self.normal_of(face, q.edge)
    let axis = frame.x_axis.cross(frame.y_axis)
    let r = at(self.edges, q.edge).middle() - frame.origin
    guard n.dot(r - axis.scale(r.dot(axis))) > 0.0 else { raise no() }
    let mut low = @double.infinity
    let mut high = -@double.infinity
    for p in along {
      let t = (p - frame.origin).dot(axis)
      low = fmin(low, t)
      high = fmax(high, t)
    }
    // (a cone not all the way to its tip)
    let past = (t : Double, way : Double) => {
      let mut step = more
      while step > 1.0e-3 * more && radius(t + way * step) < 0.2 * radius(t) {
        step = step * 0.8
      }
      t + way * step
    }
    low = past(low, -1.0)
    high = past(high, 1.0)
    guard radius(low) > 1.0e-3 && radius(high) > 1.0e-3 else { raise no() }
    let made = @primitives.make_cone(
      frame.origin + axis.scale(low),
      axis,
      radius(low),
      radius(high),
      high - low,
    ) catch {
      e => raise NotCovered(e.message())
    }
    // turned so that no joint of its curves is near the first of the places
    let mut turn = 0.0
    for f in made.brep.faces {
      if f.surface is (Cone(frame=own, ..) | Cylinder(frame=own, ..)) {
        let y = axis.cross(own.x_axis)
        let r = at(along, 0) - frame.origin
        turn = @det.atan2(r.dot(y), r.dot(own.x_axis)) - 0.75 * PI
      }
    }
    let turned = @primitives.transform(
      made,
      @primitives.motion(v3(0.0, 0.0, 0.0), frame.origin, axis, turn),
    ) catch {
      e => raise NotCovered(e.message())
    }
    turned.brep
  }
  match f.surface {
    Plane(..) => {
      let (o, n) = self.flat_face(face)
      let near = at(along, 0)
      let side = if n.x.abs() < 0.6 {
        v3(1.0, 0.0, 0.0)
      } else {
        v3(0.0, 1.0, 0.0)
      }
      let x = unit_of(n.cross(side))
      let w = 1.5 * more
      let made = @extrude.extrude_region(
        { origin: near + n.scale((o - near).dot(n)), x, y: n.cross(x), },
        {
          outer: @values.Loop2::polygon([
            v2(-w, -w),
            v2(w, -w),
            v2(w, w),
            v2(-w, w),
          ]),
          holes: [],
        },
        -w,
        0.0,
      ) catch {
        Invalid(m) | Failed(m) => raise NotCovered("the space of a wall: \{m}")
      }
      made.brep
    }
    Cylinder(frame~, radius~) => round(frame, _ => radius)
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let slope = @det.sin(half_angle) / @det.cos(half_angle)
      round(frame, t => radius_at_origin + slope * t)
    }
    _ => raise no()
  }
}

///|
/// The valley alone: the space of its two faces together, within those it ends at; and which of
/// this body's faces each of its faces is, by the surface.
fn Draft::valley_alone(
  self : Draft,
  wall : Int32,
  floor : Int32,
  side : Int32,
  end : Int32,
  crease : Int32,
  size : Double,
) -> (@brep.Brep, Array[ToolFace]) raise DressError {
  let e = at(self.edges, crease)
  let curve = e.nurbs.unwrap_or(e.curve)
  let along : Array[@values.Vec3] = [e.middle()]
  for k in 0..<=8 {
    let t = e.interval.0 + (e.interval.1 - e.interval.0) * k.to_double() / 8.0
    along.push(curve_at(curve, t).0)
  }
  let a = self.within_face(wall, along, size)
  let b = self.within_face(floor, along, size)
  let (both, from) = combined(a, b, Union)
  let mut now = both
  // a face lies on that one's surface where the body's own edge middles would: by its corners
  let mut kinds : Array[ToolFace] = []
  let names = (body : @brep.Brep, face : Int32) => {
    // the first face `within_face` makes is not always the wall: it is the one the crease is on
    let made = Draft::of(body)
    let out : Array[ToolFace] = []
    for i, f in made.faces {
      let mut on = true
      for p in along {
        on = on && made.is_on(i, f, p)
      }
      out.push(if on { Carried(face) } else { Air })
    }
    out
  }
  let (na, nb) = (names(a, wall), names(b, floor))
  for o in from {
    match o {
      [(0, i), ..] => kinds.push(at(na, i))
      [(1, i), ..] => kinds.push(at(nb, i))
      _ => raise Broken("a face of no origin")
    }
  }
  for stop in [end, side] {
    let v = if stop == end { along[1] } else { along[9] }
    let other = if stop == end { along[9] } else { along[1] }
    let place = self.is_on_face(stop, v)
    let v = if place { v } else { other }
    // all of it, and no larger: areas are the surer the nearer a plane's origin is
    let (lo, hi) = bounds(Draft::of(now))
    let space = self.within_face(stop, [v], (hi - lo).len())
    let made = Draft::of(space)
    let (next, from) = combined(now, space, Intersection)
    let after : Array[ToolFace] = []
    for o in from {
      match o {
        [(0, i), ..] => after.push(at(kinds, i))
        [(1, i), ..] =>
          after.push(
            if made.is_on(i, at(made.faces, i), v) {
              Wall(stop)
            } else {
              Air
            },
          )
        _ => raise Broken("a face of no origin")
      }
    }
    now = next
    kinds = after
  }
  (now, kinds)
}

///|
/// The body with its vertex at `p` first, which volumes are measured from: they are the surer the
/// nearer that is to what changes.
fn counted_from(body : @brep.Brep, p : @values.Vec3) -> @brep.Brep {
  let mut first = 0
  for i, v in body.vertices {
    if (v.point - p).len() < 1.0e-6 {
      first = i
    }
  }
  let to = (i : Int32) => {
    if i == first {
      0
    } else if i == 0 {
      first
    } else {
      i
    }
  }
  {
    ..body,
    vertices: Array::makei(body.vertices.length(), i => body.vertices[to(i)]),
    edges: body.edges.map(e => {
      ..e,
      vertices: (to(e.vertices.0), to(e.vertices.1)),
    }),
  }
}

///|
/// How far a place is off a flat or round face's surface; None for another kind.
fn Draft::off_face(
  self : Draft,
  i : Int32,
  f : DFace,
  p : @values.Vec3,
) -> Double? raise DressError {
  let radial = (frame : @brep.Frame) => {
    let axis = frame.x_axis.cross(frame.y_axis)
    let r = p - frame.origin
    let t = r.dot(axis)
    ((r - axis.scale(t)).len(), t)
  }
  match f.surface {
    Plane(..) => {
      let (o, n) = self.flat_face(i)
      Some((p - o).dot(n).abs())
    }
    Cylinder(frame~, radius~) => Some((radial(frame).0 - radius).abs())
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let (r, t) = radial(frame)
      let (sin, cos) = @det.sin_cos(half_angle)
      Some(((r - radius_at_origin) * cos - t * sin).abs())
    }
    _ => None
  }
}

///|
/// Whether a place lies on a flat or round face's surface.
fn Draft::is_on(
  self : Draft,
  i : Int32,
  f : DFace,
  p : @values.Vec3,
) -> Bool raise DressError {
  self.off_face(i, f, p) is Some(d) && d < 1.0e-6
}

///|
/// How far the edge runs off the surfaces of its faces at the most, as far as they are flat or
/// round, and it and those beside it off the vertices they end at.
fn Draft::edge_off(self : Draft, edge : Int32) -> Double raise DressError {
  let own = at(self.edges, edge)
  let curve = own.nurbs.unwrap_or(own.curve)
  let (f, g) = self.edge_faces(edge)
  let mut far = 0.0
  for k in 0..<=64 {
    let t = own.interval.0 +
      (own.interval.1 - own.interval.0) * k.to_double() / 64.0
    let p = curve_at(curve, t).0
    for i in [f, g] {
      if self.off_face(i, at(self.faces, i), p) is Some(d) {
        far = fmax(far, d)
      }
    }
  }
  // and its images on them, by which their areas are measured
  for face in self.faces {
    let surface = face.nurbs.unwrap_or(face.surface)
    for l in face.loops {
      for q in l {
        if q.edge == edge {
          for k in 0..<=64 {
            let t = own.interval.0 +
              (own.interval.1 - own.interval.0) * k.to_double() / 64.0
            let place = pcurve_at(q.pcurve, t).0
            let p = surface_at(surface, place.x, place.y).0
            far = fmax(far, (p - curve_at(curve, t).0).len())
          }
        }
      }
    }
  }
  for e in self.edges {
    for v in [own.ends.0, own.ends.1] {
      for end in [(e.ends.0, e.interval.0), (e.ends.1, e.interval.1)] {
        if end.0 == v {
          let p = curve_at(e.nurbs.unwrap_or(e.curve), end.1).0
          far = fmax(far, (p - at(self.vertices, v).point).len())
        }
      }
    }
  }
  far
}

///|
fn Draft::is_on_face(
  self : Draft,
  i : Int32,
  p : @values.Vec3,
) -> Bool raise DressError {
  self.is_on(i, at(self.faces, i), p)
}

///|
/// The curve of an edge on this face, found anew.
fn DFace::traced_use(self : DFace, e : DEdge) -> @brep.Curve2 raise DressError {
  if self.surface is Plane(..) {
    return plane_pcurve(self.surface, e)
  }
  let (t0, t1) = e.interval
  let curve = e.nurbs.unwrap_or(e.curve)
  let place = (x : Double) => curve_at(curve, t0 + (t1 - t0) * x).0
  let kinks : Array[Double] = []
  if curve is (Spline(knots~, ..) | RationalSpline(knots~, ..)) {
    for k in distinct(knots) {
      let x = (k - t0) / (t1 - t0)
      if x > 2.0e-3 &&
        x < 1.0 - 2.0e-3 &&
        x - kinks.last().unwrap_or(0.0) > 2.0e-3 {
        kinks.push(x)
      }
    }
  }
  guard self
    .wider()
    .wall()
    .trace(self.domain, place, place(0.5), inside=true, kinks~, short=true)
    is Spline(knots~, points~) else {
    raise Broken("a trace of another kind")
  }
  Spline(
    knots=knots.map(x => if x == 1.0 { t1 } else { t0 + (t1 - t0) * x }),
    points~,
  )
}

///|
fn l_has(ends : (Int32, Int32), v : Int32) -> Bool {
  ends.0 == v || ends.1 == v
}

///|
/// The edge that is the edge `old` of `other`, however its curve is written.
fn Draft::edge_like(
  self : Draft,
  other : Draft,
  old : Int32,
) -> Int32 raise DressError {
  let mut found : Int32? = None
  let o = at(other.edges, old)
  let p = at(other.vertices, o.ends.0).point
  let q = at(other.vertices, o.ends.1).point
  let middle = o.middle()
  for i, e in self.edges {
    let a = at(self.vertices, e.ends.0).point
    let b = at(self.vertices, e.ends.1).point
    let near = (p : @values.Vec3, q : @values.Vec3) => (p - q).len() < 1.0e-5
    if ((near(a, p) && near(b, q)) || (near(a, q) && near(b, p))) &&
      e.nearest(middle) < 1.0e-6 {
      guard found is None else { raise NotCovered("two edges in one place") }
      found = Some(i)
    }
  }
  guard found is Some(i) else {
    raise NotCovered("an edge changed by the round before it")
  }
  i
}

///|
/// The one edge between two faces at a vertex.
fn Draft::edge_at(
  self : Draft,
  v : Int32,
  f : Int32,
  g : Int32,
) -> Int32 raise DressError {
  let mut found : Int32? = None
  for i, e in self.edges {
    if l_has(e.ends, v) {
      let (a, b) = self.edge_faces(i)
      if (a == f && b == g) || (a == g && b == f) {
        guard found is None else { raise NotCovered(FOUR_FACES) }
        found = Some(i)
      }
    }
  }
  guard found is Some(i) else { raise NotCovered(FOUR_FACES) }
  i
}

///|
/// Whether of the two other edges at an end of a valley where three faces meet one is a valley too.
fn Draft::is_end_of_valleys(
  self : Draft,
  crease : Int32,
  v : Int32,
) -> Bool raise DressError {
  let mut valleys = 0
  for i, e in self.edges {
    if i != crease && l_has(e.ends, v) && self.convex(i) == Some(false) {
      valleys += 1
    }
  }
  valleys == 1
}

///|
/// Where the round of a valley stops at a corner where two more faces, or one that both its own
/// lie on, meet its own two: the valley's face beside that one, the valley's other face, and it.
fn Draft::valley_stop(
  self : Draft,
  crease : Int32,
  corner : Int32,
  others : Array[Int32],
) -> (Int32, Int32, Int32) raise DressError {
  let no = () => NotCovered("a valley that doesn't end at two more faces")
  let (a, b) = self.edge_faces(crease)
  if others is [side] {
    // a face that leans on one of the two: there it runs on
    if self.convex(self.edge_at(corner, a, side)) == Some(true) {
      (a, b, side)
    } else {
      (b, a, side)
    }
  } else {
    guard others.length() == 2 else { raise no() }
    // the face whose outline leaves the corner along the valley has it on its left
    let mut right : Int32? = None
    for l in at(self.faces, a).loops {
      for q in l {
        if q.edge == crease {
          let leaves = q.start(self) == corner
          right = Some(if leaves == at(self.faces, a).forward { a } else { b })
        }
      }
    }
    guard right is Some(right) else { raise no() }
    // yet not at a face whose outline runs straight on there, as a post's wall whose foot's chamfer
    // is just as high as the arm: then at the other one, on both sides of the arm (453, 460)
    let mut floor = right
    for f in others {
      let along : Array[@values.Vec3] = []
      for i, e in self.edges {
        if l_has(e.ends, corner) {
          let (g, h) = self.edge_faces(i)
          if g == f || h == f {
            along.push(unit_of(e.leaving(corner)))
          }
        }
      }
      guard along is [p, q] else { raise no() }
      if p.dot(q) < -1.0 + 1.0e-9 {
        ignore(self.edge_at(corner, right, f)) catch {
          _ => continue
        }
        floor = if right == a { b } else { a }
      } else {
        guard p.dot(q) > -0.999 else { raise no() }
      }
    }
    let beside : Array[Int32] = []
    for f in others {
      ignore(self.edge_at(corner, floor, f)) catch {
        _ => continue
      }
      beside.push(f)
    }
    guard beside is [side] else { raise no() }
    (floor, if floor == a { b } else { a }, side)
  }
}

///|
/// The valley `cut` of the body, whose record this is, rounded up to one of the two faces it ends
/// on.
fn Draft::sewn(
  self : Draft,
  body : @brep.Brep,
  cut : (Int32, Int32, Cut),
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
  alone~ : Bool,
) -> Dressed raise DressError {
  let no = () => NotCovered("a valley that doesn't end at two more faces")
  let crease = cut.1
  guard cut.2 is Round(_) && self.convex(crease) == Some(false) else {
    raise no()
  }
  let (a, b) = self.edge_faces(crease)
  let ends = at(self.edges, crease).ends
  let corners = self.corners()
  let count = v => at(corners, v).length()
  let (free, corner) = match (count(ends.0), count(ends.1)) {
    (3, 4) => ends
    (4, 3) => (ends.1, ends.0)
    (3, 3) =>
      match
        (
          self.is_end_of_valleys(crease, ends.0),
          self.is_end_of_valleys(crease, ends.1),
        ) {
        (false, true) => ends
        (true, false) => (ends.1, ends.0)
        _ => raise no()
      }
    _ => raise no()
  }
  let end = third(at(corners, free).map(h => h.0), a, b)
  let others : Array[Int32] = []
  for h in at(corners, corner) {
    if h.0 != a && h.0 != b && !others.contains(h.0) {
      others.push(h.0)
    }
  }
  let (floor, wall, side) = self.valley_stop(crease, corner, others)
  guard self.convex(self.edge_at(corner, floor, side)) == Some(true) else {
    raise no()
  }
  let o = at(self.vertices, corner).point
  let middle = at(self.edges, crease).middle()
  let mut size = 0.0
  for v in self.vertices {
    size = fmax(size, (v.point - o).len())
  }
  // (a wall may bulge past the corners)
  let size = 4.0 * (size + 1.0)
  let (low, kinds) = if alone {
    guard cut.2 is Round(radius) else { raise no() }
    let more = 2.0 * radius +
      0.5 *
      (at(self.vertices, corner).point - at(self.vertices, free).point).len()
    let (low, kinds) = self.valley_alone(wall, floor, side, end, crease, more)
    (counted_from(low, o), kinds)
  } else {
    guard at(self.faces, side).surface is Plane(..) else { raise no() }
    let (_, n) = self.flat_face(side)
    guard (middle - o).dot(n) < -1.0e-6 else { raise no() }
    let all : Array[ToolFace] = Array::makei(body.faces.length(), i => {
      Carried(i)
    })
    cut_behind(body, all, { point: o, normal: n, face: side, }, o, size)
  }
  let named = kinds.map(k => {
    match k {
      Carried(f) | Wall(f) => Some(f)
      _ => None
    }
  })
  let part = Draft::of(low)
  let edge = part.edge_like(self, crease)
  let made = blend(low, [(cut.0, edge, cut.2)])
  let names : Array[Int32?] = made.faces.map(f => {
    match f {
      Operand(i) => named.get(i).unwrap_or(None)
      _ => None
    }
  })
  let rounds : Array[Int32] = []
  for i, f in made.faces {
    if f is Blend(_) {
      rounds.push(i)
    }
  }
  guard rounds is [round] else { raise no() }
  let layer : SewnLayer = {
    crease,
    free,
    corner,
    wall,
    floor,
    side,
    end,
    made: Draft::of(made.body),
    alone,
    names,
    round,
  }
  // where the face, carried on, cuts the other one of the valley, from the corner to its foot
  let mut seam : DEdge? = None
  let mut on_wall : @brep.Curve2? = None
  let mut on_side : @brep.Curve2? = None
  for i, e in part.edges {
    let (f, g) = part.edge_faces(i) catch { _ => continue }
    let (p, q) = (at(named, f), at(named, g))
    if !((p == Some(wall) && q == Some(side)) ||
      (p == Some(side) && q == Some(wall))) {
      continue
    }
    let near = (v : Int32) => (at(part.vertices, v).point - o).len() < 1.0e-6
    if near(e.ends.0) || near(e.ends.1) {
      guard seam is None else { raise no() }
      seam = Some({
        ..e,
        ends: if near(e.ends.0) {
          (corner, -1)
        } else {
          (-1, corner)
        },
      })
      let (f, g) = if p == Some(wall) { (f, g) } else { (g, f) }
      on_wall = part.curve_on(f, i)
      on_side = part.curve_on(g, i)
    }
  }
  guard seam is Some(seam) &&
    on_wall is Some(on_wall) &&
    on_side is Some(on_side) else {
    raise no()
  }
  let (v0, _) = self.measure()
  let (v1, _) = part.measure()
  let (v2, _) = layer.made.measure()
  guard v2 > v1 else { raise no() }
  if alone {
    // nothing else of the body may be where the round comes
    let mut reach = 0.0
    for l in at(layer.made.faces, round).loops {
      for p in layer.made.loop_points(l, 16) {
        reach = fmax(reach, at(self.edges, crease).nearest(p))
      }
    }
    guard !self.has_others_near(crease, 1.1 * reach, ends, [wall, floor]) else {
      raise no()
    }
  }
  let done = self.with_layer(layer, seam, (on_wall, on_side), cut)
  // each of the three is known as well as the valley's outlines are (as in canal_build.mbt)
  let (lo, hi) = bounds(self)
  let long = (at(self.vertices, corner).point - at(self.vertices, free).point).len()
  let slack = 1.0e-9 * v0 +
    fmin(
      fmax(1.0e-7, self.edge_off(crease)) * 2.0 * long * (hi - lo).len() / 3.0,
      1.0e-3 * (v2 - v1),
    )
  done.checked(v => (v - (v0 + v2 - v1)).abs() <= slack)
}

///|
/// The curve of the edge on a face that uses it once.
fn Draft::curve_on(
  self : Draft,
  face : Int32,
  edge : Int32,
) -> @brep.Curve2? raise DressError {
  let mut found : @brep.Curve2? = None
  for l in at(self.faces, face).loops {
    for q in l {
      if q.edge == edge {
        guard found is None else { return None }
        found = Some(q.pcurve)
      }
    }
  }
  found
}

///|
/// This body's record with the round of the layer in the place of the valley.
fn Draft::with_layer(
  self : Draft,
  layer : SewnLayer,
  seam : DEdge,
  seam_on : (@brep.Curve2, @brep.Curve2),
  cut : (Int32, Int32, Cut),
) -> Draft raise DressError {
  let no = () => NotCovered("a valley's round of other than four edges")
  let { made, wall, floor, side, end, free, corner, crease, .. } = layer
  let out : Draft = {
    tolerance: self.tolerance,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  let own = at(made.faces, layer.round)
  guard own.loops is [ring] && ring.length() == 4 else { raise no() }
  // the round's four edges by the faces beside them: the wall, the flat face, the side, the end
  let beside = [wall, floor, side, end]
  let edges : Array[Int32?] = beside.map(_ => None)
  let faces : Array[Int32] = beside.map(_ => 0)
  for q in ring {
    let (f, g) = made.edge_faces(q.edge)
    let f = if f == layer.round { g } else { f }
    guard at(layer.names, f) is Some(name) &&
      place_of(beside, b => b == name) is Some(k) &&
      at(edges, k) is None else {
      raise no()
    }
    edges[k] = Some(q.edge)
    faces[k] = f
  }
  guard edges is [Some(on_wall), Some(on_floor), Some(at_side), Some(at_end)] else {
    raise no()
  }
  // its corners, as vertices of this body
  let to : Map[Int32, Int32] = Map([])
  let meet = (e : Int32, g : Int32) => {
    let (p, q) = at(made.edges, e).ends
    let v = if l_has(at(made.edges, g).ends, p) { p } else { q }
    guard l_has(at(made.edges, g).ends, v) else { raise no() }
    match to.get(v) {
      Some(i) => i
      None => {
        let old = at(made.vertices, v)
        let i = out.vertex(old.point, old.tolerance)
        to[v] = i
        i
      }
    }
  }
  let wall_end = meet(on_wall, at_end)
  let floor_end = meet(on_floor, at_end)
  let wall_side = meet(on_wall, at_side)
  let floor_side = meet(on_floor, at_side)
  guard to.length() == 4 else { raise no() }
  let taken = (e : Int32) => {
    let old = at(made.edges, e)
    guard to.get(old.ends.0) is Some(p) && to.get(old.ends.1) is Some(q) else {
      raise no()
    }
    out.edge({ ..old, ends: (p, q), })
  }
  let of_wall = taken(on_wall)
  let of_floor = taken(on_floor)
  let of_side = taken(at_side)
  let of_end = taken(at_end)
  // the edges there were, cut back to it
  let wall_foot = self.edge_at(free, wall, end)
  let floor_foot = self.edge_at(free, floor, end)
  let ridge = self.edge_at(corner, floor, side)
  out.cut_back(wall_foot, free, wall_end)
  out.cut_back(floor_foot, free, floor_end)
  out.cut_back(ridge, corner, floor_side)
  let under = out.edge(seam)
  out.cut_back(under, -1, wall_side)
  let cut_edges = [wall_foot, floor_foot, ridge]
  let use_of = (e : Int32, from : Int32, pcurve : @brep.Curve2) => {
    let it : DUse = {
      edge: e,
      forward: at(out.edges, e).ends.0 == from,
      pcurve,
    }
    it
  }
  let on = (k : Int32, e : Int32, new : Int32) => {
    let f = at(self.faces, at(beside, k))
    if layer.alone || f.surface is Plane(..) {
      return f.traced_use(at(out.edges, new))
    }
    guard made.curve_on(at(faces, k), e) is Some(c) else { raise no() }
    c
  }
  for i in [wall, floor, side, end] {
    let f = at(self.faces, i)
    let loops = f.loops.map(l => {
      let whole : Array[DUse] = []
      for q in l {
        if q.edge == crease {
          let from_free = q.start(self) == free
          if i == wall {
            let c = if layer.alone {
              f.traced_use(at(out.edges, under))
            } else {
              f.recut_use(seam_on.0, at(out.edges, under))
            }
            let d = on(0, on_wall, of_wall)
            if from_free {
              whole.push(use_of(of_wall, wall_end, d))
              whole.push(use_of(under, wall_side, c))
            } else {
              whole.push(use_of(under, corner, c))
              whole.push(use_of(of_wall, wall_side, d))
            }
          } else {
            whole.push(
              use_of(
                of_floor,
                if from_free {
                  floor_end
                } else {
                  floor_side
                },
                on(1, on_floor, of_floor),
              ),
            )
          }
          continue
        }
        let now : DUse = if cut_edges.contains(q.edge) {
          { ..q, pcurve: f.recut_use(q.pcurve, at(out.edges, q.edge)), }
        } else {
          q
        }
        if i == side && q.edge == ridge {
          let c = if layer.alone {
            f.traced_use(at(out.edges, under))
          } else {
            f.recut_use(seam_on.1, at(out.edges, under))
          }
          let d = on(2, at_side, of_side)
          if q.start(self) == corner {
            whole.push(use_of(under, corner, c))
            whole.push(use_of(of_side, wall_side, d))
            whole.push(now)
          } else {
            whole.push(now)
            whole.push(use_of(of_side, floor_side, d))
            whole.push(use_of(under, wall_side, c))
          }
          continue
        }
        whole.push(now)
        if i == end && q.end(self) == free {
          whole.push(
            use_of(
              of_end,
              if q.edge == wall_foot {
                wall_end
              } else {
                floor_end
              },
              on(3, at_end, of_end),
            ),
          )
        }
      }
      whole
    })
    let next : DFace = { ..f, loops, }
    out.faces[i] = if f.surface is Plane(..) {
      check_loops_apart(loops)
      next
    } else {
      next.reaching()
    }
  }
  let edges : Map[Int32, Int32] = Map([])
  for
    p in [
      (on_wall, of_wall),
      (on_floor, of_floor),
      (at_side, of_side),
      (at_end, of_end),
    ] {
    edges[p.0] = p.1
  }
  out.faces.push({
    ..own,
    loops: [
      ring.map(q => {
        guard edges.get(q.edge) is Some(e) else { raise no() }
        { ..q, edge: e, }
      }),
    ],
    from: Blend(edge=crease, pick=cut.0),
  })
  out
}

///|
/// Whether an outline of the body but those that the edge's ends are on comes nearer to it than
/// `reach`, in front of those of the valley's two faces that are flat: there the round comes.
fn Draft::has_others_near(
  self : Draft,
  edge : Int32,
  reach : Double,
  ends : (Int32, Int32),
  valley : Array[Int32],
) -> Bool raise DressError {
  let e = at(self.edges, edge)
  let flats : Array[(@values.Vec3, @values.Vec3)] = []
  for f in valley {
    if at(self.faces, f).surface is Plane(..) {
      flats.push(self.flat_face(f))
    }
  }
  for f in self.faces {
    for l in f.loops {
      if l.iter().any(q => l_has(ends, q.start(self))) {
        continue
      }
      for p in self.loop_points(l, 16) {
        if e.nearest(p) < reach &&
          flats.iter().all(f => (p - f.0).dot(f.1) > -1.0e-6) {
          return true
        }
      }
    }
  }
  false
}

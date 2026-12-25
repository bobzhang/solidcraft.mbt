// New in this port, not ported: the blend of a pocket's or a hole's rim that runs past the edge
// of the flat face it is in. The original's blend executives (solidcore-blend, its #32012) carry
// the flat face on and stop the blend at the faces beside it; here what the blend takes off is
// turned round the rim's axis and cut out of the body.

///|
/// The rim `cuts`, all of a circle between a flat face and a ball's or a cylinder's wall round its
/// axis, with the body outside of it.
fn blend_rim_past(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let no = () => NotCovered("a rim that isn't cut out by itself")
  let draft = Draft::hollow(body)
  guard cuts.get(0) is Some(first) &&
    at(draft.edges, first.1).curve is Circle(radius~, ..) else {
    raise no()
  }
  if draft.convex(first.1) == Some(false) {
    return blend_foot_past(body, cuts, warning)
  }
  let mut flat = -1
  let mut surface : @brep.Surface? = None
  let walls : Array[Int32] = []
  let mut size : Cut? = None
  for c in cuts {
    guard draft.convex(c.1) == Some(true) &&
      draft.on_circle(first.1, at(draft.edges, c.1).middle()) &&
      draft.on_circle(
        first.1,
        at(draft.vertices, at(draft.edges, c.1).ends.0).point,
      ) else {
      raise no()
    }
    let (a, b) = draft.edge_faces(c.1)
    // a chamfer's first distance is on the edge's first face
    let (f, w, cut) = if at(draft.faces, a).surface is Plane(..) {
      (a, b, c.2)
    } else {
      (
        b,
        a,
        match c.2 {
          Flat(x, y) => Cut::Flat(y, x)
          Round(r) => Cut::Round(r)
        },
      )
    }
    guard (flat < 0 || flat == f) &&
      (size is None || (size is Some(s) && same_cut(s, cut))) else {
      raise no()
    }
    flat = f
    size = Some(cut)
    let s = at(draft.faces, w).surface
    if surface is Some(known) {
      guard one_round_wall(known, s) else { raise no() }
    }
    surface = Some(s)
    if !walls.contains(w) {
      walls.push(w)
    }
  }
  guard size is Some(size) && surface is Some(surface) else { raise no() }
  // all there is of the rim
  for i, e in draft.edges {
    if !cuts.iter().any(c => c.1 == i) &&
      draft.on_circle(first.1, e.middle()) &&
      draft.both_faces(i) is Some((a, b)) &&
      (a == flat || b == flat) {
      raise no()
    }
  }
  let (o, up) = draft.flat_face(flat)
  let down = -up
  // the rim's centre, how deep under the face the ball's is, and the ball's radius
  let (center, ball) = match surface {
    Sphere(frame~, radius=r) => {
      let deep = (frame.origin - o).dot(down)
      (frame.origin - down.scale(deep), Some((deep, r)))
    }
    Cylinder(frame~, ..) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      guard axis.cross(up).len() < 1.0e-9 else { raise no() }
      (frame.origin + axis.scale((o - frame.origin).dot(axis)), None)
    }
    _ => raise no()
  }
  let point = at(draft.edges, first.1).middle()
  guard ((point - center).len() - radius).abs() < 1.0e-6 else { raise no() }
  let out = unit_of(point - center)
  guard draft.normal_of(at(walls, 0), first.1).dot(out) < -1.0e-3 else {
    raise no()
  }
  // the section, from the axis out and down from the face
  let (outer, foot, deep, side) = match (size, ball) {
    (Round(r), Some((c, big))) => {
      let square = (big + r) * (big + r) - (r - c) * (r - c)
      guard square > 0.0 else { raise too_large() }
      let out = square.sqrt()
      let part = big / (big + r)
      let end = @det.atan2(c - r, -out)
      let end = if end > -0.5 * PI { end - 2.0 * PI } else { end }
      (
        out,
        out * part,
        c + (r - c) * part,
        @values.Seg2::Arc(
          center=v2(out, r),
          radius=r,
          start=-0.5 * PI,
          sweep=end + 0.5 * PI,
        ),
      )
    }
    (Round(r), None) =>
      (
        radius + r,
        radius,
        r,
        Arc(
          center=v2(radius + r, r),
          radius=r,
          start=-0.5 * PI,
          sweep=-0.5 * PI,
        ),
      )
    (Flat(a, b), Some((c, big))) => {
      guard b < 2.0 * big else { raise too_large() }
      let turn = @det.atan2(-c, radius) + 2.0 * @det.asin(b / (2.0 * big))
      let (p, q) = (big * @det.cos(turn), c + big * @det.sin(turn))
      (radius + a, p, q, Line(a=v2(radius + a, 0.0), b=v2(p, q)))
    }
    (Flat(a, b), None) =>
      (radius + a, radius, b, Line(a=v2(radius + a, 0.0), b=v2(radius, b)))
  }
  guard foot > 1.0e-3 && deep > 1.0e-6 else { raise too_large() }
  let near = (p : @values.Vec3) => {
    let r = p - center
    (r - up.scale(r.dot(up))).len() < outer + 1.0e-6
  }
  // the face goes on past edges that fall away alone, and holes in it are another matter
  let rim = cuts.map(c => c.1)
  let mut widest = 0
  let mut size_of = 0.0
  let loops = at(draft.faces, flat).loops
  for k, l in loops {
    let ((a, b), (c, d)) = around([l])
    if b - a + d - c > size_of {
      size_of = b - a + d - c
      widest = k
    }
  }
  let beside : Array[Int32] = [flat, ..walls]
  for k, l in loops {
    for q in l {
      if rim.contains(q.edge) {
        continue
      }
      let e = at(draft.edges, q.edge)
      let (t0, t1) = e.interval
      let mut close = false
      for i in 0..<=64 {
        let t = t0 + (t1 - t0) * i.to_double() / 64.0
        close = close || near(curve_at(e.nurbs.unwrap_or(e.curve), t).0)
      }
      if e.curve is Line(..) {
        let (a, b) = (
          at(draft.vertices, e.ends.0).point,
          at(draft.vertices, e.ends.1).point,
        )
        let d = unit_of(b - a)
        let along = fmin(fmax((center - a).dot(d), 0.0), (b - a).len())
        close = close || near(a + d.scale(along))
      }
      if close {
        guard k == widest && draft.convex(q.edge) == Some(true) else {
          raise no()
        }
      }
      if draft.both_faces(q.edge) is Some((a, b)) {
        beside.push(if a == flat { b } else { a })
      }
    }
  }

  let inner = 0.5 * foot
  // round a ball the original has the band in two pieces from the ball's seam on, round a
  // cylinder in one that closes on the wall's (of a chamfer the pieces count as one)
  let (x, closed) = draft.rim_seam(rim, walls, center, up)
  let parts = if ball is Some(_) && (closed || size is Flat(_, _)) {
    2
  } else {
    1
  }
  let sweep = 2.0 * PI / parts.to_double()
  let mut made = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  let mut turns = Array::make(body.faces.length(), 0)
  for k in 0..<parts {
    let x = if k == 0 { x } else { -x }
    let ring = @primitives.revolve_region(
      { origin: center, x, y: down, },
      {
        outer: {
          segs: [
            Line(a=v2(inner, 0.0), b=v2(outer, 0.0)),
            side,
            Line(a=v2(foot, deep), b=v2(inner, deep)),
            Line(a=v2(inner, deep), b=v2(inner, 0.0)),
          ],
        },
        holes: [],
      },
      @values.vec2_zero,
      v2(0.0, 1.0),
      sweep,
    ) catch {
      e => raise NotCovered(e.message())
    }
    let (next, from) = combined(made, ring.brep, Difference)
    let old = faces
    let halves = turns
    faces = []
    turns = []
    for o in from {
      match o {
        [(0, i), ..] => {
          faces.push(at(old, i))
          turns.push(at(halves, i))
        }
        [(1, i), ..] => {
          turns.push(k)
          match at(ring.origins, i) {
            Segment(segments~, ..) if segments.contains(1) =>
              faces.push(Blend(edge=first.1, pick=first.0))
            // the first half's ends go with the second
            Segment(_) => raise no()
            _ if k + 1 < parts => faces.push(Corner(-1))
            _ => raise no()
          }
        }
        _ => raise Broken("a face of no origin")
      }
    }
    made = next
  }
  guard !faces.contains(Corner(-1)) else { raise no() }
  let after = Draft::of(made)
  // what doesn't touch the flat face is as it was
  let corners = (d : Draft, f : Int32) => {
    let out : Array[@values.Vec3] = []
    for l in at(d.faces, f).loops {
      for q in l {
        out.push(at(d.vertices, q.start(d)).point)
      }
    }
    out
  }
  for i in 0..<body.faces.length() {
    if beside.contains(i) {
      continue
    }
    let now : Array[@values.Vec3] = []
    for k, f in faces {
      if f == Operand(i) {
        now.append(corners(after, k))
      }
    }
    let old = corners(draft, i)
    guard now.length() == old.length() &&
      old.iter().all(p => now.iter().any(q => (p - q).len() < 1.0e-6)) else {
      raise no()
    }
  }
  // two rolled balls of their own
  let made = if size is Round(_) && parts == 2 {
    let own = made.faces.copy()
    let mut k = 0
    for i, f in faces {
      if f is Blend(_) {
        guard k < 2 else { raise too_large() }
        own[i] = {
          ..at(own, i),
          surface: draft.rolled(
            first.1,
            after,
            i,
            start=if at(turns, i) == 0 { x } else { -x },
          ),
        }
        k += 1
      }
    }
    { ..made, faces: own, }
  } else {
    made
  }
  after.check_joined()
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: made, faces, warning, }
}

///|
/// Whether two walls lie on one ball or one cylinder.
fn one_round_wall(a : @brep.Surface, b : @brep.Surface) -> Bool {
  match (a, b) {
    (Sphere(frame=p, radius=r), Sphere(frame=q, radius=s)) =>
      (r - s).abs() < 1.0e-6 && (p.origin - q.origin).len() < 1.0e-6
    (Cylinder(frame=p, radius=r), Cylinder(frame=q, radius=s)) => {
      let axis = p.x_axis.cross(p.y_axis)
      let d = q.origin - p.origin
      (r - s).abs() < 1.0e-6 &&
      axis.cross(q.x_axis.cross(q.y_axis)).len() < 1.0e-9 &&
      (d - axis.scale(d.dot(axis))).len() < 1.0e-6
    }
    _ => false
  }
}

///|
/// Which way from its centre a band round a rim starts, and whether the rim goes all the way
/// round: at the wall's seam then, else in the middle of what is open.
fn Draft::rim_seam(
  self : Draft,
  rim : Array[Int32],
  walls : Array[Int32],
  center : @values.Vec3,
  up : @values.Vec3,
) -> (@values.Vec3, Bool) raise DressError {
  let away = (p : @values.Vec3) => {
    let r = p - center
    unit_of(r - up.scale(r.dot(up)))
  }
  let ends : Map[Int32, Int32] = Map([])
  for i in rim {
    let (a, b) = at(self.edges, i).ends
    for v in [a, b] {
      ends[v] = ends.get(v).unwrap_or(0) + 1
    }
  }
  let free : Array[Int32] = []
  for v, n in ends {
    if n == 1 {
      free.push(v)
    }
  }
  match free {
    [] => {
      for w in walls {
        if at(self.faces, w).own_seam() is Some(q) {
          return (away(at(self.edges, q.edge).middle()), true)
        }
      }
      (away(at(self.vertices, at(self.edges, at(rim, 0)).ends.0).point), true)
    }
    [a, b] => {
      let (p, q) = (
        away(at(self.vertices, a).point),
        away(at(self.vertices, b).point),
      )
      let middle = if (p + q).len() < 1.0e-6 {
        up.cross(p)
      } else {
        unit_of(p + q)
      }
      for i in rim {
        let e = at(self.edges, i)
        let m = away(e.middle())
        let half = away(at(self.vertices, e.ends.0).point).dot(m)
        // on this arc: the gap is across
        if middle.dot(m) > half {
          return (-middle, false)
        }
      }
      (middle, false)
    }
    _ => raise NotCovered("a rim in several stretches")
  }
}

// New in this port, not ported: a blend of a post's foot that ends at the edges of the face it
// stands on, those chamfered with it or before. The original's blend executives (solidcore-blend)
// carry the flat faces at its ends on over that face and stop the band there; here what the blend
// adds is turned round the post, cut by those faces' planes and joined to the body.

///|
/// The ridges among `cuts` made by `blend`, then the one valley, an arc round a post.
fn blend_valley(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a valley that isn't filled by itself")
  let draft = Draft::hollow(body)
  let ridges : Array[(Int32, Int32, Cut)] = []
  let valleys : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    match draft.convex(c.1) {
      Some(true) => ridges.push(c)
      Some(false) => valleys.push(c)
      None => raise no()
    }
  }
  guard valleys.get(0) is Some(first) &&
    at(draft.edges, first.1).curve is Circle(radius~, ..) else {
    raise no()
  }
  for c in valleys {
    guard same_cut(c.2, first.2) &&
      draft.on_circle(first.1, at(draft.edges, c.1).middle()) else {
      raise no()
    }
  }
  // the original refuses the two at once where the wall and the face at the end meet in a ridge
  for c in ridges {
    let (p, q) = at(draft.edges, c.1).ends
    for i, e in draft.edges {
      for v in [p, q] {
        if (e.ends.0 == v || e.ends.1 == v) &&
          !cuts.iter().any(c => c.1 == i) &&
          valleys
          .iter()
          .any(c => {
            let e = draft.edges[c.1]
            e.ends.0 == v || e.ends.1 == v
          }) &&
          (draft.convex(i) catch { _ => None }) == Some(true) {
          raise no()
        }
      }
    }
  }
  let before = if ridges.is_empty() {
    {
      body,
      faces: Array::makei(body.faces.length(), i => FaceFrom::Operand(i)),
      warning,
    }
  } else {
    blend(body, ridges)
  }
  let now = Draft::hollow(before.body)
  // what the ridges leave of the valley
  let run : Array[Int32] = []
  for i, e in now.edges {
    guard e.curve is Circle(..) &&
      e.ends.0 != e.ends.1 &&
      draft.on_circle(first.1, e.middle()) &&
      draft.on_circle(first.1, at(now.vertices, e.ends.0).point) &&
      draft.on_circle(first.1, at(now.vertices, e.ends.1).point) else {
      continue
    }
    let middle = e.middle()
    let mut inside = false
    for c in valleys {
      let old = at(draft.edges, c.1)
      let half = (old.middle() - at(draft.vertices, old.ends.0).point).len()
      if (old.middle() - middle).len() < half {
        inside = true
      }
    }
    if inside {
      run.push(i)
    }
  }
  guard run.get(0) is Some(one) else { raise no() }
  let strip = strip_of(now, first.0, one, first.2, None)
  let (floor, wall, wide, high) = if at(now.faces, strip.faces.0).surface
    is Plane(..) {
    (strip.faces.0, strip.faces.1, strip.back.0, strip.back.1)
  } else {
    (strip.faces.1, strip.faces.0, strip.back.1, strip.back.0)
  }
  guard at(now.faces, wall).surface is Cylinder(frame~, ..) else { raise no() }
  let (o, up) = now.flat_face(floor)
  let axis = frame.x_axis.cross(frame.y_axis)
  guard axis.cross(up).len() < 1.0e-9 else { raise no() }
  let center = frame.origin + axis.scale((o - frame.origin).dot(axis))
  let x = unit_of(at(now.edges, one).middle() - center)
  // a post, not a hole
  guard now.normal_of(wall, one).dot(x) > 0.5 else { raise no() }
  let y = up.cross(x)
  let angle = (p : @values.Vec3) => {
    let d = p - center
    @det.atan2(d.dot(y), d.dot(x))
  }
  // the two ends of the run
  let ends : Map[Int32, Int32] = Map([])
  let mut low = 0.0
  let mut high_ = 0.0
  for i in run {
    let (a, b) = at(now.edges, i).ends
    for v in [a, b] {
      ends[v] = ends.get(v).unwrap_or(0) + 1
    }
  }
  let tips : Array[Int32] = []
  for v, n in ends {
    if n == 1 {
      tips.push(v)
    }
  }
  guard tips is [a, b] else { raise no() }
  let (a, b) = if angle(at(now.vertices, a).point) <
    angle(at(now.vertices, b).point) {
    (a, b)
  } else {
    (b, a)
  }
  low = angle(at(now.vertices, a).point)
  high_ = angle(at(now.vertices, b).point)
  guard low < -1.0e-6 && high_ > 1.0e-6 else { raise no() }
  // the planes at its ends, and how far round the post from there each still cuts all of the band
  let spare = 0.25 * (2.0 * PI - (high_ - low))
  let corners = now.corners()
  let stops : Array[Stop] = []
  let turns : Array[Double] = []
  for v in [a, b] {
    let mut face : Int32? = None
    for c in at(corners, v) {
      if c.0 != floor && c.0 != wall && !now.one_cylinder(c.0, wall) {
        guard face is None || face == Some(c.0) else { raise no() }
        face = Some(c.0)
      }
    }
    guard face is Some(face) else { raise no() }
    let (_, n) = now.flat_face(face)
    let point = at(now.vertices, v).point
    let out = n - up.scale(n.dot(up))
    guard out.len() > 1.0e-3 else { raise no() }
    // beyond where that plane is farthest in, the band would come out of it again
    let mut turn = @det.atan2(out.dot(y), out.dot(x))
    let from = angle(point)
    let whole = 2.0 * PI
    if v == a {
      while turn > from + 1.0e-7 {
        turn -= whole
      }
      guard from - turn < PI - 1.0e-6 else { raise no() }
      turn = fmax(turn, from - spare)
    } else {
      while turn < from - 1.0e-7 {
        turn += whole
      }
      guard turn - from < PI - 1.0e-6 else { raise no() }
      turn = fmin(turn, from + spare)
    }
    turns.push(turn)
    stops.push({ point, normal: n, face, })
  }
  guard (turns, stops) is ([t0, t1], [first_stop, last_stop]) else {
    raise no()
  }
  let (inner, outer) = (0.5 * radius, radius + wide)
  let hollow : Array[@values.Seg2] = match first.2 {
    Flat(_, _) => [Line(a=v2(outer, 0.0), b=v2(radius, high))]
    Round(r) =>
      [Arc(center=v2(outer, high), radius=r, start=-0.5 * PI, sweep=-0.5 * PI)]
  }
  let around = @primitives.revolve_region(
    { origin: center, x, y: up, },
    {
      outer: {
        segs: [
          Line(a=v2(inner, 0.0), b=v2(outer, 0.0)),
          ..hollow,
          Line(a=v2(radius, high), b=v2(inner, high)),
          Line(a=v2(inner, high), b=v2(inner, 0.0)),
        ],
      },
      holes: [],
    },
    @values.vec2_zero,
    v2(0.0, 1.0),
    t1 - t0,
    // (the profile's plane has its normal the other way from the axis' turn)
    start=-t1,
  ) catch {
    e => raise NotCovered(e.message())
  }
  let mut tool = around.brep
  let mut kinds : Array[ToolFace] = around.origins.map(o => {
    match o {
      Segment(segments~, ..) if segments.contains(1) => Round_
      _ => Air
    }
  })
  let near = center + up.scale(0.5 * high)
  let size = 4.0 * (radius + wide + high)
  let same = (first_stop.normal - last_stop.normal).len() < 1.0e-9 &&
    (first_stop.point - last_stop.point).dot(first_stop.normal).abs() < 1.0e-9
  for k, stop in [first_stop, last_stop] {
    let side = if k == 0 { -1.0 } else { 1.0 }
    // whether its plane, carried on, cuts the band on the other side of its middle too
    let end = if k == 0 { t1 } else { t0 }
    let mut reaches = false
    for i in 0..<=16 {
      let t = end * i.to_double() / 16.0
      let out = x.scale(@det.cos(t)) + y.scale(@det.sin(t))
      for
        p in [
          center + out.scale(outer),
          center + out.scale(radius) + up.scale(high),
        ] {
        reaches = reaches || (p - stop.point).dot(stop.normal) > 1.0e-9
      }
    }
    if !reaches || same {
      let (next, now) = cut_behind(tool, kinds, stop, near, size)
      tool = next
      kinds = now
      continue
    }
    let middle : Stop = { point: center, normal: y.scale(-side), face: -1, }
    let (half, half_kinds) = cut_behind(tool, kinds, middle, near, size)
    let (gone, gone_kinds) = cut_behind(
      half,
      half_kinds,
      { ..stop, normal: -stop.normal, },
      near,
      size,
    )
    let (next, from) = combined(tool, gone, Difference)
    let now : Array[ToolFace] = []
    for o in from {
      match o {
        [(0, i), ..] => now.push(at(kinds, i))
        [(1, i), ..] => now.push(at(gone_kinds, i))
        _ => raise Broken("a face of no origin")
      }
    }
    tool = next
    kinds = now
  }
  let (made, from) = combined(before.body, tool, Union)
  let mut bands = 0
  let faces = from.map(o => {
    match o {
      [(0, i), ..] => at(before.faces, i)
      [(1, i), ..] =>
        match at(kinds, i) {
          Round_ => {
            bands += 1
            Blend(edge=first.1, pick=first.0)
          }
          Wall(f) if f >= 0 => at(before.faces, f)
          _ => raise too_large()
        }
      _ => raise Broken("a face of no origin")
    }
  })
  guard bands == 1 else { raise too_large() }
  Draft::of(made).check_joined()
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: made, faces, warning, }
}

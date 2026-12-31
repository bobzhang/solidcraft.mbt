// The shape in the flat of a hole that goes through a panel at a slant: what `shadow` of
// crates/doc/src/sheet_surface_shadow.rs reads from its walls, for walls whose rulings all run one
// way, so that the hole's rim on one side is its rim on the other moved along the panel.

///|
/// A hole seen square through the panel: its outline, the wall behind each of its edges, all its
/// walls, and what it covers besides either rim.
priv struct Swept {
  region : @values.Region2
  edges : Array[(@values.Seg2, Int32)]
  faces : Array[Int32]
  more : Double
}

///|
/// A stretch of a rim on the hole's outline, run counter-clockwise: its points there, or a line,
/// and the wall behind it.
priv struct Stretched {
  points : Array[@values.Vec2]
  far : Bool
  face : Int32
}

///|
/// How `far` lies from `near`, two rims of a hole, where one is the other moved.
fn moved_rim(near : @values.Region2, far : @values.Region2) -> @values.Vec2? {
  let (a, b) = (near.outer.ccw().segs, far.outer.ccw().segs)
  guard near.holes.is_empty() &&
    far.holes.is_empty() &&
    a.length() == b.length() &&
    !a.is_empty() else {
    return None
  }
  let middle = (l : Array[@values.Seg2]) => {
    l
    .fold(init=v2(0.0, 0.0), (sum, s) => sum + s.point_at(0.0))
    .scale(1.0 / l.length().to_double())
  }
  let by = middle(b) - middle(a)
  let same = a.all(s => {
    b.any(o => o.point_at(0.0).dist2(s.point_at(0.0) + by) <= AGREES) &&
    b.any(o => off_seg(o, s.point_at(0.5) + by) <= AGREES)
  })
  if same && by.dist2(v2(0.0, 0.0)) > AGREES {
    Some(by)
  } else {
    None
  }
}

///|
/// The point of an edge's curve at `t`, a spline's by de Boor's corner cutting.
fn edge_point(e : @brep.Edge, t : Double) -> @values.Vec3 raise SheetError {
  let on = (f : @brep.Frame, a : Double, b : Double) => {
    f.origin +
    (f.x_axis.scale(a * @det.cos(t)) + f.y_axis.scale(b * @det.sin(t)))
  }
  let (knots, points) : (Array[Double], Array[@geom.HPoint]) = match
    e.parameters() {
    Line(start~, end~) => return start + (end - start).scale(t)
    Circle(frame~, radius~) => return on(frame, radius, radius)
    Ellipse(frame~, radii~) => return on(frame, radii.0, radii.1)
    Spline(knots~, points~) => (knots, points.map(p => hp(p, 1.0)))
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
    _ => raise NotCovered("a cut with an edge that is no line, arc or spline")
  }
  let ((p, q, a), _) = last_corners(knots, points, t)
  let mix = (x : Double, y : Double) => x * (1.0 - a) + y * a
  let w = mix(p.w, q.w)
  guard w > 0.0 else { raise Broken("a spline's weights") }
  v3(mix(p.x, q.x) / w, mix(p.y, q.y) / w, mix(p.z, q.z) / w)
}

///|
/// The last two points of de Boor's corner cutting at `t` and how far between them the curve is,
/// and how wide the span is.
fn last_corners(
  knots : Array[Double],
  points : Array[@geom.HPoint],
  t : Double,
) -> ((@geom.HPoint, @geom.HPoint, Double), Double) raise SheetError {
  let n = points.length()
  let degree = knots.length() - n - 1
  guard degree >= 1 && n > degree else { raise Broken("a spline's knots") }
  let t = fmin(fmax(t, knots[degree]), knots[n])
  let mut span = degree
  while span + 1 < n && knots[span + 1] <= t {
    span += 1
  }
  let row = points[span - degree:span + 1].to_owned()
  let share = (k : Int32, r : Int32) => {
    let width = knots[k + degree - r + 1] - knots[k]
    if width > 0.0 {
      (t - knots[k]) / width
    } else {
      0.0
    }
  }
  for r in 1..<degree {
    for j = degree; j >= r; j = j - 1 {
      let a = share(span - degree + j, r)
      let (p, q) = (row[j - 1], row[j])
      let mix = (x : Double, y : Double) => x * (1.0 - a) + y * a
      row[j] = {
        x: mix(p.x, q.x),
        y: mix(p.y, q.y),
        z: mix(p.z, q.z),
        w: mix(p.w, q.w),
      }
    }
  }
  (
    (row[degree - 1], row[degree], share(span, degree)),
    knots[span + 1] - knots[span],
  )
}

///|
/// How an edge's curve goes on at `t`.
fn edge_rate(e : @brep.Edge, t : Double) -> @values.Vec3 raise SheetError {
  let on = (f : @brep.Frame, a : Double, b : Double) => {
    f.y_axis.scale(b * @det.cos(t)) - f.x_axis.scale(a * @det.sin(t))
  }
  let (knots, points) : (Array[Double], Array[@geom.HPoint]) = match
    e.parameters() {
    Line(start~, end~) => return end - start
    Circle(frame~, radius~) => return on(frame, radius, radius)
    Ellipse(frame~, radii~) => return on(frame, radii.0, radii.1)
    Spline(knots~, points~) => (knots, points.map(p => hp(p, 1.0)))
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
    _ => raise NotCovered("a cut with an edge that is no line, arc or spline")
  }
  let (row, wide) = last_corners(knots, points, t)
  let (p, q, a) = (row.0, row.1, row.2)
  let n = (knots.length() - points.length() - 1).to_double()
  let mix = (x : Double, y : Double) => x * (1.0 - a) + y * a
  let rate = (x : Double, y : Double) => (y - x) * n / wide
  let w = mix(p.w, q.w)
  guard w > 0.0 && wide > 0.0 else { raise Broken("a spline's weights") }
  let at = v3(mix(p.x, q.x), mix(p.y, q.y), mix(p.z, q.z)).scale(1.0 / w)
  let d = v3(rate(p.x, q.x), rate(p.y, q.y), rate(p.z, q.z))
  (d - at.scale(rate(p.w, q.w))).scale(1.0 / w)
}

///|
/// The way an edge's curve runs at `t` from `a` to `b`.
fn edge_way(
  e : @brep.Edge,
  t : Double,
  a : Double,
  b : Double,
) -> @values.Vec3 raise SheetError {
  let h = (b - a) * 1.0e-6
  let (lo, hi) = (fmax(fmin(a, b), t - h.abs()), fmin(fmax(a, b), t + h.abs()))
  let d = edge_point(e, hi) - edge_point(e, lo)
  d.normalized().unwrap_or(d)
}

///|
/// Points of an edge from its start to its end, each with its parameter: as many as keep the curve
/// within `sag` of the chords between them, turning less than a twentieth of a turn between two
/// (`Query::edge_points` of solidcore/crates/solidcore-kernel/src/eval/query.rs).
fn rim_points(
  e : @brep.Edge,
  sag : Double,
) -> Array[(Double, @values.Vec3)] raise SheetError {
  let (t0, t1) = e.interval
  let (p0, p1) = (edge_point(e, t0), edge_point(e, t1))
  if e.parameters() is Line(..) {
    return [(t0, p0), (t1, p1)]
  }
  let sag = fmax(sag, 1.0e-12)
  let turn = @det.cos(TAU / 20.0)
  let out = [(t0, p0)]
  let todo = [(t0, p0, t1, p1, 0)]
  while todo.pop() is Some((a, pa, b, pb, depth)) {
    let m = 0.5 * (a + b)
    let pm = edge_point(e, m)
    let chord = pb - pa
    let off = if chord.len() > 0.0 {
      (pm - pa).cross(chord).len() / chord.len()
    } else {
      pm.dist(pa)
    }
    let bent = edge_way(e, a, t0, t1).dot(edge_way(e, b, t0, t1)) < turn
    if (off > sag || bent || (depth == 0 && pa.dist(pb) <= sag)) &&
      depth < 16 &&
      out.length() + todo.length() < 4096 {
      todo.push((m, pm, b, pb, depth + 1))
      todo.push((a, pa, m, pm, depth + 1))
    } else {
      out.push((b, pb))
    }
  }
  out
}

///|
/// The curve through points of the flat: a line where they lie on one, else cubics joined with no
/// change of curvature (`curve_through` of crates/feature-sheet-metal/src/flat/layout.rs).
fn curve_through(
  points : Array[@values.Vec2],
) -> Array[@values.Seg2] raise SheetError {
  let n = points.length()
  guard n >= 2 else { return [] }
  let (a, b) = (at(points, 0), at(points, n - 1))
  guard (b - a).unit2() is Some(d) else { return [] }
  if points.all(p => (p - a).cross2(d).abs() <= 1.0e-9) {
    return [Line(a~, b~)]
  }
  spline_through(points)
}

///|
/// Cubics through points, joined with no change of curvature.
fn spline_through(
  points : Array[@values.Vec2],
) -> Array[@values.Seg2] raise SheetError {
  let n = points.length()
  guard n >= 2 else { return [] }
  let (a, b) = (at(points, 0), at(points, n - 1))
  let (start, end) = if n > 2 {
    (
      (at(points, 1).scale(4.0) - a.scale(3.0) - at(points, 2)).scale(0.5),
      (b.scale(3.0) - at(points, n - 2).scale(4.0) + at(points, n - 3)).scale(
        0.5,
      ),
    )
  } else {
    (b - a, b - a)
  }
  let rates = clamped_rates(points, 1.0, start, end)
  Array::makei(n - 1, i => {
    let (p, q) = (at(points, i), at(points, i + 1))
    Cubic(
      p0=p,
      p1=p + at(rates, i).scale(1.0 / 3.0),
      p2=q - at(rates, i + 1).scale(1.0 / 3.0),
      p3=q,
    )
  })
}

///|
/// A wall leaning less than this, the cosine of its normal's angle to the thickness, is edge-on.
const EDGE_ON : Double = 1.0e-12

///|
/// The stretches of the rim `e` that show on the hole's outline: on the near side where the wall
/// leans out below it, on the far side where it leans in. `rim`: the hole there; `way`: which way
/// the far rim lies, `deeper` the way through the
/// panel, `ruling` the wall's.
fn shown_stretches(
  e : @brep.Edge,
  wall : @brep.Surface,
  face : Int32,
  far : Bool,
  rim : @values.Region2,
  way : @values.Vec2,
  deeper : @values.Vec3,
  ruling : @values.Vec3,
  sag : Double,
  onto : (@values.Vec3) -> @values.Vec2,
) -> Array[Stretched] raise SheetError {
  let unclear = () => NotCovered(NOT_SQUARE)
  let (t0, t1) = e.interval
  guard !(e.parameters() is Circle(..)) else { raise unclear() }
  // along an ellipse or a conic the original takes other places than these: its curve differs
  if e.parameters() is RationalSpline(..) &&
    !(wall is (Cylinder(..) | Plane(..) | PlaneThrough(..))) {
    raise NotCovered("an ellipse or a conic cut through the sheet at a slant")
  }
  let samples = rim_points(e, sag)
  // which side of the edge the hole is on
  let m = 0.5 * (t0 + t1)
  let p = onto(edge_point(e, m))
  let step = (t1 - t0) * 1.0e-6
  let along = onto(edge_point(e, m + step)) - p
  guard along.unit2() is Some(d) else { raise unclear() }
  let ccw = rim.holds(p + d.left().scale(1.0e-3))
  guard ccw != rim.holds(p - d.left().scale(1.0e-3)) else { raise unclear() }
  // how far the wall's normal into the hole goes deeper, as the original has it: a wall edge-on
  // to the thickness narrows the hole
  let steep = (t : Double) => {
    let p = edge_point(e, t)
    let n = match wall {
      Cylinder(frame~, ..) => {
        let axis = frame.x_axis.cross(frame.y_axis)
        let off = p - frame.origin
        off - axis.scale(off.dot(axis))
      }
      Plane(u_axis~, v_axis~, ..) => u_axis.cross(v_axis)
      PlaneThrough(origin~, u_point~, v_point~) =>
        (u_point - origin).cross(v_point - origin)
      _ => edge_rate(e, t).cross(ruling)
    }
    n.normalized().unwrap_or(n).dot(deeper)
  }
  let mut facing = 1.0
  let mut most = 0.0
  for s in samples {
    let t = fmin(fmax(s.0, t0 + step), t1 - step)
    let d = onto(edge_point(e, t + step)) - onto(edge_point(e, t - step))
    let across = way.cross2(d.unit2().unwrap_or(d))
    let ahead = if ccw { across } else { -across }
    if ahead.abs() > most {
      most = ahead.abs()
      facing = if (ahead > 0.0) == (steep(s.0) > 0.0) { 1.0 } else { -1.0 }
    }
  }
  let leans = (t : Double) => facing * steep(t) - EDGE_ON
  let stops = [t0]
  for i in 1..<samples.length() {
    let (a, b) = (samples[i - 1].0, samples[i].0)
    let side = leans(a) > 0.0
    if side != (leans(b) > 0.0) {
      let mut lo = a
      let mut hi = b
      for _ in 0..<64 {
        let m = 0.5 * (lo + hi)
        if (leans(m) > 0.0) == side {
          lo = m
        } else {
          hi = m
        }
      }
      stops.push(0.5 * (lo + hi))
    }
  }
  stops.push(t1)
  let out = []
  for i in 1..<stops.length() {
    let (a, b) = (stops[i - 1], stops[i])
    let (from, to) = (edge_point(e, a), edge_point(e, b))
    if from.dist(to) <= AGREES || (leans(0.5 * (a + b)) > 0.0) != far {
      continue
    }
    let points = [onto(from)]
    for s in samples {
      if s.0 > a && s.0 < b {
        points.push(onto(s.1))
      }
    }
    points.push(onto(to))
    if !ccw {
      points.rev_in_place()
    }
    out.push({ points, far, face, })
  }
  out
}

///|
/// The hole whose rims are `near` and, `by` further, `under`. `faces`: its walls.
fn swept_hole(
  now : @brep.Brep,
  near : @values.Region2,
  under : @values.Region2,
  by : @values.Vec2,
  faces : Array[Int32],
  deeper : @values.Vec3,
  ruling : @values.Vec3,
  sag : Double,
  chart : (@values.Vec3) -> (@values.Vec2, Double, Bool),
) -> Swept raise SheetError {
  let unclear = () => NotCovered(NOT_SQUARE)
  guard by.unit2() is Some(way) else { raise unclear() }
  let left : Array[Stretched] = []
  for e in now.edges {
    let mine = e.uses.filter(u => faces.contains(u.face))
    guard mine is [u] && e.uses.length() == 2 else { continue }
    let far = chart(at(now.vertices, e.vertices.0).point).1 > AGREES
    left.append(
      shown_stretches(
        e,
        at(now.faces, u.face).surface,
        u.face,
        far,
        if far {
          under
        } else {
          near
        },
        way,
        deeper,
        ruling,
        sag,
        p => chart(p).0,
      ),
    )
  }
  // round the hole, over to the other rim once and back once
  let ends = (s : Stretched) => {
    (at(s.points, 0), at(s.points, s.points.length() - 1))
  }
  let join = 1.0e-5
  guard left.search_by(s => {
      left.all(o => o.far != s.far || ends(o).1.dist2(ends(s).0) > join)
    })
    is Some(first) else {
    raise unclear()
  }
  let mut now_at = left.remove(first)
  let (begin, begin_face) = (ends(now_at).0, now_at.face)
  let segs : Array[@values.Seg2] = []
  let edges : Array[(@values.Seg2, Int32)] = []
  let mut plain = true
  let mut overs = 0
  let put = (s : @values.Seg2, face : Int32) => {
    segs.push(s)
    edges.push((s, face))
  }
  while true {
    for part in curve_through(now_at.points) {
      // cubics written the other way are another wall than those before a corner
      let part : @values.Seg2 = match part {
        Cubic(p0~, p1~, p2~, p3~) if !plain => Bezier([p0, p1, p2, p3])
        _ => part
      }
      put(part, now_at.face)
    }
    let end = ends(now_at).1
    let next = match left.search_by(s => ends(s).0.dist2(end) <= join) {
      Some(i) => {
        plain = !plain
        let s = left.remove(i)
        s.points[0] = end
        s
      }
      None => {
        let to = if now_at.far { end - by } else { end + by }
        overs += 1
        plain = true
        if left.is_empty() {
          guard to.dist2(begin) <= join else { raise unclear() }
          put(Line(a=end, b=begin), Int32::min(now_at.face, begin_face))
          break
        }
        guard left.search_by(s => {
            s.far != now_at.far && ends(s).0.dist2(to) <= join
          })
          is Some(i) else {
          raise unclear()
        }
        let s = left.remove(i)
        put(Line(a=end, b=ends(s).0), Int32::min(now_at.face, s.face))
        s
      }
    }
    now_at = next
  }
  guard overs == 2 else { raise unclear() }
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  let more = area_of([region]) - area_of([near])
  guard more >= 0.0 else { raise unclear() }
  { region, edges, faces, more, }
}

///|
/// Whether a surface of `n` points along this way of it is one straight span there.
fn straight(knots : Array[Double], n : Int32) -> Bool {
  n == 2 && knots.length() == 4
}

///|
/// Whether wall `f` of a hole runs from face to face of the panel in rulings that go `by` along it:
/// each of its edges on one side, or such a ruling.
fn ruled_through(
  now : @brep.Brep,
  f : Int32,
  t : Double,
  by : @values.Vec2,
  way : @values.Vec3,
  sag : Double,
  chart : (@values.Vec3) -> (@values.Vec2, Double, Bool),
) -> Bool raise SheetError {
  let face = at(now.faces, f)
  let ruled = match face.surface {
    Plane(..) | PlaneThrough(..) => true
    Cylinder(frame~, ..) =>
      match way.normalized() {
        Some(w) => frame.x_axis.cross(frame.y_axis).dot(w).abs() > 1.0 - 1.0e-9
        None => false
      }
    Spline(u_knots~, v_knots~, points~) =>
      straight(u_knots, points.length()) ||
      straight(v_knots, points.get(0).map(r => r.length()).unwrap_or(0))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      straight(u_knots, homogeneous.length()) ||
      straight(v_knots, homogeneous.get(0).map(r => r.length()).unwrap_or(0))
    _ => false
  }
  if !ruled {
    return false
  }
  for l in face.loops {
    guard l is Edges(edges~) else { return false }
    for u in edges {
      let e = at(now.edges, u.edge)
      let (p, a, _) = chart(at(now.vertices, e.vertices.0).point)
      let (q, b, _) = chart(at(now.vertices, e.vertices.1).point)
      if (a - b).abs() > AGREES {
        let (p, q, a, b) = if a < b { (p, q, a, b) } else { (q, p, b, a) }
        let straight = rim_points(e, sag).all(x => {
          let (at, depth, _) = chart(x.1)
          at.dist2(p + by.scale(depth / t)) <= AGREES
        })
        guard straight &&
          a.abs() <= AGREES &&
          (b - t).abs() <= AGREES &&
          (p + by).dist2(q) <= AGREES else {
          return false
        }
        continue
      }
      let side = if a.abs() <= AGREES { 0.0 } else { t }
      guard rim_points(e, sag).all(p => (chart(p.1).1 - side).abs() <= AGREES) else {
        return false
      }
    }
  }
  true
}

///|
/// The holes among what is gone from either side of a panel, `gone` and `under`, that go through it
/// at a slant, and the rest of both. `edges`: the walls at the edges of the panel's two sides.
fn slanted_holes(
  now : @brep.Brep,
  t : Double,
  sag : () -> Double raise SheetError,
  gone : Array[@values.Region2],
  under : Array[@values.Region2],
  edges : (Array[(@values.Seg2, Int32)], Array[(@values.Seg2, Int32)]),
  chart : (@values.Vec3) -> (@values.Vec2, Double, Bool),
  vector : (@values.Vec3) -> @values.Vec3,
) -> (Array[Swept], Array[@values.Region2], Array[@values.Region2]) raise SheetError {
  let holes = []
  let rest = []
  let below = under.copy()
  for g in gone {
    let mut found = None
    if edges_of(g).any(s => !(s is Line(..))) {
      for i, u in below {
        if moved_rim(g, u) is Some(by) {
          found = Some((i, by))
          break
        }
      }
    }
    guard found is Some((i, by)) else {
      rest.push(g)
      continue
    }
    let faces = []
    for e in edges.0 {
      let m = e.0.point_at(0.5)
      if !faces.contains(e.1) && g.outer.segs.any(s => off_seg(s, m) <= AGREES) {
        faces.push(e.1)
      }
    }
    let way = vector(v3(by.x, by.y, t))
    let sag = sag()
    for f in faces {
      guard ruled_through(now, f, t, by, way, sag, chart) else {
        raise NotCovered(NOT_SQUARE)
      }
    }
    let hole = swept_hole(
      now,
      g,
      at(below, i),
      by,
      faces,
      vector(v3(0.0, 0.0, 1.0)),
      way,
      sag,
      chart,
    )
    let _ = below.remove(i)
    holes.push(hole)
  }
  (holes, rest, below)
}

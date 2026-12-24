// New in this port, not ported: two faces of one cone beside each other made one. The original
// (solidcore-blend) cuts a chamfer's band off at the cone it runs into and stretches the cone's
// face to there; here that stretch comes out of a boolean as a face of its own.

///|
/// How a face is laid on its cone: over a turn of a circle `turn` long, the second parameter's 0
/// so high along the axis, and the rise per unit of it.
priv struct OnCone {
  turn : Double
  low : Double
  rise : Double
}

///|
/// The first parameter is a circle's four quarters from `frame`'s x axis on, the second the
/// height along the cone.
fn DFace::on_cone(
  self : DFace,
  frame : @brep.Frame,
  radius : Double,
  slope : Double,
) -> OnCone? raise DressError {
  guard self.nurbs is Some(RationalSpline(u_knots~, ..) as form) else {
    return None
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let ((u0, u1), (v0, v1)) = self.domain
  let height = (v : Double) => {
    (surface_at(form, u0, v).0 - frame.origin).dot(axis)
  }
  guard v1 - v0 > 1.0e-9 && u1 - u0 > 1.0e-9 else { return None }
  let rise = (height(v1) - height(v0)) / (v1 - v0)
  let low = height(v0) - rise * v0
  let span = at(u_knots, u_knots.length() - 1) - at(u_knots, 0)
  let net = circle_net(@values.vec3_zero, frame.x_axis, frame.y_axis, 1.0)
  for
    turn in [
      span,
      1.0,
      4.0,
      2.0 * PI,
      2.0 * PI * radius,
      2.0 * PI * (radius + slope * height(v0)),
      2.0 * PI * (radius + slope * height(v1)),
    ] {
    guard turn > 1.0e-9 && u1 - u0 <= turn * (1.0 + 1.0e-9) else { continue }
    let circle : @brep.Curve = RationalSpline(
      knots=quarter_knots(turn),
      homogeneous=net,
    )
    let mut fits = true
    for i in 0..<=8 {
      let u = u0 + (u1 - u0) * i.to_double() / 8.0
      let v = v0 + (v1 - v0) * (i * 3 % 8).to_double() / 8.0
      let h = low + rise * v
      let out = curve_at(circle, within_turn(u, turn)).0
      let p = frame.origin + axis.scale(h) + out.scale(radius + slope * h)
      fits = fits &&
        (surface_at(form, u, v).0 - p).len() < 1.0e-9 * (1.0 + radius)
    }
    if fits {
      return Some({ turn, low, rise, })
    }
  }
  None
}

///|
/// A pcurve with its second parameter `x` made `x · by + add`.
fn risen(curve : @brep.Curve2, by : Double, add : Double) -> @brep.Curve2 {
  match curve {
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => v2(p.x, p.y * by + add)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => v3(h.x, h.y * by + add * h.z, h.z)),
      )
  }
}

///|
/// The body with the face `other` made part of the face `first`, both of one cone; `None` where
/// that isn't seen to be so.
fn Draft::one_cone(
  self : Draft,
  first : Int32,
  other : Int32,
) -> Draft? raise DressError {
  let f = at(self.faces, first)
  let g = at(self.faces, other)
  guard f.surface is Cone(frame~, radius_at_origin=radius, half_angle~) &&
    g.surface is Cone(..) &&
    f.forward == g.forward else {
    return None
  }
  let slope = @det.sin(half_angle) / @det.cos(half_angle)
  guard f.on_cone(frame, radius, slope) is Some(a) &&
    g.on_cone(frame, radius, slope) is Some(b) &&
    a.turn == b.turn &&
    a.rise.abs() > 1.0e-9 else {
    return None
  }
  let turn = a.turn
  // `other`'s places on `first`'s parameters, on the same turn as the edges between them
  let by = b.rise / a.rise
  let add = (b.low - a.low) / a.rise
  let edges = (f : DFace) => f.loops.iter().flat_map(l => l.iter()).to_array()
  let mine = edges(f)
  let theirs = edges(g).map(q => {
    ({ ..q, pcurve: risen(q.pcurve, by, add), } : DUse)
  })
  let joints : Array[Int32] = []
  let mut shift : Double? = None
  for q in mine {
    for o in theirs {
      if q.edge == o.edge {
        let (x, _) = self.use_ends(q)
        let (_, y) = self.use_ends(o)
        let turns = ((x.x - y.x) / turn).round() * turn
        guard q.forward != o.forward &&
          (shift is None || shift == Some(turns)) &&
          (x.x - y.x - turns).abs() < 1.0e-7 * turn &&
          (x.y - y.y).abs() * a.rise.abs() < 1.0e-6 else {
          return None
        }
        shift = Some(turns)
        joints.push(q.edge)
      }
    }
  }
  guard shift is Some(shift) else { return None }
  let left = [
    ..mine,
    ..theirs.map(q => {
      ({ ..q, pcurve: shifted(q.pcurve, v2(shift, 0.0)), } : DUse)
    }),
  ].filter(q => !joints.contains(q.edge))
  // chained again, each on from where the last ends
  let loops : Array[Array[DUse]] = []
  while !left.is_empty() {
    let q = left.remove(0)
    let l = [q]
    let from = q.start(self)
    let (begin, end) = self.use_ends(q)
    let mut end = end
    let mut v = q.end(self)
    let near = (p : @values.Vec2, q : @values.Vec2) => {
      (p.x - q.x).abs() < 1.0e-6 * turn &&
      (p.y - q.y).abs() * a.rise.abs() < 1.0e-6
    }
    while v != from || !near(end, begin) {
      let mut next : Int32? = None
      for k, o in left {
        if o.start(self) == v && near(self.use_ends(o).0, end) {
          guard next is None else { return None }
          next = Some(k)
        }
      }
      guard next is Some(k) else { return None }
      let o = left.remove(k)
      l.push(o)
      end = self.use_ends(o).1
      v = o.end(self)
    }
    loops.push(l)
  }
  let ((u0, u1), (v0, v1)) = around(loops)
  guard u1 - u0 <= turn * (1.0 + 1.0e-9) && v1 > v0 else { return None }
  let back = -(u0 / turn + 1.0e-9).floor() * turn
  let (u0, u1) = (u0 + back, u1 + back)
  let loops = loops.map(l => {
    l.map(q => ({ ..q, pcurve: shifted(q.pcurve, v2(back, 0.0)), } : DUse))
  })
  // two turns of the circle, and of them this stretch
  let knots = quarter_knots(turn)
  ignore(knots.pop())
  for k in quarter_knots(turn)[3:] {
    knots.push(k + turn)
  }
  let unit = circle_net(@values.vec3_zero, frame.x_axis, frame.y_axis, 1.0)
  let (knots, net) = clipped_net(knots, [..unit, ..unit[1:]], fmax(u0, 0.0), u1)
  let axis = frame.x_axis.cross(frame.y_axis)
  let rows = net.map(h => {
    [v0, v1].map(v => {
      let up = a.low + a.rise * v
      let wide = radius + slope * up
      let o = frame.origin + axis.scale(up)
      (
        {
          x: h.x * wide + o.x * h.w,
          y: h.y * wide + o.y * h.w,
          z: h.z * wide + o.z * h.w,
          w: h.w,
        } : @geom.HPoint)
    })
  })
  let faces = self.faces.copy()
  faces[first] = {
    ..f,
    nurbs: Some(
      RationalSpline(u_knots=knots, v_knots=[v0, v0, v1, v1], homogeneous=rows),
    ),
    domain: ((fmax(u0, 0.0), u1), (v0, v1)),
    loops,
  }
  faces.remove(other) |> ignore
  Some({ ..self, faces, })
}

///|
/// The place on a circle's four quarters over [0, 1] at the angle `t` from its start, `t` between
/// 0 and a turn.
fn quarters_at(t : Double) -> Double {
  let k = fmin((t / (0.5 * PI)).floor(), 3.0)
  let a = t - k * 0.5 * PI
  // from the nearer end of the quarter
  let (b, back) = if a > 0.25 * PI { (0.5 * PI - a, true) } else { (a, false) }
  let (sin, cos) = (@det.sin(b), @det.cos(b))
  let root = 2.0.sqrt()
  let r = (root - root * (cos - sin)) / (2.0 * cos)
  let s = r / (1.0 + r)
  0.25 * (k + (if back { 1.0 - s } else { s }))
}

///|
/// `one_cone` for faces laid on their cone in different ways, neither of them closed on itself:
/// both on four quarters that start opposite what they cover, or `aside` of there by an angle.
fn Draft::one_cone_anew(
  self : Draft,
  first : Int32,
  other : Int32,
  aside~ : Double = 0.0,
) -> Draft? raise DressError {
  let f = at(self.faces, first)
  let g = at(self.faces, other)
  guard f.surface is Cone(frame~, radius_at_origin=radius, half_angle~) &&
    g.surface is Cone(..) &&
    f.own_seam() is None &&
    g.own_seam() is None else {
    return None
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let slope = @det.sin(half_angle) / @det.cos(half_angle)
  let angle = (p : @values.Vec3) => {
    let r = p - frame.origin
    @det.atan2(r.dot(frame.y_axis), r.dot(frame.x_axis))
  }
  // whether a face lies on that cone, and which way its form's normal looks from the axis
  let outward = (f : DFace) => {
    let ((u0, u1), (v0, v1)) = f.domain
    let form = f.nurbs.unwrap_or(f.surface)
    let mut out : Bool? = None
    for i in 0..<=4 {
      let (p, su, sv) = surface_at(
        form,
        u0 + (u1 - u0) * i.to_double() / 4.0,
        v0 + (v1 - v0) * (i * 3 % 5).to_double() / 4.0,
      )
      let r = p - frame.origin
      let h = r.dot(axis)
      let flat = r - axis.scale(h)
      guard (flat.len() - radius - slope * h).abs() < 1.0e-9 * (1.0 + radius) else {
        return None
      }
      out = Some(su.cross(sv).dot(flat) > 0.0)
    }
    out
  }
  guard outward(f) is Some(out) &&
    outward(g) is Some(other_out) &&
    out == other_out &&
    f.forward == g.forward else {
    return None
  }
  let left : Array[DUse] = []
  for a in [f, g] {
    let b = if physical_equal(a, f) { g } else { f }
    for l in a.loops {
      for q in l {
        if !b.loops.iter().any(l => l.iter().any(o => o.edge == q.edge)) {
          left.push(q)
        }
      }
    }
  }
  guard !left.is_empty() else { return None }
  // chained again: one loop, the angle followed along it
  let start = left.remove(0)
  let loop_ = [start]
  let from = start.start(self)
  let mut v = start.end(self)
  while v != from {
    let mut next : Int32? = None
    for k, o in left {
      if o.start(self) == v {
        guard next is None else { return None }
        next = Some(k)
      }
    }
    guard next is Some(k) else { return None }
    let o = left.remove(k)
    loop_.push(o)
    v = o.end(self)
  }
  guard left.is_empty() else { return None }
  let many = 64
  // each use's angles from its edge's start on, each less than half a turn from the last
  let turns : Array[Array[Double]] = []
  let mut last = angle(at(self.vertices, from).point)
  let begin = last
  let mut lo = last
  let mut hi = last
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  for q in loop_ {
    let e = at(self.edges, q.edge)
    let (t0, t1) = e.interval
    let curve = e.nurbs.unwrap_or(e.curve)
    let list : Array[Double] = []
    for i in 0..<=many {
      let s = i.to_double() / many.to_double()
      let s = if q.forward { s } else { 1.0 - s }
      let (p, _) = curve_at(curve, t0 + (t1 - t0) * s)
      let a = angle(p)
      last = a + ((last - a) / (2.0 * PI)).round() * 2.0 * PI
      list.push(last)
      lo = fmin(lo, last)
      hi = fmax(hi, last)
      let h = (p - frame.origin).dot(axis)
      low = fmin(low, h)
      high = fmax(high, h)
    }
    if !q.forward {
      list.rev_in_place()
    }
    turns.push(list)
  }
  guard (last - begin).abs() < 1.0e-6 && hi - lo < 2.0 * PI - 0.05 && high > low else {
    return None
  }
  guard hi - lo + 2.0 * aside.abs() < 2.0 * PI - 0.05 else { return None }
  let zero = 0.5 * (lo + hi) - PI + aside
  let x = frame.x_axis.scale(@det.cos(zero)) +
    frame.y_axis.scale(@det.sin(zero))
  let y = axis.cross(x)
  let up = if out { 1.0 } else { -1.0 }
  let mut u_low = 1.0
  let mut u_high = 0.0
  let made : Array[DUse] = []
  for k, q in loop_ {
    let e = at(self.edges, q.edge)
    let (t0, t1) = e.interval
    let curve = e.nurbs.unwrap_or(e.curve)
    let list = at(turns, k)
    let turn = (s : Double) => {
      let (p, _) = curve_at(curve, t0 + (t1 - t0) * s)
      let a = angle(p)
      let near = at(
        list,
        fmin(fmax((s * many.to_double()).round(), 0.0), many.to_double()).to_int(),
      )
      (a + ((near - a) / (2.0 * PI)).round() * 2.0 * PI - zero, p)
    }
    // where it passes from one quarter to the next
    let breaks : Array[Double] = []
    for i in 0..<many {
      let quarter = (t : Double) => (t / (0.5 * PI)).floor()
      let (a, b) = (at(list, i) - zero, at(list, i + 1) - zero)
      if quarter(a) != quarter(b) {
        let bound = fmax(quarter(a), quarter(b)) * 0.5 * PI
        let mut c = i.to_double() / many.to_double()
        let mut d = (i + 1).to_double() / many.to_double()
        for _ in 0..<60 {
          let m = 0.5 * (c + d)
          if (turn(m).0 < bound) == (a < bound) {
            c = m
          } else {
            d = m
          }
        }
        let s = 0.5 * (c + d)
        if s > 1.0e-9 && s < 1.0 - 1.0e-9 {
          breaks.push(s)
        }
      }
    }
    // and where the edge's own pieces meet
    let joints = match curve {
      Spline(knots~, ..) | RationalSpline(knots~, ..) => distinct(knots)
      _ => []
    }
    for k in joints {
      let s = (k - t0) / (t1 - t0)
      if s > 1.0e-6 &&
        s < 1.0 - 1.0e-6 &&
        breaks.iter().all(b => (b - s).abs() > 1.0e-6) {
        breaks.push(s)
      }
    }
    breaks.sort()
    let (knots, points) = fitted(
      s => {
        let (t, p) = turn(s)
        v3(quarters_at(t), up * (p - frame.origin).dot(axis), 0.0)
      },
      breaks~,
    )
    for p in points {
      u_low = fmin(u_low, p.x)
      u_high = fmax(u_high, p.x)
    }
    made.push({
      ..q,
      pcurve: Spline(
        knots=knots.map(s => t0 + (t1 - t0) * s),
        points=points.map(p => v2(p.x, p.y)),
      ),
    })
  }
  guard u_low > 0.0 && u_high < 1.0 else { return None }
  let (v0, v1) = if out { (low, high) } else { (-high, -low) }
  let (_, (w0, w1)) = around([made])
  let (v0, v1) = (fmin(v0, w0), fmax(v1, w1))
  let (knots, net) = clipped_net(
    quarter_knots(1.0),
    circle_net(@values.vec3_zero, x, y, 1.0),
    u_low,
    u_high,
  )
  let rows = net.map(h => {
    [v0, v1].map(v => {
      let up = up * v
      let wide = radius + slope * up
      let o = frame.origin + axis.scale(up)
      (
        {
          x: h.x * wide + o.x * h.w,
          y: h.y * wide + o.y * h.w,
          z: h.z * wide + o.z * h.w,
          w: h.w,
        } : @geom.HPoint)
    })
  })
  let faces = self.faces.copy()
  faces[first] = {
    ..f,
    surface: Cone(
      frame={ origin: frame.origin, x_axis: x, y_axis: y, },
      radius_at_origin=radius,
      half_angle~,
    ),
    nurbs: Some(
      RationalSpline(u_knots=knots, v_knots=[v0, v0, v1, v1], homogeneous=rows),
    ),
    domain: ((u_low, u_high), (v0, v1)),
    loops: [made],
  }
  faces.remove(other) |> ignore
  Some({ ..self, faces, })
}

///|
/// `one_cone_anew` with its quarters turned to where they don't end close by an edge's own.
fn Draft::one_cone_turned(
  self : Draft,
  first : Int32,
  other : Int32,
) -> Draft? raise DressError {
  let mut last : DressError? = None
  for aside in [0.0, 0.1, -0.1, 0.2, -0.2, 0.3, -0.3] {
    return self.one_cone_anew(first, other, aside~) catch {
      NotCovered(_) as e => {
        last = Some(e)
        continue
      }
      e => raise e
    }
  }
  guard last is Some(e) else { return None }
  raise e
}

///|
/// The body with the faces of one name that lie on one cone made one, and its faces' names.
fn with_whole_cones(
  body : @brep.Brep,
  names : Array[FaceFrom],
) -> (@brep.Brep, Array[FaceFrom]) raise DressError {
  let mut draft = Draft::of(body)
  let (before, _) = draft.measure()
  let mut changed = false
  let mut again = true
  while again {
    again = false
    for i in 0..<draft.edges.length() {
      guard draft.both_faces(i) is Some((a, b)) &&
        at(draft.faces, a).from is Operand(x) &&
        at(draft.faces, b).from is Operand(y) &&
        at(names, x) == at(names, y) &&
        at(draft.faces, a).surface is Cone(..) &&
        at(draft.faces, b).surface is Cone(..) else {
        continue
      }
      let (first, other) = if x < y { (a, b) } else { (b, a) }
      let next = match draft.one_cone(first, other) {
        Some(next) => Some(next)
        None => draft.one_cone_turned(first, other)
      }
      if next is Some(next) {
        draft = next
        changed = true
        again = true
        break
      }
    }
  }
  guard changed else { return (body, names) }
  let made = draft.checked(v => (v - before).abs() <= 1.0e-9 * before)
  let now = made.faces.map(f => {
    guard f is Operand(i) else { raise Broken("a face of no origin") }
    at(names, i)
  })
  (made.body, now)
}

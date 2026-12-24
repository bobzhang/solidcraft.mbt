// The constructive seed on lines, arcs and tangency: a filleted rectangle, a slot,
// a tangent line–arc–line chain (also at axis-aligned line angles), a bolt circle,
// a mirrored point, collinear lines, points at a distance from a line, equal lines
// and points on an arc of unknown radius, under scaled dimension edits. Every arc
// must keep its side of its lines and its sweep, every line its direction, every
// point its side of its lines. Ported from
// `crates/sketch/src/construct_rounds_tests.rs` without its ignored measurement.

///|
/// What an edit must keep.
priv enum Holds {
  /// The first point stays on its side of the line through the other two.
  OnSide(Int32, Int32, Int32)
  /// The line from the first point to the second points within a quarter turn of a
  /// direction (where the edit turns it).
  Toward(Int32, Int32, @values.Vec2)
  /// The first point stays ahead of or behind the second along the line from there
  /// to the third.
  Ahead(Int32, Int32, Int32)
  /// The counter-clockwise sweep of an arc stays in a range (radians).
  Sweeps(Int32, Double, Double)
  /// A point ends at a place.
  EndsAt(Int32, @values.Vec2)
}

///|
/// A family member: the solved sketch, the dimension edits (constraint index, new
/// value) and what they must keep.
priv struct Member {
  sk : Sketch
  edits : Array[(Int32, Double)]
  checks : Array[Holds]
}

///|
fn arc_sweep(sk : Sketch, curve : Int32) -> Double {
  guard sk.curves[curve].kind is Arc(c~, a~, b~) else {
    return @double.not_a_number
  }
  let c = sk.points[c].pos
  rem_euclid(
    (sk.points[b].pos - c).angle() - (sk.points[a].pos - c).angle(),
    TAU,
  )
}

///|
/// Does `sk` keep every check (sides as in `before`)?
fn keeps_all(sk : Sketch, checks : Array[Holds], before : Sketch) -> Bool {
  fn p(i : Int32) {
    sk.points[i].pos
  }

  checks.all(c => {
    match c {
      OnSide(x, a, b) => {
        fn side(s : Sketch) {
          orientation_of(s.points[a].pos, s.points[b].pos, s.points[x].pos)
        }

        side(sk) == side(before)
      }
      Toward(a, b, d) => (p(b) - p(a)).dot(d) > 0.0
      Ahead(x, a, b) => {
        fn along(s : Sketch) {
          let from = s.points[a].pos
          sign_of((s.points[b].pos - from).dot(s.points[x].pos - from))
        }

        along(sk) == along(before)
      }
      Sweeps(curve, lo, hi) => {
        let sweep = arc_sweep(sk, curve)
        sweep >= lo && sweep < hi
      }
      EndsAt(x, at) => p(x).dist(at) < 1.0e-6
    }
  })
}

///|
/// The member's sketch with its edits applied.
fn edited(m : Member) -> Sketch {
  let sk = m.sk.copy()
  for e in m.edits {
    sk.constraints[e.0].set_value(e.1)
  }
  sk
}

///|
/// Apply the edits and solve; (failed, a check broke).
fn run_edits(m : Member) -> (Bool, Bool) {
  let sk = edited(m)
  if !sk.solve().ok() {
    return (true, false)
  }
  (false, !keeps_all(sk, m.checks, m.sk))
}

///|
fn random_point(rnd : Lcg, size : Double) -> @values.Vec2 {
  let x = rnd.range(-size, size)
  v(x, rnd.range(-size, size))
}

///|
fn clamped(x : Double, lo : Double, hi : Double) -> Double {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
/// A rounded rectangle, counter-clockwise: bottom, right, top and left lines
/// between quarter arcs at the corners, every line tangent to both its arcs. The
/// bottom line's start is fixed; lengths of the bottom and left lines and the four
/// radii are dimensions, scaled by `lo..hi`. Only edits where the top and right
/// lines keep a length are kept.
fn filleted_rectangle(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let o = random_point(rnd, 50.0)
  let w = rnd.range(60.0, 100.0)
  let h = rnd.range(40.0, 70.0)
  let r = Array::makei(4, _ => rnd.range(4.0, 12.0)) // BR, TR, TL, BL
  let sk = Sketch::new()
  fn at(x : Double, y : Double) {
    o + v(x, y)
  }

  let bottom = sk.add_line(at(r[3], 0.0), at(w - r[0], 0.0))
  let right = sk.add_line(at(w, r[0]), at(w, h - r[1]))
  let top = sk.add_line(at(w - r[1], h), at(r[2], h))
  let left = sk.add_line(at(0.0, h - r[2]), at(0.0, r[3]))
  let (b0, b1) = ends_of(sk, bottom)
  let (r0, r1) = ends_of(sk, right)
  let (t0, t1) = ends_of(sk, top)
  let (l0, l1) = ends_of(sk, left)
  let corners = [
    (at(w - r[0], r[0]), b1, r0, bottom, right),
    (at(w - r[1], h - r[1]), r1, t0, right, top),
    (at(r[2], h - r[2]), t1, l0, top, left),
    (at(r[3], r[3]), l1, b0, left, bottom),
  ]
  let checks = []
  let radius = []
  for k, corner in corners {
    let (c, a, b, la, lb) = corner
    let arc = sk.add_arc(c, sk.points[a].pos, sk.points[b].pos, a~, b~)
    let centre = centre_of(sk, arc)
    hold_all(sk, [Tangent(a=la, b=arc), Tangent(a=lb, b=arc)])
    radius.push(hold(sk, Radius(c=arc, value=r[k])))
    for l in [la, lb] {
      let (a, b) = ends_of(sk, l)
      checks.push(OnSide(centre, a, b))
    }
    checks.push(Sweeps(arc, 0.0, PI))
  }
  for l in [bottom, right, top, left] {
    let (a, b) = ends_of(sk, l)
    checks.push(Toward(a, b, sk.points[b].pos - sk.points[a].pos))
  }
  hold_all(sk, [
    Fix(p=b0),
    Horizontal(l=bottom),
    Horizontal(l=top),
    Vertical(l=left),
    Vertical(l=right),
  ])
  let lb = w - r[3] - r[0]
  let ll = h - r[2] - r[3]
  let len_b = hold(sk, Length(l=bottom, value=lb))
  let len_l = hold(sk, Length(l=left, value=ll))
  let r2 = r.map(r => r * rnd.range(lo, hi))
  let lb2 = lb * rnd.range(lo, hi)
  let ll2 = ll * rnd.range(lo, hi)
  // Width and height after the edit; the top and right lines must keep a length.
  let w2 = lb2 + r2[3] + r2[0]
  let h2 = ll2 + r2[2] + r2[3]
  if w2 - r2[1] - r2[2] < 2.0 || h2 - r2[0] - r2[1] < 2.0 {
    return None
  }
  let edits = radius.mapi((k, i) => (i, r2[k]))
  edits.append([(len_b, lb2), (len_l, ll2)])
  Some({ sk, edits, checks, })
}

///|
/// A slot at an angle: two semicircular caps of equal radius joined by two lines
/// tangent to both, the bottom line at a line angle and the top one parallel to
/// it, cap A's centre fixed. The angle turns by up to ±145°, the radius and the cap
/// distance (centre distance, or the overall length) scale by `lo..hi`.
fn slot(rnd : Lcg, lo : Double, hi : Double, overall : Bool) -> Member? raise {
  let th = rnd.range(-3.1, 3.1)
  let len = rnd.range(30.0, 60.0)
  let r = rnd.range(5.0, 13.0)
  let u = from_angle(th)
  let side = u.perp().scale(r)
  let sk = Sketch::new()
  let ca = random_point(rnd, 40.0)
  let cb = ca + u.scale(len)
  let bottom = sk.add_line(ca - side, cb - side)
  let top = sk.add_line(cb + side, ca + side)
  let (ba, bb) = ends_of(sk, bottom)
  let (tb, ta) = ends_of(sk, top)
  let arc_b = sk.add_arc(cb, cb - side, cb + side, a=bb, b=tb)
  let arc_a = sk.add_arc(ca, ca + side, ca - side, a=ta, b=ba)
  let (pa, pb) = (centre_of(sk, arc_a), centre_of(sk, arc_b))
  hold(sk, Fix(p=pa)) |> ignore
  let angle = hold(sk, LineAngle(l=bottom, value=th))
  hold_all(sk, [
    Parallel(a=top, b=bottom),
    Tangent(a=bottom, b=arc_a),
    Tangent(a=bottom, b=arc_b),
    Tangent(a=top, b=arc_a),
    Tangent(a=top, b=arc_b),
  ])
  let radius = hold(sk, Radius(c=arc_a, value=r))
  hold(sk, Equal(a=arc_a, b=arc_b)) |> ignore
  let length = hold(
    sk,
    if overall {
      SlotOverallLength(a=arc_a, b=arc_b, value=len + 2.0 * r)
    } else {
      Distance(p=pa, q=pb, value=len)
    },
  )
  let r2 = r * rnd.range(lo, hi)
  let len2 = len * rnd.range(lo, hi)
  let th2 = th + rnd.range(-2.5, 2.5)
  let half = PI / 2.0
  let checks = [
    OnSide(pa, ba, bb),
    OnSide(pb, ba, bb),
    OnSide(pa, tb, ta),
    OnSide(pb, tb, ta),
    Sweeps(arc_a, half, 3.0 * half),
    Sweeps(arc_b, half, 3.0 * half),
    Toward(pa, pb, from_angle(th2)),
  ]
  let edits = [
    (angle, th2),
    (radius, r2),
    (length, if overall { len2 + 2.0 * r2 } else { len2 }),
  ]
  Some({ sk, edits, checks, })
}

///|
/// Line – arc – line, tangent at shared ends: L1 from a fixed point at a line angle
/// with a length, the arc turning left or right by β with a radius, L2 at β from L1
/// with a length. Lengths and radius scale by `lo..hi`, the line angle turns by up
/// to ±115°, β scales within 15°–165°.
fn tangent_chain(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let alpha = rnd.range(-3.1, 3.1)
  let alpha2 = alpha + rnd.range(-2.0, 2.0)
  Some(chain_at(rnd, lo, hi, alpha, alpha2))
}

///|
/// `tangent_chain` with L1 along an axis, turned to another axis (a quarter or half
/// turn either way).
fn axis_chain(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let quarter = PI / 2.0
  let alpha = quarter * (rnd.next() * 4.0).floor() - PI
  let turn = [-2.0, -1.0, 1.0, 2.0][(rnd.next() * 4.0).to_int() % 4]
  Some(chain_at(rnd, lo, hi, alpha, alpha + quarter * turn))
}

///|
/// The chain of `tangent_chain` with L1 at `alpha`, edited to `alpha2`.
fn chain_at(
  rnd : Lcg,
  lo : Double,
  hi : Double,
  alpha : Double,
  alpha2 : Double,
) -> Member raise {
  let a = rnd.range(20.0, 40.0)
  let b = rnd.range(20.0, 40.0)
  let r = rnd.range(5.0, 15.0)
  let beta = rnd.range(deg(30.0), deg(150.0))
  let turn = rnd.sign()
  let p0 = random_point(rnd, 30.0)
  let u1 = from_angle(alpha)
  let u2 = from_angle(alpha + turn * beta)
  let e1 = p0 + u1.scale(a)
  let c = e1 + u1.perp().scale(turn * r)
  let e2 = c - u2.perp().scale(turn * r)
  let p3 = e2 + u2.scale(b)
  let sk = Sketch::new()
  let l1 = sk.add_line(p0, e1)
  let (i0, i1) = ends_of(sk, l1)
  let l2 = sk.add_line(e2, p3)
  let (i2, i3) = ends_of(sk, l2)
  let arc = if turn > 0.0 {
    sk.add_arc(c, e1, e2, a=i1, b=i2)
  } else {
    sk.add_arc(c, e2, e1, a=i2, b=i1)
  }
  let ic = centre_of(sk, arc)
  hold(sk, Fix(p=i0)) |> ignore
  let angle = hold(sk, LineAngle(l=l1, value=alpha))
  let len1 = hold(sk, Length(l=l1, value=a))
  let bend = hold(sk, Angle(a=l1, b=l2, value=turn * beta, flip=false))
  let len2 = hold(sk, Length(l=l2, value=b))
  let radius = hold(sk, Radius(c=arc, value=r))
  hold_all(sk, [Tangent(a=l1, b=arc), Tangent(a=l2, b=arc)])
  let beta2 = clamped(beta * rnd.range(lo, hi), deg(15.0), deg(165.0))
  let a2 = a * rnd.range(lo, hi)
  let b2 = b * rnd.range(lo, hi)
  let r2 = r * rnd.range(lo, hi)
  {
    sk,
    edits: [
      (len1, a2),
      (len2, b2),
      (radius, r2),
      (bend, turn * beta2),
      (angle, alpha2),
    ],
    checks: [
      OnSide(ic, i0, i1),
      OnSide(ic, i2, i3),
      Sweeps(arc, 0.0, PI),
      Toward(i0, i1, from_angle(alpha2)),
      Toward(i2, i3, from_angle(alpha2 + turn * beta2)),
    ],
  }
}

///|
/// Bolt circle: `k` points on a circle (diameter dimension, centre fixed), each on
/// a line from the centre; the first line at a line angle, each next at 360°/k from
/// the one before. The diameter scales by `lo..hi`, the first angle turns by up to
/// ±170°; every point must end where the dimensions put it.
fn bolt_circle(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let k = 3 + (rnd.next() * 6.0).to_int()
  let r = rnd.range(15.0, 40.0)
  let phi = rnd.range(-3.1, 3.1)
  let step = TAU / k.to_double()
  let sk = Sketch::new()
  let c = random_point(rnd, 30.0)
  let centre = sk.add_point(c)
  let circle = sk.add_circle(c, r, c=centre)
  hold(sk, Fix(p=centre)) |> ignore
  let diameter = hold(sk, Diameter(c=circle, value=2.0 * r))
  let lines = []
  let holes = []
  for i in 0..<k {
    let h = sk.add_point(c + from_angle(phi + i.to_double() * step).scale(r))
    lines.push(sk.add_line_pts(centre, h))
    holes.push(h)
    hold(sk, PointOnCurve(p=h, c=circle)) |> ignore
  }
  let angle = hold(sk, LineAngle(l=lines[0], value=phi))
  for i in 1..<k {
    hold(sk, Angle(a=lines[i - 1], b=lines[i], value=step, flip=false))
    |> ignore
  }
  let r2 = r * rnd.range(lo, hi)
  let phi2 = phi + rnd.range(-3.0, 3.0)
  let checks = holes.mapi((i, h) => {
    EndsAt(h, c + from_angle(phi2 + i.to_double() * step).scale(r2))
  })
  Some({ sk, edits: [(diameter, 2.0 * r2), (angle, phi2)], checks, })
}

///|
/// A point mirrored across a line: the line from a fixed point at a line angle with
/// a length, `p` at two distances from its ends (one side), `q` its mirror image.
/// The angle turns by up to ±115°, the dimensions scale by `lo..hi` (only edits
/// where the triangle still exists).
fn mirrored_point(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let theta = rnd.range(-3.1, 3.1)
  let len = rnd.range(30.0, 60.0)
  let u = from_angle(theta)
  let a = random_point(rnd, 30.0)
  let t = rnd.range(0.2, 0.8) * len
  let h = rnd.range(5.0, 20.0)
  let h = h * rnd.sign()
  let p = a + u.scale(t) + u.perp().scale(h)
  let q = a + u.scale(t) - u.perp().scale(h)
  let end = a + u.scale(len)
  let sk = Sketch::new()
  let axis = sk.add_line(a, end)
  let (ia, ib) = ends_of(sk, axis)
  let ip = sk.add_point(p)
  let iq = sk.add_point(q)
  hold(sk, Fix(p=ia)) |> ignore
  let angle = hold(sk, LineAngle(l=axis, value=theta))
  let length = hold(sk, Length(l=axis, value=len))
  let (d1, d2) = (p.dist(a), p.dist(end))
  let k1 = hold(sk, Distance(p=ia, q=ip, value=d1))
  let k2 = hold(sk, Distance(p=ib, q=ip, value=d2))
  hold(sk, Symmetric(p=ip, q=iq, l=axis)) |> ignore
  let theta2 = theta + rnd.range(-2.0, 2.0)
  let len2 = len * rnd.range(lo, hi)
  let e1 = d1 * rnd.range(lo, hi)
  let e2 = d2 * rnd.range(lo, hi)
  if e1 + e2 < len2 * 1.02 || (e1 - e2).abs() > len2 * 0.98 {
    return None
  }
  Some({
    sk,
    edits: [(angle, theta2), (length, len2), (k1, e1), (k2, e2)],
    checks: [
      OnSide(ip, ia, ib),
      OnSide(iq, ia, ib),
      Toward(ia, ib, from_angle(theta2)),
    ],
  })
}

///|
/// Two collinear lines: L1 from a fixed point at a line angle with a length, L2
/// collinear with it, its start a distance past L1's end, with a length. The angle
/// turns by up to ±115°, the dimensions scale by `lo..hi`; both lines and the gap
/// keep their direction.
fn collinear_lines(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let theta = rnd.range(-3.1, 3.1)
  let a = rnd.range(20.0, 40.0)
  let g = rnd.range(5.0, 30.0)
  let b = rnd.range(20.0, 40.0)
  let u = from_angle(theta)
  let o = random_point(rnd, 30.0)
  let sk = Sketch::new()
  let l1 = sk.add_line(o, o + u.scale(a))
  let l2 = sk.add_line(o + u.scale(a + g), o + u.scale(a + g + b))
  let (i0, i1) = ends_of(sk, l1)
  let (i2, i3) = ends_of(sk, l2)
  hold(sk, Fix(p=i0)) |> ignore
  let angle = hold(sk, LineAngle(l=l1, value=theta))
  let len1 = hold(sk, Length(l=l1, value=a))
  hold(sk, Collinear(a=l1, b=l2)) |> ignore
  let gap = hold(sk, Distance(p=i1, q=i2, value=g))
  let len2 = hold(sk, Length(l=l2, value=b))
  let theta2 = theta + rnd.range(-2.0, 2.0)
  let u2 = from_angle(theta2)
  let a2 = a * rnd.range(lo, hi)
  let g2 = g * rnd.range(lo, hi)
  let b2 = b * rnd.range(lo, hi)
  Some({
    sk,
    edits: [(angle, theta2), (len1, a2), (gap, g2), (len2, b2)],
    checks: [Toward(i0, i1, u2), Toward(i1, i2, u2), Toward(i2, i3, u2)],
  })
}

///|
/// Points at a distance from a line: the line from a fixed point at a line angle
/// with a length; `p` at a distance from it (left) and from its start, `r` at half a
/// linear diameter from it (right) and at a distance from its end. The angle turns
/// by up to ±115°, the dimensions scale by `lo..hi` (only edits where both points
/// still exist).
fn line_distance(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let theta = rnd.range(-3.1, 3.1)
  let len = rnd.range(30.0, 60.0)
  let u = from_angle(theta)
  let o = random_point(rnd, 30.0)
  let n = u.perp()
  let h1 = rnd.range(5.0, 20.0)
  let h2 = rnd.range(5.0, 20.0)
  let p = o + u.scale(rnd.range(5.0, 25.0)) + n.scale(h1)
  let r = o + u.scale(len - rnd.range(5.0, 25.0)) - n.scale(h2)
  let sk = Sketch::new()
  let l = sk.add_line(o, o + u.scale(len))
  let (ia, ib) = ends_of(sk, l)
  let ip = sk.add_point(p)
  let ir = sk.add_point(r)
  hold(sk, Fix(p=ia)) |> ignore
  let angle = hold(sk, LineAngle(l~, value=theta))
  let length = hold(sk, Length(l~, value=len))
  let kh1 = hold(sk, PointLineDistance(p=ip, l~, value=h1))
  let (d1, d2) = (p.dist(o), r.dist(o + u.scale(len)))
  let kd1 = hold(sk, Distance(p=ia, q=ip, value=d1))
  let kh2 = hold(sk, LinearDiameter(p=ir, l~, value=2.0 * h2))
  let kd2 = hold(sk, Distance(p=ib, q=ir, value=d2))
  let theta2 = theta + rnd.range(-2.0, 2.0)
  let len2 = len * rnd.range(lo, hi)
  let g1 = h1 * rnd.range(lo, hi)
  let e1 = d1 * rnd.range(lo, hi)
  let g2 = h2 * rnd.range(lo, hi)
  let e2 = d2 * rnd.range(lo, hi)
  if e1 < g1 * 1.1 || e2 < g2 * 1.1 {
    return None
  }
  Some({
    sk,
    edits: [
      (angle, theta2),
      (length, len2),
      (kh1, g1),
      (kd1, e1),
      (kh2, 2.0 * g2),
      (kd2, e2),
    ],
    checks: [
      OnSide(ip, ia, ib),
      OnSide(ir, ia, ib),
      Ahead(ip, ia, ib),
      Ahead(ir, ib, ia),
      Toward(ia, ib, from_angle(theta2)),
    ],
  })
}

///|
/// Equal lines: L1 from a fixed point at a line angle, its end at a distance (no
/// length dimension), L2 from L1's end at an angle β from it and equal to it. The
/// angle turns by up to ±115°, the distance scales by `lo..hi`, β within 15°–165°
/// either way.
fn equal_lines(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let theta = rnd.range(-3.1, 3.1)
  let a = rnd.range(20.0, 40.0)
  let beta = rnd.range(deg(30.0), deg(150.0))
  let beta = beta * rnd.sign()
  let o = random_point(rnd, 30.0)
  let b = o + from_angle(theta).scale(a)
  let sk = Sketch::new()
  let l1 = sk.add_line(o, b)
  let (i0, i1) = ends_of(sk, l1)
  let l2 = sk.add_line(b, b + from_angle(theta + beta).scale(a), a=i1)
  let (_, i2) = ends_of(sk, l2)
  hold(sk, Fix(p=i0)) |> ignore
  let angle = hold(sk, LineAngle(l=l1, value=theta))
  let dist = hold(sk, Distance(p=i0, q=i1, value=a))
  let bend = hold(sk, Angle(a=l1, b=l2, value=beta, flip=false))
  hold(sk, Equal(a=l1, b=l2)) |> ignore
  let theta2 = theta + rnd.range(-2.0, 2.0)
  let beta2 = sign_of(beta) *
    clamped(beta.abs() * rnd.range(lo, hi), deg(15.0), deg(165.0))
  Some({
    sk,
    edits: [(angle, theta2), (dist, a * rnd.range(lo, hi)), (bend, beta2)],
    checks: [
      Toward(i0, i1, from_angle(theta2)),
      Toward(i1, i2, from_angle(theta2 + beta2)),
      OnSide(i2, i0, i1),
    ],
  })
}

///|
/// Points on an arc of unknown radius: the arc's centre fixed, its start on a line
/// from the centre at a line angle and a distance (no radius dimension), its end and
/// a point on it on lines from the centre at angles σ and τ from the first. The
/// angle turns by up to ±115°, the distance scales by `lo..hi`, σ within 20°–170° (τ
/// keeps its share of σ).
fn points_on_arc(rnd : Lcg, lo : Double, hi : Double) -> Member? raise {
  let phi = rnd.range(-3.1, 3.1)
  let r = rnd.range(15.0, 40.0)
  let sigma = rnd.range(deg(40.0), deg(150.0))
  let share = rnd.range(0.2, 0.8)
  let o = random_point(rnd, 30.0)
  fn at(a : Double) {
    o + from_angle(a).scale(r)
  }

  let sk = Sketch::new()
  let arc = sk.add_arc(o, at(phi), at(phi + sigma))
  let c = centre_of(sk, arc)
  let (s0, e0) = ends_of(sk, arc)
  let p = sk.add_point(at(phi + share * sigma))
  let ls = sk.add_line_pts(c, s0)
  let le = sk.add_line_pts(c, e0)
  let lp = sk.add_line_pts(c, p)
  hold(sk, Fix(p=c)) |> ignore
  let angle = hold(sk, LineAngle(l=ls, value=phi))
  let dist = hold(sk, Distance(p=c, q=s0, value=r))
  let ke = hold(sk, Angle(a=ls, b=le, value=sigma, flip=false))
  let kp = hold(sk, Angle(a=ls, b=lp, value=share * sigma, flip=false))
  hold(sk, PointOnCurve(p~, c=arc)) |> ignore
  let phi2 = phi + rnd.range(-2.0, 2.0)
  let sigma2 = clamped(sigma * rnd.range(lo, hi), deg(20.0), deg(170.0))
  Some({
    sk,
    edits: [
      (angle, phi2),
      (dist, r * rnd.range(lo, hi)),
      (ke, sigma2),
      (kp, share * sigma2),
    ],
    checks: [
      Sweeps(arc, 0.0, PI),
      Toward(c, e0, from_angle(phi2 + sigma2)),
      Toward(c, p, from_angle(phi2 + share * sigma2)),
    ],
  })
}

///|
let families : Array[(String, (Lcg, Double, Double) -> Member? raise)] = [
  ("filleted rectangle", filleted_rectangle),
  ("slot (centre distance)", (r, lo, hi) => slot(r, lo, hi, false)),
  ("slot (overall length)", (r, lo, hi) => slot(r, lo, hi, true)),
  ("tangent chain", tangent_chain),
  ("axis-aligned chain", axis_chain),
  ("bolt circle", bolt_circle),
  ("mirrored point", mirrored_point),
  ("collinear lines", collinear_lines),
  ("distance from a line", line_distance),
  ("equal lines", equal_lines),
  ("points on an arc", points_on_arc),
]

///|
/// `n` feasible members of `family` at scales `lo..hi`; fails the test when the
/// family yields fewer than one in fifty.
fn sample_members(
  rnd : Lcg,
  family : (Lcg, Double, Double) -> Member? raise,
  lo : Double,
  hi : Double,
  n : Int32,
) -> Array[Member] raise {
  let out = []
  for _ in 0..<(n * 50) {
    if out.length() == n {
      break
    }
    if family(rnd, lo, hi) is Some(m) {
      out.push(m)
    }
  }
  assert_eq(out.length(), n, msg="too few feasible members at \{lo}–\{hi}×")
  out
}

///|
test "rounds and tangents keep their sides on dimension edits" {
  for entry in families {
    let (name, family) = entry
    for scale in [(0.8, 1.25), (0.5, 2.0), (0.3, 3.0)] {
      let rnd : Lcg = { state: 7UL, }
      let mut failed = 0
      let mut broke = 0
      for m in sample_members(rnd, family, scale.0, scale.1, 200) {
        let (f, b) = run_edits(m)
        if f {
          failed += 1
        }
        if b {
          broke += 1
        }
      }
      assert_eq(
        (failed, broke),
        (0, 0),
        msg="\{name} \{scale.0}–\{scale.1}×",
      )
    }
  }
}

///|
/// The solved members of every family are left exactly where they are.
test "solved members stay put" {
  let rnd : Lcg = { state: 3UL, }
  for entry in families {
    let (name, family) = entry
    for m in sample_members(rnd, family, 1.0, 1.0, 10) {
      let sk = m.sk.copy()
      let rep = solve_both(sk)
      assert_true(rep.ok() && rep.dof == 0, msg="\{name}: \{show(rep)}")
      for i, p in sk.points {
        assert_true(p.pos.dist(m.sk.points[i].pos) < 1.0e-7, msg=name)
      }
    }
  }
}

///|
/// The seed only moves the start: with it and without, the edits give the same
/// status, degrees of freedom and determined flags.
test "seed differential on every family" {
  let rnd : Lcg = { state: 5UL, }
  for entry in families {
    for m in sample_members(rnd, entry.1, 0.5, 2.0, 15) {
      solve_both(edited(m)) |> ignore
    }
  }
}

///|
/// Every point of every family is placed by the seed (not left to the numerical
/// solve), so edits solve in few iterations.
test "every point of every family is constructed" {
  let rnd : Lcg = { state: 9UL, }
  for entry in families {
    for m in sample_members(rnd, entry.1, 0.5, 2.0, 10) {
      let sk = edited(m)
      let s = seed_of(sk)
      for c in sk.curves {
        for p in c.kind.point_ids() {
          assert_true(
            s.placed_by[p] is Some(how) && how.anchors(),
            msg="\{entry.0}: point \{p} not placed: \{show(s)}",
          )
        }
      }
    }
  }
}

///|
test "seed on lines and rounds is independent of constraint order" {
  let rnd : Lcg = { state: 13UL, }
  for entry in families {
    let m = sample_members(rnd, entry.1, 0.5, 2.0, 1)[0]
    assert_order_does_not_matter(edited(m), entry.0)
  }
}

///|
/// The canonical bracket with the third dimension on a point the rigid triangle
/// carries through a constraint the decomposition reads from the shared loci: the
/// midpoint of P R, or the centre of a circle tangent to P R at a known distance
/// from Q. No propagation order reaches P, Q, R; the decomposition grows the
/// triangle by that point and places all four.
test "decomposition grows clusters through lines and tangency" {
  let truth = bracket_truth
  for tangent in [false, true] {
    let sk = Sketch::new()
    let ids = add_points(
      sk,
      truth.mapi((i, t) => {
        if i < 2 {
          t
        } else {
          t + v(0.7 * i.to_double(), -0.4 * i.to_double())
        }
      }),
    )
    let (o1, o2, p, q) = (ids[0], ids[1], ids[2], ids[3])
    let r = ids[4]
    hold_all(sk, [Fix(p=o1), Fix(p=o2)])
    let pr = sk.add_line_pts(p, r)
    hold_all(sk, [
      Distance(p~, q~, value=truth[2].dist(truth[3])),
      Distance(p=q, q=r, value=truth[3].dist(truth[4])),
      Distance(p=o1, q=p, value=truth[0].dist(truth[2])),
      Distance(p=o1, q=r, value=truth[0].dist(truth[4])),
      Distance(p~, q=r, value=truth[2].dist(truth[4])),
    ])
    let m = if tangent {
      // Circle of radius 6 tangent to P R on Q's side, 25 from Q.
      let (a, b) = (truth[2], truth[4])
      guard (b - a).normalized() is Some(d) else { fail("no direction") }
      let n = d.perp().scale(sign_of(d.cross(truth[3] - a)))
      let foot = a + d.scale(6.0) + n.scale(6.0)
      // On the offset line, 25 from Q.
      let rel = foot - truth[3]
      let off = rel.cross(d)
      let at = foot + d.scale(-rel.dot(d) + (625.0 - off * off).sqrt())
      let circle = sk.add_circle(at + v(0.5, 0.3), 6.0)
      let c = centre_of(sk, circle)
      hold_all(sk, [
        Radius(c=circle, value=6.0),
        Tangent(a=pr, b=circle),
        Distance(p=q, q=c, value=25.0),
        Distance(p=o2, q=c, value=truth[1].dist(at)),
      ])
      c
    } else {
      let mid = (truth[2] + truth[4]).scale(0.5)
      let m = sk.add_point(mid + v(0.4, 0.2))
      hold_all(sk, [
        Midpoint(p=m, l=pr),
        Distance(p=o2, q=m, value=truth[1].dist(mid)),
      ])
      m
    }
    let out = seed_of(sk)
    for x in [p, q, r, m] {
      assert_eq(
        out.placed_by[x],
        Some(Clustered),
        msg="tangent \{tangent}, point \{x}",
      )
    }
    let rep = solve_both(sk)
    assert_true(
      rep.ok() && rep.dof == 0 && rep.iterations == 0,
      msg="tangent \{tangent}: \{show(rep)}",
    )
    for pair in [(p, 2), (q, 3), (r, 4)] {
      assert_true(sk.points[pair.0].pos.dist(truth[pair.1]) < 1.0e-9)
    }
  }
}

///|
/// A circle's radius known from a dimension is part of the seed: the circle's
/// radius starts there.
test "a dimensioned radius is seeded" {
  let rnd : Lcg = { state: 17UL, }
  guard bolt_circle(rnd, 2.0, 2.0) is Some(m) else { fail("infeasible") }
  let sk = edited(m)
  let s = seed_of(sk)
  guard sk.constraints[1].kind is Diameter(c~, value~) else {
    fail("no diameter")
  }
  assert_eq(s.radius[c], Some(value / 2.0))
}

///|
/// Hostile curve references and values in the constraints the seed reads neither
/// panic nor change the report.
test "hostile lines and rounds neither panic nor change the report" {
  let nan = @double.not_a_number
  let far = 2147483647
  let kinds : Array[ConstraintKind] = [
    Midpoint(p=1, l=999),
    Midpoint(p=far, l=0),
    Symmetric(p=1, q=2, l=far),
    Tangent(a=0, b=0),
    Tangent(a=2, b=77),
    Radius(c=2, value=nan),
    Radius(c=2, value=-3.0),
    Diameter(c=0, value=1.0e300),
    PointOnCurve(p=1, c=2),
    PointOnCurve(p=1, c=far),
    PointLineDistance(p=1, l=1, value=@double.infinity),
    LineAngle(l=0, value=nan),
    Angle(a=0, b=1, value=1.0e300, flip=true),
    Parallel(a=0, b=0),
    Perpendicular(a=0, b=2),
    Equal(a=0, b=2),
    Concentric(a=2, b=2),
    SlotOverallLength(a=2, b=2, value=5.0),
    LinearDiameter(p=3, l=0, value=-1.0),
    // Not in the original: an index here can be negative.
    Midpoint(p=-1, l=0),
    Midpoint(p=1, l=-1),
    Tangent(a=-1, b=2),
    PointOnCurve(p=-1, c=2),
    Symmetric(p=1, q=-1, l=0),
    Radius(c=-1, value=3.0),
  ]
  let cases : Array[(Sketch) -> Unit] = kinds.map(kind => {
    sk => hold_raw(sk, kind)
  })
  cases.push(sk => sk.points[2].pos = v(nan, 0.0))
  cases.push(sk => sk.points[3].pos = v(1.0e300, -1.0e300))
  for i, case in cases {
    let rnd : Lcg = { state: 21UL, }
    guard tangent_chain(rnd, 0.5, 2.0) is Some(m) else { fail("infeasible") }
    case(m.sk)
    let sk = edited(m)
    let s = seed_with(
      sk,
      given_points(sk),
      Some([v(nan, 0.0)]),
      false,
      points_on_curves(sk),
    )
    for p in s.pos {
      if p is Some(p) {
        assert_true(p.is_finite(), msg="case \{i}")
      }
    }
    for r in s.radius {
      if r is Some(r) {
        assert_true(@values.is_finite(r) && r > 0.0, msg="case \{i}")
      }
    }
    solve_both(m.sk) |> ignore
  }
}

///|
/// An axis-aligned line angle turned half a turn (0° → 180°) with a line at an
/// angle to it and a tangent arc: the explicit angle decides the direction, not the
/// reference's axis sign, so the seed builds the chain forward along the new angle
/// and nothing folds.
test "an axis aligned line angle turned half a turn is built along it" {
  let rnd : Lcg = { state: 31UL, }
  let m = chain_at(rnd, 1.0, 1.0, 0.0, PI)
  let sk = edited(m)
  let (i0, i1) = ends_of(sk, 0)
  let s = seed_of(sk)
  guard s.pos[i1] is Some(e1) else { fail("L1's end unplaced: \{show(s)}") }
  assert_true(
    e1.x - sk.points[i0].pos.x < 0.0,
    msg="L1 built along the reference's axis, not its angle",
  )
  assert_eq(run_edits(m), (false, false))
}

///|
/// Horizontal and vertical lines tied by a contradictory parallel (or a
/// perpendicular between two horizontal lines) are still read as horizontal and
/// vertical one by one: their rows and columns are seeded.
test "contradictory levels still read each line on its own" {
  for perpendicular in [false, true] {
    let sk = Sketch::new()
    let l1 = sk.add_line(v(0.0, 0.0), v(40.0, 0.5))
    let (a, b) = ends_of(sk, l1)
    let l2 = sk.add_line(
      v(0.0, 30.0),
      if perpendicular {
        v(30.0, 30.4)
      } else {
        v(0.3, 60.0)
      },
    )
    let (c, d) = ends_of(sk, l2)
    hold_all(sk, [
      Fix(p=a),
      Fix(p=c),
      Horizontal(l=l1),
      Length(l=l1, value=40.0),
      if perpendicular {
        Horizontal(l=l2)
      } else {
        Vertical(l=l2)
      },
      Length(l=l2, value=30.0),
      if perpendicular {
        Perpendicular(a=l1, b=l2)
      } else {
        Parallel(a=l1, b=l2)
      },
    ])
    let s = seed_of(sk)
    let want = if perpendicular { v(30.0, 30.0) } else { v(0.0, 60.0) }
    for pair in [(b, v(40.0, 0.0)), (d, want)] {
      assert_true(
        s.pos[pair.0] is Some(p) && p.dist(pair.1) < 1.0e-9,
        msg="perpendicular \{perpendicular}: \{show(s)}",
      )
    }
  }
}

///|
/// A dimensioned circle's radius is seeded also when nothing is given to build on.
test "a dimensioned radius is seeded with nothing given" {
  let sk = Sketch::new()
  let circle = sk.add_circle(v(10.0, 5.0), 10.0)
  hold(sk, Diameter(c=circle, value=30.0)) |> ignore
  let s = seed_with(sk, Array::make(sk.points.length(), false), None, true, [])
  assert_eq(s.radius[circle], Some(15.0))
}

///|
/// A line's end constrained onto a circle is the tangency's touch point only
/// through the solve's point-on-curve index: with it the circle's centre is placed
/// on the normal there, without it only a touching pair of loci is left.
test "the touch point comes from the point on curve index" {
  let end = v(40.0, 12.0)
  let sk = Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), end)
  let (a, b) = ends_of(sk, l)
  guard end.normalized() is Some(d) else { fail("no direction") }
  let circle = sk.add_circle(end + d.perp().scale(8.5), 8.0)
  let c = centre_of(sk, circle)
  hold_all(sk, [
    Fix(p=a),
    LineAngle(l~, value=@det.atan2(12.0, 40.0)),
    Length(l~, value=end.len()),
    Radius(c=circle, value=8.0),
    Tangent(a=l, b=circle),
    PointOnCurve(p=b, c=circle),
  ])
  let with_index = seed_of(sk)
  assert_true(
    with_index.placed_by[c] is Some(how) && how.anchors(),
    msg=show(with_index),
  )
  assert_true(
    with_index.pos[c] is Some(p) && p.dist(end + d.perp().scale(8.0)) < 1.0e-9,
    msg=show(with_index),
  )
  let without = seed_with(sk, given_points(sk), None, true, [])
  assert_false(
    without.placed_by[c] is Some(how) && how.anchors(),
    msg=show(without),
  )
}

///|
/// Many pair clusters each grown by one shared point: a fixed point on every line
/// from another fixed point to a point at a distance from it. Each cluster grows
/// the shared point and then merges with the ground, and every growth requeues the
/// clusters holding that point, so the steps outnumber any multiple of the starting
/// clusters: the merge loop is bounded by its work budget, not by a count of steps,
/// and places every point.
test "long growth chains are not starved" {
  let o = v(5.0, -3.0)
  let u = from_angle(0.4)
  let sk = Sketch::new()
  let p = sk.add_point(o)
  let z = sk.add_point(o + u.scale(12.0))
  hold_all(sk, [Fix(p~), Fix(p=z), Distance(p~, q=z, value=12.0)])
  let qs = []
  for j in 0..<40 {
    let d = 20.0 + 3.0 * j.to_double()
    let q = sk.add_point(o + u.scale(d) + v(0.5, -0.4))
    let l = sk.add_line_pts(p, q)
    hold_all(sk, [Distance(p~, q~, value=d), PointOnCurve(p=z, c=l)])
    qs.push(q)
  }
  let s = seed_of(sk)
  for j, q in qs {
    assert_eq(s.placed_by[q], Some(Clustered), msg="point \{j}")
    let want = o + u.scale(20.0 + 3.0 * j.to_double())
    assert_true(
      s.pos[q] is Some(at) && at.dist(want) < 1.0e-9,
      msg="point \{j}",
    )
  }
}

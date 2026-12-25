// Ported from solidcore-ops/src/eval_surface.rs: a face's own surface with its derivatives, in the
// parameters its trims are written in.

///|
/// The highest derivative taken: the fourth, for the continuity of the change of curvature.
const ORDER : Int32 = 4

///|
/// A surface of a record.
priv enum Surf {
  /// `o + u·x + v·y`.
  Flat(@values.Vec3, @values.Vec3, @values.Vec3)
  /// Turned about `z` by u, its outline over v.
  Turned(
    o~ : @values.Vec3,
    x~ : @values.Vec3,
    y~ : @values.Vec3,
    z~ : @values.Vec3,
    outline~ : Outline,
  )
  Net(Net)
}

///|
/// How far from the axis and how high a turned surface is over v.
priv enum Outline {
  /// The radius at height v is `at + v·slope`.
  Straight(at~ : Double, slope~ : Double)
  /// A circle of `radius`, its middle `out` of the axis, from the angle `from`.
  Round(out~ : Double, radius~ : Double, from~ : Double)
}

///|
/// A rational spline surface; the control at (i, j) is `rows[i][j]`, i along u.
priv struct Net {
  knots : (Array[Double], Array[Double])
  degree : (Int32, Int32)
  rows : Array[Array[@geom.HPoint]]
  /// Whether it meets itself, along u and along v.
  closed : (Bool, Bool)
}

///|
fn Surf::of(face : @brep.Face) -> Surf raise Refused {
  Surf::from(face.parameters())
}

///|
fn Surf::from(surface : @brep.Surface) -> Surf raise Refused {
  match surface {
    Plane(origin~, u_axis~, v_axis~) => Flat(origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      Flat(origin, u_point - origin, v_point - origin)
    Cylinder(frame~, radius~) => turned(frame, Straight(at=radius, slope=0.0))
    Cone(frame~, radius_at_origin~, half_angle~) =>
      turned(frame, Straight(at=radius_at_origin, slope=@det.tan(half_angle)))
    Sphere(frame~, radius~) => turned(frame, Round(out=0.0, radius~, from=0.0))
    Torus(frame~, major_radius~, minor_radius~, tube_start~) =>
      turned(
        frame,
        Round(out=major_radius, radius=minor_radius, from=tube_start),
      )
    Spline(u_knots~, v_knots~, points~) =>
      net(
        u_knots,
        v_knots,
        points.map(row => {
          row.map(p => ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint))
        }),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      net(u_knots, v_knots, homogeneous)
    _ => raise Refused("this kind of surface can't be measured yet")
  }
}

///|
fn turned(frame : @brep.Frame, outline : Outline) -> Surf {
  Turned(
    o=frame.origin,
    x=frame.x_axis,
    y=frame.y_axis,
    z=frame.x_axis.cross(frame.y_axis),
    outline~,
  )
}

///|
fn net(
  u_knots : Array[Double],
  v_knots : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> Surf raise Refused {
  let nu = rows.length()
  let nv = if nu > 0 { rows[0].length() } else { 0 }
  let degree = (u_knots.length() - nu - 1, v_knots.length() - nv - 1)
  let sound = (knots : Array[Double], n : Int32, p : Int32) => {
    p >= 1 &&
    p <= @nurbs.MAX_SPLINE_DEGREE &&
    n > p &&
    knots.iter().all(k => k.is_finite()) &&
    knots[p] < knots[n]
  }
  if !sound(u_knots, nu, degree.0) ||
    !sound(v_knots, nv, degree.1) ||
    rows.any(row => row.length() != nv || row.any(c => !(c.w > 0.0))) {
    raise Refused("the face's surface is not sound")
  }
  let mut size = 0.0
  let first = rows[0][0].xyz().scale(1.0 / rows[0][0].w)
  for row in rows {
    for c in row {
      size = size.fmax((c.xyz().scale(1.0 / c.w) - first).len())
    }
  }
  let same = (a : @geom.HPoint, b : @geom.HPoint) => {
    (a.xyz().scale(1.0 / a.w) - b.xyz().scale(1.0 / b.w)).len() <= 1.0e-9 * size
  }
  let clamped = (knots : Array[Double], n : Int32, p : Int32) => {
    knots[0] == knots[p] && knots[n] == knots[n + p]
  }
  let closed = (
    clamped(u_knots, nu, degree.0) &&
    Array::makei(nv, j => same(rows[0][j], rows[nu - 1][j])).iter().all(x => x),
    clamped(v_knots, nv, degree.1) &&
    rows.iter().all(row => same(row[0], row[nv - 1])),
  )
  Net({ knots: (u_knots, v_knots), degree, rows, closed, })
}

///|
fn choose(n : Int32, k : Int32) -> Double {
  let mut out = 1.0
  for i in 0..<k {
    out = out * (n - i).to_double() / (i + 1).to_double()
  }
  out
}

///|
/// The functions of a spline that are not nought at `t`, and their derivatives up to `order`,
/// with the number of the first.
fn functions(
  knots : Array[Double],
  degree : Int32,
  count : Int32,
  t : Double,
  order : Int32,
) -> (Int32, FixedArray[FixedArray[Double]])? {
  let t = t.fmax(knots[degree]).fmin(knots[count])
  let span = @nurbs.span_of(knots, degree, count, t)
  let out = FixedArray::makei(order + 1, _ => FixedArray::make(@nurbs.W, 0.0))
  if @nurbs.basis_ders_upto(knots, span, degree, t, order, out) {
    Some((span - degree, out))
  } else {
    None
  }
}

///|
/// The derivatives, `[i][j]` i times in u and j times in v, up to `order` together.
fn Surf::partials(
  self : Surf,
  u : Double,
  v : Double,
  order : Int32,
) -> Array[Array[@values.Vec3]]? {
  if !(u.is_finite() && v.is_finite()) {
    return None
  }
  let zero = @values.vec3(0.0, 0.0, 0.0)
  let out = Array::makei(order + 1, _ => Array::make(order + 1, zero))
  match self {
    Flat(o, x, y) => {
      out[0][0] = o + x.scale(u) + y.scale(v)
      if order >= 1 {
        out[1][0] = x
        out[0][1] = y
      }
    }
    Turned(o~, x~, y~, z~, outline~) => {
      let (sin, cos) = @det.sin_cos(u)
      let round = [
        x.scale(cos) + y.scale(sin),
        y.scale(cos) - x.scale(sin),
        -(x.scale(cos) + y.scale(sin)),
        x.scale(sin) - y.scale(cos),
      ]
      for j in 0..<=order {
        let (far, high) = match outline {
          Straight(at~, slope~) =>
            match j {
              0 => (at + v * slope, v)
              1 => (slope, 1.0)
              _ => (0.0, 0.0)
            }
          Round(out~, radius~, from~) => {
            let (s, c) = @det.sin_cos(v + from)
            let (far, high) = match j % 4 {
              0 => (c, s)
              1 => (-s, c)
              2 => (-c, -s)
              _ => (s, -c)
            }
            (far * radius + (if j == 0 { out } else { 0.0 }), high * radius)
          }
        }
        for i in 0..<=(order - j) {
          let p = round[i % 4].scale(far)
          out[i][j] = if i == 0 { p + z.scale(high) } else { p }
        }
      }
      out[0][0] = o + out[0][0]
    }
    Net(net) => {
      let u = wrapped(u, net.range(0), net.closed.0)
      let v = wrapped(v, net.range(1), net.closed.1)
      guard functions(net.knots.0, net.degree.0, net.rows.length(), u, order)
        is Some((i0, bu)) &&
        functions(net.knots.1, net.degree.1, net.rows[0].length(), v, order)
        is Some((j0, bv)) else {
        return None
      }
      // The derivatives of the weighted point, then of the quotient.
      let weights = Array::makei(order + 1, _ => Array::make(order + 1, 0.0))
      for i in 0..<=order {
        for j in 0..<=(order - i) {
          let mut sum = @geom.hpoint_zero
          for a in 0..<=net.degree.0 {
            let row = net.rows[i0 + a]
            for b in 0..<=net.degree.1 {
              sum = sum + row[j0 + b].scale(bu[i][a] * bv[j][b])
            }
          }
          out[i][j] = sum.xyz()
          weights[i][j] = sum.w
        }
      }
      let w = weights[0][0]
      if !(w.abs() > 1.0e-300) {
        return None
      }
      for total in 0..<=order {
        for i in 0..<=total {
          let j = total - i
          let mut p = out[i][j]
          for a in 0..<=i {
            for b in 0..<=j {
              if a + b > 0 && weights[a][b] != 0.0 {
                p = p -
                  out[i - a][j - b].scale(
                    choose(i, a) * choose(j, b) * weights[a][b],
                  )
              }
            }
          }
          out[i][j] = p.scale(1.0 / w)
        }
      }
    }
  }
  if out[0][0].is_finite() {
    Some(out)
  } else {
    None
  }
}

///|
/// The knots' range along u (0) or v (1).
fn Net::range(self : Net, d : Int32) -> (Double, Double) {
  if d == 0 {
    (self.knots.0[self.degree.0], self.knots.0[self.rows.length()])
  } else {
    (self.knots.1[self.degree.1], self.knots.1[self.rows[0].length()])
  }
}

///|
/// `x` moved into the range by whole turns, where there are any.
fn wrapped(x : Double, range : (Double, Double), turns : Bool) -> Double {
  let (lo, hi) = range
  if turns && (x < lo || x > hi) {
    let period = hi - lo
    lo + (x - lo - ((x - lo) / period).floor() * period)
  } else {
    x
  }
}

///|
let tau : Double = 6.283185307179586

///|
/// The turn along u and along v after which the surface comes again.
fn Surf::periods(self : Surf) -> (Double?, Double?) {
  match self {
    Flat(_, _, _) => (None, None)
    Turned(outline=Straight(..), ..) => (Some(tau), None)
    Turned(outline=Round(..), ..) => (Some(tau), Some(tau))
    Net(net) => {
      let of = (d : Int32, closed : Bool) => {
        let (lo, hi) = net.range(d)
        if closed {
          Some(hi - lo)
        } else {
          None
        }
      }
      (of(0, net.closed.0), of(1, net.closed.1))
    }
  }
}

///|
/// How often the surface goes round itself over its period in u and in v, 64 times at most.
fn Surf::winds(
  self : Surf,
  domain : ((Double, Double), (Double, Double)),
) -> (Int32, Int32) {
  guard self is Net(_) else { return (1, 1) }
  let ((u0, u1), (v0, v1)) = domain
  let same = (du : Double, dv : Double) => {
    [(0.03, 0.1), (0.0621, 0.93), (0.0117, 0.47), (0.0873, 0.71)]
    .iter()
    .all(at => {
      let (u, v) = if du > 0.0 {
        (u0 + at.0 * (u1 - u0), v0 + at.1 * (v1 - v0))
      } else {
        (u0 + at.1 * (u1 - u0), v0 + at.0 * (v1 - v0))
      }
      self.partials(u, v, 0) is Some(a) &&
      self.partials(u + du, v + dv, 0) is Some(b) &&
      (a[0][0] - b[0][0]).len() <= 1.0e-6
    })
  }
  let of = (period : Double?, across : (Double) -> Bool) => {
    guard period is Some(period) else { return 1 }
    for n = 64; n > 1; n = n - 1 {
      if across(period / n.to_double()) {
        return n
      }
    }
    1
  }
  let periods = self.periods()
  (of(periods.0, d => same(d, 0.0)), of(periods.1, d => same(0.0, d)))
}

///|
/// Whether a step along u or v goes no further than `reach` anywhere through the point: near a
/// pole. Not told of a surface that is nowhere wider than that.
fn Surf::at_pole(self : Surf, u : Double, v : Double, reach : Double) -> Bool {
  match self {
    Flat(_, _, _) => false
    Turned(outline~, ..) => {
      let far = match outline {
        Straight(at~, slope~) => at + v * slope
        Round(out~, radius~, from~) => out + radius * @det.cos(v + from)
      }
      2.0 * far.abs() <= reach
    }
    Net(net) => {
      let narrow = (points : Iter[@geom.HPoint]) => {
        let points = points.map(c => c.xyz().scale(1.0 / c.w)).to_array()
        points.iter().all(p => (p - points[0]).len() <= reach)
      }
      let u = wrapped(u, net.range(0), net.closed.0)
      let v = wrapped(v, net.range(1), net.closed.1)
      (
        functions(net.knots.0, net.degree.0, net.rows.length(), u, 0)
        is Some((i0, bu)) &&
        narrow(
          (0)
          .until(net.rows[0].length())
          .map(j => {
            let mut sum = @geom.hpoint_zero
            for a in 0..<=net.degree.0 {
              sum = sum + net.rows[i0 + a][j].scale(bu[0][a])
            }
            sum
          }),
        )
      ) ||
      (
        functions(net.knots.1, net.degree.1, net.rows[0].length(), v, 0)
        is Some((j0, bv)) &&
        narrow(
          net.rows
          .iter()
          .map(row => {
            let mut sum = @geom.hpoint_zero
            for b in 0..<=net.degree.1 {
              sum = sum + row[j0 + b].scale(bv[0][b])
            }
            sum
          }),
        )
      )
    }
  }
}

///|
/// The knots between which the surface is one piece, inside its range.
fn Surf::knots(self : Surf) -> (Array[Double], Array[Double]) {
  match self {
    Net(net) => net.knots
    _ => ([], [])
  }
}

///|
/// The parameters of the point of the surface nearest to `p`, looked for from `near`.
fn Surf::nearest(
  self : Surf,
  p : @values.Vec3,
  near : (Double, Double),
) -> (Double, Double)? {
  let by_turns = (x : Double, near : Double) => {
    x - ((x - near) / tau).round() * tau
  }
  match self {
    Flat(o, x, y) => {
      let d = p - o
      let (xx, xy, yy) = (x.dot(x), x.dot(y), y.dot(y))
      let det = xx * yy - xy * xy
      let (dx, dy) = (d.dot(x), d.dot(y))
      Some(((dx * yy - dy * xy) / det, (dy * xx - dx * xy) / det))
    }
    Turned(o~, x~, y~, z~, outline~) => {
      let d = p - o
      let (a, b, h) = (d.dot(x), d.dot(y), d.dot(z))
      let far = @det.hypot(a, b)
      let u = if far > 0.0 { @det.atan2(b, a) } else { near.0 }
      let v = match outline {
        Straight(at~, slope~) =>
          ((far - at) * slope + h) / (1.0 + slope * slope)
        Round(out~, from~, ..) =>
          by_turns(@det.atan2(h, far - out) - from, near.1)
      }
      Some((by_turns(u, near.0), v))
    }
    Net(net) => {
      let clamp = (x : Double, d : Int32, closed : Bool) => {
        let (lo, hi) = net.range(d)
        if closed {
          x
        } else {
          x.fmax(lo).fmin(hi)
        }
      }
      let mut u = near.0
      let mut v = near.1
      let mut best = 1.0 / 0.0
      for _ in 0..<50 {
        guard self.partials(u, v, 2) is Some(d) else { return None }
        let off = d[0][0] - p
        let gap = off.dot(off)
        // Half the way back while a step leads further off.
        if !(gap <= best * (1.0 + 1.0e-12)) && best < 1.0 / 0.0 {
          break
        }
        best = gap
        let (su, sv) = (d[1][0], d[0][1])
        let (gu, gv) = (off.dot(su), off.dot(sv))
        let solve = (a : Double, b : Double, c : Double) => {
          let det = a * c - b * b
          if det > 1.0e-14 * a * c && a > 0.0 {
            Some(((gu * c - gv * b) / det, (gv * a - gu * b) / det))
          } else {
            None
          }
        }
        let full = solve(
          su.dot(su) + off.dot(d[2][0]),
          su.dot(sv) + off.dot(d[1][1]),
          sv.dot(sv) + off.dot(d[0][2]),
        )
        let step = match full {
          Some(step) => step
          None =>
            match solve(su.dot(su), su.dot(sv), sv.dot(sv)) {
              Some(step) => step
              None => break
            }
        }
        let next = (
          clamp(u - step.0, 0, net.closed.0),
          clamp(v - step.1, 1, net.closed.1),
        )
        let moved = su.scale(next.0 - u) + sv.scale(next.1 - v)
        u = next.0
        v = next.1
        if moved.len() <= 1.0e-13 * (1.0 + p.len()) {
          break
        }
      }
      Some((u, v))
    }
  }
}

///|
/// The larger principal curvature, either way, of a round surface at a point of it, by its
/// form; none of a surface of another kind, or at a cone's tip.
fn round_bend(form : @brep.Surface, p : @values.Vec3) -> Double? {
  let from_axis = (frame : @brep.Frame) => {
    let d = p - frame.origin
    @det.hypot(d.dot(frame.x_axis), d.dot(frame.y_axis))
  }
  match form {
    Cylinder(radius~, ..) => Some(1.0 / radius)
    Sphere(radius~, ..) | BallPatch(radius~, ..) => Some(1.0 / radius)
    Cone(frame~, half_angle~, ..) => {
      let far = from_axis(frame)
      if far > POLE_REACH {
        Some(@det.cos(half_angle) / far)
      } else {
        None
      }
    }
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      let far = from_axis(frame)
      if far > POLE_REACH {
        let about = (far - major_radius).abs() / (minor_radius * far)
        Some((1.0 / minor_radius).fmax(about))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// The two principal curvatures and the natural normal; positive bends towards it.
fn principal_curvatures(
  d : Array[Array[@values.Vec3]],
) -> (Double, Double, @values.Vec3)? {
  let (su, sv) = (d[1][0], d[0][1])
  guard su.cross(sv).normalized() is Some(n) else { return None }
  let (l, m, k) = (n.dot(d[2][0]), n.dot(d[1][1]), n.dot(d[0][2]))
  // The second form along two directions square to each other, so that where the surface bends
  // alike every way nothing is lost in a square root.
  let p = su.len()
  let e = su.scale(1.0 / p)
  let q = sv.dot(e)
  let r = sv.dot(n.cross(e))
  if !(r > 1.0e-12 * sv.len()) {
    return None
  }
  let xx = l / (p * p)
  let xy = (m / p - q * xx) / r
  let yy = (k - q * q * xx - 2.0 * q * r * xy) / (r * r)
  let mean = 0.5 * (xx + yy)
  let half = @det.hypot(0.5 * (xx - yy), xy)
  let (a, b) = (mean + half, mean - half)
  if a.is_finite() && b.is_finite() {
    Some((a, b, n))
  } else {
    None
  }
}

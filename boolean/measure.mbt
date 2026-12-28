// Not a port (see error.mbt): volume and area of a closed boundary from its edges alone.
// Over a plane, cylinder, cone, sphere or swept curve the flux and the area reduce (Green) to integrals
// along the loops in the chart, taken by Gauss-Legendre quadrature piece by piece.

///|
let gauss : Array[(Double, Double)] = [
  (0.1488743389816312, 0.2955242247147529),
  (0.4333953941292472, 0.2692667193099963),
  (0.6794095682990244, 0.2190863625159820),
  (0.8650633666889845, 0.1494513491505806),
  (0.9739065285171717, 0.0666713443086881),
]

///|
/// The integral of `f` over `[a, b]`.
fn integral(
  a : Double,
  b : Double,
  f : (Double) -> (Double, Double),
) -> (Double, Double) {
  integral_with(a, b, (t, _) => f(t))
}

///|
/// The same for an `f` that is told its node's weight too, for sums of its own.
fn integral_with(
  a : Double,
  b : Double,
  f : (Double, Double) -> (Double, Double),
) -> (Double, Double) {
  let c = 0.5 * (a + b)
  let h = 0.5 * (b - a)
  let mut x = 0.0
  let mut y = 0.0
  for g in gauss {
    let p = f(c - h * g.0, g.1 * h)
    let q = f(c + h * g.0, g.1 * h)
    x += g.1 * (p.0 + q.0)
    y += g.1 * (p.1 + q.1)
  }
  (x * h, y * h)
}

///|
/// For one loop on `s`: the flux of the position (from `o`) through the region along the
/// surface's gradient, and the region's area, both signed by the loop's sense about the
/// gradient. Unless `exact`, a stretch met before may be told from the other way round.
fn loop_measure(
  s : Srf,
  path : Array[Seg],
  o : @values.Vec3,
  exact~ : Bool = false,
  flow? : Ref[@values.Vec3],
) -> (Double, Double) {
  let mut flux = 0.0
  let mut area = 0.0
  let add = (p : (Double, Double)) => {
    flux += p.0
    area += p.1
  }
  if path.is_empty() {
    return (0.0, 0.0)
  }
  match s {
    Plane(o=c, x~, y~, n~) => {
      let h = (c - o).dot(n)
      for g in path {
        if g.crv is Line(_, _) {
          let (a, b) = (g.crv.at(g.ta) - c, g.crv.at(g.tb) - c)
          area += 0.5 * (a.dot(x) * b.dot(y) - a.dot(y) * b.dot(x))
          continue
        }
        let (_, a) = integral(g.ta, g.tb, t => {
          let (p, d, _) = g.crv.ders(t)
          let v = p - c
          (0.0, 0.5 * (v.dot(x) * d.dot(y) - v.dot(y) * d.dot(x)))
        })
        area += a
      }
      flux = area * h
      if flow is Some(all) {
        all.val = all.val + n.scale(area)
      }
    }
    Wall(w) =>
      for g in path {
        if g.crv is Line(_, _) && (g.a.x - g.b.x).abs() < 1.0e-9 {
          // a ruling
          continue
        }
        let mut sum = @values.vec3_zero
        add(
          integral_with(g.ta, g.tb, (t, weight) => {
            let (p, d, _) = g.crv.ders(t)
            let f = w.foot(p)
            let h = w.height(p)
            let l = d.dot(f.d)
            sum = along(sum, -h * l * weight, f.n)
            (-(p - o).dot(f.n) * h * l, -h * l)
          }),
        )
        if flow is Some(n) {
          n.val = n.val + sum
        }
      }
    Net(w) => {
      // the strips run the way with fewer patches
      let second = distinct(w.vk, w.pv, w.rows[0].length()).length() <=
        distinct(w.uk, w.pu, w.rows.length()).length()
      for g in path {
        if (if second { g.a.x - g.b.x } else { g.a.y - g.b.y }).abs() < 1.0e-9 &&
          g.sag < 1.0e-9 {
          // along a strip
          continue
        }
        let (x, y, n) = w.remember(g, o, exact, () => {
          let mut sum = @values.vec3_zero
          let (x, y) = integral_with(g.ta, g.tb, (t, weight) => {
            let (p, d, _) = g.crv.ders(t)
            let near = s.angles_of(
              g.a + (g.b - g.a).scale((t - g.ta) / (g.tb - g.ta)),
            )
            let (at, _) = w.params(s.angles_of(w.chart(p, near)))
            let (a, b) = w.jet(at.x, at.y).along(d)
            let (x, y, n) = w.strip(at.x, at.y, second, o)
            let k = if second { -a } else { b }
            sum = along(sum, k * weight, n)
            (x * k, y * k)
          })
          (x, y, sum)
        })
        add((x, y))
        if flow is Some(all) {
          all.val = all.val + n
        }
      }
    }
    Cap(w) => {
      // as below, the pole's part by the angles between the curves of the outline
      let v = w.a.o - o
      let top = w.l
      for i, g in path {
        let from = if i > 0 { path[i - 1].b } else { path[path.length() - 1].b }
        for part in [(from, g.a, g.a.y), (g.a, g.b, top)] {
          let (p, q, y) = part
          if (p.x - q.x).abs() / w.r > 1.0e-12 {
            let (x, a) = w.swath(v, p.x / w.r, q.x / w.r, y)
            add((-x, -a))
          }
        }
        if (g.a.x - g.b.x).abs() / w.r < 1.0e-12 && g.sag < 1.0e-9 {
          // up a meridian
          continue
        }
        add(
          integral(g.ta, g.tb, t => {
            let (p, d, _) = g.crv.ders(t)
            guard w.a.turn(p) is Some((rho, e)) else { return (0.0, 0.0) }
            let dth = d.dot(e) / rho
            if dth == 0.0 {
              return (0.0, 0.0)
            }
            let q = w.chart(p, s.angles_of(g.a))
            let (x, y) = w.strip(v, q.x / w.r, q.y, top)
            (x * dth, y * dth)
          }),
        )
      }
    }
    Other(_) => {
      // a fan of flat triangles: enough to tell a shell's sense
      let c = path[0].crv.at(path[0].ta)
      let mut n = @values.vec3_zero
      for g in path {
        let (a, b) = (g.crv.at(g.ta), g.crv.at(g.tb))
        let w = (a - c).cross(b - c).scale(0.5)
        flux += w.dot((a + b + c).scale(1.0 / 3.0) - o)
        n = n + w
      }
      area = n.len()
    }
    _ => {
      guard s.axis() is Some(a) else { return (0.0, 0.0) }
      let v = a.o - o
      let up = v.dot(a.z)
      // the integrals up to height (or latitude) w at the angle th, for -d(th): the flux,
      // the area, and of the unit normal
      let rim = (th : Double, w : Double) => {
        let spoke = a.spoke(th).0
        let e = v.dot(spoke)
        // what of the flux goes with e, with `up` and with neither, and the area
        let (m, h, c, area) = match s {
          Cylinder(_, r~) => (r * w, 0.0, r * r * w, r * w)
          Cone(_, r0~, k~, c~) => {
            // rho (e + rho - k (up + z)) = (r0 + k z)(e + r0 - k up)
            let m = r0 * w + 0.5 * k * w * w
            (m, -k * m, r0 * m, m / c)
          }
          Torus(_, big~, r~) => {
            // (p - o)·n dA with n = e cos f + z sin f, dA = r (R + r cos f) df dth
            let f = w / r
            let (si, co) = @det.sin_cos(f)
            let m = big * si + r * 0.5 * (f + si * co)
            (
              r * m,
              r * (0.5 * r * si * si - big * co),
              r * (big * m + r * big * f + r * r * si),
              r * (big * f + r * si),
            )
          }
          Sphere(_, r~) => {
            let (si, co) = @det.sin_cos(w / r)
            (
              r * r * 0.5 * (w / r + si * co),
              r * r * 0.5 * si * si,
              r * r * r * si,
              r * r * si,
            )
          }
          Spun(u) => {
            let (x, y) = u.rim(v, th, w)
            (0.0, 0.0, x, y)
          }
          _ => (0.0, 0.0, 0.0, 0.0)
        }
        (m * e + h * up + c, area, along(spoke.scale(m), h, a.z))
      }
      let mut sum = @values.vec3_zero
      let scale = s.angle_of(1.0)
      for i, g in path {
        let from = if i > 0 { path[i - 1].b } else { path[path.length() - 1].b }
        if (from.x - g.a.x).abs() * scale > 1.0e-9 {
          // along an axis' end
          let w = g.a.y
          add(
            integral_with(from.x * scale, g.a.x * scale, (th, weight) => {
              let (x, y, n) = rim(th, w)
              sum = along(sum, -weight, n)
              (-x, -y)
            }),
          )
        }
        if g.crv is Line(_, _) &&
          s is Cylinder(_, ..) &&
          (g.a.x - g.b.x).abs() < 1.0e-12 {
          // a ruling turns nowhere
          continue
        }
        // A curve that all but goes through a pole (or an apex) turns there faster than any
        // quadrature sees. So the part belonging to the pole's own height, which needs the
        // angles at the ends only, is taken along the angle, and only the rest, which
        // fades as the square of the distance from the pole, along the curve.
        let pole = match s {
          Sphere(_, r~) => {
            let y = s.chart(g.crv.at(0.5 * (g.ta + g.tb)), s.angles_of(g.a)).y
            Some(if y < 0.0 { -0.5 * PI * r } else { 0.5 * PI * r })
          }
          Cone(_, r0~, k~, ..) => Some(-r0 / k)
          Spun(u) => Some(u.pole(0.5 * (g.a.y + g.b.y)))
          _ => None
        }
        if pole is Some(w) {
          add(
            integral_with(g.a.x * scale, g.b.x * scale, (th, weight) => {
              let (x, y, n) = rim(th, w)
              sum = along(sum, -weight, n)
              (-x, -y)
            }),
          )
        }
        add(
          integral_with(g.ta, g.tb, (t, weight) => {
            let (p, d, _) = g.crv.ders(t)
            guard a.turn(p) is Some((rho, e)) else { return (0.0, 0.0) }
            let dth = d.dot(e) / rho
            if dth == 0.0 {
              return (0.0, 0.0)
            }
            let q = s.chart(p, s.angles_of(g.a))
            let th = s.angle_of(q.x)
            let (x, y, n) = rim(th, q.y)
            let (x0, y0, n0) = match pole {
              Some(w) => rim(th, w)
              None => (0.0, 0.0, @values.vec3_zero)
            }
            sum = along(sum, dth * weight, n0 - n)
            ((x0 - x) * dth, (y0 - y) * dth)
          }),
        )
      }
      if flow is Some(n) {
        n.val = n.val + sum
      }
    }
  }
  (flux, area)
}

///|
/// The volume a set of faces encloses (negative when they face inwards) and their area.
fn Work::measure(
  self : Work,
  sheets : ArrayView[Sheet],
  o : @values.Vec3,
  exact~ : Bool = false,
) -> (Double, Double) {
  let mut volume = 0.0
  let mut area = 0.0
  for s in sheets {
    let f = self.faces[s.face]
    let mut x = 0.0
    let mut y = 0.0
    for l in s.loops {
      let (u, v) = self.measure_loop(f, l, o, exact~)
      x += u
      y += v
    }
    // the flux along the outward normal, whichever sense the loops run in
    let way = if s.forward { 1.0 } else { -1.0 }
    if f.srf is Other(_) {
      volume += way * x / 3.0
      area += y.abs()
    } else {
      volume += way * x / 3.0
      area += y * f.sign
    }
  }
  (volume, area)
}

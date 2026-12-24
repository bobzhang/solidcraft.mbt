// Not a port (see error.mbt): polynomials in Bernstein form, on [0, 1] and on its square, and
// the equation of a plane, quadric or torus along a rational curve or over a rational patch.
// Their coefficients bound the values they take, which is what makes the searches in
// contact.mbt proofs and not samples.

///|
/// The binomial coefficients up to the degree 48.
let binomials : Array[Array[Double]] = {
  let rows : Array[Array[Double]] = [[1.0]]
  for n in 1..<49 {
    let last = rows[n - 1]
    rows.push(
      Array::makei(n + 1, k => {
        (if k > 0 { last[k - 1] } else { 0.0 }) +
        (if k < n { last[k] } else { 0.0 })
      }),
    )
  }
  rows
}

///|
/// A polynomial of degrees `du` and `dv` over the unit square: `c[i * (dv + 1) + j]`. One
/// of a single variable has `dv` 0.
priv struct Bern {
  du : Int32
  dv : Int32
  c : Array[Double]
}

///|
fn Bern::mul(self : Bern, o : Bern) -> Bern {
  let du = self.du + o.du
  let dv = self.dv + o.dv
  let c = Array::make((du + 1) * (dv + 1), 0.0)
  let (au, av) = (binomials[self.du], binomials[self.dv])
  let (bu, bv) = (binomials[o.du], binomials[o.dv])
  for i in 0..<(self.du + 1) {
    for j in 0..<(self.dv + 1) {
      let x = self.c[i * (self.dv + 1) + j] * au[i] * av[j]
      if x == 0.0 {
        continue
      }
      for k in 0..<(o.du + 1) {
        for l in 0..<(o.dv + 1) {
          c[(i + k) * (dv + 1) + j + l] += x *
            o.c[k * (o.dv + 1) + l] *
            bu[k] *
            bv[l]
        }
      }
    }
  }
  let (cu, cv) = (binomials[du], binomials[dv])
  for i in 0..<(du + 1) {
    for j in 0..<(dv + 1) {
      c[i * (dv + 1) + j] /= cu[i] * cv[j]
    }
  }
  { du, dv, c, }
}

///|
/// `x·self + y·o`, of the same degrees.
fn Bern::mix(self : Bern, x : Double, o : Bern, y : Double) -> Bern {
  { ..self, c: self.c.mapi((i, v) => x * v + y * o.c[i]), }
}

///|
/// The derivative by the first variable (`false`) or the second (`true`).
fn Bern::slope(self : Bern, second : Bool) -> Bern {
  let n = self.dv + 1
  if second {
    if self.dv == 0 {
      return { du: self.du, dv: 0, c: Array::make(self.du + 1, 0.0), }
    }
    let c = []
    for i in 0..<(self.du + 1) {
      for j in 0..<self.dv {
        c.push(
          self.dv.to_double() * (self.c[i * n + j + 1] - self.c[i * n + j]),
        )
      }
    }
    { du: self.du, dv: self.dv - 1, c, }
  } else {
    if self.du == 0 {
      return { du: 0, dv: self.dv, c: Array::make(n, 0.0), }
    }
    let c = []
    for i in 0..<self.du {
      for j in 0..<n {
        c.push(
          self.du.to_double() * (self.c[(i + 1) * n + j] - self.c[i * n + j]),
        )
      }
    }
    { du: self.du - 1, dv: self.dv, c, }
  }
}

///|
/// The halves in the first variable, or the second.
fn Bern::halves(self : Bern, second : Bool) -> (Bern, Bern) {
  let low = self.c.copy()
  let high = self.c.copy()
  // `lines` runs of `n + 1` coefficients, `step` apart
  let (n, step, lines, stride) = if second {
    (self.dv, 1, self.du + 1, self.dv + 1)
  } else {
    (self.du, self.dv + 1, self.dv + 1, 1)
  }
  let row = Array::make(n + 1, 0.0)
  for l in 0..<lines {
    let at = l * stride
    for k in 0..<(n + 1) {
      row[k] = self.c[at + k * step]
    }
    for r in 0..<(n + 1) {
      low[at + r * step] = row[0]
      high[at + (n - r) * step] = row[n - r]
      for k in 0..<(n - r) {
        row[k] = 0.5 * (row[k] + row[k + 1])
      }
    }
  }
  ({ ..self, c: low, }, { ..self, c: high, })
}

///|
/// 1 or -1 where it is certainly positive or negative by more than `by`, else 0.
fn Bern::sign(self : Bern, by : Double) -> Int32 {
  let mut lo = inf
  let mut hi = -inf
  for x in self.c {
    lo = dmin(x, lo)
    hi = dmax(x, hi)
  }
  if lo > by {
    1
  } else if hi < -by {
    -1
  } else {
    0
  }
}

///|
/// The side along which the polynomial is 0 to the second order, to within `by`, when it has
/// one sign everywhere else: as `side` tells them, and the sign.
fn Bern::rim(self : Bern, by : Double) -> (Bool, Bool, Int32)? {
  if self.du < 2 || self.dv < 2 {
    return None
  }
  let n = self.dv + 1
  for second in [false, true] {
    for high in [false, true] {
      let mut lo = inf
      let mut hi = -inf
      let mut flat = true
      for i in 0..<=self.du {
        for j in 0..<=self.dv {
          let (k, last) = if second { (j, self.dv) } else { (i, self.du) }
          let x = self.c[i * n + j]
          if (if high { last - k } else { k }) < 2 {
            flat = flat && x.abs() <= by
          } else {
            lo = dmin(x, lo)
            hi = dmax(x, hi)
          }
        }
      }
      if flat && (lo > by || hi < -by) {
        return Some((second, high, if lo > by { 1 } else { -1 }))
      }
    }
  }
  None
}

///|
/// As `rim`, for a side along which it is 0 all but exactly (within `by`), when it leaves
/// that to a higher order at an end.
fn Bern::rim_to_an_end(self : Bern, by : Double) -> (Bool, Bool, Int32)? {
  if self.du < 2 || self.dv < 2 {
    return None
  }
  for second in [false, true] {
    for high in [false, true] {
      if self.leaves(second, high, by) is Some(sign) {
        return Some((second, high, sign))
      }
    }
  }
  None
}

///|
/// The sign of the polynomial off a side along which it is 0 to the second order (all but
/// exactly, within `by`), when none of its numbers has the other: then it is 0 nowhere in
/// the inside, though it may be to a higher order at the side's ends. On each of the other
/// sides one has to stand out, or it might be 0 all along that one too.
fn Bern::leaves(self : Bern, second : Bool, high : Bool, by : Double) -> Int32? {
  let mut lo = 0.0
  let mut hi = 0.0
  // the most on the far side, and on those at either end
  let most = FixedArray::make(3, 0.0)
  for i in 0..<=self.du {
    for j in 0..<=self.dv {
      let (k, last, l, end) = if second {
        (j, self.dv, i, self.du)
      } else {
        (i, self.du, j, self.dv)
      }
      let k = if high { last - k } else { k }
      let x = self.c[i * (self.dv + 1) + j]
      if k < 2 {
        if !(x.abs() <= by) {
          return None
        }
        continue
      }
      lo = dmin(x, lo)
      hi = dmax(x, hi)
      if k == last {
        most[0] = dmax(x.abs(), most[0])
      }
      if l == 0 {
        most[1] = dmax(x.abs(), most[1])
      }
      if l == end {
        most[2] = dmax(x.abs(), most[2])
      }
    }
  }
  if most.iter().any(x => !(x > 1.0e3 * by)) {
    None
  } else if lo >= -by {
    Some(1)
  } else if hi <= by {
    Some(-1)
  } else {
    None
  }
}

///|
/// The polynomial along a side of the square: `u` 0 or 1 (`second` false), `v` 0 or 1.
fn Bern::side(self : Bern, second : Bool, high : Bool) -> Bern {
  let n = self.dv + 1
  if second {
    let j = if high { self.dv } else { 0 }
    {
      du: self.du,
      dv: 0,
      c: Array::makei(self.du + 1, i => self.c[i * n + j]),
    }
  } else {
    let i = if high { self.du } else { 0 }
    { du: self.dv, dv: 0, c: Array::makei(n, j => self.c[i * n + j]), }
  }
}

///|
/// The value of a polynomial of one variable.
fn Bern::value(self : Bern, t : Double) -> Double {
  let row = self.c.copy()
  for r in 0..<self.du {
    for k in 0..<(self.du - r) {
      row[k] = (1.0 - t) * row[k] + t * row[k + 1]
    }
  }
  row[0]
}

///|
/// Where a polynomial of one variable changes sign or may touch zero: every such place is
/// within 1e-12 of one returned, or, where several crowd, within `crowd` of one.
fn Bern::roots(self : Bern, crowd : Double) -> Array[Double] {
  let out : Array[Double] = []
  let add = (t : Double) => {
    if !(out.length() > 0 && (t - out[out.length() - 1]).abs() <= 1.0e-13) {
      out.push(t)
    }
  }
  letrec visit = (p : Bern, a : Double, b : Double) => {
    // changes of sign bound the roots inside
    let mut changes = 0
    let mut last = 0.0
    for x in p.c {
      if x != 0.0 {
        if last != 0.0 && (x > 0.0) != (last > 0.0) {
          changes += 1
        }
        last = x
      }
    }
    if last == 0.0 {
      // zero throughout
      add(0.5 * (a + b))
      return
    }
    if p.c[0] == 0.0 {
      add(a)
    }
    if changes == 1 && p.c[0] != 0.0 && p.c[p.du] != 0.0 {
      let mut lo = 0.0
      let mut hi = 1.0
      let up = p.c[p.du] > 0.0
      for _ in 0..<52 {
        let m = 0.5 * (lo + hi)
        if (p.value(m) > 0.0) == up {
          hi = m
        } else {
          lo = m
        }
        if (hi - lo) * (b - a) < 1.0e-14 {
          break
        }
      }
      add(a + 0.5 * (lo + hi) * (b - a))
    } else if changes > 0 {
      if b - a <= crowd {
        add(0.5 * (a + b))
      } else {
        let (l, h) = p.halves(false)
        let m = 0.5 * (a + b)
        visit(l, a, m)
        visit(h, m, b)
      }
    }
    if p.c[p.du] == 0.0 && b == 1.0 {
      add(b)
    }
  }
  visit(self, 0.0, 1.0)
  out
}

///|
/// The four homogeneous coordinates of a rational curve or patch.
priv struct Coords {
  x : Bern
  y : Bern
  z : Bern
  w : Bern
}

///|
fn Coords::new(du : Int32, dv : Int32, h : Array[@geom.HPoint]) -> Coords {
  {
    x: { du, dv, c: h.map(p => p.x), },
    y: { du, dv, c: h.map(p => p.y), },
    z: { du, dv, c: h.map(p => p.z), },
    w: { du, dv, c: h.map(p => p.w), },
  }
}

///|
/// `v·P - s·w`: how far the points lie along `v`, homogeneous.
fn Coords::towards(self : Coords, v : @values.Vec3, s : Double) -> Bern {
  {
    ..self.x,
    c: Array::makei(self.x.c.length(), i => {
      v.x * self.x.c[i] +
      v.y * self.y.c[i] +
      v.z * self.z.c[i] -
      s * self.w.c[i]
    }),
  }
}

///|
/// The surface's own equation at the points, times a power of the weight: positive on the
/// gradient's side. `None` for a surface without one.
fn Srf::equation(self : Srf, p : Coords) -> Bern? {
  match self {
    Plane(o~, n~, ..) => Some(p.towards(n, n.dot(o)))
    Cylinder(a, ..) | Cone(a, ..) => {
      let (r0, k) = match self {
        Cylinder(_, r~) => (r, 0.0)
        Cone(_, r0~, k~, ..) => (r0, k)
        _ => (0.0, 0.0)
      }
      let x = p.towards(a.x, a.x.dot(a.o))
      let y = p.towards(a.y, a.y.dot(a.o))
      // r0 w + k z
      let r = p.towards(a.z.scale(k), k * a.z.dot(a.o) - r0)
      Some(x.mul(x).mix(1.0, y.mul(y), 1.0).mix(1.0, r.mul(r), -1.0))
    }
    Sphere(a, r~) => {
      let x = p.towards(a.x, a.x.dot(a.o))
      let y = p.towards(a.y, a.y.dot(a.o))
      let z = p.towards(a.z, a.z.dot(a.o))
      let w = p.w.mul(p.w)
      Some(
        x
        .mul(x)
        .mix(1.0, y.mul(y), 1.0)
        .mix(1.0, z.mul(z), 1.0)
        .mix(1.0, w, -r * r),
      )
    }
    Torus(a, big~, r~) => {
      // (x² + y² + z² + R² - r²)² - 4 R² (x² + y²)
      let x = p.towards(a.x, a.x.dot(a.o))
      let y = p.towards(a.y, a.y.dot(a.o))
      let z = p.towards(a.z, a.z.dot(a.o))
      let w = p.w.mul(p.w)
      let flat = x.mul(x).mix(1.0, y.mul(y), 1.0)
      let s = flat.mix(1.0, z.mul(z), 1.0).mix(1.0, w, (big - r) * (big + r))
      Some(s.mul(s).mix(1.0, flat.mul(w), -4.0 * big * big))
    }
    Wall(_) | Net(_) | Spun(_) | Cap(_) | Other(_) => None
  }
}

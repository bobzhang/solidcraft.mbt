// solidcore/crates/solidcore-kernel/src/offset/construction/bernstein.rs: polynomials of two
// variables in Bernstein form, and the same with a bound on the rounding they carry. Left out:
// what only the kernel's offsets use (`values_on`, `basis_table`, `flip_v`, `div_v1`,
// `transpose_uv`, `restrict` and `halves` of a bounded one, and the forms of three without a
// bound).

///|
const MAX_DEGREE : Int32 = 128

///|
/// Pascal's triangle to twice the largest degree.
priv struct Binomials {
  rows : Array[Array[Double]]
}

///|
fn Binomials::new() -> Binomials {
  let rows = []
  let mut row = [1.0]
  for _ in 0..<=(2 * MAX_DEGREE) {
    let next = [1.0]
    for i in 1..<row.length() {
      next.push(row[i - 1] + row[i])
    }
    next.push(1.0)
    rows.push(row)
    row = next
  }
  { rows, }
}

///|
fn Binomials::get(self : Binomials, n : Int32, k : Int32) -> Double {
  match self.rows.get(n) {
    Some(r) => r.get(k).unwrap_or(0.0)
    None => 0.0
  }
}

///|
/// A polynomial of degree `du` in u and `dv` in v by its Bernstein coefficients, those of one
/// power of u after another.
priv struct Bernstein2 {
  du : Int32
  dv : Int32
  c : Array[Double]
}

///|
fn Bernstein2::new(
  du : Int32,
  dv : Int32,
  c : Array[Double],
) -> Bernstein2 raise {
  if du > MAX_DEGREE || dv > MAX_DEGREE {
    raise internal("Bernstein degree too large")
  }
  if du < 0 || dv < 0 || c.length() != (du + 1) * (dv + 1) {
    raise internal("Bernstein coefficient count")
  }
  { du, dv, c, }
}

///|
fn Bernstein2::min_coefficient(self : Bernstein2) -> Double {
  self.c.fold(init=@double.infinity, fmin)
}

///|
fn Bernstein2::max_coefficient(self : Bernstein2) -> Double {
  self.c.fold(init=@double.neg_infinity, fmax)
}

///|
fn Bernstein2::is_finite(self : Bernstein2) -> Bool {
  self.c.iter().all(x => x.is_finite())
}

///|
fn Bernstein2::max_abs_coefficient(self : Bernstein2) -> Double {
  self.c.fold(init=0.0, (m, x) => fmax(m, x.abs()))
}

///|
fn Bernstein2::scale(self : Bernstein2, x : Double) -> Bernstein2 {
  { ..self, c: self.c.map(c => c * x), }
}

///|
fn Bernstein2::mul(
  self : Bernstein2,
  other : Bernstein2,
  b : Binomials,
) -> Bernstein2 raise {
  let du = self.du + other.du
  let dv = self.dv + other.dv
  if du > MAX_DEGREE || dv > MAX_DEGREE {
    raise internal("Bernstein product degree too large")
  }
  let out = Array::make((du + 1) * (dv + 1), 0.0)
  let width = other.dv + 1
  let scaled = other.c.mapi((i, y) => {
    y * b.get(other.du, i / width) * b.get(other.dv, i % width)
  })
  for ia in 0..<=self.du {
    for ja in 0..<=self.dv {
      let x = self.c[ia * (self.dv + 1) + ja] *
        b.get(self.du, ia) *
        b.get(self.dv, ja)
      for ib in 0..<=other.du {
        let row = (ia + ib) * (dv + 1) + ja
        for jb in 0..<width {
          out[row + jb] = out[row + jb] + x * scaled[ib * width + jb]
        }
      }
    }
  }
  for i, y in out {
    out[i] = y / (b.get(du, i / (dv + 1)) * b.get(dv, i % (dv + 1)))
  }
  Bernstein2::new(du, dv, out)
}

///|
fn Bernstein2::elevate(
  self : Bernstein2,
  du : Int32,
  dv : Int32,
  b : Binomials,
) -> Bernstein2 raise {
  if du < self.du || dv < self.dv {
    raise internal("Bernstein elevation below the degree")
  }
  if du == self.du && dv == self.dv {
    return self
  }
  let ones = Bernstein2::new(
    du - self.du,
    dv - self.dv,
    Array::make((du - self.du + 1) * (dv - self.dv + 1), 1.0),
  )
  self.mul(ones, b)
}

///|
fn Bernstein2::add_scaled(
  self : Bernstein2,
  other : Bernstein2,
  x : Double,
  b : Binomials,
) -> Bernstein2 raise {
  let du = self.du.max(other.du)
  let dv = self.dv.max(other.dv)
  let a = self.elevate(du, dv, b)
  let o = other.elevate(du, dv, b)
  Bernstein2::new(du, dv, a.c.mapi((i, p) => p + x * o.c[i]))
}

///|
fn Bernstein2::deriv_u(self : Bernstein2) -> Bernstein2 {
  let width = self.dv + 1
  if self.du == 0 {
    return { du: 0, dv: self.dv, c: Array::make(width, 0.0), }
  }
  let k = self.du.to_double()
  {
    du: self.du - 1,
    dv: self.dv,
    c: Array::makei(self.du * width, i => k * (self.c[i + width] - self.c[i])),
  }
}

///|
fn Bernstein2::deriv_v(self : Bernstein2) -> Bernstein2 {
  if self.dv == 0 {
    return { du: self.du, dv: 0, c: Array::make(self.du + 1, 0.0), }
  }
  let k = self.dv.to_double()
  let c = []
  for i in 0..<=self.du {
    for j in 0..<self.dv {
      let at = i * (self.dv + 1) + j
      c.push(k * (self.c[at + 1] - self.c[at]))
    }
  }
  { du: self.du, dv: self.dv - 1, c, }
}

///|
fn Bernstein2::transpose(self : Bernstein2) -> Bernstein2 {
  let c = []
  for j in 0..<=self.dv {
    for i in 0..<=self.du {
      c.push(self.c[i * (self.dv + 1) + j])
    }
  }
  { du: self.dv, dv: self.du, c, }
}

///|
/// The parts below and above `v = t`, each over 0 to 1.
fn Bernstein2::split_v(
  self : Bernstein2,
  t : Double,
) -> (Bernstein2, Bernstein2) {
  let left = []
  let right = []
  for i in 0..<=self.du {
    let from = i * (self.dv + 1)
    let (l, r) = split_1d(self.c[from:from + self.dv + 1].to_owned(), t)
    left.append(l)
    right.append(r)
  }
  ({ ..self, c: left, }, { ..self, c: right, })
}

///|
fn Bernstein2::split_u(
  self : Bernstein2,
  t : Double,
) -> (Bernstein2, Bernstein2) {
  let (l, r) = self.transpose().split_v(t)
  (l.transpose(), r.transpose())
}

///|
/// The part over `u0..u1` by `v0..v1`.
fn Bernstein2::restrict(
  self : Bernstein2,
  u0 : Double,
  u1 : Double,
  v0 : Double,
  v1 : Double,
) -> Bernstein2 {
  let mut p = self
  if u0 > 0.0 {
    p = p.split_u(u0).1
  }
  if u1 < 1.0 {
    p = p.split_u((u1 - u0) / (1.0 - u0)).0
  }
  if v0 > 0.0 {
    p = p.split_v(v0).1
  }
  if v1 < 1.0 {
    p = p.split_v((v1 - v0) / (1.0 - v0)).0
  }
  p
}

///|
fn Bernstein2::eval(self : Bernstein2, u : Double, v : Double) -> Double {
  let column = Array::makei(self.du + 1, i => {
    let from = i * (self.dv + 1)
    eval_1d(self.c[from:from + self.dv + 1].to_owned(), v)
  })
  eval_1d(column, u)
}

///|
fn split_1d(c : Array[Double], t : Double) -> (Array[Double], Array[Double]) {
  let left = []
  let right = []
  let cur = c
  let mut n = cur.length()
  while n > 0 {
    left.push(cur[0])
    right.push(cur[n - 1])
    for i in 0..<(n - 1) {
      cur[i] = (1.0 - t) * cur[i] + t * cur[i + 1]
    }
    n = n - 1
  }
  right.rev_in_place()
  (left, right)
}

///|
fn eval_1d(cur : Array[Double], t : Double) -> Double {
  for n in cur.length()>..1 {
    for i in 0..<n {
      cur[i] = (1.0 - t) * cur[i] + t * cur[i + 1]
    }
  }
  cur.get(0).unwrap_or(0.0)
}

///|
/// Roundings in one coefficient of a product of these degrees.
fn product_rounding(du : Int32, dv : Int32) -> Int32 {
  (du + dv) * 2 + (du + 1) * (dv + 1) + 7
}

///|
fn gamma(n : Int32) -> Double {
  @geom.gamma(n.to_uint64())
}

///|
/// `x` and the rounding of the few operations that made it.
fn rounded_up(x : Double) -> Double {
  x * (1.0 + gamma(16)) + 2.2250738585072014e-308
}

///|
/// A polynomial, and how far its coefficients may be from the exact ones.
priv struct Bounded {
  f : Bernstein2
  err : Double
}

///|
fn Bounded::is_finite(self : Bounded) -> Bool {
  self.err.is_finite() && self.f.is_finite()
}

///|
fn Bounded::mul(
  self : Bounded,
  other : Bounded,
  b : Binomials,
) -> Bounded raise {
  let f = self.f.mul(other.f, b)
  let ma = self.f.max_abs_coefficient()
  let mb = other.f.max_abs_coefficient()
  let carried = ma * other.err + self.err * mb + self.err * other.err
  let err = rounded_up(
    carried + gamma(product_rounding(f.du, f.dv)) * (ma * mb),
  )
  { f, err, }
}

///|
fn Bounded::add_scaled(
  self : Bounded,
  other : Bounded,
  x : Double,
  b : Binomials,
) -> Bounded raise {
  let f = self.f.add_scaled(other.f, x, b)
  let size = self.f.max_abs_coefficient() +
    x.abs() * other.f.max_abs_coefficient()
  let ops = product_rounding(f.du, f.dv) + 2
  let err = rounded_up(self.err + x.abs() * other.err + gamma(ops) * size)
  { f, err, }
}

///|
fn Bounded::sub(
  self : Bounded,
  other : Bounded,
  b : Binomials,
) -> Bounded raise {
  self.add_scaled(other, -1.0, b)
}

///|
fn Bounded::add(
  self : Bounded,
  other : Bounded,
  b : Binomials,
) -> Bounded raise {
  self.add_scaled(other, 1.0, b)
}

///|
fn Bounded::scale(self : Bounded, x : Double) -> Bounded {
  let f = self.f.scale(x)
  {
    f,
    err: rounded_up(x.abs() * self.err + gamma(1) * f.max_abs_coefficient()),
  }
}

///|
fn Bounded::deriv(self : Bounded, along_u : Bool) -> Bounded {
  let (f, n) = if along_u {
    (self.f.deriv_u(), self.f.du)
  } else {
    (self.f.deriv_v(), self.f.dv)
  }
  let err = rounded_up(
    2.0 * n.to_double() * self.err + gamma(2) * f.max_abs_coefficient(),
  )
  { f, err, }
}

///|
/// A quarter: the upper or lower half along each of u and v.
fn Bounded::quarter(self : Bounded, upper_u : Bool, upper_v : Bool) -> Bounded {
  let half = (upper : Bool) => if upper { (0.5, 1.0) } else { (0.0, 0.5) }
  let (u0, u1) = half(upper_u)
  let (v0, v1) = half(upper_v)
  let f = self.f.restrict(u0, u1, v0, v1)
  {
    f,
    err: rounded_up(
      self.err + gamma(f.du + f.dv) * self.f.max_abs_coefficient(),
    ),
  }
}

///|
/// A vector of three.
priv struct Bounded3 {
  x : Bounded
  y : Bounded
  z : Bounded
}

///|
fn Bounded3::map(self : Bounded3, f : (Bounded) -> Bounded) -> Bounded3 {
  { x: f(self.x), y: f(self.y), z: f(self.z), }
}

///|
fn Bounded3::dot(self : Bounded3, o : Bounded3, b : Binomials) -> Bounded raise {
  self.x.mul(o.x, b).add(self.y.mul(o.y, b), b).add(self.z.mul(o.z, b), b)
}

///|
fn Bounded3::cross(
  self : Bounded3,
  o : Bounded3,
  b : Binomials,
) -> Bounded3 raise {
  {
    x: self.y.mul(o.z, b).sub(self.z.mul(o.y, b), b),
    y: self.z.mul(o.x, b).sub(self.x.mul(o.z, b), b),
    z: self.x.mul(o.y, b).sub(self.y.mul(o.x, b), b),
  }
}

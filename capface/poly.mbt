// Polynomials of two parameters by their Bernstein coefficients, each known to lie in an interval.
// Ported from `solidcore/crates/solidcore-kernel/src/geom/form_fill/regularity.rs`.

///|
const MAX_COEFFICIENTS : Int32 = 10000

///|
const MAX_DEGREE : Int32 = 96

///|
/// Why a face over an opening can't be made.
pub suberror CapError {
  CapError(String)
}

///|
fn[T] refuse(why : String) -> T raise CapError {
  raise CapError(why)
}

///|
/// How much a proof may still compute.
priv struct Work {
  mut left : Int32
}

///|
fn Work::spend(self : Work, cost : Int32) -> Unit raise CapError {
  if cost < 0 || self.left < cost {
    refuse("regularity proof work limit")
  }
  self.left -= cost
}

///|
/// `values` run along u first.
priv struct Poly {
  degree : (Int32, Int32)
  values : Array[@geom.Interval]
}

///|
fn Poly::new(
  degree : (Int32, Int32),
  values : Array[@geom.Interval],
) -> Poly raise CapError {
  if degree.0 > MAX_DEGREE ||
    degree.1 > MAX_DEGREE ||
    (degree.0 + 1) * (degree.1 + 1) != values.length() ||
    values.length() > MAX_COEFFICIENTS ||
    !values.all(x => x.is_finite()) {
    refuse("invalid bounded regularity polynomial")
  }
  { degree, values, }
}

///|
fn Poly::at(self : Poly, u : Int32, v : Int32) -> @geom.Interval {
  self.values[u + (self.degree.0 + 1) * v]
}

///|
/// Its four corners: u, then v.
fn Poly::corners(self : Poly) -> Array[(Int32, Int32)] {
  let (p, q) = self.degree
  [(0, 0), (p, 0), (0, q), (p, q)]
}

///|
/// Along u (`axis` 0) or v.
fn Poly::derivative(
  self : Poly,
  axis : Int32,
  work : Work,
) -> Poly raise CapError {
  let (p, q) = self.degree
  let n = if axis == 0 { p } else { q }
  if n == 0 {
    return Poly::new((0, 0), [@geom.interval_zero])
  }
  let (du, dv) = if axis == 0 { (1, 0) } else { (0, 1) }
  let degree = (p - du, q - dv)
  work.spend((degree.0 + 1) * (degree.1 + 1))
  let values = []
  for v in 0..<=degree.1 {
    for u in 0..<=degree.0 {
      values.push(
        self.at(u + du, v + dv).sub(self.at(u, v)).scale(n.to_double()),
      )
    }
  }
  Poly::new(degree, values)
}

///|
fn Poly::minus(self : Poly, other : Poly, work : Work) -> Poly raise CapError {
  if self.degree != other.degree {
    refuse("incompatible regularity polynomial degrees")
  }
  work.spend(self.values.length())
  Poly::new(self.degree, self.values.mapi((i, a) => a.sub(other.values[i])))
}

///|
fn binomials(n : Int32) -> Array[@geom.Interval] {
  let row = Array::make(n + 1, @geom.interval_zero)
  row[0] = @geom.Interval::point(1.0)
  for k in 1..<=n {
    for i = k; i >= 1; i = i - 1 {
      row[i] = row[i].add(row[i - 1])
    }
  }
  row
}

///|
fn product_weights(p : Int32, q : Int32) -> Array[Array[@geom.Interval]] {
  let a = binomials(p)
  let b = binomials(q)
  let c = binomials(p + q)
  a.mapi((i, x) => b.mapi((j, y) => x.mul(y).div(c[i + j])))
}

///|
fn Poly::times(self : Poly, other : Poly, work : Work) -> Poly raise CapError {
  let (p, q) = self.degree
  let (r, s) = other.degree
  let degree = (p + r, q + s)
  if degree.0 > MAX_DEGREE ||
    degree.1 > MAX_DEGREE ||
    (degree.0 + 1) * (degree.1 + 1) > MAX_COEFFICIENTS {
    refuse("regularity product degree limit")
  }
  work.spend(self.values.length() * other.values.length())
  let along_u = product_weights(p, r)
  let along_v = product_weights(q, s)
  let values = Array::make((degree.0 + 1) * (degree.1 + 1), @geom.interval_zero)
  for a, x in self.values {
    let (i, j) = (a % (p + 1), a / (p + 1))
    for b, y in other.values {
      let (k, l) = (b % (r + 1), b / (r + 1))
      let at = i + k + (degree.0 + 1) * (j + l)
      values[at] = values[at].add(
        x.mul(y).mul(along_u[i][k]).mul(along_v[j][l]),
      )
    }
  }
  Poly::new(degree, values)
}

///|
/// Along the side where u (`axis` 0) or v is at its lowest or its highest.
fn Poly::boundary(
  self : Poly,
  axis : Int32,
  high : Bool,
) -> Poly raise CapError {
  let (p, q) = self.degree
  let values = if axis == 0 {
    Array::makei(q + 1, k => self.at(if high { p } else { 0 }, k))
  } else {
    Array::makei(p + 1, k => self.at(k, if high { q } else { 0 }))
  }
  Poly::new((values.length() - 1, 0), values)
}

///|
/// Its two halves along u or v.
fn Poly::halves(
  self : Poly,
  axis : Int32,
  work : Work,
) -> (Poly, Poly) raise CapError {
  let (p, q) = self.degree
  let (n, rows) = if axis == 0 { (p, q + 1) } else { (q, p + 1) }
  work.spend(rows * (n + 1) * (n + 1))
  let left = self.values.copy()
  let right = self.values.copy()
  let index = (k, row) => {
    if axis == 0 {
      k + (p + 1) * row
    } else {
      row + (p + 1) * k
    }
  }
  for row in 0..<rows {
    let line = Array::makei(n + 1, k => self.values[index(k, row)])
    for level in 0..<=n {
      left[index(level, row)] = line[0]
      right[index(n - level, row)] = line[n - level]
      for k in 0..<(n - level) {
        line[k] = line[k].scale(0.5).add(line[k + 1].scale(0.5))
      }
    }
  }
  (Poly::new(self.degree, left), Poly::new(self.degree, right))
}

///|
/// In the middle of both parameters.
fn Poly::middle(self : Poly, work : Work) -> @geom.Interval raise CapError {
  let edge = self.halves(0, work).0.boundary(0, true)
  let half = edge.halves(0, work).0
  half.at(half.degree.0, 0)
}

// Gauss-Legendre rules, and an integral over an interval split until two rules agree. New for
// this port: the original measures a body in its kernel's integrator, not in its mesher.

///|
/// The nodes on [−1, 1] and weights of a rule.
priv struct Rule {
  x : Array[Double]
  w : Array[Double]
}

///|
/// The rule of `n` points, exact for polynomials of degree `2n − 1`.
fn Rule::gauss(n : Int32) -> Rule {
  let x = Array::make(n, 0.0)
  let w = Array::make(n, 0.0)
  let count = n.to_double()
  for i in 0..<((n + 1) / 2) {
    // Newton from the usual estimate of the i-th root of the Legendre polynomial.
    let mut z = @det.cos(PI * (i.to_double() + 0.75) / (count + 0.5))
    let mut slope = 1.0
    for _ in 0..<100 {
      let mut p = 1.0
      let mut before = 0.0
      for k in 0..<n {
        let j = k.to_double()
        let next = ((2.0 * j + 1.0) * z * p - j * before) / (j + 1.0)
        before = p
        p = next
      }
      slope = count * (z * p - before) / (z * z - 1.0)
      let step = p / slope
      z -= step
      if step.abs() <= 1.0e-16 {
        break
      }
    }
    let weight = 2.0 / ((1.0 - z * z) * slope * slope)
    x[i] = -z
    x[n - 1 - i] = z
    w[i] = weight
    w[n - 1 - i] = weight
  }
  { x, w, }
}

///|
let gauss4 : Rule = Rule::gauss(4)

///|
let gauss8 : Rule = Rule::gauss(8)

///|
let gauss12 : Rule = Rule::gauss(12)

///|
/// What is integrated over a face, in this order: 1, x, y, z, and then x·n, and x, y, z
/// times x·n.
const MOMENTS : Int32 = 8

///|
/// With what a tensor of inertia needs too: xx, yy, zz, xy, yz and zx times x·n.
const WITH_SECOND : Int32 = 14

///|
/// The integrals of a face over its area.
priv struct Moments {
  sum : FixedArray[Double]
}

///|
fn Moments::new(count : Int32) -> Moments {
  { sum: FixedArray::make(count, 0.0), }
}

///|
fn Moments::add(self : Moments, other : Moments, k : Double) -> Unit {
  for i in 0..<self.sum.length() {
    self.sum[i] += k * other.sum[i]
  }
}

///|
/// The largest difference of the two, each integral against its own scale.
fn Moments::off(self : Moments, other : Moments, scale : Moments) -> Double {
  let mut worst = 0.0
  for i in 0..<self.sum.length() {
    let d = (self.sum[i] - other.sum[i]).abs()
    if d > 0.0 {
      worst = worst.fmax(d / scale.sum[i])
    }
    if d.is_nan() {
      return inf
    }
  }
  worst
}

///|
/// Two rules' closeness, as a share of the face's own integrals, that accepts the finer
/// one: its error is then far below the difference.
const AGREE : Double = 1.0e-11

///|
/// The same along the boundary of a folded surface, whose inner integrals have creases.
const FOLDED_AGREE : Double = 1.0e-9

///|
/// Most halvings of an interval whose rules don't agree.
const MAX_HALVINGS : Int32 = 14

///|
/// The integral of `f` (which adds its values times a weight to a sum) over [a, b],
/// halved until the rules of 8 and 12 points agree to `agree` of `scale`. Whether it
/// did everywhere.
fn integrate(
  f : (Double, Double, Moments) -> Unit raise TessError,
  a : Double,
  b : Double,
  scale : Moments,
  agree : Double,
  into : Moments,
  depth : Int32,
) -> Bool raise TessError {
  let with_rule = (rule : Rule) => {
    let out = Moments::new(scale.sum.length())
    let half = 0.5 * (b - a)
    let mid = 0.5 * (a + b)
    for i, x in rule.x {
      f(mid + half * x, half * rule.w[i], out)
    }
    out
  }
  let coarse = with_rule(gauss8)
  let fine = with_rule(gauss12)
  let agreed = fine.off(coarse, scale) <= agree
  if agreed || depth >= MAX_HALVINGS {
    into.add(fine, 1.0)
    return agreed
  }
  let mid = 0.5 * (a + b)
  let left = integrate(f, a, mid, scale, agree, into, depth + 1)
  let right = integrate(f, mid, b, scale, agree, into, depth + 1)
  left && right
}

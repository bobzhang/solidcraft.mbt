// Whether a tangent strength above 1 folds the surface: `check_folds` and what it uses of
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs. The Bézier patches come of knots
// inserted, as `decompose_to_bez` of nurbs/srf_tool gives them up to rounding.

///|
/// A conditioned side with a strength above 1.
priv struct FoldCheck {
  curve : CurveId
  strength : Double
  along_u : Bool
  end : Int32
  tol : Double
}

///|
const FOLD_LEVELS : Int32 = 6

///|
const FOLD_EXTRA_CELLS : Int32 = 65536

///|
const FOLD_BISECTIONS : Int32 = 24

///|
/// The two derivatives of a patch.
priv struct Slopes {
  du : Bounded3
  dv : Bounded3
}

///|
fn Slopes::along(self : Slopes, along_u : Bool) -> Bounded3 {
  if along_u {
    self.du
  } else {
    self.dv
  }
}

///|
/// A rectangle of parameters.
priv struct Rect {
  u0 : Double
  u1 : Double
  v0 : Double
  v1 : Double
}

///|
priv struct FoldPatch {
  d : Slopes
  rect : Rect
}

///|
/// A line of controls cut into its Bézier pieces, one for each span of `breaks`.
fn bezier_pieces(
  space : @nurbs.Space,
  breaks : Array[Double],
  ctrl : Array[@values.Vec3],
) -> Array[Array[@values.Vec3]] raise {
  let p = space.degree()
  let inner = breaks.iter().drop(1).take(breaks.length() - 2).to_array()
  let (_, points) = @nurbs.insert_to_multiplicity(
    p,
    space.knots(),
    ctrl.map(c => { x: c.x, y: c.y, z: c.z, w: 1.0, }),
    inner,
    p,
  )
  if points.length() != (breaks.length() - 1) * p + 1 {
    raise internal("a patch without knots")
  }
  Array::makei(breaks.length() - 1, i => {
    Array::makei(p + 1, k => vec_of(points[i * p + k]))
  })
}

///|
fn net_reach(net : Array[Array[@values.Vec3]]) -> Double {
  let mut m = 0.0
  for col in net {
    for c in col {
      m = fmax(fmax(fmax(m, c.x.abs()), c.y.abs()), c.z.abs())
    }
  }
  m
}

///|
fn fold_patches(
  su : @nurbs.Space,
  sv : @nurbs.Space,
  net : Array[Array[@values.Vec3]],
  extra : Double,
) -> Array[FoldPatch] raise {
  let p = su.degree()
  let q = sv.degree()
  let e0 = (gamma(16 * (p + q)) * net_reach(net) + extra) * (1.0 + gamma(2))
  if !e0.is_finite() {
    raise internal("a net that is not finite")
  }
  let ub = breaks_of(su)
  let vb = breaks_of(sv)
  // strips along u: strip[i][j][k], the k-th control of the i-th span on the j-th line
  let lines = transpose(net).map(line => bezier_pieces(su, ub, line))
  let out = []
  for i in 0..<(ub.length() - 1) {
    // for each of the span's controls along u, its patches along v
    let rows = Array::makei(p + 1, k => {
      bezier_pieces(sv, vb, lines.map(line => line[i][k]))
    })
    for j in 0..<(vb.length() - 1) {
      let coordinate = (read : (@values.Vec3) -> Double) => {
        let c = []
        for row in rows {
          for point in row[j] {
            c.push(read(point))
          }
        }
        Bounded::{ f: Bernstein2::new(p, q, c), err: e0, }
      }
      let at : Bounded3 = {
        x: coordinate(c => c.x),
        y: coordinate(c => c.y),
        z: coordinate(c => c.z),
      }
      out.push({
        d: { du: at.map(c => c.deriv(true)), dv: at.map(c => c.deriv(false)), },
        rect: { u0: ub[i], u1: ub[i + 1], v0: vb[j], v1: vb[j + 1], },
      })
    }
  }
  out
}

///|
priv enum FoldSign {
  Regular
  Folds
  Open
}

///|
/// Positive where the cell's normal is longer than what the fit may have added to it.
fn fold_q(
  n : Bounded3,
  d : Slopes,
  along_u : Bool,
  tol : Double,
  h : (Double, Double),
  b : Binomials,
) -> Bounded raise {
  let along = d.along(along_u)
  let x = tol * (if along_u { h.1 } else { h.0 })
  n.dot(n, b).add_scaled(along.dot(along, b), -(x * x), b)
}

///|
/// The part of a vector of three along `e`.
fn Bounded3::on(
  self : Bounded3,
  e : @values.Vec3,
  b : Binomials,
) -> Bounded raise {
  self.x.scale(e.x).add(self.y.scale(e.y), b).add(self.z.scale(e.z), b)
}

///|
/// Whether every normal of the cell leans the way its middle one does.
fn regular_along(
  n : Bounded3,
  d : Slopes,
  along_u : Bool,
  tol : Double,
  h : (Double, Double),
  b : Binomials,
) -> Bool raise {
  guard unit(
      v3(n.x.f.eval(0.5, 0.5), n.y.f.eval(0.5, 0.5), n.z.f.eval(0.5, 0.5)),
    )
    is Some(e) else {
    return false
  }
  let ne = n.on(e, b)
  let s = d.along(along_u)
  let mut largest = 0.0
  for i, x in s.x.f.c {
    largest = fmax(
      largest,
      v3(x, s.y.f.c.get(i).unwrap_or(0.0), s.z.f.c.get(i).unwrap_or(0.0)).len(),
    )
  }
  let across = if along_u { h.1 } else { h.0 }
  let floor = (ne.err + tol * across * (largest + s.x.err + s.y.err + s.z.err)) *
    (1.0 + gamma(8))
  ne.is_finite() && floor.is_finite() && ne.f.c.iter().all(c => c > floor)
}

///|
/// Where a polynomial's corner values are among its coefficients.
fn corner_places(f : Bernstein2) -> Array[Int32] {
  [0, f.dv, f.du * (f.dv + 1), f.du * (f.dv + 1) + f.dv]
}

///|
fn fold_sign(q : Bounded) -> FoldSign {
  if !q.is_finite() {
    return Open
  }
  if q.f.c.iter().all(x => x > q.err) {
    return Regular
  }
  if corner_places(q.f).any(i => q.f.c.get(i) is Some(x) && x + q.err <= 0.0) {
    return Folds
  }
  Open
}

///|
/// Whether a cell keeps its sides, by each direction checked.
fn cell_sign(
  d : Slopes,
  orients : Array[(Bool, Double)],
  h : (Double, Double),
  b : Binomials,
) -> FoldSign raise {
  let n = d.du.cross(d.dv, b)
  let mut out = Regular
  for o in orients {
    let (along_u, tol) = o
    if regular_along(n, d, along_u, tol, h, b) {
      continue
    }
    match fold_sign(fold_q(n, d, along_u, tol, h, b)) {
      Regular => ()
      Folds => return Folds
      Open =>
        if folds_across(n, d, along_u, tol, h, b) {
          return Folds
        } else {
          out = Open
        }
    }
  }
  out
}

///|
/// Whether the normal turns over between two corners of the cell while it stays on one line.
fn folds_across(
  n : Bounded3,
  d : Slopes,
  along_u : Bool,
  tol : Double,
  h : (Double, Double),
  b : Binomials,
) -> Bool raise {
  let corners = corner_places(n.x.f)
  let of = (p : Bounded, i : Int32) => p.f.c.get(i).unwrap_or(0.0)
  let at = (i : Int32) => v3(of(n.x, i), of(n.y, i), of(n.z, i))
  // (the last of the longest, as Rust's `max_by`)
  let mut top = corners[0]
  for i in corners {
    if total_cmp(at(i).len(), at(top).len()) >= 0 {
      top = i
    }
  }
  guard unit(at(top)) is Some(e) else { return false }
  let ne = n.on(e, b)
  let value = (i : Int32) => ne.f.c.get(i).unwrap_or(@double.not_a_number)
  let turns = value(top) > ne.err && corners.any(i => value(i) + ne.err <= 0.0)
  if !turns || !ne.is_finite() {
    return false
  }
  let side : Bounded3 = {
    x: n.y.scale(e.z).sub(n.z.scale(e.y), b),
    y: n.z.scale(e.x).sub(n.x.scale(e.z), b),
    z: n.x.scale(e.y).sub(n.y.scale(e.x), b),
  }
  let off = side.dot(side, b)
  let along = d.along(along_u)
  let speed = along.dot(along, b)
  let x = tol * (if along_u { h.1 } else { h.0 })
  let most = (off.f.max_coefficient() + off.err) * (1.0 + gamma(4))
  let least = speed.f.min_coefficient() - speed.err
  off.is_finite() && speed.is_finite() && least > 0.0 && most <= x * x * least
}

///|
/// A piece of a patch, with the same piece at strength 1.
priv struct FoldCell {
  rect : Rect
  h : (Double, Double)
  level : Int32
  d : Slopes
  one : Slopes?
}

///|
fn Slopes::quarter(self : Slopes, upper_u : Bool, upper_v : Bool) -> Slopes {
  {
    du: self.du.map(c => c.quarter(upper_u, upper_v)),
    dv: self.dv.map(c => c.quarter(upper_u, upper_v)),
  }
}

///|
fn FoldCell::quarters(self : FoldCell) -> Array[FoldCell] {
  let { u0, u1, v0, v1, } = self.rect
  let um = (u0 + u1) / 2.0
  let vm = (v0 + v1) / 2.0
  [(false, false), (true, false), (false, true), (true, true)].map(way => {
    let (hu, hv) = way
    {
      rect: {
        u0: if hu {
          um
        } else {
          u0
        },
        u1: if hu {
          u1
        } else {
          um
        },
        v0: if hv {
          vm
        } else {
          v0
        },
        v1: if hv {
          v1
        } else {
          vm
        },
      },
      h: self.h,
      level: self.level + 1,
      d: self.d.quarter(hu, hv),
      one: match self.one {
        Some(o) => Some(o.quarter(hu, hv))
        None => None
      },
    }
  })
}

///|
fn first_cells(
  patches : Array[FoldPatch],
  one : Array[FoldPatch]?,
) -> Array[FoldCell] raise {
  patches.mapi((i, p) => {
    let one = match one {
      Some(ones) => Some(at(ones, i, "the patches at strength 1").d)
      None => None
    }
    {
      rect: p.rect,
      h: (p.rect.u1 - p.rect.u0, p.rect.v1 - p.rect.v0),
      level: 0,
      d: p.d,
      one,
    }
  })
}

///|
/// The knots of both, each as often as the one that has it most.
fn merged_knots(a : ArrayView[Double], b : ArrayView[Double]) -> Array[Double] {
  let out = []
  let count = (v : ArrayView[Double], k : Int32, x : Double) => {
    let mut n = 0
    while k + n < v.length() && v[k + n] == x {
      n = n + 1
    }
    n
  }
  let mut i = 0
  let mut j = 0
  while i < a.length() || j < b.length() {
    let next = if i >= a.length() {
      b[j]
    } else if j >= b.length() {
      a[i]
    } else {
      fmin(a[i], b[j])
    }
    let ca = count(a, i, next)
    let cb = count(b, j, next)
    if ca + cb == 0 {
      break
    }
    for _ in 0..<ca.max(cb) {
      out.push(next)
    }
    i = i + ca
    j = j + cb
  }
  out
}

///|
/// The directions to check, each with the least of its sides' tolerances.
fn orientations(checks : Array[FoldCheck]) -> Array[(Bool, Double)] {
  let out : Array[(Bool, Double)] = []
  for c in checks {
    match out.search_by(o => o.0 == c.along_u) {
      Some(i) => out[i] = (c.along_u, fmin(out[i].1, c.tol))
      None => out.push((c.along_u, c.tol))
    }
  }
  out
}

///|
fn[T] not_proved(c : FoldCheck, largest : Double) -> T raise {
  refuse(StrengthNotProved(curve=c.curve, strength=c.strength, largest~))
}

///|
/// What the check says when the surface at strength 1 is not made: its own failure to fit, else
/// that the strength isn't shown to fit.
fn compared_with(e : Error, first : FoldCheck) -> Error {
  match e {
    Stop::Refused(FitFailed(..)) => e
    Stop::Refused(_) =>
      Stop::Refused(
        StrengthNotProved(
          curve=first.curve,
          strength=first.strength,
          largest=1.0,
        ),
      )
    _ => e
  }
}

///|
/// Refuses the surface where a strength above 1 folds it, or can't be shown not to, with the
/// largest strength shown to fit.
fn check_folds(
  made : Made,
  at_one : () -> Made raise,
  extra : Int32,
) -> Unit raise {
  guard made.checks.get(0) is Some(first) else { return }
  let orients = orientations(made.checks)
  let b = Binomials::new()
  let mut left = extra
  let spend = () => {
    if left == 0 {
      false
    } else {
      left = left - 1
      true
    }
  }
  let patches = fold_patches(made.su, made.sv, made.net, 0.0)
  left = left + patches.length()
  let stack = first_cells(patches, None)
  let mut shown = true
  while stack.pop() is Some(cell) {
    if !spend() {
      not_proved(first, 1.0)
    }
    if cell_sign(cell.d, orients, cell.h, b) is Regular {
      continue
    }
    if cell.level < FOLD_LEVELS {
      stack.append(cell.quarters())
    } else {
      shown = false
      break
    }
  }
  if shown {
    return
  }
  let one = at_one() catch { e => raise compared_with(e, first) }
  // Both surfaces on common knots, cell by cell: a fold is the strength's where strength 1 is
  // shown to have none.
  let on_common = () => {
    let cu = @nurbs.Space::new(
      made.su.degree(),
      merged_knots(made.su.knots(), one.su.knots()),
    )
    let cv = @nurbs.Space::new(
      made.sv.degree(),
      merged_knots(made.sv.knots(), one.sv.knots()),
    )
    let common = (m : Made) => {
      let inserted = (cu.knots().length() - m.su.knots().length()).max(0) +
        (cv.knots().length() - m.sv.knots().length()).max(0)
      let net = embed_net(m.net, m.su, m.sv, cu, cv)
      fold_patches(cu, cv, net, gamma(9 * inserted) * net_reach(m.net))
    }
    (common(made), common(one))
  }
  let (at_sigma, ones) = on_common() catch { _ => not_proved(first, 1.0) }
  left = left + at_sigma.length()
  let stack = first_cells(at_sigma, Some(ones))
  let cells : Array[(FoldCell, Bool)] = []
  while stack.pop() is Some(cell) {
    if !spend() {
      not_proved(first, 1.0)
    }
    let sigma = cell_sign(cell.d, orients, cell.h, b)
    if sigma is Regular {
      continue
    }
    let one = match cell.one {
      Some(o) => cell_sign(o, orients, cell.h, b)
      None => Open
    }
    if one is Regular && (sigma is Folds || cell.level == FOLD_LEVELS) {
      cells.push((cell, sigma is Folds))
    } else if cell.level < FOLD_LEVELS {
      stack.append(cell.quarters())
    }
  }
  if cells.is_empty() {
    return
  }
  let folds = cells.any(c => c.1)
  let mut good = 0.0
  let mut bad = 1.0
  for _ in 0..<FOLD_BISECTIONS {
    let mid = (good + bad) / 2.0
    guard blends_fit(cells, mid, orients, b, spend) is Some(fits) else { break }
    if fits {
      good = mid
    } else {
      bad = mid
    }
  }
  let gap = (c : FoldCheck) => {
    let mut least = @double.infinity
    for it in cells {
      if it.1 != folds {
        continue
      }
      let { u0, u1, v0, v1, } = it.0.rect
      let (lo, hi) = if c.along_u { (v0, v1) } else { (u0, u1) }
      let line = c.end.to_double()
      least = fmin(least, fmin((lo - line).abs(), (hi - line).abs()))
    }
    least
  }
  let mut named = first
  for c in made.checks {
    if gap(c) < gap(named) {
      named = c
    }
  }
  let largest = 1.0 + good * (named.strength - 1.0)
  if folds {
    refuse(StrengthFolds(curve=named.curve, strength=named.strength, largest~))
  }
  not_proved(named, largest)
}

///|
/// Whether every cell keeps its sides `mid` of the way from strength 1 to its strength; `None`
/// where the work runs out.
fn blends_fit(
  cells : Array[(FoldCell, Bool)],
  mid : Double,
  orients : Array[(Bool, Double)],
  b : Binomials,
  spend : () -> Bool,
) -> Bool? raise {
  let blend = (o : Bounded, s : Bounded) => o.add_scaled(s.sub(o, b), mid, b)
  let blend3 = (o : Bounded3, s : Bounded3) => Bounded3::{
    x: blend(o.x, s.x),
    y: blend(o.y, s.y),
    z: blend(o.z, s.z),
  }
  for it in cells {
    let cell = it.0
    guard cell.one is Some(one) else { return Some(false) }
    let stack : Array[FoldCell] = [
      {
        ..cell,
        d: { du: blend3(one.du, cell.d.du), dv: blend3(one.dv, cell.d.dv), },
        one: None,
      },
    ]
    while stack.pop() is Some(c) {
      if !spend() {
        return None
      }
      if cell_sign(c.d, orients, c.h, b) is Regular {
        continue
      }
      if c.level < FOLD_LEVELS {
        stack.append(c.quarters())
      } else {
        return Some(false)
      }
    }
  }
  Some(true)
}

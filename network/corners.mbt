// The corners of a surface with conditions on sides of both directions: `Weighted`,
// `fit_weighted` and what they use of solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
const CORNER_PEAK : Double = 0.171

///|
/// A field of one direction less what the coarse operator across it carries, times the
/// operator's own function across, weighted so that it is 0 on the crossing sides.
priv struct Weighted {
  along_u : Bool
  beta_space : @nurbs.Space
  beta : Array[Double]
  rho_space : @nurbs.Space
  rho : Array[@values.Vec3]
  family : (Bool, Bool)
  crossing : (Bool, Bool)
}

///|
/// The product of the distances from the ends that count, and its slope.
fn distance_product(ends : (Bool, Bool), x : Double) -> (Double, Double) {
  match ends {
    (true, true) => (x * (1.0 - x), 1.0 - 2.0 * x)
    (true, false) => (x, 1.0)
    (false, true) => (1.0 - x, -1.0)
    (false, false) => (1.0, 0.0)
  }
}

///|
fn squared(d : (Double, Double)) -> (Double, Double) {
  (d.0 * d.0, 2.0 * d.0 * d.1)
}

///|
priv struct AlongField {
  rho : (@values.Vec3, @values.Vec3)
  a : (Double, Double)
}

///|
priv struct AcrossField {
  beta : (Double, Double)
  b : (Double, Double)
}

///|
fn Weighted::along(self : Weighted, s : Double) -> AlongField raise {
  {
    rho: (
      eval_points(self.rho_space, self.rho, s, 0),
      eval_points(self.rho_space, self.rho, s, 1),
    ),
    a: squared(distance_product(self.crossing, s)),
  }
}

///|
fn Weighted::across(self : Weighted, t : Double) -> AcrossField raise {
  {
    beta: (
      self.beta_space.eval(self.beta, t, 0),
      self.beta_space.eval(self.beta, t, 1),
    ),
    b: squared(distance_product(self.family, t)),
  }
}

///|
/// The term's derivative, `ds` times along and `dt` times across.
fn Weighted::partial(
  self : Weighted,
  p : AlongField,
  q : AcrossField,
  ds : Int32,
  dt : Int32,
) -> @values.Vec3 {
  let (a, da) = p.a
  let (b, db) = q.b
  let sum = a + b
  let (w, ws, wt, wst) = if self.crossing == (false, false) || !gt(sum, 0.0) {
    (1.0, 0.0, 0.0, 0.0)
  } else {
    let sum2 = sum * sum
    (a / sum, da * b / sum2, -a * db / sum2, da * db * (a - b) / (sum2 * sum))
  }
  let (r, dr) = p.rho
  let (be, dbe) = q.beta
  match (ds, dt) {
    (0, 0) => r.scale(be * w)
    (_, 0) => (dr.scale(w) + r.scale(ws)).scale(be)
    (0, _) => r.scale(dbe * w + be * wt)
    _ =>
      (dr.scale(w) + r.scale(ws)).scale(dbe) +
      (dr.scale(wt) + r.scale(wst)).scale(be)
  }
}

///|
/// A corner between two conditioned sides, and the width its cells start with.
priv struct Corner {
  u : CurveId
  v : CurveId
  at : (Double, Double)
  cell : Double
}

///|
fn breaks_of(space : @nurbs.Space) -> Array[Double] {
  let out : Array[Double] = []
  for k in space.knots() {
    if out.last() != Some(k) {
      out.push(k)
    }
  }
  out
}

///|
/// Adds the numbers of `new` strictly inside 0 to 1 that are not there yet, and counts them.
fn add_breaks(breaks : Array[Double], new : Array[Double]) -> Int32 {
  let mut added = 0
  for x in new {
    if x.is_finite() &&
      x > 0.0 &&
      x < 1.0 &&
      !breaks.any(b => (b - x).abs() < BREAK_GAP) {
      breaks.push(x)
      added = added + 1
    }
  }
  breaks.sort_by(total_cmp)
  added
}

///|
/// Halves the cell at the end `at` until it is no wider than `cell`.
fn graded(breaks : Array[Double], at : Double, cell : Double) -> Unit {
  let n = breaks.length()
  let mut width = if n < 2 {
    0.0
  } else if at <= 0.0 {
    breaks[1] - breaks[0]
  } else {
    breaks[n - 1] - breaks[n - 2]
  }
  let new = []
  while gt(width, cell) && width >= 4.0 * BREAK_GAP {
    width = width / 2.0
    new.push(if at <= 0.0 { width } else { 1.0 - width })
  }
  let _ = add_breaks(breaks, new)
}

///|
/// A place the fit is checked at: its span, and the basis there with its slopes.
priv struct Sample {
  span : Int32
  at : Double
  n0 : (Int32, Array[Double])
  n1 : (Int32, Array[Double])
}

///|
fn samples(space : @nurbs.Space, breaks : Array[Double]) -> Array[Sample] raise {
  let out = []
  for span in 0..<(breaks.length() - 1) {
    let a = breaks[span]
    let b = breaks[span + 1]
    for q in sample_at {
      let at = a + (b - a) * q
      out.push({ span, at, n0: space.basis(at, 0), n1: space.basis(at, 1), })
    }
  }
  out
}

///|
fn dot_basis(
  ctrl : Array[@values.Vec3],
  n : (Int32, Array[Double]),
) -> @values.Vec3 {
  let mut sum = nought
  for k, nk in n.1 {
    if ctrl.get(n.0 + k) is Some(c) {
      sum = sum + c.scale(nk)
    }
  }
  sum
}

///|
/// Every term's two factors at a grid of parameters.
priv struct TermGrid {
  along : Array[Array[AlongField]]
  across : Array[Array[AcrossField]]
}

///|
fn TermGrid::new(
  terms : Array[Weighted],
  us : Array[Double],
  vs : Array[Double],
) -> TermGrid raise {
  {
    along: terms.map(term => {
      (if term.along_u { us } else { vs }).map(x => term.along(x))
    }),
    across: terms.map(term => {
      (if term.along_u { vs } else { us }).map(x => term.across(x))
    }),
  }
}

///|
fn TermGrid::sum(
  self : TermGrid,
  terms : Array[Weighted],
  i : Int32,
  j : Int32,
  du : Int32,
  dv : Int32,
) -> @values.Vec3 {
  let mut sum = nought
  for k, term in terms {
    let (s, t, ds, dt) = if term.along_u {
      (i, j, du, dv)
    } else {
      (j, i, dv, du)
    }
    if self.along[k].get(s) is Some(p) && self.across[k].get(t) is Some(q) {
      sum = sum + term.partial(p, q, ds, dt)
    }
  }
  sum
}

///|
/// The sum of `terms` as one bicubic net, its breaks refined towards the corners until the sum
/// and its slopes are met.
fn fit_weighted(
  terms : Array[Weighted],
  corners : Array[Corner],
  su : @nurbs.Space,
  sv : @nurbs.Space,
  tol_pos : Double,
  tol_der : Double,
) -> (@nurbs.Space, @nurbs.Space, Array[Array[@values.Vec3]]) raise {
  let ub = breaks_of(su)
  let vb = breaks_of(sv)
  let cap = (ub.length() + MAX_SPANS, vb.length() + MAX_SPANS)
  for c in corners {
    graded(ub, c.at.0, c.cell)
    graded(vb, c.at.1, c.cell)
  }
  while true {
    let fu = @nurbs.Space::with_breaks(3, ub)
    let fv = @nurbs.Space::with_breaks(3, vb)
    let iu = @nurbs.Interpolant::complete(fu, ub)
    let iv = @nurbs.Interpolant::complete(fv, vb)
    let cu = iu.conds().to_owned()
    let cv = iv.conds().to_owned()
    let pu = cu.map(c => c.t)
    let pv = cv.map(c => c.t)
    let grid = TermGrid::new(terms, pu, pv)
    let net = @nurbs.tensor_fit(iu, iv, (k, l) => {
      match (cu.get(k), cv.get(l)) {
        (Some(c), Some(d)) => h_of(grid.sum(terms, k, l, c.der, d.der))
        _ => @geom.hpoint_zero
      }
    })
    let gu = samples(fu, ub)
    let gv = samples(fv, vb)
    let xu = gu.map(s => s.at)
    let xv = gv.map(s => s.at)
    let grid = TermGrid::new(terms, xu, xv)
    let failing = []
    let mut worst : (Double, Double, (Double, Double))? = None
    for i, a in gu {
      for j, b in gv {
        let read = (n, m) => vec_of(@nurbs.contract(net, n, m))
        let off = [
          read(a.n0, b.n0).dist(grid.sum(terms, i, j, 0, 0)) / tol_pos,
          read(a.n1, b.n0).dist(grid.sum(terms, i, j, 1, 0)) / tol_der,
          read(a.n0, b.n1).dist(grid.sum(terms, i, j, 0, 1)) / tol_der,
        ]
        let mut k = 0
        let mut ratio = 0.0
        for n, r in off {
          if gt(r, ratio) {
            k = n
            ratio = r
          }
        }
        if ratio > 1.0 || ratio.is_nan() {
          failing.push((i, j))
          if !(worst is Some(w) && !gt(ratio, w.0)) {
            let scale = if k == 0 { tol_pos } else { tol_der }
            worst = Some((ratio, ratio * scale, (a.at, b.at)))
          }
        }
      }
    }
    guard worst is Some((_, off, at)) else {
      return (fu, fv, net.map(c => c.map(vec_of)))
    }
    let rows = TermGrid::new(terms, pu, xv)
    let cols = TermGrid::new(terms, xu, pv)
    let split_u = Array::make((ub.length() - 1).max(0), false)
    let split_v = Array::make((vb.length() - 1).max(0), false)
    let line = (
      interp : @nurbs.Interpolant,
      n : Int32,
      f : (Int32) -> @values.Vec3,
    ) => fit_points(interp, Array::makei(n, f))
    let along_v : Array[(Array[@values.Vec3], Array[@values.Vec3])?] = gv.map(_ => {
      None
    })
    let along_u : Array[(Array[@values.Vec3], Array[@values.Vec3])?] = gu.map(_ => {
      None
    })
    for ij in failing {
      let (i, j) = ij
      let a = gu[i]
      let b = gv[j]
      let exact = (du : Int32, dv : Int32) => grid.sum(terms, i, j, du, dv)
      if along_v[j] is None {
        let n = cu.length()
        along_v[j] = Some(
          (
            line(iu, n, k => rows.sum(terms, k, j, cu[k].der, 0)),
            line(iu, n, k => rows.sum(terms, k, j, cu[k].der, 1)),
          ),
        )
      }
      if along_u[i] is None {
        let n = cv.length()
        along_u[i] = Some(
          (
            line(iv, n, l => cols.sum(terms, i, l, 0, cv[l].der)),
            line(iv, n, l => cols.sum(terms, i, l, 1, cv[l].der)),
          ),
        )
      }
      let misfit = (
        fits : (Array[@values.Vec3], Array[@values.Vec3])?,
        b0 : (Int32, Array[Double]),
        b1 : (Int32, Array[Double]),
        cross : (Int32, Int32),
      ) => {
        guard fits is Some((f0, f1)) else { return @double.infinity }
        let along = if cross.0 == 1 { (0, 1) } else { (1, 0) }
        fmax(
          fmax(
            dot_basis(f0, b0).dist(exact(0, 0)) / tol_pos,
            dot_basis(f0, b1).dist(exact(along.0, along.1)) / tol_der,
          ),
          dot_basis(f1, b0).dist(exact(cross.0, cross.1)) / tol_der,
        )
      }
      let ru = misfit(along_v[j], a.n0, a.n1, (0, 1))
      let rv = misfit(along_u[i], b.n0, b.n1, (1, 0))
      let (cut_u, cut_v) = match (ru > 0.5, rv > 0.5) {
        (false, false) => (true, true)
        both => both
      }
      if cut_u {
        split_u[a.span] = true
      }
      if cut_v {
        split_v[b.span] = true
      }
    }
    let mids = (b : Array[Double], split : Array[Bool]) => {
      let out = []
      for i, s in split {
        if s {
          out.push((b[i] + b[i + 1]) / 2.0)
        }
      }
      out
    }
    let mu = mids(ub, split_u)
    let mv = mids(vb, split_v)
    let added = add_breaks(ub, mu) + add_breaks(vb, mv)
    if added == 0 || ub.length() > cap.0 || vb.length() > cap.1 {
      let near = least_index(corners.length(), k => {
        let c = corners[k]
        fmax((c.at.0 - at.0).abs(), (c.at.1 - at.1).abs())
      })
      guard near is Some(k) else {
        raise internal("a weighted term without a corner")
      }
      refuse(CornerNotFitted(u=corners[k].u, v=corners[k].v, off~))
    }
  } nobreak {
    raise internal("a weighted term without an end")
  }
}

///|
fn transpose(m : Array[Array[@values.Vec3]]) -> Array[Array[@values.Vec3]] {
  let cols = match m.get(0) {
    Some(r) => r.length()
    None => 0
  }
  Array::makei(cols, c => m.map(row => row.get(c).unwrap_or(nought)))
}

///|
/// The net of one pair of spaces in a finer pair.
fn embed_net(
  net : Array[Array[@values.Vec3]],
  su : @nurbs.Space,
  sv : @nurbs.Space,
  tu : @nurbs.Space,
  tv : @nurbs.Space,
) -> Array[Array[@values.Vec3]] raise {
  let cols = net.map(c => embed_points(sv, c, tv))
  transpose(transpose(cols).map(r => embed_points(su, r, tu)))
}

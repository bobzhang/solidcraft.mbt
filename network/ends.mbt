// The surface's derivatives across a side that goes on from a face: `Frame`, `EndCondition`,
// `end_conditions` and `end_frame` of solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
const FIELD_STEPS : Int32 = 32

///|
/// A face at a point of a curve along its edge: its normal, the curve's direction in it, the
/// direction out of it, and its second form on those two.
priv struct Frame {
  n : @values.Vec3
  t : @values.Vec3
  b : @values.Vec3
  form : (Double, Double, Double)
}

///|
/// The face's second form on `a b + c t`.
fn Frame::second(self : Frame, a : Double, c : Double) -> Double {
  let (tt, tb, bb) = self.form
  c * c * tt + 2.0 * a * c * tb + a * a * bb
}

///|
/// A side's condition: along it, how fast the surface leaves in the face (across the side, along
/// it) and what its second derivative has in the face.
priv struct EndCondition {
  end : Int32
  curve : Int32
  order : Int32
  strength : Double
  neighbour : (Int32, Double)?
  /// The four numbers at each curve across, as that curve has them.
  at : Array[Array[Double]]
  /// What to add to the four numbers between the curves across, as splines.
  corr : Array[Array[Double]]
  /// The slope and angle by which each curve across leans off the face.
  lean : Array[(Double, Double)]
}

///|
/// The four numbers a side has of itself: out towards the next curve.
fn EndCondition::natural(
  self : EndCondition,
  us : Array[Track],
  up : Array[Placement],
  frame : Frame,
  x : Double,
) -> Array[Double] raise {
  guard self.neighbour is Some((k, gap)) else { return [0.0, 0.0, 0.0, 0.0] }
  let point = (i : Int32) => {
    at(up, i, "a placement index").point(at(us, i, "a curve index"), x)
  }
  let p = point(self.curve)
  let q = point(k)
  let step = if self.end == 0 { q - p } else { p - q }
  let gap = fmax(gap, 1.0e-12)
  let mut a = step.len() / gap * (if self.end == 0 { 1.0 } else { -1.0 })
  let mut c = step.dot(frame.t) / gap
  if self.strength != 1.0 {
    a = a * self.strength
    c = c * self.strength
  }
  [a, c, 0.0, 0.0]
}

///|
/// The surface's first and second derivatives across the side at `x`, and the face there.
fn EndCondition::derivatives(
  self : EndCondition,
  us : Array[Track],
  up : Array[Placement],
  across : Across?,
  x : Double,
) -> (@values.Vec3, @values.Vec3, Frame) raise {
  let frame = end_frame(us, up, self.curve, x)
  let v = self.natural(us, up, frame, x)
  if across is Some(au) {
    for k, c in self.corr {
      let more : Double = au.space().eval(c, x, 0)
      v[k] = v[k] + more
    }
  }
  guard v is [a, c, kb, kt] else { raise internal("a side's four numbers") }
  let d1 = frame.b.scale(a) + frame.t.scale(c)
  let d2 = frame.n.scale(frame.second(a, c)) +
    frame.b.scale(kb) +
    frame.t.scale(kt)
  (d1, d2, frame)
}

///|
/// The largest the two derivatives are along the side.
fn EndCondition::scale(
  self : EndCondition,
  us : Array[Track],
  up : Array[Placement],
  across : Across?,
) -> (Double, Double) raise {
  let mut big0 = 0.0
  let mut big1 = 0.0
  for k in 0..<=FIELD_STEPS {
    let x = k.to_double() / FIELD_STEPS.to_double()
    let (d1, d2, frame) = self.derivatives(us, up, across, x)
    let out = d1.dot(frame.b) * (if self.end == 0 { 1.0 } else { -1.0 })
    if !gt(out, 0.0) {
      refuse(TangentTurnsBack(curve=at(us, self.curve, "a curve index").id))
    }
    big0 = fmax(big0, d1.len())
    big1 = fmax(big1, d2.len())
  }
  (fmax(big0, 1.0e-9), fmax(fmax(big1, big0 * 1.0e-3), 1.0e-9))
}

///|
/// The face beside curve `i` at the parameter `x`.
fn end_frame(
  us : Array[Track],
  up : Array[Placement],
  i : Int32,
  x : Double,
) -> Frame raise {
  let place = at(up, i, "a placement index")
  let track = at(us, i, "a curve index")
  let p = place.point(track, x)
  let (d1, _) = place.ders(track, x)
  let curve = track.id
  guard track.condition is Some(c) else {
    raise internal("a conditioned curve without its face")
  }
  guard (c.face)(p, d1) is Some(f) else {
    refuse(FaceNotEvaluated(curve~, at=p))
  }
  guard unit(f.normal) is Some(n) else { refuse(FaceNoNormal(curve~)) }
  guard unit(d1 - n.scale(d1.dot(n))) is Some(t) else {
    refuse(AlongNormal(curve~))
  }
  let b = f.outward - n.scale(f.outward.dot(n))
  guard unit(b - t.scale(b.dot(t))) is Some(b) else {
    refuse(NoOutward(curve~))
  }
  { n, t, b, form: f.form, }
}

///|
/// The condition of each end of the curves `ts` that has one, from the curves `os` across them:
/// each of those must leave the face as the condition asks.
fn end_conditions(
  ts : Array[Track],
  tp : Array[Placement],
  own : Array[Double],
  os : Array[Track],
  op : Array[Placement],
  along : Array[Double],
  order : (Int32, Int32),
  size : Double,
  plain : Across?,
) -> (EndCondition?, EndCondition?) raise {
  let one = (end : Int32) => {
    let order = of_end(order, end)
    if order == 0 {
      return None
    }
    Some(end_condition(ts, tp, own, os, op, along, end, order, size))
  }
  // (every curve across is checked at both ends before either end's fields are made)
  let first = one(0)
  let last = one(1)
  let finish = (c : EndCondition?) => {
    guard c is Some(cond) && plain is Some(au) else { return c }
    let diffs : Array[Array[Double]] = [[], [], [], []]
    for j, xj in along {
      guard cond.at.get(j) is Some(at) else { continue }
      let frame = end_frame(ts, tp, cond.curve, xj)
      let natural = cond.natural(ts, tp, frame, xj)
      for k in 0..<4 {
        diffs[k].push(at[k] - natural[k])
      }
    }
    let corr = diffs.map(d => {
      au.fit_numbers(datum => {
        match datum {
          OfCurve(j) => at(d, j, "a crossing")
          _ => 0.0
        }
      })
    })
    Some({ ..cond, corr, })
  }
  (finish(first), finish(last))
}

///|
fn end_condition(
  ts : Array[Track],
  tp : Array[Placement],
  own : Array[Double],
  os : Array[Track],
  op : Array[Placement],
  along : Array[Double],
  end : Int32,
  order : Int32,
  size : Double,
) -> EndCondition raise {
  let nu = ts.length()
  let i = if end == 0 { 0 } else { nu - 1 }
  let own_curve = at(ts, i, "a curve index")
  let here = at(own, i, "a parameter index")
  let neighbour = if nu >= 2 {
    let k = if end == 0 { 1 } else { nu - 2 }
    Some((k, (at(own, k, "a parameter index") - here).abs()))
  } else {
    None
  }
  let ul = own_curve.id
  let values = []
  let leans = []
  for j, vt in os {
    let frame = end_frame(ts, tp, i, at(along, j, "a parameter index"))
    let vl = vt.id
    let place = at(op, j, "a placement index")
    let (d1, d2) = place.ders(vt, here)
    let len = d1.len()
    if !gt(len, 0.0) {
      refuse(NoDirection(v=vl, u=ul))
    }
    let lean = d1.dot(frame.n).abs()
    let degrees = degrees_of(@det.asin(clamp(lean / len, 0.0, 1.0)))
    if lean > @det.sin(TANGENT_TOL) * len {
      refuse(
        LeavesFace(v=vl, u=ul, continuity=own_curve.continuity(), degrees~),
      )
    }
    let a = d1.dot(frame.b)
    let outward = if end == 0 { a } else { -a }
    if outward <= @det.sin(TANGENT_TOL) * len {
      refuse(TurnsBack(v=vl, u=ul))
    }
    let c = d1.dot(frame.t)
    let mut kb = 0.0
    let mut kt = 0.0
    if order >= 2 {
      let tproj = frame.b.scale(a) + frame.t.scale(c)
      let want = frame.second(a, c) / tproj.dot(tproj)
      let (e1, e2) = place.ders_at_one(vt, here)
      let got = e2.dot(frame.n) / e1.dot(e1)
      let scale = fmax(want.abs(), 1.0 / fmax(size, 1.0e-9))
      if (got - want).abs() > CURVATURE_TOL * scale {
        refuse(CurvatureOff(v=vl, u=ul, got~, want~))
      }
      kb = d2.dot(frame.b)
      kt = d2.dot(frame.t)
    }
    values.push([a, c, kb, kt])
    leans.push((lean, degrees))
  }
  {
    end,
    curve: i,
    order,
    strength: own_curve.strength,
    neighbour,
    at: values,
    corr: [],
    lean: leans,
  }
}

///|
/// Rust's `f64::to_degrees`.
fn degrees_of(x : Double) -> Double {
  x * 57.2957795130823208767981548141051703
}

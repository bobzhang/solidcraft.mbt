// Ported from solidcore-kernel/src/nurbs/b_spline_curve/p3.rs (`split_sharp_ends`,
// `cut_sharp_end`, `bounded_scale`) and nurbs/crv_basic.rs (`crv_trim`). The kernel finds the
// smallest radius of curvature with its global solver, here it is sampled.

///|
/// The most cuts at the ends of one curve.
const SHARP_END_CUTS : Int32 = 53

///|
/// Where a curve bends in a radius below the splitting threshold.
priv enum Sharp {
  Nowhere
  AtStart
  AtEnd
  Elsewhere
}

///|
/// The radius of curvature at `u`: 0 where the curve stands still.
fn Nurb::bend_radius(self : Nurb, u : Double) -> Double {
  let d = self.derivs(u, 2)
  let speed = @geom.vector_length(d[1])
  let turn = @geom.vector_length(d[1].cross(d[2]))
  if speed < EFF_ZERO {
    0.0
  } else if turn > 0.0 {
    speed * speed * speed / turn
  } else {
    @double.infinity
  }
}

///|
/// Where the curve bends too sharply: at the end where its smallest radius is.
fn Nurb::sharp(self : Nurb) -> Sharp {
  let span = self.span()
  let box = self.bounds()
  let limit = distance(box.min, box.max) / span.length() / 10000.0
  let ends = (self.bend_radius(span.lo), self.bend_radius(span.hi))
  let mut least = fmin(ends.0, ends.1)
  let mut inside = false
  // the samples stand closer together towards both ends
  let n = 64 * (distinct(self.knots) - 1)
  for i in 1..<n {
    let t = (1.0 - @det.cos(PI * i.to_double() / n.to_double())) / 2.0
    let r = self.bend_radius(span.at(t))
    if r < least {
      least = r
      inside = true
    }
  }
  if !(least < limit) {
    Nowhere
  } else if inside {
    Elsewhere
  } else if ends.0 <= ends.1 {
    AtStart
  } else {
    AtEnd
  }
}

///|
/// `alpha` of `a` and the rest of `b`, a coordinate they share kept as it is (`affine2`).
fn blend(alpha : Double, a : HPoint, b : HPoint) -> HPoint {
  let of = (p : Double, q : Double) => {
    if p == q {
      p
    } else {
      alpha * p + (1.0 - alpha) * q
    }
  }
  { x: of(a.x, b.x), y: of(a.y, b.y), z: of(a.z, b.z), w: of(a.w, b.w), }
}

///|
/// The curve cut in two at `u`, inside its span, by knots put in there; its interior knots
/// are as many as its degree (`joined`).
fn Nurb::cut(self : Nurb, u : Double) -> (Nurb, Nurb)? {
  let p = self.degree
  let pieces = (self.points.length() - 1) / p
  for i in 0..<pieces {
    let (lo, hi) = (at(self.knots, i * p + 1), at(self.knots, (i + 1) * p + 1))
    if !(u > lo && u <= hi) {
      continue
    }
    let row = Array::makei(p + 1, j => self.point(i * p + j))
    let alpha = (u - lo) / (hi - lo)
    let (left, right) = ([row[0]], [row[p]])
    for k in 1..<(p + 1) {
      for j in 0..<(p + 1 - k) {
        row[j] = blend(alpha, row[j + 1], row[j])
      }
      left.push(row[0])
      right.push(row[p - k])
    }
    right.rev_in_place()
    let head = self.points[:i * p].to_owned()
    head.append(left)
    let head_knots = self.knots[:i * p + 1].to_owned()
    for _ in 0..<p {
      head_knots.push(lo)
    }
    for _ in 0..<(p + 1) {
      head_knots.push(u)
    }
    let first = { ..self, points: head, knots: head_knots, }
    let tail = if u == hi {
      self.points[(i + 1) * p:].to_owned()
    } else {
      right.append(self.points[(i + 1) * p + 1:].to_owned())
      right
    }
    if tail.length() <= p {
      return None
    }
    let tail_knots = Array::make(p + 1, u)
    let from = if u == hi { i + 2 } else { i + 1 }
    for k in from..<(pieces + 1) {
      for _ in 0..<p {
        tail_knots.push(at(self.knots, k * p + 1))
      }
    }
    tail_knots.push(self.span().hi)
    return Some((first, { ..self, points: tail, knots: tail_knots, }))
  }
  None
}

///|
/// The curve cut where the longest piece at its start or end that bends gently enough ends,
/// found by halving; none once that piece is within the body's tolerance.
fn Nurb::cut_sharp_end(self : Nurb, at_start : Bool) -> (Nurb, Nurb)? {
  let { lo, hi, } = self.span()
  let mut len = hi - lo
  for ;; {
    len *= 0.5
    let s = if at_start { lo + len } else { hi - len }
    guard s > lo && s < hi && self.cut(s) is Some((a, b)) else { return None }
    let piece = if at_start { a } else { b }
    let box = piece.bounds()
    if !(distance(box.min, box.max) >= BODY_TOL) {
      return None
    }
    if piece.sharp() is Nowhere {
      return Some((a, b))
    }
  }
}

///|
/// The curve cut near an end it bends too sharply at, so that no part does; whole where
/// nothing is sharp, or no cuts help.
fn Nurb::gentle_parts(self : Nurb) -> Array[Nurb] {
  let (head, tail) = ([], [])
  let mut rest = self
  for _ in 0..<(SHARP_END_CUTS + 1) {
    let at_start = match rest.sharp() {
      Nowhere => {
        tail.rev_in_place()
        head.push(rest)
        head.append(tail)
        return head
      }
      AtStart => true
      AtEnd => false
      Elsewhere => return [self]
    }
    guard rest.cut_sharp_end(at_start) is Some((a, b)) else { return [self] }
    if at_start {
      head.push(a)
      rest = b
    } else {
      tail.push(b)
      rest = a
    }
  }
  [self]
}

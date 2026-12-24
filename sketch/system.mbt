// The equations: which unknowns each block reads, the residuals and their
// Jacobian by central differences. Ported from `crates/sketch/src/solver.rs`.

///|
/// A block with the unknowns it reads, in order.
priv struct Equation {
  block : Block
  vars : Array[Int32]
}

///|
/// The place of `v` in the sorted `sorted`, or -1.
fn index_in(sorted : Array[Int32], v : Int32) -> Int32 {
  match sorted.binary_search(v) {
    Ok(i) => i
    Err(_) => -1
  }
}

///|
/// The unknowns the block reads, and whether it reads a constant too.
fn block_vars(sk : Sketch, lay : Layout, b : Block) -> (Array[Int32], Bool) {
  let vars = []
  let mut constant = false
  fn point(p : Int32) {
    let v = lay.var_of(p)
    if v >= 0 {
      vars.push(v)
      vars.push(v + 1)
    } else {
      constant = true
    }
  }

  fn curve(c : Int32) {
    match sk.curves.get(c) {
      Some(k) => {
        for p in k.kind.point_ids() {
          point(p)
        }
        let v = lay.radius_var(c)
        if v >= 0 {
          vars.push(v)
        }
      }
      None => constant = true
    }
  }

  fn line(c : Int32) {
    if sk.is_line(c) {
      curve(c)
    } else {
      constant = true
    }
  }

  fn round(c : Int32) {
    if sk.is_round(c) {
      curve(c)
    } else {
      constant = true
    }
  }

  fn tangent(a : Int32, b : Int32) {
    if sk.is_freeform(a) || sk.is_freeform(b) {
      curve(a)
      curve(b)
    } else if sk.is_line(a) {
      line(a)
      round(b)
    } else if sk.is_line(b) {
      round(a)
      line(b)
    } else {
      round(a)
      round(b)
    }
  }

  match b {
    ArcEnds(c~, a~, b~) => {
      point(c)
      point(a)
      point(b)
    }
    Closure(a~, b~) => {
      point(a)
      point(b)
    }
    Frame(p~, o~, x~, ..) => {
      point(p)
      point(o)
      point(x)
    }
    FrameLength(o~, x~, ..) => {
      point(o)
      point(x)
    }
    FrameRadius(r~, l0=Some(_), ..) => curve(r)
    FrameRadius(r~, o~, x~, ..) => {
      curve(r)
      point(o)
      point(x)
    }
    Carried(m) => {
      point(m.o)
      point(m.x)
    }
    Pattern(d) => {
      for pair in d.pairs {
        point(pair.0)
        point(pair.1)
      }
      for way in [d.ways.0, d.ways.1] {
        if way is (OnLine(l) | Across(l)) {
          line(l)
        }
      }
    }
    TangentAt(_, k, p) => {
      point(p)
      if k is Tangent(a~, b~) {
        tangent(a, b)
      }
    }
    User(_, k) =>
      match k {
        Coincident(p~, q~)
        | HorizontalPoints(p~, q~)
        | VerticalPoints(p~, q~)
        | Distance(p~, q~, ..)
        | DistanceX(p~, q~, ..)
        | DistanceY(p~, q~, ..) => {
          point(p)
          point(q)
        }
        PointOnCurve(p~, c~) | PointAlong(p~, c~, ..) => {
          point(p)
          curve(c)
        }
        Midpoint(p~, l~) => {
          point(p)
          if sk.is_arc(l) {
            curve(l)
          } else {
            line(l)
          }
        }
        PointLineDistance(p~, l~, ..) | LinearDiameter(p~, l~, ..) => {
          point(p)
          line(l)
        }
        LineCircleDistance(l~, c~, ..) => {
          line(l)
          round(c)
        }
        PointCircleDistance(p~, c~, ..) => {
          point(p)
          round(c)
        }
        CircleCircleDistance(a~, b~, ..)
        | Concentric(a~, b~)
        | SlotOverallLength(a~, b~, ..) => {
          round(a)
          round(b)
        }
        Horizontal(l~) | Vertical(l~) | Length(l~, ..) | LineAngle(l~, ..) =>
          line(l)
        ArcSweep(c~, ..)
        | Radius(c~, ..)
        | Diameter(c~, ..)
        | ArcLength(c~, ..) => curve(c)
        Perpendicular(a~, b~) if !(sk.is_line(a) && sk.is_line(b)) => {
          let (l, c) = if sk.is_line(a) { (a, b) } else { (b, a) }
          line(l)
          round(c)
        }
        Parallel(a~, b~)
        | Perpendicular(a~, b~)
        | Collinear(a~, b~)
        | Angle(a~, b~, ..) => {
          line(a)
          line(b)
        }
        Equal(a~, b~) =>
          if sk.is_line(a) {
            line(a)
            line(b)
          } else if sk.curves.get(a) is Some({ kind: Ellipse(..), .. }) {
            curve(a)
            curve(b)
          } else {
            round(a)
            round(b)
          }
        Tangent(a~, b~) => tangent(a, b)
        Smooth(a~, b~) => {
          curve(a)
          curve(b)
        }
        Symmetric(p~, q~, l~) => {
          point(p)
          point(q)
          line(l)
        }
        SymmetricLines(a~, b~, l~) => {
          line(a)
          line(b)
          line(l)
        }
        PatternPoint(p~, q~, center~, directions~, ..) => {
          point(p)
          point(q)
          if center is Some(c) {
            point(c)
          }
          for d in directions {
            guard d is Some(d) else { continue }
            line(d.0)
          }
        }
        PatternRadius(a~, b~) => {
          curve(a)
          curve(b)
        }
        Fix(..) | OffsetDistance(..) | Pierce(..) | PatternSpacing(..) => ()
      }
    Offset(o) => {
      let (points, curves) = o.reads()
      points.each(point)
      curves.each(curve)
    }
  }
  vars.sort()
  vars.dedup()
  (vars, constant)
}

///|
/// The equations of a sketch, each with whether it reads a constant.
fn build_equations(
  sk : Sketch,
  lay : Layout,
  on_curve : Array[(Int32, Int32)],
) -> (Array[Equation], Array[Bool]) {
  let raw = []
  for k, c in sk.curves {
    match c.kind {
      Spline(pts=[a, .., b], periodic=true, control=false, ..) if a != b =>
        raw.push(Closure(a~, b~))
      Arc(c~, a~, b~) if !sk.offset_arc_follows_source(k) =>
        raw.push(ArcEnds(c~, a~, b~))
      _ => ()
    }
  }
  for entry in sk.driven_offsets() {
    raw.push(Offset(entry.1))
  }
  for f, group in sk.frame_rows() {
    let { o, x, .. } = group
    for entry in group.points {
      let (p, at) = entry
      raw.push(Frame(p~, o~, x~, u=at.x, v=at.y, f~))
    }
    let l0 = if group.scale is Fixed { Some(group.length) } else { None }
    if l0 is Some(l0) {
      raw.push(FrameLength(o~, x~, l0~))
    }
    for entry in group.radii {
      raw.push(FrameRadius(r=entry.0, o~, x~, k=entry.1, l0~, f~))
    }
  }
  // The relations that a block for the whole pattern stands for.
  let copied = Set([])
  for entry in sk.driven_patterns() {
    for ci in entry.1 {
      copied.insert(ci)
    }
    raw.push(Pattern(entry.0))
  }
  let held = sk.held_mask()
  let touch = Ref(None)
  for i, c in sk.constraints {
    if c.driven ||
      c.kind is (PatternSpacing(..) | OffsetDistance(..)) ||
      copied.contains(i) ||
      sk.follows_its_source(c.kind) ||
      (held is Some(held) && held[i]) {
      continue
    }
    raw.push(
      match touch_point(sk, c.kind, on_curve, touch) {
        Some(p) => TangentAt(i, c.kind, p)
        None => User(i, c.kind)
      },
    )
  }
  let equations = []
  let reads_constant = []
  for block in raw {
    let (vars, constant) = block_vars(sk, lay, block)
    equations.push({ block, vars, })
    reads_constant.push(constant)
  }
  (equations, reads_constant)
}

///|
/// The slope by unknown `v` of a distance that is 0 and should not be, where
/// the distance itself has none: the direction it opens in. `None` where the
/// central difference serves.
fn State::opening_slope(self : State, b : Block, v : Int32) -> Double? {
  guard b is User(_, k) else { return None }
  let lay = self.lay
  fn point(p : Int32, gradient : @values.Vec2) -> Double {
    let first = lay.var_of(p)
    if first < 0 {
      0.0
    } else if v == first {
      gradient.x
    } else if v == first + 1 {
      gradient.y
    } else {
      0.0
    }
  }

  fn moves(p : Int32) -> Bool {
    let first = lay.var_of(p)
    first >= 0 && (v == first || v == first + 1)
  }

  fn ends(p : Int32, q : Int32) -> Double? {
    let d = self.p(q) - self.p(p)
    if d.len() > TOL {
      return None
    }
    let direction = d.normalized().unwrap_or(@values.vec2(0.6, 0.8))
    Some(point(q, direction) - point(p, direction))
  }

  match k {
    Distance(p~, q~, value~) if value > TOL => ends(p, q)
    Length(l~, value~) if value > TOL =>
      match self.sk.curves.get(l) {
        Some({ kind: Line(a~, b~), .. }) => ends(a, b)
        _ => None
      }
    DistanceX(p~, q~, value~) if value > TOL &&
      (self.p(q).x - self.p(p).x).abs() <= TOL =>
      Some(point(q, @values.vec2_x) - point(p, @values.vec2_x))
    DistanceY(p~, q~, value~) if value > TOL &&
      (self.p(q).y - self.p(p).y).abs() <= TOL =>
      Some(point(q, @values.vec2_y) - point(p, @values.vec2_y))
    CircleCircleDistance(a~, b~, value~, circles~, axis~) => {
      guard axis.dir() is Some(dir) else { return None }
      fn centre(c : Int32) -> Int32 {
        match self.sk.curves.get(c) {
          Some({ kind: Circle(c~, ..) | Arc(c~, ..), .. }) => c
          _ => -1
        }
      }

      let (p, q) = (centre(a), centre(b))
      if p < 0 || q < 0 {
        return None
      }
      let apart = circles.centres_apart(value, self.round(a).1, self.round(b).1)
      if apart <= TOL ||
        !(moves(p) || moves(q)) ||
        apart_along(self.p(p), self.p(q), Some(dir)) > TOL {
        return None
      }
      let sign = if circles is (Crossing | Nested) { -1.0 } else { 1.0 }
      Some(sign * (point(q, dir) - point(p, dir)))
    }
    PointCircleDistance(p~, c~, value~, inside~, far~, axis~) => {
      let (centre, start) = match self.sk.curves.get(c) {
        Some({ kind: Circle(c=centre, ..), .. }) => (centre, -1)
        Some({ kind: Arc(c=centre, a~, ..), .. }) => (centre, a)
        _ => return None
      }
      let apart = apart_for_circle_edge_gap(value, self.round(c).1, inside, far)
      if !(moves(centre) || moves(p)) ||
        (axis is Aligned && apart <= TOL) ||
        apart_along(self.p(centre), self.p(p), axis.dir()) > TOL {
        return None
      }
      let dir = axis.dir().unwrap_or(@values.vec2(0.6, 0.8))
      let (of_point, of_start) = circle_edge_gap_opening(
        self.p(centre),
        if start >= 0 {
          Some(self.p(start))
        } else {
          None
        },
        dir,
        inside,
        far,
      )
      Some(
        point(p, of_point) +
        (if start >= 0 { point(start, of_start) } else { 0.0 }) -
        point(centre, of_point + of_start),
      )
    }
    PointLineDistance(p~, l~, value~) if value > TOL => {
      guard self.sk.curves.get(l) is Some({ kind: Line(a=ai, b=bi), .. }) else {
        return None
      }
      let (a, b) = self.line(l)
      let signed = line_dist(self.p(p), a, b)
      if signed.abs() > TOL {
        return None
      }
      let d = b - a
      let length = d.len()
      if length <= 1.0e-12 {
        return None
      }
      let normal = d
        .perp()
        .scale((if signed < 0.0 { -1.0 } else { 1.0 }) / length)
      let along = (self.p(p) - a).dot(d) / (length * length)
      Some(
        point(p, normal) +
        point(ai, normal.scale(along - 1.0)) -
        point(bi, normal.scale(along)),
      )
    }
    _ => None
  }
}

///|
/// The step a central difference takes: smaller for the direction of a short
/// infinite line.
fn State::difference_step(
  self : State,
  b : Block,
  v : Int32,
  value : Double,
) -> Double {
  let mut step = 1.0e-7 * fmax(value.abs(), 1.0)
  guard b is User(_, kind) else { return step }
  let lines = match kind {
    Angle(a~, b~, ..) => [a, b]
    LineAngle(l~, ..) => [l]
    Horizontal(l~) | Vertical(l~) if self.sk.is_infinite(l) => [l]
    _ => return step
  }
  for l in lines {
    guard self.sk.curves.get(l)
      is Some({ kind: Line(a~, b~), infinite: true, .. }) else {
      continue
    }
    fn depends(p : Int32) {
      let first = self.lay.var_of(p)
      first >= 0 && (v == first || v == first + 1)
    }

    if depends(a) || depends(b) {
      let length = (self.p(b) - self.p(a)).len()
      if length > 0.0 {
        step = fmin(step, length * 1.0e-3)
      }
    }
  }
  fmax(step, value.abs() * EPSILON * 8.0)
}

///|
/// The residuals of the equations, and the equation each row comes from.
fn State::evaluate(
  self : State,
  equations : Array[Equation],
) -> (Array[Double], Array[Int32]) {
  let r = []
  let owner = []
  for i, e in equations {
    self.block_residuals(e.block, r)
    while owner.length() < r.length() {
      owner.push(i)
    }
  }
  (r, owner)
}

///|
/// Call `entry(row, v, d)` for the derivative of each row of one block by each
/// of `vars`, by central differences; the block's row count.
fn State::differentiate(
  self : State,
  b : Block,
  vars : Array[Int32],
  plus : Array[Double],
  minus : Array[Double],
  entry : (Int32, Int32, Double) -> Unit,
) -> Int32 {
  if self.bspline_gradient(b) is Some(grad) {
    for i, v in vars {
      let mut d = 0.0
      for g in grad {
        if g.0 == v {
          d = g.1
        }
      }
      entry(0, i, d)
    }
    return 1
  }
  let x = self.x
  plus.clear()
  self.block_residuals(b, plus)
  let rows = plus.length()
  for i, v in vars {
    if v < 0 {
      continue
    }
    let x0 = x[v]
    let opening = self.opening_slope(b, v)
    let h = self.difference_step(b, v, x0)
    x[v] = x0 + h
    plus.clear()
    self.block_residuals(b, plus)
    x[v] = x0 - h
    minus.clear()
    self.block_residuals(b, minus)
    x[v] = x0
    for k in 0..<rows {
      let d = (plus.get(k).unwrap_or(0.0) - minus.get(k).unwrap_or(0.0)) /
        (2.0 * h)
      entry(k, i, if k == 0 { opening.unwrap_or(d) } else { d })
    }
  }
  rows
}

///|
/// The residuals and their Jacobian by the unknowns `col` gives a column below
/// `ncols` (-1 for none), with the equation of each row.
fn State::local_system(
  self : State,
  equations : Array[Equation],
  col : Array[Int32],
  ncols : Int32,
) -> (Array[Double], @linalg.Mat, Array[Int32]) {
  let (r, owner) = self.evaluate(equations)
  let j = @linalg.Mat::zeros(r.length(), ncols)
  let mut row = 0
  let plus = []
  let minus = []
  for e in equations {
    let vars = e.vars.filter(v => col[v] >= 0 && col[v] < ncols)
    let base = row
    row += self.differentiate(e.block, vars, plus, minus, (k, i, d) => {
      j.set(base + k, col[vars[i]], d)
    })
  }
  (r, j, owner)
}

///|
/// The largest size; infinite where one is no finite number.
fn max_abs(v : Array[Double]) -> Double {
  let mut m = 0.0
  for x in v {
    m = if @values.is_finite(x) { fmax(m, x.abs()) } else { @double.infinity }
  }
  m
}

///|
fn norm2(v : Array[Double]) -> Double {
  let mut sum = 0.0
  for x in v {
    sum += x * x
  }
  sum
}

///|
/// Number the columns: the place in `keep` of each unknown there, -1 for the
/// others of `all`.
fn columns(col : Array[Int32], keep : Array[Int32], all : Array[Int32]) -> Unit {
  for v in all {
    col[v] = -1
  }
  for k, v in keep {
    col[v] = k
  }
}

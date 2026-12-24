// Group members that the solve leaves out. Ported from
// `crates/sketch/src/carried.rs`.
//
// A member point that nothing else reads follows its group's axis: its frame row
// only says where it goes once the axis is known. Those points and radii are left
// out with their rows and placed after the solve, so a group of any size solves
// as fast as its axis does. The analysis means the same: each left-out unknown
// has as many rows as unknowns, and is fixed when the freedoms the axis keeps
// move it by nothing. A relation of a curve of its own among left-out points of
// one group holds wherever the frame puts them, and is left out with them.
//
// The solve moves its unknowns as little as may be, so what moving the members
// would cost is laid on the axis: see `Moments`.

///|
/// What moving a group's axis costs for the members left out. With `w = u + iv`
/// a point's place in the frame, the point moves `(1 − w)·δO + w·δX`; the sums of
/// the squares of the moves are kept here.
priv struct Moments {
  o : Int32
  x : Int32
  /// `Σ|1 − w|²` and `Σ|w|²`.
  outer : Double
  inner : Double
  /// `Σ conj(1 − w)·w`, its real and imaginary parts.
  re : Double
  im : Double
  /// `Σk²` over the radii that grow with the axis.
  radii : Double
}

///|
/// An unknown left out: a point by its place in the frame, or a radius by its
/// share of the group's length, which is the axis' own unless `length` is given.
priv enum CarriedUnit {
  CarriedPoint(Int32, Double, Double)
  CarriedRadius(Int32, Double, length~ : Double?)
}

///|
/// The members of one group that are left out.
priv struct CarriedFrame {
  o : Int32
  x : Int32
  points : Array[CarriedUnit]
  radii : Array[CarriedUnit]
}

///|
/// The members of every group that are left out.
priv struct Carried {
  frames : Array[CarriedFrame]
  /// The relations of curves among left-out points, checked once those are
  /// placed.
  implied : Array[Equation]
}

///|
/// The tests turn this on to keep every member in the solve and compare.
let keep_members_in : Ref[Bool] = Ref(false)

///|
/// A null vector that moves a member by less moves it by nothing.
const STILL : Double = 1.0e-7

///|
fn CarriedFrame::units(self : CarriedFrame) -> Array[CarriedUnit] {
  self.points + self.radii
}

///|
fn CarriedFrame::moments(self : CarriedFrame) -> Moments {
  let mut outer = 0.0
  let mut inner = 0.0
  let mut re = 0.0
  let mut im = 0.0
  let mut radii = 0.0
  for unit in self.points {
    guard unit is CarriedPoint(_, u, v) else { continue }
    // conj(1 − w)·w = (1 − u + iv)(u + iv) = u − u² − v² + iv.
    outer += (1.0 - u) * (1.0 - u) + v * v
    inner += u * u + v * v
    re += u - u * u - v * v
    im += v
  }
  for unit in self.radii {
    if unit is CarriedRadius(_, k, length=None) {
      radii += k * k
    }
  }
  { o: self.o, x: self.x, outer, inner, re, im, radii, }
}

///|
/// The equations without the rows of the group members nothing else reads, and
/// in their place a block that weighs on each group's axis; whether each reads a
/// constant; and what was left out.
fn carry(
  sk : Sketch,
  lay : Layout,
  equations : Array[Equation],
  reads_constant : Array[Bool],
) -> (Array[Equation], Array[Bool], Carried) {
  let none : Carried = { frames: [], implied: [], }
  if sk.groups.is_empty() || keep_members_in.val {
    return (equations, reads_constant, none)
  }
  // By the first unknown of a point or radius: the group whose one row places it,
  // -1 for none and -2 when more than one does.
  let owner = Array::make(lay.n, -1)
  for e in equations {
    let (u, f) = match e.block {
      Frame(p~, f~, ..) => (lay.var_of(p), f)
      FrameRadius(r~, f~, ..) => (lay.radius_var(r), f)
      _ => continue
    }
    if u >= 0 {
      owner[u] = if owner[u] == -1 { f } else { -2 }
    }
  }
  // Still to be left out.
  let open = owner.map(f => f >= 0)
  if !open.contains(true) {
    return (equations, reads_constant, none)
  }
  let readers : Array[Array[Int32]] = Array::makei(lay.n, _ => [])
  let units = equations.mapi((i, e) => {
    let us = []
    for v in e.vars {
      let u = lay.unit(v)
      if us.last() != Some(u) {
        us.push(u)
        readers[u].push(i)
      }
    }
    us
  })
  fn mine(u : Int32, f : Int32) -> Bool {
    u >= 0 && open[u] && owner[u] == f
  }

  // The group whose left-out unknowns the row only places or relates, or -1.
  fn fate(i : Int32) -> Int32 {
    match equations[i].block {
      Frame(p~, f~, ..) => if mine(lay.var_of(p), f) { f } else { -1 }
      FrameRadius(r~, o~, x~, f~, ..) => {
        let (vo, vx) = (lay.var_of(o), lay.var_of(x))
        if mine(lay.radius_var(r), f) &&
          units[i].all(u => u == vo || u == vx || mine(u, f)) {
          f
        } else {
          -1
        }
      }
      // A fixed point does not move with the frame, so the row still binds.
      ArcEnds(..) | Closure(..) if !reads_constant[i] &&
        units[i].get(0) is Some(u) => {
        let f = owner[u]
        if f >= 0 && units[i].all(u => mine(u, f)) {
          f
        } else {
          -1
        }
      }
      _ => -1
    }
  }

  // Take back every unknown read by a row that does not go with it, and look
  // again at the rows that read that one.
  let stack = Array::makei(equations.length(), i => equations.length() - 1 - i)
  while stack.pop() is Some(i) {
    let f = fate(i)
    let close = units[i].filter(u => !(f >= 0 && mine(u, f)))
    for u in close {
      if open[u] {
        open[u] = false
        stack.append(readers[u])
      }
    }
  }
  let place : Map[Int32, CarriedFrame] = Map([])
  let frames = []
  fn frame_of(f : Int32, o : Int32, x : Int32) -> CarriedFrame {
    match place.get(f) {
      Some(frame) => frame
      None => {
        let frame : CarriedFrame = { o, x, points: [], radii: [], }
        place[f] = frame
        frames.push(frame)
        frame
      }
    }
  }

  let implied = []
  let kept = []
  let kept_constant = []
  for i, e in equations {
    let f = fate(i)
    if f < 0 {
      kept.push(e)
      kept_constant.push(reads_constant[i])
      continue
    }
    match e.block {
      Frame(p~, o~, x~, u~, v~, ..) =>
        frame_of(f, o, x).points.push(CarriedPoint(p, u, v))
      FrameRadius(r~, o~, x~, k~, l0~, ..) =>
        frame_of(f, o, x).radii.push(CarriedRadius(r, k, length=l0))
      _ => implied.push(e)
    }
  }
  for frame in frames {
    let (vars, _) = block_vars(
      sk,
      lay,
      FrameLength(o=frame.o, x=frame.x, l0=0.0),
    )
    if vars.is_empty() {
      continue
    }
    kept.push({ block: Carried(frame.moments()), vars, })
    kept_constant.push(vars.length() < 4)
  }
  (kept, kept_constant, { frames, implied, })
}

///|
/// What the left-out members add to the damping of a step: the row and column (in
/// `col`, below `n`) and the weight of each entry.
fn State::damping(
  self : State,
  equations : Array[Equation],
  col : Array[Int32],
  n : Int32,
) -> Array[(Int32, Int32, Double)] {
  let out = []
  for e in equations {
    guard e.block is Carried(m) else { continue }
    let cols = self.lay.axis_columns(m.o, m.x, col, n)
    let w = Array::make(16, 0.0)
    fn add(i : Int32, j : Int32, v : Double) {
      w[4 * i + j] += v
    }

    for k in 0..<2 {
      add(k, k, m.outer)
      add(k + 2, k + 2, m.inner)
    }
    // Between the two ends: the matrix that multiplies by re + i·im.
    let across = [m.re, -m.im, m.im, m.re]
    for i in 0..<2 {
      for j in 0..<2 {
        add(i, j + 2, across[2 * i + j])
        add(j + 2, i, across[2 * i + j])
      }
    }
    if m.radii > 0.0 {
      let d = self.p(m.x) - self.p(m.o)
      let len = d.len()
      if len > 0.0 && @values.is_finite(len) {
        let g = [d.x / len, d.y / len]
        for i in 0..<2 {
          for j in 0..<2 {
            let gg = m.radii * g[i] * g[j]
            add(i, j, gg)
            add(i + 2, j + 2, gg)
            add(i, j + 2, -gg)
            add(i + 2, j, -gg)
          }
        }
      }
    }
    for i, ci in cols {
      for j, cj in cols {
        let v = w[4 * i + j]
        if ci >= 0 && cj >= 0 && v != 0.0 {
          out.push((ci, cj, v))
        }
      }
    }
  }
  out
}

///|
/// The columns of an axis' ends, `o` before `x`; -1 for a coordinate without one
/// below `n`.
fn Layout::axis_columns(
  self : Layout,
  o : Int32,
  x : Int32,
  col : Array[Int32],
  n : Int32,
) -> Array[Int32] {
  let out = []
  for p in [o, x] {
    let v = self.var_of(p)
    for k in 0..<2 {
      out.push(if v >= 0 && col[v + k] < n { col[v + k] } else { -1 })
    }
  }
  out
}

///|
/// Put every left-out member where the axis of its group puts it.
fn Carried::place(self : Carried, s : State) -> Unit {
  for frame in self.frames {
    let (o, x) = (s.p(frame.o), s.p(frame.x))
    let d = x - o
    for unit in frame.points {
      if unit is CarriedPoint(p, u, v) {
        s.set_point(s.lay.var_of(p), o + d.scale(u) + d.perp().scale(v))
      }
    }
    for unit in frame.radii {
      if unit is CarriedRadius(r, k, length~) {
        let at = s.lay.radius_var(r)
        if at >= 0 {
          s.x[at] = k * length.unwrap_or(o.dist(x))
        }
      }
    }
  }
}

///|
/// Per point of `n`: is it left out.
fn Carried::point_mask(self : Carried, n : Int32) -> Array[Bool] {
  let mask = Array::make(n, false)
  for frame in self.frames {
    for unit in frame.points {
      if unit is CarriedPoint(p, _, _) && p >= 0 && p < n {
        mask[p] = true
      }
    }
  }
  mask
}

///|
/// The largest residual of the curves' own relations among left-out points.
fn Carried::implied_residual(self : Carried, s : State) -> Double {
  max_abs(s.evaluate(self.implied).0)
}

///|
/// The groups with an axis end among the sorted unknowns of one component.
fn Carried::in_component(
  self : Carried,
  lay : Layout,
  vars : Array[Int32],
) -> Array[CarriedFrame] {
  self.frames.filter(fr => {
    index_in(vars, lay.var_of(fr.o)) >= 0 ||
    index_in(vars, lay.var_of(fr.x)) >= 0
  })
}

///|
/// Mark the left-out members of the groups whose axis is constant as fixed; the
/// rank of their rows.
fn Carried::settle_constant(
  self : Carried,
  lay : Layout,
  det : Array[Bool],
) -> Int32 {
  let mut rank = 0
  for frame in self.frames {
    if lay.var_of(frame.o) < 0 && lay.var_of(frame.x) < 0 {
      for unit in frame.units() {
        rank += unit.mark(lay, det, true)
      }
    }
  }
  rank
}

///|
/// A pose with what elimination left of its Jacobian: the columns are `col`,
/// below `cols`.
priv struct Freedoms {
  pose : State
  reduced : @linalg.Reduced
  col : Array[Int32]
  cols : Int32
}

///|
/// For the groups `frames` of one component: mark each left-out unknown as fixed
/// when no freedom moves it (no point is in a component free to be moved as a
/// whole, `floating`); the rank of their rows, and whether one so marked is only
/// held by where it is while its axis turns.
fn Freedoms::settle(
  self : Freedoms,
  frames : Array[CarriedFrame],
  floating : Bool,
  det : Array[Bool],
) -> (Int32, Bool) {
  let mut rank = 0
  let mut still_while_turning = false
  let moves = self.axis_moves(frames)
  for f, frame in frames {
    for unit in frame.units() {
      let still = !(floating && unit is CarriedPoint(_, _, _)) &&
        moves[f].all(m => self.moved(unit, frame, m) <= STILL)
      if still && !moves[f].is_empty() {
        still_while_turning = true
      }
      rank += unit.mark(self.pose.lay, det, still)
    }
  }
  (rank, still_while_turning)
}

///|
/// Clear the mark of the left-out unknowns that the freedoms here move.
fn Freedoms::unsettle(
  self : Freedoms,
  frames : Array[CarriedFrame],
  det : Array[Bool],
) -> Unit {
  let moves = self.axis_moves(frames)
  for f, frame in frames {
    for unit in frame.units() {
      if moves[f].any(m => self.moved(unit, frame, m) > STILL) {
        unit.mark(self.pose.lay, det, false) |> ignore
      }
    }
  }
}

///|
/// For each group, how its axis ends move along each freedom that moves them: the
/// moves of `o` and of `x`. An end without a column stays.
fn Freedoms::axis_moves(
  self : Freedoms,
  frames : Array[CarriedFrame],
) -> Array[Array[(@values.Vec2, @values.Vec2)]] {
  let slots = frames.map(fr => {
    self.pose.lay.axis_columns(fr.o, fr.x, self.col, self.cols)
  })
  let wanted = []
  for s in slots {
    for c in s {
      if c >= 0 {
        wanted.push(c)
      }
    }
  }
  wanted.sort()
  wanted.dedup()
  let vectors = if wanted.is_empty() {
    []
  } else {
    self.reduced.null_on(wanted)
  }
  slots.map(s => {
    let out = []
    for n in vectors {
      let m = s.map(c => {
        let k = if c >= 0 { index_in(wanted, c) } else { -1 }
        n.get(k).unwrap_or(0.0)
      })
      if m.any(v => v != 0.0) {
        out.push((@values.vec2(m[0], m[1]), @values.vec2(m[2], m[3])))
      }
    }
    out
  })
}

///|
/// How far the unknown moves (its larger coordinate) when the axis moves by `m`.
fn Freedoms::moved(
  self : Freedoms,
  unit : CarriedUnit,
  frame : CarriedFrame,
  m : (@values.Vec2, @values.Vec2),
) -> Double {
  let e = m.1 - m.0
  match unit {
    CarriedPoint(_, u, v) => {
      let moved = m.0 + e.scale(u) + e.perp().scale(v)
      fmax(moved.x.abs(), moved.y.abs())
    }
    CarriedRadius(_, _, length=Some(_)) => 0.0
    CarriedRadius(_, k, length=None) => {
      let d = self.pose.p(frame.x) - self.pose.p(frame.o)
      let len = d.len()
      if len > 0.0 {
        (k * d.dot(e) / len).abs()
      } else {
        (k * e.len()).abs()
      }
    }
  }
}

///|
/// Mark the unknown as fixed or not; how many numbers it is.
fn CarriedUnit::mark(
  self : CarriedUnit,
  lay : Layout,
  det : Array[Bool],
  fixed : Bool,
) -> Int32 {
  match self {
    CarriedPoint(p, _, _) => {
      let v = lay.var_of(p)
      if v < 0 {
        return 0
      }
      det[v] = fixed
      det[v + 1] = fixed
      2
    }
    CarriedRadius(r, _, ..) => {
      let v = lay.radius_var(r)
      if v < 0 {
        return 0
      }
      det[v] = fixed
      1
    }
  }
}

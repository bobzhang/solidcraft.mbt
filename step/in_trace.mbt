// New in this port: a face's loops followed round its surface, in parameters that go on where
// the surface closes.

///|
/// An edge as a loop runs along it: the edge, and whether from its start to its end.
priv struct Use {
  rim : Int32
  forward : Bool
  /// Where on the edge the loop comes to it and leaves it, for one that a seam is to cut: the
  /// vertices, -1 for the edge's own.
  start : Int32
  stop : Int32
}

///|
fn use_of(rim : Int32, forward : Bool) -> Use {
  { rim, forward, start: -1, stop: -1, }
}

///|
fn reversed_uses(uses : Array[Use]) -> Array[Use] {
  uses.rev().map(u => { ..u, forward: !u.forward, })
}

///|
/// A point of an edge on the surface: the edge's parameter and the surface's.
priv struct Mark {
  t : Double
  a : Double
  b : Double
}

///|
/// One use of a loop, in the order the loop runs.
priv struct Leg {
  use_ : Use
  marks : Array[Mark]
  /// The farthest a point of it is from the surface.
  off : Double
}

///|
/// A loop on its surface.
priv struct Trace {
  legs : Array[Leg]
  /// How many times it goes round in a and in b.
  winds : (Int32, Int32)
  /// The farthest any point of it is from the surface.
  off : Double
}

///|
/// The most points one edge is followed at.
const MAX_MARKS : Int32 = 20_000

///|
/// Follows a loop round a surface. `rims` are the edges its uses name.
fn trace(
  work : Work,
  rims : Array[Rim],
  locus : Locus,
  uses : Array[Use],
) -> Trace raise StepError {
  let legs : Array[Leg] = []
  let mut off = 0.0
  let (pa, pb) = locus.period
  let mut before : (Double, Double)? = None
  let mut from_pole = (false, false)
  for use_ in uses {
    let rim = rims[use_.rim]
    let breaks = rim.breaks()
    let per = if breaks.length() > 500 {
      2
    } else if breaks.length() > 40 {
      4
    } else {
      8
    }
    work.spend(16 * per * breaks.length())
    let ts = [breaks[0]]
    for i in 1..<breaks.length() {
      for k in 1..<(per + 1) {
        ts.push(
          if k == per {
            breaks[i]
          } else {
            breaks[i - 1] +
            (breaks[i] - breaks[i - 1]) * k.to_double() / per.to_double()
          },
        )
      }
    }
    if !use_.forward {
      ts.rev_in_place()
    }
    // Each point from the one before it, with more between two that are far apart.
    let marks : Array[(Mark, Bool, Bool)] = []
    let mut hint = before
    let mut worst = 0.0
    let find = (t : Double, hint : (Double, Double)?) => {
      match locus.locate(rim.point(t), hint) {
        Some(s) => s
        None => raise Refused("an edge that can't be found on its surface")
      }
    }
    for t in ts {
      let todo = [t]
      while todo.last() is Some(t) {
        let s = find(t, hint)
        if marks.last() is Some((m, pole_a, pole_b)) {
          let far = (d : Double, period : Double) => {
            period > 0.0 && d.abs() > 0.2 * period
          }
          if (
              (far(s.a - m.a, pa) && !pole_a && !s.at_pole.0) ||
              (far(s.b - m.b, pb) && !pole_b && !s.at_pole.1)
            ) &&
            todo.length() < 12 {
            todo.push(0.5 * (m.t + t))
            continue
          }
        }
        todo.pop() |> ignore
        if marks.length() > MAX_MARKS {
          raise Refused("an edge with too many turns to follow")
        }
        worst = fmax(worst, s.off)
        marks.push(({ t, a: s.a, b: s.b, }, s.at_pole.0, s.at_pole.1))
        hint = Some((s.a, s.b))
      }
    }
    off = fmax(off, worst)
    if worst > rim.tolerance {
      rim.tolerance = 1.01 * worst
    }
    let n = marks.length()
    // At a pole the undefined parameter is the one the edge comes to it with.
    let settled = marks.map(m => m.0)
    let undefined = (i : Int32, along_a : Bool) => {
      if along_a {
        marks[i].1
      } else {
        marks[i].2
      }
    }
    for along_a in [true, false] {
      let get = (i : Int32) => if along_a { settled[i].a } else { settled[i].b }
      let set = (i : Int32, x : Double) => {
        settled[i] = if along_a {
          { ..settled[i], a: x, }
        } else {
          { ..settled[i], b: x, }
        }
      }
      for i in 1..<(n - 1) {
        if undefined(i, along_a) {
          raise NotCovered(
            "not supported yet: an edge through a pole of its surface",
          )
        }
      }
      if n >= 4 && undefined(n - 1, along_a) {
        let (x1, x2) = (get(n - 2), get(n - 3))
        let (t0, t1, t2) = (
          settled[n - 1].t,
          settled[n - 2].t,
          settled[n - 3].t,
        )
        set(n - 1, x1 + (x1 - x2) * (t0 - t1) / (t1 - t2))
      }
      if n >= 4 && undefined(0, along_a) {
        let period = if along_a { pa } else { pb }
        let (x1, x2) = (get(1), get(2))
        let (t0, t1, t2) = (settled[0].t, settled[1].t, settled[2].t)
        let x = x1 + (x1 - x2) * (t0 - t1) / (t1 - t2)
        // From the end of the use before: along the pole the way that keeps the surface on
        // the left.
        let shift = if period > 0.0 && before is Some((a, b)) {
          let last = if along_a { a } else { b }
          let up = locus.pole_runs_up(settled[0], along_a)
          pole_step(last, x, period, up) - x
        } else {
          0.0
        }
        set(0, x)
        if shift != 0.0 {
          for i in 0..<n {
            set(i, get(i) + shift)
          }
        }
      }
    }
    from_pole = (marks[n - 1].1, marks[n - 1].2)
    before = Some((settled[n - 1].a, settled[n - 1].b))
    legs.push({ use_, marks: settled, off: worst, })
  }
  guard legs is [first, ..] && legs.last() is Some(last) else {
    raise Refused("a loop without edges")
  }
  let start = first.marks[0]
  let end = last.marks[last.marks.length() - 1]
  let turns = (from : Double, to : Double, period : Double, along_a : Bool) => {
    if period <= 0.0 {
      0
    } else if (if along_a { from_pole.0 } else { from_pole.1 }) {
      let up = locus.pole_runs_up(end, along_a)
      nearest_whole((pole_step(to, from, period, up) - from) / period).to_int()
    } else {
      nearest_whole((to - from) / period).to_int()
    }
  }
  {
    legs,
    winds: (turns(start.a, end.a, pa, true), turns(start.b, end.b, pb, false)),
    off,
  }
}

///|
/// The value of `x` by whole periods that comes next after `last`, up or down and not where
/// it is.
fn pole_step(last : Double, x : Double, period : Double, up : Bool) -> Double {
  let tiny = 1.0e-7 * period
  if up {
    let k = ((last + tiny - x) / period).ceil()
    x + k * period
  } else {
    let k = ((last - tiny - x) / period).floor()
    x + k * period
  }
}

///|
/// Which way a loop with the surface on its left runs along the pole it is at: along the low
/// end of b towards higher a, along the high end back; along the ends of a the other way.
fn Locus::pole_runs_up(self : Locus, m : Mark, along_a : Bool) -> Bool {
  if along_a {
    self.low_pole is Some(low) && (m.b - low).abs() < 1.0e-6 * (1.0 + low.abs())
  } else {
    self.right_pole is Some(right) &&
    (m.a - right).abs() < 1.0e-6 * (1.0 + right.abs())
  }
}

///|
/// The loop's points as one polygon.
fn Trace::polygon(self : Trace) -> Array[Vec2] {
  let out = []
  for l in self.legs {
    for m in l.marks {
      out.push(@values.vec2(m.a, m.b))
    }
  }
  out
}

///|
/// Whether a point is inside a polygon.
fn inside(ring : Array[Vec2], p : Vec2) -> Bool {
  let n = ring.length()
  let mut odd = false
  for i in 0..<n {
    let (a, b) = (ring[i], ring[(i + 1) % n])
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y) {
      odd = !odd
    }
  }
  odd
}

///|
/// Whether a point is inside a polygon after whole periods are added to it, and which.
fn inside_after(
  ring : Array[Vec2],
  p : Vec2,
  period : (Double, Double),
) -> (Double, Double)? {
  let mut lo = @values.vec2(inf, inf)
  let mut hi = @values.vec2(-inf, -inf)
  for q in ring {
    lo = @values.vec2(fmin(lo.x, q.x), fmin(lo.y, q.y))
    hi = @values.vec2(fmax(hi.x, q.x), fmax(hi.y, q.y))
  }
  let shifts = (x : Double, lo : Double, hi : Double, period : Double) => {
    let out = []
    if period > 0.0 {
      let mut k = ((lo - x) / period).ceil()
      while x + k * period <= hi && out.length() < 2000 {
        out.push(k * period)
        k += 1.0
      }
    } else {
      out.push(0.0)
    }
    out
  }
  for a in shifts(p.x, lo.x, hi.x, period.0) {
    for b in shifts(p.y, lo.y, hi.y, period.1) {
      if inside(ring, @values.vec2(p.x + a, p.y + b)) {
        return Some((a, b))
      }
    }
  }
  None
}

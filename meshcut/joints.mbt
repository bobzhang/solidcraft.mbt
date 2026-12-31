// The fitted curves made to meet where the section goes on from one to the next. Ported from
// `stitch_ends`, `join_rounds`, `refine_rounds` and what they use of `crates/doc/src/project.rs`.

///|
/// Ends of a sketch's curves no further apart than this are one corner of a profile.
const JOIN : Double = 1.0e-4

///|
/// How far the point is from the curve.
fn Curve::distance(self : Curve, p : Vec2) -> Double {
  match self {
    Line(a, b) => {
      let d = b - a
      let t = if d.len2() > 0.0 {
        fmax(fmin((p - a).dot(d) / d.len2(), 1.0), 0.0)
      } else {
        0.0
      }
      p.dist(a.lerp(b, t))
    }
    Circle(c, r) => (p.dist(c) - r).abs()
    Arc(c, a, b) =>
      if turn_of((p - c).angle(), (a - c).angle()) <=
        turn_of((b - c).angle(), (a - c).angle()) + 1.0e-9 {
        (p.dist(c) - c.dist(a)).abs()
      } else {
        fmin(p.dist(a), p.dist(b))
      }
  }
}

///|
/// Moves ends that are each other's nearest, no further apart than `tol`, to the middle between
/// them. An arc then takes the middle nearest to its own that is as far from both its ends.
fn stitch_ends(curves : Array[Curve], tol : Double) -> Array[Curve] {
  if !(tol > 0.0) {
    return curves
  }
  let ends : Array[(Int32, Vec2)] = []
  for i, g in curves {
    match g {
      Line(a, b) | Arc(_, a, b) => {
        ends.push((i, a))
        ends.push((i, b))
      }
      Circle(_, _) => ()
    }
  }
  let cell = (p : Vec2) => {
    ((p.x / tol).floor().to_int64(), (p.y / tol).floor().to_int64())
  }
  let grid : Map[(Int64, Int64), Array[Int32]] = Map([])
  for k, e in ends {
    let key = cell(e.1)
    match grid.get(key) {
      Some(list) => list.push(k)
      None => grid[key] = [k]
    }
  }
  let nearest = Array::makei(ends.length(), k => {
    let (i, p) = ends[k]
    let (cx, cy) = cell(p)
    let mut best = None
    let mut least = tol
    for dx in [-1L, 0L, 1L] {
      for dy in [-1L, 0L, 1L] {
        for m in grid.get((cx + dx, cy + dy)).unwrap_or([]) {
          let (j, q) = ends[m]
          let d = p.dist(q)
          if j != i && (d < least || (best is None && d <= tol)) {
            best = Some(m)
            least = d
          }
        }
      }
    }
    best
  })
  let moved = Array::makei(ends.length(), k => {
    if nearest[k] is Some(m) && nearest[m] == Some(k) {
      ends[k].1.lerp(ends[m].1, 0.5)
    } else {
      ends[k].1
    }
  })
  let mut at = 0
  curves.map(g => {
    if g is Circle(_, _) {
      return g
    }
    let (a, b) = (moved[at], moved[at + 1])
    at += 2
    match g {
      Arc(c, a0, b0) => {
        if a == a0 && b == b0 {
          return g
        }
        let mid = a.lerp(b, 0.5)
        match (b - a).normalized() {
          Some(u) => {
            let across = u.perp()
            Arc(mid + across.scale((c - mid).dot(across)), a, b)
          }
          None => g
        }
      }
      _ => Line(a, b)
    }
  })
}

///|
/// Has each arc's end meet the line whose end is nearest to it of all, when that is within `tol`.
fn join_rounds_nearest(curves : Array[Curve], tol : Double) -> Array[Curve] {
  for i in 0..<curves.length() {
    guard curves[i] is Arc(c, a, b) else { continue }
    let r = c.dist(a)
    let joined = [a, b].map(end => {
      let mut best : (Int32, Double)? = None
      for j, g in curves {
        if j == i {
          continue
        }
        match g {
          Line(p, q) | Arc(_, p, q) => {
            let gap = fmin(p.dist(end), q.dist(end))
            if best is None || (best is Some((_, least)) && gap < least) {
              best = Some((j, gap))
            }
          }
          Circle(_, _) => ()
        }
      }
      if best is Some((j, gap)) && gap <= tol && curves[j] is Line(p, q) {
        let (line, joint) = met(p, q, end, c, r, tol)
        curves[j] = line
        joint
      } else {
        end
      }
    })
    curves[i] = Arc(c, joined[0], joined[1])
  }
  curves
}

///|
/// Has each arc's ends meet every line that ends within `tol` of them.
fn join_rounds(curves : Array[Curve], tol : Double) -> Array[Curve] {
  for i in 0..<curves.length() {
    guard curves[i] is Arc(c, a, b) else { continue }
    let r = c.dist(a)
    let joined = [a, b].map(end => {
      let mut end = end
      for j in 0..<curves.length() {
        if curves[j] is Line(p, q) && fmin(p.dist(end), q.dist(end)) <= tol {
          let (line, joint) = met(p, q, end, c, r, tol)
          curves[j] = line
          end = joint
        }
      }
      end
    })
    curves[i] = Arc(c, joined[0], joined[1])
  }
  curves
}

///|
/// The line with its end nearest to `end` where it meets the circle, and that point.
fn met(
  p : Vec2,
  q : Vec2,
  end : Vec2,
  c : Vec2,
  r : Double,
  tol : Double,
) -> (Curve, Vec2) {
  if p.dist(end) <= q.dist(end) {
    let joint = line_meets_round(q, p, c, r, tol)
    (Line(joint, q), joint)
  } else {
    let joint = line_meets_round(p, q, c, r, tol)
    (Line(p, joint), joint)
  }
}

///|
/// Where a line from `far` that ends near `near` meets the circle: where it touches it, when it
/// runs into it there, else where it crosses it, else the circle's nearest point.
fn line_meets_round(
  far : Vec2,
  near : Vec2,
  c : Vec2,
  r : Double,
  tol : Double,
) -> Vec2 {
  let nearest = (x : Vec2, y : Vec2) => {
    if x.dist(near) <= y.dist(near) {
      x
    } else {
      y
    }
  }
  let to_middle = c - far
  let span = to_middle.len()
  if span > r && to_middle.normalized() is Some(unit) {
    let reach = (span * span - r * r).sqrt()
    let along = unit.scale(reach * reach / span)
    let side = unit.perp().scale(reach * r / span)
    let tangent = nearest(far + along + side, far + along - side)
    if tangent.dist(near) <= tol + (2.0 * r * tol).sqrt() {
      return tangent
    }
  }
  guard (near - far).normalized() is Some(dir) else { return near }
  let foot = far + dir.scale((c - far).dot(dir))
  let half = r * r - (foot - c).len2()
  if half >= 0.0 {
    let step = dir.scale(half.sqrt())
    return nearest(foot + step, foot - step)
  }
  match (near - c).normalized() {
    Some(unit) => c + unit.scale(r)
    None => near
  }
}

///|
/// Each circle and arc fitted again to the exact crossings near it. Lines go with the arcs they
/// meet; where two arcs meet, both stay as they are if their ends would part.
fn refine_rounds(
  fitted : Array[Curve],
  exact : Array[Vec2],
  size : Double,
) -> Array[Curve] {
  let meet = size * 1.0e-7
  let refits = fitted.map(g => {
    if g is Line(_, _) {
      g
    } else {
      refine_round(g, exact, size * 2.0e-3)
    }
  })
  let stands = fitted.map(g => g is Arc(_, _, _))
  let ends = (g : Curve) => if g is Arc(_, a, b) { [a, b] } else { [] }
  // Where two arcs met: an arc and its end, and the other's.
  let joints = []
  for i in 0..<fitted.length() {
    for j in (i + 1)..<fitted.length() {
      for k, p in ends(fitted[i]) {
        for l, q in ends(fitted[j]) {
          if p.dist(q) <= meet {
            joints.push((i, k, j, l))
          }
        }
      }
    }
  }
  let end_now = (i : Int32, k : Int32) => {
    ends(if stands[i] { refits[i] } else { fitted[i] })[k]
  }
  let mut changed = true
  while changed {
    changed = false
    for joint in joints {
      let (i, k, j, l) = joint
      if end_now(i, k).dist(end_now(j, l)) > JOIN && (stands[i] || stands[j]) {
        stands[i] = false
        stands[j] = false
        changed = true
      }
    }
  }
  let out = fitted.copy()
  for i, g in fitted {
    match g {
      Arc(_, a0, b0) => {
        guard stands[i] && refits[i] is Arc(_, a1, b1) else { continue }
        let moved = (e : Vec2) => {
          if e.dist(a0) <= meet {
            a1
          } else if e.dist(b0) <= meet {
            b1
          } else {
            e
          }
        }
        for j in 0..<out.length() {
          if out[j] is Line(s, t) {
            out[j] = Line(moved(s), moved(t))
          }
        }
        out[i] = refits[i]
      }
      Circle(_, _) => out[i] = refits[i]
      Line(_, _) => ()
    }
  }
  out
}

///|
/// A circle or an arc through the exact crossings near it, when there are enough.
fn refine_round(g : Curve, exact : Array[Vec2], tol : Double) -> Curve {
  let (c, r) = match g {
    Circle(c, r) => (c, r)
    Arc(c, a, _) => (c, c.dist(a))
    Line(_, _) => return g
  }
  let near = exact.filter(p => {
    (p.dist(c) - r).abs() <= tol &&
    (if g is Arc(_, a, b) {
      let from = (a - c).angle()
      turn_of((p - c).angle(), from) <= turn_of((b - c).angle(), from) + 1.0e-9
    } else {
      true
    })
  })
  guard near.length() >= 4 && ls_circle(near) is Some((c2, r2)) else {
    return g
  }
  if c2.dist(c) > tol ||
    (r2 - r).abs() > tol ||
    near.iter().any(p => (p.dist(c2) - r2).abs() > tol * 1.0e-3) {
    return g
  }
  let on = (q : Vec2) => {
    c2 + (q - c).normalized().unwrap_or({ x: 1.0, y: 0.0, }).scale(r2)
  }
  match g {
    Arc(_, a, b) => Arc(c2, on(a), on(b))
    _ => Circle(c2, r2)
  }
}

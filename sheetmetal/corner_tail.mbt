// A panel's outline past the end of a corner two flanges share, where one is taller than the
// other: crates/feature-sheet-metal/src/flat/corner_tail.rs.

///|
/// The outline with its straight side from `from` along the unit `m` for `rise` set back by `by`
/// along `into` from `h` on, up to the edge after it; or to `past`, that edge's line where an
/// earlier step used the edge up. None where the side or a straight edge after it isn't found, or
/// the step can't meet that edge without turning it round.
fn set_back_from(
  region : @values.Region2,
  from : @values.Vec2,
  m : @values.Vec2,
  rise : Double,
  h : Double,
  into : @values.Vec2,
  by : Double,
  past : (@values.Vec2, @values.Vec2)?,
) -> @values.Region2? raise SheetError {
  let segs = region.outer.segs
  let n = segs.length()
  let top = from + m.scale(rise)
  let tol = fmax(rise, 1.0) * 1.0e-9
  let same = (p : @values.Vec2, q : @values.Vec2) => p.dist2(q) <= tol
  let mut side = None
  for k, s in segs {
    if side is None && s is Line(a~, b~) {
      if same(a, from) && same(b, top) {
        side = Some((k, true))
      } else if same(a, top) && same(b, from) {
        side = Some((k, false))
      }
    }
  }
  guard side is Some((k, up)) else { return None }
  let next = if up { (k + 1) % n } else { (k + n - 1) % n }
  let (pa, pb) = match past {
    Some(x) => x
    None => {
      guard at(segs, next) is Line(a~, b~) else { return None }
      (a, b)
    }
  }
  let p = from + m.scale(h)
  let q = p + into.scale(by)
  let w = pb - pa
  let cross = m.cross2(w)
  if cross.abs() <= 1.0e-12 {
    return None
  }
  let ahead = (pa - q).cross2(w) / cross
  let points = if ahead > 0.0 {
    [from, p, q, q + m.scale(ahead)]
  } else {
    let across = into.cross2(w)
    if across.abs() <= 1.0e-12 {
      return None
    }
    [from, p, p + into.scale((pa - p).cross2(w) / across)]
  }
  let end = at(points, points.length() - 1)
  if past is None {
    let kept = if up { pb - end } else { end - pa }
    if !(kept.dot2(w) > 0.0) {
      return None
    }
  } else if end.dist2(top) > tol {
    points.push(top)
  } else {
    put(points, points.length() - 1, top)
  }
  let points = if up { points } else { points.rev() }
  let out : Array[@values.Seg2] = []
  for i, s in segs {
    if i == k {
      for j in 1..<points.length() {
        out.push(Line(a=at(points, j - 1), b=at(points, j)))
      }
    } else if past is None && i == next {
      out.push(if up { Line(a=end, b=pb) } else { Line(a=pa, b=end) })
    } else {
      out.push(s)
    }
  }
  if past is Some(_) && meets_itself(out, tol) {
    return None
  }
  Some({ outer: { segs: out, }, holes: region.holes, })
}

///|
/// Whether a loop of lines and arcs crosses or touches itself anywhere but where its neighbours
/// join (`loop_crosses_itself` of the kernel).
fn meets_itself(
  segs : Array[@values.Seg2],
  tol : Double,
) -> Bool raise SheetError {
  let n = segs.length()
  if !segs.all(s => s is (Line(..) | Arc(..))) {
    return false
  }
  for i in 0..<n {
    for j in (i + 1)..<n {
      let (a, b) = (segs[i], segs[j])
      let joins = (p : @values.Vec2) => {
        (j == i + 1 && p.dist2(a.end()) <= tol) ||
        (i == 0 && j == n - 1 && p.dist2(a.start()) <= tol)
      }
      for p in meetings(a, b) {
        if !joins(p) {
          return true
        }
      }
      for p in [b.start(), b.end()] {
        if off_seg(a, p) <= tol && !joins(p) {
          return true
        }
      }
      for p in [a.start(), a.end()] {
        if off_seg(b, p) <= tol && !joins(p) {
          return true
        }
      }
    }
  }
  false
}

///|
/// The outline with the setback an earlier corner made past the end of the edge `edge` taken away
/// and another made there: `retarget_corner_tail`. The bend's edge runs from `origin` along the
/// unit `dir` for `length`; `old` and `new` are what the corner cuts back.
fn retarget_tail(
  region : @values.Region2,
  edge : (@values.Vec2, @values.Vec2),
  origin : @values.Vec2,
  dir : @values.Vec2,
  length : Double,
  old : Double,
  new : Double,
) -> @values.Region2 raise SheetError {
  let off = (p : @values.Vec2) => dir.cross2(p - origin).abs()
  let (from, end) = if off(edge.0) <= off(edge.1) {
    edge
  } else {
    (edge.1, edge.0)
  }
  guard (end - from).unit2() is Some(direction) else {
    raise Refused("the corner has no length")
  }
  let along = if (from - origin).dot2(dir) < length / 2.0 { dir } else { -dir }
  guard (along - direction.scale(along.dot2(direction))).unit2() is Some(into) else {
    raise Refused("the corner side runs along its bend")
  }
  let rise_axis = if along.left().dot2(direction) > 0.0 {
    along.left()
  } else {
    -along.left()
  }
  let height = from.dist2(end)
  let tol = fmax(height, 1.0) * 1.0e-9
  let same = (p : @values.Vec2, q : @values.Vec2) => p.dist2(q) <= tol
  let old_end = end + into.scale(old)
  let mut restored = region
  let mut past = None
  if old.abs() > 1.0e-12 {
    let steps = []
    for k, s in region.outer.segs {
      if s is Line(a~, b~) {
        if same(a, end) && same(b, old_end) {
          steps.push((k, true))
        } else if same(a, old_end) && same(b, end) {
          steps.push((k, false))
        }
      }
    }
    let count = region.outer.segs.length()
    match steps {
      [] => ()
      [(step, forward)] if count >= 4 => {
        let first = (step + count - 1) % count
        let segs = Array::makei(count, i => {
          region.outer.segs[(first + i) % count]
        })
        let modified = Refused("the corner's previous side trim was modified")
        guard at(segs, 0) is Line(a=a0, b=a1) && at(segs, 2) is Line(a=c0, b=c1) else {
          raise modified
        }
        let (top, connected) = if forward {
          (c1, same(a0, from) && same(a1, end) && same(c0, old_end))
        } else {
          (a0, same(a1, old_end) && same(c0, end) && same(c1, from))
        }
        let next = if forward { 3 } else { count - 1 }
        guard at(segs, next) is Line(a=p0, b=p1) else {
          raise Refused(
            "the edge past the corner's previous trim is not straight",
          )
        }
        if !connected ||
          !same(if forward { p0 } else { p1 }, top) ||
          direction.cross2(top - old_end).abs() > tol ||
          (top - old_end).dot2(direction) <= tol {
          raise modified
        }
        let w = p1 - p0
        let cross = direction.cross2(w)
        guard cross.abs() > 1.0e-12 else {
          raise Refused("the edge past the corner runs along its side")
        }
        let whole = from + direction.scale((p0 - from).cross2(w) / cross)
        if (whole - from).dot2(direction) <= height + tol {
          raise Refused(
            "the corner's previous side trim no longer reaches past the other flange",
          )
        }
        let gone = same(whole, if forward { p1 } else { p0 })
        if gone {
          if count < 6 {
            raise modified
          }
          past = Some((p0, p1))
        }
        let out : Array[@values.Seg2] = [
          if forward {
            Line(a=from, b=whole)
          } else {
            Line(a=whole, b=from)
          },
        ]
        for i in 3..<count {
          if i != next {
            out.push(at(segs, i))
          } else if !gone {
            out.push(
              if forward {
                Line(a=whole, b=p1)
              } else {
                Line(a=p0, b=whole)
              },
            )
          }
        }
        restored = { outer: { segs: out, }, holes: region.holes, }
      }
      _ => raise Refused("the corner's previous side trim is ambiguous")
    }
  }
  let sides = []
  for s in restored.outer.segs {
    guard s is Line(a~, b~) else { continue }
    let top = if same(a, from) {
      b
    } else if same(b, from) {
      a
    } else {
      continue
    }
    let rise = (top - from).dot2(direction)
    if rise > height + tol && direction.cross2(top - from).abs() <= tol {
      sides.push(rise)
    }
  }
  match sides {
    [] => {
      let changed = restored.outer.segs.any(s => {
        let (a, b) = (s.start(), s.end())
        [end, old_end].any(tip => {
          (same(a, tip) && (b - tip).dot2(rise_axis) > tol) ||
          (same(b, tip) && (a - tip).dot2(rise_axis) > tol)
        })
      })
      if changed {
        raise Refused(
          "the corner's taller side was modified; its trim cannot be changed",
        )
      }
      restored
    }
    [rise] =>
      if new.abs() <= 1.0e-12 {
        restored
      } else {
        match
          set_back_from(
            restored, from, direction, rise, height, into, new, past,
          ) {
          Some(r) => r
          None =>
            raise Refused(
              "the edge past the corner's taller side is not straight",
            )
        }
      }
    _ => raise Refused("the corner's taller side is ambiguous")
  }
}

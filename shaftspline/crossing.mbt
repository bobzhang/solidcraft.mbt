// Whether an outline crosses itself: the chords of one tooth against those of all others, by a
// tree of discs around them. Ported from `Ring` of `crates/feature-shaft-spline/src/outline.rs`.

///|
/// One tooth in points, all but the last, and how many times it goes around.
priv struct Ring {
  chain : Array[Point]
  teeth : Int32
}

///|
/// A disc around the chords `first` to `end - 1`.
priv struct Disc {
  centre : Point
  radius : Double
  first : Int32
  end : Int32
}

///|
/// The chords in one leaf of the tree.
const LEAF : Int32 = 4

///|
fn side_of(from : Point, to : Point, p : Point) -> Double {
  (to.x - from.x) * (p.y - from.y) - (to.y - from.y) * (p.x - from.x)
}

///|
fn holding(a : Disc, b : Disc) -> Disc {
  let d = distance(a.centre, b.centre)
  let first = @cmp.minimum(a.first, b.first)
  let end = @cmp.maximum(a.end, b.end)
  if d + b.radius <= a.radius {
    return { ..a, first, end, }
  }
  if d + a.radius <= b.radius {
    return { ..b, first, end, }
  }
  let radius = (d + a.radius + b.radius) / 2.0
  let share = if d > 0.0 { (radius - a.radius) / d } else { 0.0 }
  {
    centre: pt(
      a.centre.x + (b.centre.x - a.centre.x) * share,
      a.centre.y + (b.centre.y - a.centre.y) * share,
    ),
    radius: radius * (1.0 + 1.0e-12),
    first,
    end,
  }
}

///|
fn Ring::pitch(self : Ring) -> Double {
  TAU / self.teeth.to_double()
}

///|
fn Ring::turned(self : Ring, p : Point, turns : Int32) -> Point {
  let turns = (turns % self.teeth + self.teeth) % self.teeth
  if turns == 0 {
    p
  } else {
    rotated(p, self.pitch() * turns.to_double())
  }
}

///|
/// Twice the area inside, negative where the outline runs clockwise.
fn Ring::doubled_area(self : Ring) -> Double {
  let n = self.chain.length()
  let mut tooth = -0.0
  for i, a in self.chain {
    let b = if i + 1 < n {
      self.chain[i + 1]
    } else {
      self.turned(self.chain[0], 1)
    }
    tooth = tooth + (a.x * b.y - b.x * a.y)
  }
  tooth * self.teeth.to_double()
}

///|
/// The points of a tooth with the one before and the one after them.
fn Ring::tooth_with_neighbours(self : Ring, turns : Int32) -> Array[Point] {
  let n = self.chain.length()
  let out = [self.turned(self.chain[n - 1], turns - 1)]
  for p in self.chain {
    out.push(self.turned(p, turns))
  }
  out.push(self.turned(self.chain[0], turns + 1))
  out
}

///|
/// The leaves first, the single root last.
fn Ring::tree(self : Ring, points : Array[Point]) -> Array[Array[Disc]] {
  let m = self.chain.length()
  let leaves = Array::makei((m + LEAF - 1) / LEAF, j => {
    let first = j * LEAF
    let end = @cmp.minimum((j + 1) * LEAF, m)
    let mut x0 = @double.infinity
    let mut y0 = @double.infinity
    let mut x1 = @double.neg_infinity
    let mut y1 = @double.neg_infinity
    for i in (first + 1)..<=(end + 1) {
      let p = points[i]
      x0 = smaller(x0, p.x)
      y0 = smaller(y0, p.y)
      x1 = larger(x1, p.x)
      y1 = larger(y1, p.y)
    }
    let centre = pt((x0 + x1) / 2.0, (y0 + y1) / 2.0)
    let mut radius = 0.0
    for i in (first + 1)..<=(end + 1) {
      radius = larger(radius, distance(points[i], centre))
    }
    Disc::{ centre, radius: radius * (1.0 + 1.0e-12), first, end, }
  })
  let levels = [leaves]
  let mut level = leaves
  while level.length() > 1 {
    let below = level
    level = Array::makei((below.length() + 1) / 2, i => {
      if 2 * i + 1 < below.length() {
        holding(below[2 * i], below[2 * i + 1])
      } else {
        below[2 * i]
      }
    })
    levels.push(level)
  }
  levels
}

///|
/// Whether two chords cross by more than `eps`.
fn Ring::crosses_itself(self : Ring, eps : Double) -> Bool raise Failure {
  let m = self.chain.length()
  if m < 2 {
    return false
  }
  let first = self.tooth_with_neighbours(0)
  let levels = self.tree(first)
  let top = levels.length() - 1
  let root = levels[top][0]
  let mut work = 0L
  let allowed = 400L * m.to_int64() * self.teeth.to_int64() + 10000000L
  let reach = 2.0 * root.radius + eps
  for turns in 0..<=(self.teeth / 2) {
    let (s, c) = @det.sin_cos(self.pitch() * turns.to_double())
    let moved = (p : Point) => pt(p.x * c - p.y * s, p.x * s + p.y * c)
    if turns > 0 && distance(root.centre, moved(root.centre)) > reach {
      continue
    }
    let other = if turns == 0 {
      first
    } else {
      self.tooth_with_neighbours(turns)
    }
    let same = turns == 0
    let waiting = [(top, 0, top, 0)]
    while waiting.pop() is Some((la, ia, lb, ib)) {
      work += 1
      if work > allowed {
        raise Invalid(CrossingCheckTooIntricate)
      }
      let a = levels[la][ia]
      let b = levels[lb][ib]
      let itself = same && la == lb && ia == ib
      if !itself &&
        distance(a.centre, moved(b.centre)) > a.radius + b.radius + eps {
        continue
      }
      let children = (l : Int32, i : Int32) => {
        if l == 0 {
          []
        } else if 2 * i + 1 < levels[l - 1].length() {
          [2 * i, 2 * i + 1]
        } else {
          [2 * i]
        }
      }
      if itself {
        if la == 0 {
          for i in a.first..<a.end {
            for j in (i + 1)..<a.end {
              work += 1
              if chords_cross(first, other, i, j, same, eps) {
                return true
              }
            }
          }
        } else {
          let below = children(la, ia)
          for x, i in below {
            for j in below[x:] {
              waiting.push((la - 1, i, la - 1, j))
            }
          }
        }
        continue
      }
      if la == 0 && lb == 0 {
        for i in a.first..<a.end {
          for j in b.first..<b.end {
            work += 1
            if chords_cross(first, other, i, j, same, eps) {
              return true
            }
          }
        }
      } else if lb == 0 || (la > 0 && a.radius >= b.radius) {
        for i in children(la, ia) {
          waiting.push((la - 1, i, lb, ib))
        }
      } else {
        for i in children(lb, ib) {
          waiting.push((la, ia, lb - 1, i))
        }
      }
    }
  }
  false
}

///|
/// Whether chord `i` of `a` and chord `j` of `b` cross, or the one passes through the other at a
/// corner.
fn chords_cross(
  a : Array[Point],
  b : Array[Point],
  i : Int32,
  j : Int32,
  same : Bool,
  eps : Double,
) -> Bool {
  if same && i == j {
    return false
  }
  let (o, p, q) = (a[i], a[i + 1], a[i + 2])
  let (t, u, v) = (b[j], b[j + 1], b[j + 2])
  let (lp, lu) = (distance(p, q), distance(u, v))
  if lp > eps && lu > eps {
    let (dp, dq) = (side_of(u, v, p) / lu, side_of(u, v, q) / lu)
    let (du, dv) = (side_of(p, q, u) / lp, side_of(p, q, v) / lp)
    if dp * dq < 0.0 &&
      du * dv < 0.0 &&
      dp.abs() > eps &&
      dq.abs() > eps &&
      du.abs() > eps &&
      dv.abs() > eps {
      return true
    }
  }
  let through = (
    before : Point,
    at : Point,
    after : Point,
    from : Point,
    to : Point,
  ) => {
    let length = distance(from, to)
    if !(length > eps) {
      return false
    }
    let off = side_of(from, to, at) / length
    let along = (
        (at.x - from.x) * (to.x - from.x) + (at.y - from.y) * (to.y - from.y)
      ) /
      length
    if !(off.abs() <= eps && along > 2.0 * eps && along < length - 2.0 * eps) {
      return false
    }
    let was = side_of(from, to, before) / length
    let will = side_of(from, to, after) / length
    was * will < 0.0 && was.abs() > eps && will.abs() > eps
  }
  if through(o, p, q, u, v) || through(t, u, v, p, q) {
    return true
  }
  if distance(p, u) <= 2.0 * eps {
    let from_p = (x : Point) => pt(x.x - p.x, x.y - p.y)
    let (back, ahead) = (from_p(o), from_p(q))
    let (other_back, other_ahead) = (from_p(t), from_p(v))
    for d in [back, ahead, other_back, other_ahead] {
      if !(radius_of(d) > 2.0 * eps) {
        return false
      }
    }
    let turn_to = (d : Point) => {
      let cross = back.x * d.y - back.y * d.x
      let dot = back.x * d.x + back.y * d.y
      wrapped(@det.atan2(cross, dot))
    }
    let (sector, x, y) = (
      turn_to(ahead),
      turn_to(other_back),
      turn_to(other_ahead),
    )
    let close = (angle : Double, to : Double) => {
      (angle - to).abs() < 1.0e-9 || (angle - to).abs() > TAU - 1.0e-9
    }
    if close(x, 0.0) || close(x, sector) || close(y, 0.0) || close(y, sector) {
      return false
    }
    return (x < sector) != (y < sector)
  }
  false
}

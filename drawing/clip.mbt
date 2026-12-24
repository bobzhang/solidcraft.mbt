// Ported from crates/geom/src/paper/clip.rs: the lines of a view cut to a rectangle or a circle,
// keeping what lies inside. Each part is the same kind of curve as the whole, a dashed line
// keeps its dashes where they were, and parts that follow one another stay one line.

///|
/// How closely a curve's crossing of the edge is found, in millimetres.
const CUT_MM : Double = 1.0e-9

///|
/// The most halvings one curve takes to find where it crosses the edge.
const MAX_CUT_HALVINGS : Int32 = 4096

///|
/// The nearest to its ends, or to another cut, that a curve is cut (`Seg2::MIN_SPLIT`).
const MIN_SPLIT : Double = 1.0e-9

///|
/// How far inside the edge `p` is: negative outside.
fn Region::depth(self : Region, p : Vec2) -> Double {
  match self {
    Rectangle(min~, max~) =>
      fmin(fmin(fmin(p.x - min.x, max.x - p.x), p.y - min.y), max.y - p.y)
    Circle(centre~, radius~) => radius - p.dist(centre)
  }
}

///|
/// Whether `p` is inside, or on the edge within `EPS`.
fn Region::holds(self : Region, p : Vec2) -> Bool {
  self.depth(p) >= -EPS
}

///|
/// Where `seg` crosses the edge, as parameters between 0 and 1 in order.
fn Region::cuts(self : Region, seg : Seg2) -> Array[Double] raise DrawingError {
  let found = match (self, seg) {
    (Rectangle(min~, max~), Line(a~, b~)) => {
      let d = b - a
      [
        (a.x, d.x, min.x),
        (a.x, d.x, max.x),
        (a.y, d.y, min.y),
        (a.y, d.y, max.y),
      ].filter_map(side => {
        let (from, d, to) = side
        if d != 0.0 {
          Some((to - from) / d)
        } else {
          None
        }
      })
    }
    (Circle(centre~, radius~), Line(a~, b~)) => {
      // From the line's point nearest the centre, half the chord either way. A line within EPS
      // of touching the circle only touches it: one cut there.
      let (d, f) = (b - a, a - centre)
      let t = -f.dot(d) / d.dot(d)
      let gap = radius - (f + d.scale(t)).len()
      if gap.is_nan() || gap < -EPS {
        []
      } else if gap <= EPS {
        [t]
      } else {
        let left = radius * radius - (f + d.scale(t)).len2()
        let half = fmax(left, 0.0).sqrt() / d.len()
        [t - half, t + half]
      }
    }
    (_, Arc(center~, radius~, start~, sweep~)) =>
      self
      .arc_angles(center, radius)
      .map(angle => {
        if sweep > 0.0 {
          rem_euclid(angle - start, TAU) / sweep
        } else {
          rem_euclid(start - angle, TAU) / -sweep
        }
      })
    _ => self.halved(seg)
  }
  let cuts = found.filter(t => finite(t) && t > MIN_SPLIT && t < 1.0 - MIN_SPLIT)
  cuts.sort()
  let kept = []
  for t in cuts {
    if kept.last() is Some(last) && t - last <= MIN_SPLIT {
      continue
    }
    kept.push(t)
  }
  kept
}

///|
/// Where a curve crosses the edge, by halving it while its control points lie either side.
fn Region::halved(
  self : Region,
  seg : Seg2,
) -> Array[Double] raise DrawingError {
  let cuts = []
  let todo = [(seg, 0.0, 1.0)]
  let mut halvings = 0
  while todo.pop() is Some((piece, t0, t1)) {
    let points = control_points(piece)
    let box = Aabb2::from_iter(points.iter())
    if !self.straddles(points, box) {
      continue
    }
    if box.min.dist(box.max) <= CUT_MM {
      // A conic's halves have a parameter of their own: its cut is found by the point.
      cuts.push(
        if seg is Conic(..) {
          seg.closest_param(piece.point_at(0.5))
        } else {
          (t0 + t1) / 2.0
        },
      )
      continue
    }
    halvings += 1
    if halvings > MAX_CUT_HALVINGS {
      raise Invalid(
        "paper scene: not supported yet: a curve this close along a clip's edge (#4890 A8)",
      )
    }
    let (left, right) = piece.split_at(0.5)
    let t = (t0 + t1) / 2.0
    todo.push((right, t, t1))
    todo.push((left, t0, t))
  }
  cuts
}

///|
/// Whether a curve with these control points in this box may cross the edge widened by `EPS`.
fn Region::straddles(self : Region, points : Array[Vec2], box : Aabb2) -> Bool {
  let (lo, hi) = (box.min, box.max)
  match self {
    Rectangle(min~, max~) => {
      let (min, max) = (min - vec2(EPS, EPS), max + vec2(EPS, EPS))
      let across = (at : Double, lo : Double, hi : Double) => {
        lo <= at && at <= hi
      }
      let beside = (lo : Double, hi : Double, min : Double, max : Double) => {
        lo <= max && hi >= min
      }
      (
        (across(min.x, lo.x, hi.x) || across(max.x, lo.x, hi.x)) &&
        beside(lo.y, hi.y, min.y, max.y)
      ) ||
      (
        (across(min.y, lo.y, hi.y) || across(max.y, lo.y, hi.y)) &&
        beside(lo.x, hi.x, min.x, max.x)
      )
    }
    Circle(centre~, radius~) => {
      let r = radius + EPS
      let nearest = vec2(
        fmin(fmax(centre.x, lo.x), hi.x),
        fmin(fmax(centre.y, lo.y), hi.y),
      )
      let farthest = points
        .iter()
        .fold(init=0.0, (far, p) => fmax(far, p.dist(centre)))
      nearest.dist(centre) <= r && farthest >= r
    }
  }
}

///|
/// A curve's control points, within which it lies; none for an arc, which is never halved.
fn control_points(seg : Seg2) -> Array[Vec2] {
  match seg {
    Line(a~, b~) => [a, b]
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Conic(a~, apex~, b~, ..) => [a, apex, b]
    Bezier(points) => points
    Arc(..) => []
  }
}

///|
/// The angles round `center` where the circle of `radius` there meets the edge. Within `EPS` of
/// touching it, a circle only touches: one angle there.
fn Region::arc_angles(
  self : Region,
  center : Vec2,
  radius : Double,
) -> Array[Double] {
  match self {
    Rectangle(min~, max~) => {
      let angles = []
      let touches = (c : Double) => radius - c.abs() * radius <= EPS
      let meets = (c : Double) => (c.abs() - 1.0) * radius <= EPS
      for x in [min.x, max.x] {
        let c = (x - center.x) / radius
        if meets(c) {
          if touches(c) {
            angles.push(@det.acos(signum(c)))
          } else {
            angles.push(@det.acos(c))
            angles.push(-@det.acos(c))
          }
        }
      }
      for y in [min.y, max.y] {
        let s = (y - center.y) / radius
        if meets(s) {
          if touches(s) {
            angles.push(@det.asin(signum(s)))
          } else {
            angles.push(@det.asin(s))
            angles.push(PI - @det.asin(s))
          }
        }
      }
      angles
    }
    Circle(centre=other, radius=r) => {
      let apart = other - center
      let d = apart.len()
      if d == 0.0 || d > radius + r + EPS || d < (radius - r).abs() - EPS {
        return []
      }
      // The cosine rule.
      let cos = (radius * radius + d * d - r * r) / (2.0 * radius * d)
      let half = @det.acos(fmin(fmax(cos, -1.0), 1.0))
      let near = fmin((radius + r - d).abs(), (d - (radius - r).abs()).abs())
      if near <= EPS {
        [apart.angle() + half]
      } else {
        [apart.angle() - half, apart.angle() + half]
      }
    }
  }
}

///|
/// The parts of a stroke inside the region, as strokes in order.
fn Region::cut_stroke(
  self : Region,
  path : Array[Seg2],
  closed : Bool,
  width : Double,
  pattern : Dashes?,
) -> Array[Item] raise DrawingError {
  // How far along the stroke each run of kept parts starts, and its pieces.
  let runs : Array[(Double, Array[Seg2])] = []
  let mut along = 0.0
  // Whether the last part kept reached the end of its piece, or only parts too short to keep
  // came after it.
  let mut going = false
  let mut whole = true
  for seg in path {
    let bounds = [0.0, ..self.cuts(seg), 1.0]
    for i in 1..<bounds.length() {
      let piece = seg.part(bounds[i - 1], bounds[i])
      let length = piece.length()
      let from = along
      along += length
      if !self.holds(piece.point_at(0.5)) {
        going = false
        whole = false
        continue
      }
      if length <= EPS {
        continue
      }
      if going &&
        runs.last() is Some((_, run)) &&
        run.last() is Some(last) &&
        meet(last, piece) {
        run.push(piece)
      } else {
        runs.push((from, [piece]))
      }
      going = true
    }
  }
  let dashes = (from : Double) => {
    pattern.map(d => {
      let phase = rem_euclid(d.phase + from, sum(d.lengths))
      { lengths: d.lengths, phase, }
    })
  }
  if whole {
    return [Stroke(path~, closed~, width~, pattern=dashes(0.0))]
  }
  // Across the seam of a closed one: the run that reached the end, then the one from the start,
  // where they meet and the dashes go on.
  let continuous = match pattern {
    None => true
    Some(d) => {
      let period = sum(d.lengths)
      let drift = rem_euclid(along, period)
      drift <= EPS || drift >= period - EPS
    }
  }
  if closed &&
    going &&
    continuous &&
    runs is [(from, first), .., (_, last)] &&
    from <= EPS &&
    last.last() is Some(a) &&
    first.get(0) is Some(b) &&
    meet(a, b) {
    last.append(first)
    ignore(runs.remove(0))
  }
  runs.map(run => {
    Stroke(path=run.1, closed=false, width~, pattern=dashes(run.0))
  })
}

///|
/// A view's lines cut to the region, each on its own.
fn Region::cut(
  self : Region,
  items : Array[Item],
) -> Array[Item] raise DrawingError {
  let out = []
  for item in items {
    match item {
      Stroke(path~, closed~, width~, pattern~) =>
        out.append(
          self.cut_stroke(path, closed, width, pattern) catch {
            e => raise Invalid("its region can't be cut: \{e.message()}")
          },
        )
      Fill(loops) => if self.takes(loops) { out.push(item) }
      _ => raise NotYet("a detail view of more than lines and filled areas")
    }
  }
  out
}

///|
/// Whether a filled area lies wholly inside, or wholly outside: along the edge within `EPS` it is
/// either.
fn Region::takes(
  self : Region,
  loops : Array[Array[Seg2]],
) -> Bool raise DrawingError {
  let crossing : DrawingError = NotYet(
    "a filled area across the edge of a detail view",
  )
  let mut inside : Bool? = None
  for path in loops {
    for seg in path {
      let bounds = [0.0, ..self.cuts(seg), 1.0]
      for i in 1..<bounds.length() {
        let depth = self.depth(seg.part(bounds[i - 1], bounds[i]).point_at(0.5))
        if depth.abs() <= EPS {
          continue
        }
        let here = depth > 0.0
        if inside is Some(before) && before != here {
          raise crossing
        }
        inside = Some(here)
      }
    }
  }
  if inside is Some(true) {
    return true
  }
  // All of it outside, it may still go round the edge; all of it along the edge, it fills it.
  let middle = match self {
    Rectangle(min~, max~) => (min + max).scale(0.5)
    Circle(centre~, ..) => centre
  }
  let rings : Array[@values.Loop2] = loops.map(segs => { segs, })
  let around = rings.iter().filter(ring => ring.contains(middle)).count() % 2 ==
    1
  if around && inside is Some(false) {
    raise crossing
  }
  around
}

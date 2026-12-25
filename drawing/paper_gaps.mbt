// Ported from crates/feature-drawing/src/paper_gaps.rs and the `GapCutter` of
// drawing_centre_mark.rs: strokes on paper cut where dimension lines and texts cross them.

///|
const GAP_LIMIT : Double = 100000.0

///|
const GAP_EPS : Double = 1.0e-9

///|
/// Cross products carry two lengths; this compares them as an angle.
const GAP_ANGLE_EPS : Double = 3.552713678800501e-15

///|
/// The most lines and boxes that strokes are cut around.
const MAX_OBSTACLES : Int32 = 100000

///|
/// How far a centre mark's stroke stays off a dimension line or a text.
const CENTRE_GAP_MM : Double = 1.0

///|
/// What a sheet's centre marks are cut around.
priv struct GapObstacles {
  lines : Array[(Vec2, Vec2)]
  boxes : Array[(Vec2, Vec2, Vec2, Vec2)]
}

///|
/// Adds a dimension's lines and texts, `by` from its view's middle.
fn GapObstacles::add(self : GapObstacles, laid : Laid, by : Vec2) -> Unit {
  for line in laid.lines {
    for i in 1..<line.length() {
      let (a, b) = (line[i - 1], line[i])
      if a != b {
        self.lines.push((a + by, b + by))
      }
    }
  }
  for box in laid.boxes {
    self.boxes.push((box.0 + by, box.1 + by, box.2 + by, box.3 + by))
  }
}

///|
fn gap_point(p : Vec2) -> Bool {
  p.is_finite() && p.x.abs() <= GAP_LIMIT && p.y.abs() <= GAP_LIMIT
}

///|
fn bad_gap() -> DrawingError {
  Invalid("centre mark: invalid or excessive paper gap geometry")
}

///|
fn gap_line(p : Vec2, q : Vec2) -> Vec2 raise DrawingError {
  let edge = q - p
  if !gap_point(p) || !gap_point(q) || edge.len() <= GAP_EPS {
    raise bad_gap()
  }
  edge
}

///|
/// A convex box's corners, its edges and which way it turns.
fn gap_box(
  corners : (Vec2, Vec2, Vec2, Vec2),
) -> (Array[Vec2], Array[Vec2], Double) raise DrawingError {
  let points = [corners.0, corners.1, corners.2, corners.3]
  let edges = Array::makei(4, i => points[(i + 1) % 4] - points[i])
  if !points.all(gap_point) || edges.any(e => e.len() <= GAP_EPS) {
    raise bad_gap()
  }
  let sign = signum(cross2(edges[0], edges[1]))
  for i in 0..<4 {
    let (a, b) = (edges[i], edges[(i + 1) % 4])
    if sign == 0.0 || sign * cross2(a, b) <= GAP_ANGLE_EPS * a.len() * b.len() {
      raise bad_gap()
    }
  }
  (points, edges, sign)
}

///|
/// What is left of `[0, 1]` without the parts in `cuts`, shorter than `GAP_EPS` left out for a
/// stroke `length` long.
fn left_of(
  cuts : Array[(Double, Double)],
  length : Double,
) -> Array[(Double, Double)] {
  cuts.sort_by((a, b) => a.0.compare(b.0))
  let out = []
  let mut from = 0.0
  for cut in cuts {
    let (lo, hi) = cut
    if lo > from && (lo - from) * length > GAP_EPS {
      out.push((from, lo))
    }
    from = fmax(from, hi)
  }
  if (1.0 - from) * length > GAP_EPS {
    out.push((from, 1.0))
  }
  out
}

///|
/// The obstacles that can come near a stroke within `reach`. A box with a narrow corner reaches
/// farther than its margin and always counts.
fn GapObstacles::near(self : GapObstacles, reach : Aabb2) -> GapObstacles {
  let pad = 1.0e-7
  let meets = (points : Array[Vec2], by : Double) => {
    Aabb2::from_iter(points.iter()).inflated(by).meets(reach)
  }
  {
    lines: self.lines.filter(l => meets([l.0, l.1], CENTRE_GAP_MM + pad)),
    boxes: self.boxes.filter(b => {
      let points = [b.0, b.1, b.2, b.3]
      let edges = Array::makei(4, i => points[(i + 1) % 4] - points[i])
      let wide = Array::makei(4, i => i).all(i => {
        let (e, f) = (edges[i], edges[(i + 1) % 4])
        cross2(e, f).abs() >= 0.5 * e.len() * f.len()
      })
      !wide || meets(points, 4.0 * CENTRE_GAP_MM + pad)
    }),
  }
}

///|
/// The line from `a` to `b` cut around the obstacles: its pieces, each with where it starts along
/// the line.
fn GapObstacles::cut(
  self : GapObstacles,
  a : Vec2,
  b : Vec2,
) -> Array[(Seg2, Double)] raise DrawingError {
  let margin = CENTRE_GAP_MM
  if !gap_point(a) ||
    !gap_point(b) ||
    self.lines.length() + self.boxes.length() > MAX_OBSTACLES {
    raise bad_gap()
  }
  let d = b - a
  let length = d.len()
  if length <= GAP_EPS {
    raise bad_gap()
  }
  let near = self.near(Aabb2::from_iter([a, b].iter()))
  let cuts : Array[(Double, Double)] = []
  for line in near.lines {
    let (p, q) = line
    let e = gap_line(p, q)
    let denominator = cross2(d, e)
    if denominator.abs() <= GAP_ANGLE_EPS * length * e.len() {
      if cross2(p - a, d).abs() <= GAP_EPS * length {
        let first = (p - a).dot(d) / d.len2()
        let second = (q - a).dot(d) / d.len2()
        let lo = fmax(fmin(first, second) - margin / length, 0.0)
        let hi = fmin(fmax(first, second) + margin / length, 1.0)
        if lo < hi {
          cuts.push((lo, hi))
        }
      }
      continue
    }
    let t = cross2(p - a, e) / denominator
    let u = cross2(p - a, d) / denominator
    if t >= 0.0 && t <= 1.0 && u >= 0.0 && u <= 1.0 {
      cuts.push(
        (fmax(t - margin / length, 0.0), fmin(t + margin / length, 1.0)),
      )
    }
  }
  for corners in near.boxes {
    let (points, edges, sign) = gap_box(corners)
    let mut lo = 0.0
    let mut hi = 1.0
    for i, p in points {
      let edge = edges[i]
      let c = sign * cross2(edge, a - p) + margin * edge.len()
      let slope = sign * cross2(edge, d)
      if slope.abs() <= GAP_ANGLE_EPS * edge.len() * length {
        if c < 0.0 {
          lo = 1.0
          hi = 0.0
          break
        }
      } else if slope > 0.0 {
        lo = fmax(lo, -c / slope)
      } else {
        hi = fmin(hi, -c / slope)
      }
    }
    if lo < hi && hi > 0.0 && lo < 1.0 {
      cuts.push((fmax(lo, 0.0), fmin(hi, 1.0)))
    }
  }
  left_of(cuts, length).map(piece => {
    let (from, to) = piece
    let end = if to == 1.0 { b } else { a + d.scale(to) }
    (Seg2::Line(a=a + d.scale(from), b=end), from * length)
  })
}

///|
/// An arc cut as a line is.
fn GapObstacles::cut_arc(
  self : GapObstacles,
  centre : Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
) -> Array[(Seg2, Double)] raise DrawingError {
  let margin = CENTRE_GAP_MM
  if !gap_point(centre) ||
    !finite(radius) ||
    radius <= GAP_EPS ||
    centre.x.abs() + radius > GAP_LIMIT ||
    centre.y.abs() + radius > GAP_LIMIT ||
    !finite(start) ||
    !finite(sweep) ||
    sweep.abs() <= GAP_EPS ||
    sweep.abs() > TAU ||
    self.lines.length() + self.boxes.length() > MAX_OBSTACLES {
    raise bad_gap()
  }
  let reach = vec2(radius, radius)
  let near = self.near(
    Aabb2::from_iter([centre - reach, centre + reach].iter()),
  )
  let length = radius * sweep.abs()
  // Where on the arc an angle lies: ahead of its start, and a turn behind that, so that a gap just
  // before the start still trims it.
  let fractions = (angle : Double) => {
    let ahead = rem_euclid(signum(sweep) * (angle - start), TAU) / sweep.abs()
    [ahead, ahead - TAU / sweep.abs()]
  }
  let at = (t : Double) => start + sweep * t
  let cuts : Array[(Double, Double)] = []
  let half = margin / length
  for line in near.lines {
    let (p, q) = line
    let e = gap_line(p, q)
    let w = p - centre
    let (qa, qb, qc) = (e.len2(), 2.0 * w.dot(e), w.len2() - radius * radius)
    let disc = qb * qb - 4.0 * qa * qc
    if disc < 0.0 {
      continue
    }
    let root = disc.sqrt()
    for u in [(-qb - root) / (2.0 * qa), (-qb + root) / (2.0 * qa)] {
      if !(u >= 0.0 && u <= 1.0) {
        continue
      }
      let point = w + e.scale(u)
      for t in fractions(@det.atan2(point.y, point.x)) {
        let (lo, hi) = (fmax(t - half, 0.0), fmin(t + half, 1.0))
        if lo < hi {
          cuts.push((lo, hi))
        }
      }
    }
  }
  for corners in near.boxes {
    let (points, edges, sign) = gap_box(corners)
    // Inside an edge's half plane, moved out by the margin, where a cos + b sin + d >= 0.
    let terms = Array::makei(4, i => {
      let (p, edge) = (points[i], edges[i])
      (
        -sign * radius * edge.y,
        sign * radius * edge.x,
        sign * cross2(edge, centre - p) + margin * edge.len(),
      )
    })
    let breaks = [0.0, 1.0]
    for term in terms {
      let (a, b, d) = term
      let r = @det.hypot(a, b)
      if r <= GAP_EPS || d.abs() > r {
        continue
      }
      let phase = @det.atan2(b, a)
      let spread = @det.acos(fmin(fmax(-d / r, -1.0), 1.0))
      for angle in [phase - spread, phase + spread] {
        for t in fractions(angle) {
          if t >= 0.0 && t <= 1.0 {
            breaks.push(t)
          }
        }
      }
    }
    breaks.sort_by((a, b) => a.compare(b))
    for i in 1..<breaks.length() {
      let (lo, hi) = (breaks[i - 1], breaks[i])
      if hi - lo <= 0.0 {
        continue
      }
      let middle = at((lo + hi) / 2.0)
      let (cos, sin) = (@det.cos(middle), @det.sin(middle))
      if terms.all(term => term.0 * cos + term.1 * sin + term.2 >= 0.0) {
        cuts.push((lo, hi))
      }
    }
  }
  left_of(cuts, length).map(piece => {
    let (from, to) = piece
    (
      Seg2::Arc(
        center=centre,
        radius~,
        start=at(from),
        sweep=sweep * (to - from),
      ),
      from * length,
    )
  })
}

///|
/// Centre marks' strokes cut around the obstacles, their dashes going on as if they weren't.
fn GapObstacles::cut_items(
  self : GapObstacles,
  items : Array[Item],
) -> Array[Item] raise DrawingError {
  let out = []
  for item in items {
    guard item
      is Stroke(path=[seg], closed=false, width~, pattern=Some(pattern)) else {
      out.push(item)
      continue
    }
    let pieces = match seg {
      Line(a~, b~) => self.cut(a, b)
      Arc(center~, radius~, start~, sweep~) =>
        self.cut_arc(center, radius, start, sweep)
      _ => {
        out.push(item)
        continue
      }
    }
    let period = pattern.lengths.fold(init=0.0, (sum, l) => sum + l)
    for piece in pieces {
      out.push(
        Stroke(
          path=[piece.0],
          closed=false,
          width~,
          pattern=Some({
            lengths: pattern.lengths,
            phase: rem_euclid(pattern.phase + piece.1, period),
          }),
        ),
      )
    }
  }
  out
}

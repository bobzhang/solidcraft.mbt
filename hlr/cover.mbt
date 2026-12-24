// Pieces that lie on others, from `solidcore-hlr/src/hlr.rs`.

///|
/// A chord of a visible or hidden piece.
priv struct Cover {
  line : Int32
  piece : Int32
  state : Visibility
  a : Pair
  b : Pair
  sag : Double
}

///|
/// Whether a piece of visibility `own` is hidden by this one's lying on it: visible ones hide hidden and
/// uncertain pieces; a duplicate of a visible or hidden piece on an earlier line is dropped, and so is one of
/// an earlier hidden piece of the same line (the way back of a circle seen edge-on).
fn Cover::hides(
  self : Cover,
  line : Int32,
  piece : Int32,
  own : Visibility,
) -> Bool {
  if self.line == line && self.piece == piece {
    return false
  }
  match (own, self.state) {
    (Hidden | Uncertain, Visible) => true
    (Visible, Visible) => self.line < line
    (Hidden, Hidden) =>
      self.line < line || (self.line == line && self.piece < piece)
    _ => false
  }
}

///|
/// Marks the pieces lying within `tol` of others that are drawn for them, looked at every `step` along them.
fn cover(
  lines : Array[Line],
  tol : Double,
  step : Double,
) -> Unit raise HlrError {
  let segs : Array[Cover] = []
  let all = Box2::empty()
  let mut most = 0.0
  for li, l in lines {
    for pi, p in l.pieces {
      if p.visibility == Uncertain {
        continue
      }
      for i in 1..<p.points.length() {
        let a = p.points[i - 1]
        let b = p.points[i]
        all.add(a)
        all.add(b)
        most = most.fmax(p.sag)
        segs.push({
          line: li,
          piece: pi,
          state: p.visibility,
          a,
          b,
          sag: p.sag,
        })
      }
    }
  }
  if segs.is_empty() {
    return
  }
  let reach = most * 2.0 + tol
  let n = grid_side(segs.length(), 1024)
  let grid = Grid2::new(all, n, reach)
  for i, s in segs {
    let from = grid.cell_of(
      (s.a.0.fmin(s.b.0) - reach, s.a.1.fmin(s.b.1) - reach),
    )
    let to = grid.cell_of(
      (s.a.0.fmax(s.b.0) + reach, s.a.1.fmax(s.b.1) + reach),
    )
    for y in from.1..<=to.1 {
      for x in from.0..<=to.0 {
        grid.buckets[y * n + x].push(i)
      }
    }
  }
  let mut checks = 0
  for li, l in lines {
    for pi, p in l.pieces {
      let near = (q : Pair) => {
        checks += 1
        let (x, y) = grid.cell_of(q)
        grid.buckets[y * n + x].any(i => {
          let s = segs[i]
          s.hides(li, pi, p.visibility) &&
          point_segment(q, s.a, s.b) <= tol + s.sag + p.sag
        })
      }
      p.covered = match p.points {
        [] => false
        [q] => near(q)
        points => covered_along(points, step, near)
      }
      if checks > 200_000_000 {
        raise Budget("coverage")
      }
    }
  }
}

///|
/// Whether every point along the chords, at most `step` apart, is near a covering one.
fn covered_along(
  points : Array[Pair],
  step : Double,
  near : (Pair) -> Bool,
) -> Bool {
  for i in 1..<points.length() {
    let a = points[i - 1]
    let b = points[i]
    let k = clamp_to(
      (@det.hypot(a.0 - b.0, a.1 - b.1) / step).ceil(),
      1.0,
      1.0e6,
    ).to_int()
    for j in 0..<=k {
      let f = j.to_double() / k.to_double()
      if !near((a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f)) {
        return false
      }
    }
  }
  true
}

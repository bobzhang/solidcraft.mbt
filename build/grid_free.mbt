// Trimming one cell of a cell grid to the field as drawn, with the arcs of the boundary kept as
// arcs. Ported from `crates/feature-cell-grid/src/free.rs`.

///|
/// Distance (mm) within which two boundaries count as running along each other.
const GRID_ON : Double = 1.0e-7

///|
/// The cell to clip.
priv enum FreeCell {
  Polygon(GridConvex)
  Circle(@values.Vec2, Double)
  /// The points within `r` of the convex core, whose outline is `pieces`.
  Rounded(GridConvex, Double, Array[GridPiece])
  /// Any closed loop of lines and arcs.
  General(GridLoop)
}

///|
fn FreeCell::bounds(self : FreeCell) -> GridBox {
  match self {
    Polygon(p) => p.bounds
    Circle(c, r) => { x0: c.x - r, y0: c.y - r, x1: c.x + r, y1: c.y + r, }
    Rounded(core, r, _) => core.bounds.grown(r)
    General(ring) => ring.bounds
  }
}

///|
fn ring_pieces(pts : Array[@values.Vec2]) -> Array[GridPiece] {
  let n = pts.length()
  pts.mapi((k, p) => GridPiece::line(p, pts[ring_next(k, n)]))
}

///|
fn FreeCell::pieces(self : FreeCell) -> Array[GridPiece] {
  match self {
    Polygon(p) => ring_pieces(p.pts)
    Circle(c, r) => {
      let start = @values.vec2(c.x + r, c.y)
      [Arc(c~, r~, a0=0.0, sweep=@values.TAU, p0=start, p1=start)]
    }
    Rounded(_, _, pieces) => pieces
    General(ring) => ring.pieces
  }
}

///|
fn FreeCell::strictly_contains(self : FreeCell, p : @values.Vec2) -> Bool {
  match self {
    Polygon(poly) => poly.contains(p, 0.0)
    Circle(c, r) => apart2(p, c) < r
    Rounded(core, r, _) =>
      core.contains(p, 0.0) ||
      ring_pieces(core.pts).any(side => side.distance(p) < r)
    General(ring) => ring.contains(p)
  }
}

///|
/// Where a point lies along a piece: the fraction of its length from the start.
fn GridPiece::fraction(self : GridPiece, x : @values.Vec2) -> Double {
  match self {
    Line(a~, b~, ..) => {
      let d = b - a
      let l2 = d.dot(d)
      if l2 > 0.0 {
        (x - a).dot(d) / l2
      } else {
        0.0
      }
    }
    Arc(c~, a0~, sweep~, ..) => {
      let a = direction2(c, x)
      let along = if sweep >= 0.0 {
        rem_euclid(a - a0, @values.TAU)
      } else {
        rem_euclid(a0 - a, @values.TAU)
      }
      if sweep == 0.0 {
        0.0
      } else {
        along / sweep.abs()
      }
    }
  }
}

///|
/// Up to four points where two pieces meet; the ends of the stretch where they run along each
/// other (`intersections`).
fn cell_crossings(a : GridPiece, b : GridPiece) -> Array[@values.Vec2] {
  let out : Array[@values.Vec2] = []
  let near_unit = (t : Double) => t >= -1.0e-9 && t <= 1.0 + 1.0e-9
  let line_arc = (
    p : @values.Vec2,
    q : @values.Vec2,
    arc : GridPiece,
    c : @values.Vec2,
    r : Double,
  ) => {
    circle_segment_points(c, r, p, q).filter(x => {
      arc.contains_angle(direction2(c, x), 1.0e-9)
    })
  }
  match (a, b) {
    (Line(a=p, b=q, ..), Line(a=r, b=s, ..)) => {
      let (d1, d2) = (q - p, s - r)
      let den = d1.cross(d2)
      let scale = length2(d1) * length2(d2)
      if den.abs() > 1.0e-12 * scale && scale > 0.0 {
        let t = (r - p).cross(d2) / den
        let u = (r - p).cross(d1) / den
        if near_unit(t) && near_unit(u) {
          out.push(p + d1.scale(t.clamp(min=0.0, max=1.0)))
        }
      } else if scale > 0.0 && (r - p).cross(d1).abs() <= 1.0e-9 * length2(d1) {
        // Parallel and on one line: the ends of each that lie on the other.
        for pair in [(r, a), (s, a), (p, b), (q, b)] {
          let f = pair.1.fraction(pair.0)
          if f >= 0.0 && f <= 1.0 {
            out.push(pair.0)
          }
        }
      }
    }
    (Line(a=p, b=q, ..), Arc(c~, r~, ..)) => out.append(line_arc(p, q, b, c, r))
    (Arc(c~, r~, ..), Line(a=p, b=q, ..)) => out.append(line_arc(p, q, a, c, r))
    (Arc(c=c1, r=r1, p0=a0, p1=a1, ..), Arc(c=c2, r=r2, p0=b0, p1=b1, ..)) => {
      let d = apart2(c1, c2)
      if d < 1.0e-12 {
        if (r1 - r2).abs() < 1.0e-9 {
          for pair in [(b0, a, c1), (b1, a, c1), (a0, b, c2), (a1, b, c2)] {
            if pair.1.contains_angle(direction2(pair.2, pair.0), 1.0e-9) {
              out.push(pair.0)
            }
          }
        }
      } else if d <= r1 + r2 + 1.0e-9 && d >= (r1 - r2).abs() - 1.0e-9 {
        let u = (c2 - c1).over(d)
        let along = (r1 * r1 - r2 * r2 + d * d) / (2.0 * d)
        let h = fmax(r1 * r1 - along * along, 0.0).sqrt()
        let mid = c1 + u.scale(along)
        let across = @values.vec2(-u.y, u.x)
        for x in [mid + across.scale(h), mid - across.scale(h)] {
          if a.contains_angle(direction2(c1, x), 1.0e-9) &&
            b.contains_angle(direction2(c2, x), 1.0e-9) &&
            !out.any(q => apart2(q, x) < 1.0e-9) {
            out.push(x)
          }
        }
      }
    }
  }
  out
}

///|
/// The piece cut at the given `(fraction, point)` crossings.
fn GridPiece::split_at(
  self : GridPiece,
  cuts : Array[(Double, @values.Vec2)],
) -> Array[GridPiece] {
  let len = self.length()
  let tol = 1.0e-7
  let cuts = cuts.filter(c => c.0 * len > tol && (1.0 - c.0) * len > tol)
  stable_sort(cuts, (a, b) => total_cmp(a.0, b.0))
  let marks = [(0.0, self.start())]
  let mut last : Double? = None
  for cut in cuts {
    if last is Some(f) && (cut.0 - f) * len <= tol {
      continue
    }
    last = Some(cut.0)
    marks.push(cut)
  }
  marks.push((1.0, self.end()))
  let out : Array[GridPiece] = []
  for k in 0..<(marks.length() - 1) {
    let (f0, s) = marks[k]
    let (f1, e) = marks[k + 1]
    match self {
      Line(lattice~, ..) =>
        if apart2(s, e) > 1.0e-9 {
          out.push(Line(a=s, b=e, lattice~))
        }
      Arc(c~, r~, a0~, sweep~, ..) =>
        if (f1 - f0) * sweep.abs() > 1.0e-9 {
          out.push(
            Arc(c~, r~, a0=a0 + f0 * sweep, sweep=(f1 - f0) * sweep, p0=s, p1=e),
          )
        }
    }
  }
  out
}

///|
/// The cell within the region as loops (outer counter-clockwise, holes clockwise), with the
/// signed area of each. `None` when the pieces do not chain into closed loops (`clip_cell`).
fn GridRegion::clip_cell(
  self : GridRegion,
  cell : FreeCell,
) -> Array[(Array[GridPiece], Double)]? {
  let own = cell.pieces()
  let near = self.near(cell.bounds().grown(GRID_EPS)).map(i => self.pieces[i])
  let near_boxes = near.map(p => p.bounds())
  let own_cuts : Array[Array[(Double, @values.Vec2)]] = own.map(_ => [])
  let near_cuts : Array[Array[(Double, @values.Vec2)]] = near.map(_ => [])
  for i, p in own {
    let box = p.bounds()
    for k, r in near {
      if !box.overlaps(near_boxes[k], 1.0e-9) {
        continue
      }
      for x in cell_crossings(p, r) {
        own_cuts[i].push((p.fraction(x), x))
        near_cuts[k].push((r.fraction(x), x))
      }
    }
  }
  let kept = []
  for i, p in own {
    for sub in p.split_at(own_cuts[i]) {
      let mid = sub.mid()
      // The nearest piece of the field's boundary, if one runs along this one.
      let mut along : (Double, GridPiece)? = None
      for r in near {
        let d = r.distance(mid)
        if d <= GRID_ON && !(along is Some((best, _)) && best <= d) {
          along = Some((d, r))
        }
      }
      let keep = match along {
        Some((_, r)) => sub.direction_at(mid).dot(r.direction_at(mid)) > 0.0
        None => self.contains(mid)
      }
      if keep {
        kept.push(sub)
      }
    }
  }
  for k, r in near {
    for sub in r.split_at(near_cuts[k]) {
      let mid = sub.mid()
      // Along the cell the cell's own piece decided it.
      if !own.any(p => p.distance(mid) <= GRID_ON) &&
        cell.strictly_contains(mid) {
        kept.push(sub)
      }
    }
  }
  chain_pieces(kept)
}

///|
/// Chains pieces into closed loops. `None` when one does not close.
fn chain_pieces(subs : Array[GridPiece]) -> Array[(Array[GridPiece], Double)]? {
  let tol = 1.0e-6
  let used = subs.map(_ => false)
  let loops = []
  for first, piece in subs {
    if used[first] {
      continue
    }
    used[first] = true
    let start = piece.start()
    let around = [piece]
    let mut end = piece.end()
    while apart2(end, start) > tol {
      let mut next : (Double, Int32)? = None
      for k, s in subs {
        if used[k] {
          continue
        }
        let d = apart2(s.start(), end)
        if d <= tol && !(next is Some((best, _)) && best <= d) {
          next = Some((d, k))
        }
      }
      guard next is Some((_, k)) else { return None }
      used[k] = true
      end = subs[k].end()
      around.push(subs[k])
    }
    guard GridLoop::new(around, false) is Some(ring) else { return None }
    let area = ring.signed_area()
    if area.abs() > 1.0e-9 {
      loops.push((ring.pieces, area))
    }
  }
  Some(loops)
}

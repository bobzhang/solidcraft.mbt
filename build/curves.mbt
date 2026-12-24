// Which curves of a sketch a piece of a profile was drawn on. Ported from
// `ExactSketchCurves` and `exact_segment_contains` of
// `crates/doc/src/config_certificates.rs`, `Seg2::cubic_contains` of
// `solidcore/crates/solidcore-kernel/src/prism/profile.rs` and `bernstein_roots` of
// `solidcore/crates/solidcore-kernel/src/query/tangent_edge.rs`.

///|
/// The curves of a sketch that sides are named by.
priv struct SketchCurves {
  /// Each line, arc and circle: its id, whether it is projected, and its pieces.
  segments : Array[(String, Bool, Array[@values.Seg2])]
  /// Each free-form curve (ellipse, conic, spline) and its exact pieces.
  free_form : Array[(String, Array[@values.Seg2])]
}

///|
fn SketchCurves::new(sketch : @sketch.Sketch) -> SketchCurves {
  let segments = []
  let free_form = []
  if sketch.curves.length() <= 2000 {
    for i, curve in sketch.curves {
      if curve.construction {
        continue
      }
      match curve.kind {
        Line(..) | Arc(..) =>
          segments.push(
            (
              curve.id,
              curve.link is Some(_),
              match @sketch.line_or_arc_seg(sketch, i) {
                Some(seg) => [seg]
                None => []
              },
            ),
          )
        Circle(c~, r~) =>
          segments.push(
            (
              curve.id,
              curve.link is Some(_),
              match sketch.point(c) {
                Some(center) =>
                  [Arc(center~, radius=r, start=0.0, sweep=@values.TAU)]
                None => []
              },
            ),
          )
        _ => free_form.push((curve.id, sketch.exact_pieces(i)))
      }
    }
  }
  { segments, free_form, }
}

///|
/// The one free-form curve a piece is a whole piece of, or a part of a cubic span, either
/// way round.
fn SketchCurves::find_free_form(
  self : SketchCurves,
  piece : @values.Seg2,
) -> String? {
  let reversed = piece.reversed()
  let mut found = None
  for curve in self.free_form {
    let (id, originals) = curve
    if originals.any(o => {
        o == piece || o == reversed || cubic_contains(o, piece)
      }) {
      if found is Some(_) {
        return None
      }
      found = Some(id)
    }
  }
  found
}

///|
/// The one curve a piece lies on: a drawn one, else a projected one. Two of either are
/// none.
fn SketchCurves::find(self : SketchCurves, piece : @values.Seg2) -> String? {
  let drawn = []
  let projected = []
  for curve in self.segments {
    let (id, linked, originals) = curve
    if originals.any(o => segment_contains(o, piece)) {
      (if linked { projected } else { drawn }).push(id)
    }
  }
  match (drawn, projected) {
    ([id], _) | ([], [id]) => Some(id)
    _ => None
  }
}

///|
/// Whether the line `piece` runs along the line `original` and overlaps it.
fn overlaps_along(original : @values.Seg2, piece : @values.Seg2) -> Bool {
  guard (original, piece) is (Line(a~, b~), Line(a=c, b=d)) else {
    return false
  }
  let direction = b - a
  let scale = fmax(fmax(direction.len(), (d - c).len()), 1.0)
  if direction.len() <= 1.0e-12 ||
    direction.cross(c - a).abs() > 1.0e-10 * scale * scale ||
    direction.cross(d - a).abs() > 1.0e-10 * scale * scale {
    return false
  }
  let tc = (c - a).dot(direction) / direction.len2()
  let td = (d - a).dot(direction) / direction.len2()
  fmax(fmin(tc, td), 0.0) < fmin(fmax(tc, td), 1.0) - 1.0e-9
}

///|
/// `find`, else the one drawn line the piece runs along and overlaps.
fn SketchCurves::find_along(
  self : SketchCurves,
  piece : @values.Seg2,
) -> String? {
  if self.find(piece) is Some(id) {
    return Some(id)
  }
  guard piece is Line(..) else { return None }
  let mut found = None
  for curve in self.segments {
    let (id, linked, originals) = curve
    if !linked && originals.any(o => overlaps_along(o, piece)) {
      if found is Some(_) {
        return None
      }
      found = Some(id)
    }
  }
  found
}

///|
/// The curves a piece is drawn on: `find_along`'s one, else every drawn curve that has it
/// or runs along it (projected ones where no drawn one does), in the sketch's order.
fn SketchCurves::find_all_along(
  self : SketchCurves,
  piece : @values.Seg2,
) -> Array[String] {
  if self.find_along(piece) is Some(id) {
    return [id]
  }
  let pick = linked => {
    let out = []
    for curve in self.segments {
      let (id, l, originals) = curve
      if l == linked &&
        originals.any(o => {
          segment_contains(o, piece) || overlaps_along(o, piece)
        }) {
        out.push(id)
      }
    }
    out
  }
  let drawn = pick(false)
  if drawn.is_empty() {
    pick(true)
  } else {
    drawn
  }
}

///|
/// Whether `piece` lies wholly on `original`.
fn segment_contains(original : @values.Seg2, piece : @values.Seg2) -> Bool {
  match (original, piece) {
    (Line(a~, b~), Line(a=c, b=d)) => {
      let direction = b - a
      let scale = fmax(fmax(direction.len(), (d - c).len()), 1.0)
      let inside = (point : @values.Vec2) => {
        let t = (point - a).dot(direction) / direction.len2()
        t >= -1.0e-10 && t <= 1.0 + 1.0e-10
      }
      direction.len() > 1.0e-12 &&
      direction.cross(c - a).abs() <= 1.0e-10 * scale * scale &&
      direction.cross(d - a).abs() <= 1.0e-10 * scale * scale &&
      inside(c) &&
      inside(d)
    }
    (
      Arc(center=a, radius=ar, start=os, sweep=ow),
      Arc(center=b, radius=br, start=gs, sweep=gw),
    ) => {
      let tau = @values.TAU
      let tolerance = {
        let t = 2.0 * @sketch.TOL / fmax(ar, br)
        // Rust's `clamp`, which keeps NaN.
        if t < 1.0e-10 {
          1.0e-10
        } else if t > 1.0e-7 {
          1.0e-7
        } else {
          t
        }
      }
      let length = ow.abs()
      let piece_length = gw.abs()
      if a.dist(b) > 1.0e-10 * fmax(fmax(ar, br), 1.0) ||
        (ar - br).abs() > 1.0e-10 * fmax(fmax(ar, br), 1.0) ||
        length > tau + tolerance ||
        piece_length > length + tolerance {
        return false
      }
      if length >= tau - tolerance {
        return true
      }
      let low = if ow >= 0.0 { os } else { os + ow }
      let piece_low = if gw >= 0.0 { gs } else { gs + gw }
      let offset = rem_euclid(piece_low - low, tau)
      let offset = if offset > tau - tolerance { 0.0 } else { offset }
      offset + piece_length <= length + tolerance
    }
    _ => false
  }
}

///|
/// Whether `piece` is the part of the cubic `whole` over some stretch of it, either way
/// round.
fn cubic_contains(whole : @values.Seg2, piece : @values.Seg2) -> Bool {
  guard (whole, piece)
    is (Cubic(p0~, p1~, p2~, p3~), Cubic(p0=a, p1=b, p2=c, p3=d)) else {
    return false
  }
  let hull = @geom.Aabb2::from_iter([p0, p1, p2, p3].iter())
  let tol = fmin(
    128.0 *
    2.220446049250313e-16 *
    fmax(fmax(hull.min.len(), hull.max.len()), 1.0),
    1.0e-9,
  )
  let near_hull = (p : @values.Vec2) => {
    p.x >= hull.min.x - tol &&
    p.x <= hull.max.x + tol &&
    p.y >= hull.min.y - tol &&
    p.y <= hull.max.y + tol
  }
  if !near_hull(a) || !near_hull(d) {
    return false
  }
  let params = (p : @values.Vec2, tangent : @values.Vec2) => {
    // The coordinate that changes fastest at this end of the piece.
    let direction = if tangent.x == 0.0 && tangent.y == 0.0 {
      hull.max - hull.min
    } else {
      tangent
    }
    let coord = (q : @values.Vec2) => {
      if direction.x.abs() >= direction.y.abs() {
        q.x
      } else {
        q.y
      }
    }
    let roots = [0.0, 1.0]
    bernstein_roots(
      [p0, p1, p2, p3].map(v => coord(v) - coord(p)),
      0.0,
      1.0,
      48,
      { left: 128, },
      roots,
    )
    |> ignore
    roots
  }
  let ends = params(d, d - c)
  let lerp = (p : @values.Vec2, q : @values.Vec2, f : Double) => {
    p + (q - p).scale(f)
  }
  let blossom = (s, t, u) => {
    let ab = lerp(p0, p1, s)
    let bc = lerp(p1, p2, s)
    let cd = lerp(p2, p3, s)
    lerp(lerp(ab, bc, t), lerp(bc, cd, t), u)
  }
  params(a, b - a).any(u => {
    blossom(u, u, u).dist(a) <= tol &&
    ends.any(v => {
      u != v &&
      blossom(v, v, v).dist(d) <= tol &&
      blossom(u, u, v).dist(b) <= tol &&
      blossom(u, v, v).dist(c) <= tol
    })
  })
}

///|
/// How many more pieces `bernstein_roots` may split.
priv struct Work {
  mut left : Int32
}

///|
/// The value at `s` of the polynomial with Bernstein coefficients `c` on `[0, 1]`.
fn bernstein_value(c : Array[Double], s : Double) -> Double {
  let mut b = c
  while b.length() > 1 {
    let above = b
    b = Array::makei(above.length() - 1, i => {
      above[i] * (1.0 - s) + above[i + 1] * s
    })
  }
  b.get(0).unwrap_or(0.0)
}

///|
/// The coefficients of `c` on `[0, 1/2]` and `[1/2, 1]`.
fn bernstein_halves(c : Array[Double]) -> (Array[Double], Array[Double]) {
  let left = []
  let right = []
  let mut b = c
  while b is [first, ..] && b is [.., last] {
    left.push(first)
    right.push(last)
    let above = b
    b = Array::makei(above.length() - 1, i => 0.5 * (above[i] + above[i + 1]))
  }
  right.rev_in_place()
  (left, right)
}

///|
/// Add the roots in `[lo, hi]` of the polynomial with Bernstein coefficients `c` there,
/// each once and rising. Out of depth or work, a piece's two ends stand for its roots,
/// and the result is `false`.
fn bernstein_roots(
  c : Array[Double],
  lo : Double,
  hi : Double,
  depth : Int32,
  work : Work,
  out : Array[Double],
) -> Bool {
  guard c is [first, ..] && c is [.., last] else { return true }
  if first == 0.0 {
    out.push(lo)
  }
  let isolated = bernstein_roots_between(c, lo, hi, depth, work, out)
  if last == 0.0 {
    out.push(hi)
  }
  isolated
}

///|
/// The roots strictly between `lo` and `hi`.
fn bernstein_roots_between(
  c : Array[Double],
  lo : Double,
  hi : Double,
  depth : Int32,
  work : Work,
  out : Array[Double],
) -> Bool {
  guard c is [first, ..] && c is [.., last] else { return true }
  let mut changes = 0
  let mut was = None
  for x in c {
    if x != 0.0 {
      let sign = x > 0.0
      if was is Some(w) && w != sign {
        changes += 1
      }
      was = Some(sign)
    }
  }
  if changes == 0 {
    return true
  }
  if changes == 1 && first != 0.0 && last != 0.0 {
    let mut a = 0.0
    let mut b = 1.0
    for _ in 0..<64 {
      let m = 0.5 * (a + b)
      if !(m > a && m < b) {
        break
      }
      if (bernstein_value(c, m) > 0.0) == (first > 0.0) {
        a = m
      } else {
        b = m
      }
    }
    out.push(lo + (hi - lo) * 0.5 * (a + b))
    return true
  }
  if depth == 0 || work.left == 0 {
    out.push(lo)
    out.push(hi)
    return false
  }
  work.left -= 1
  let mid = 0.5 * (lo + hi)
  let (l, r) = bernstein_halves(c)
  let left = bernstein_roots_between(l, lo, mid, depth - 1, work, out)
  if l is [.., 0.0] {
    out.push(mid)
  }
  let right = bernstein_roots_between(r, mid, hi, depth - 1, work, out)
  left && right
}

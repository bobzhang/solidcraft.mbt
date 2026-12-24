// The pieces of a drawn curve, from `solidcore-hlr/src/hlr.rs`: classified between its cuts, what is too
// small to see joined, arcs seen edge-on folded, and each piece's curve on the paper.

///|
fn Piece::new(
  t : Pair,
  visibility : Visibility,
  accuracy : CurveAccuracy,
) -> Piece {
  {
    t,
    visibility,
    covered: false,
    geometry: [],
    accuracy,
    points: [],
    sag: 0.0,
  }
}

///|
/// A track's pieces between its splits, classified, with their exact points and sag.
fn classify_track(
  t : Track,
  ctx : Ctx,
  shadows : ShadowIndex,
) -> Array[Piece] raise HlrError {
  let c = t.curve
  let scale = ctx.scale
  let cuts = t.splits.copy()
  cuts.push(t.range.0)
  cuts.push(t.range.1)
  let cuts = cuts.filter(x => x >= t.range.0 && x <= t.range.1)
  cuts.sort_by(total_cmp)
  let span = t.range.1 - t.range.0
  // Cuts merge when their parameters and their points are both close: nearby parameters alone do not tell,
  // nor do equal points (a closed curve's two ends).
  let cuts = dedup_by(cuts, (a, b) => {
    a == b ||
    (
      (a - b).abs() <= 1.0e-10 * span &&
      c.at(a).dist(c.at(b)) <= 1.0e-9 * scale.fmax(1.0)
    )
  })
  let pieces : Array[Piece] = []
  for w in 1..<cuts.length() {
    for part in classify_range(t, cuts[w - 1], cuts[w], ctx) {
      let (r, vis) = part
      let vis = if vis == Visible && in_shadow(t, r, ctx, shadows) {
        Uncertain
      } else {
        vis
      }
      match pieces.last() {
        Some(last) if last.visibility == vis &&
          (last.t.1 - r.0).abs() <= 1.0e-12 * span.fmax(1.0e-300) =>
          last.t = (last.t.0, r.1)
        _ => pieces.push(Piece::new(r, vis, t.acc))
      }
    }
  }
  let p = ctx.scene[t.placement]
  // Two screen places closer than the coverage tolerance are already one place.
  let tol = 1.0e-7 + 1.0e-9 * scale
  let tiny = (range : Pair) => {
    let b = screen_box(c, range, p, ctx.view)
    let d = @det.hypot(b.hi.0 - b.lo.0, b.hi.1 - b.lo.1)
    finite(d) && d <= tol
  }
  let pieces = split_folded(without_tiny(pieces, tiny), c, p, ctx.view, tiny)
  for piece in pieces {
    let pts = [ctx.view.screen(p.apply(c.at(piece.t.0)))]
    let mut sag = 0.0
    for i, s in t.samples {
      if s.0 > piece.t.0 && s.0 < piece.t.1 {
        pts.push(s.1)
      }
      if i > 0 && s.0 > piece.t.0 && t.samples[i - 1].0 < piece.t.1 {
        sag = sag.fmax(t.sags[i - 1])
      }
    }
    pts.push(ctx.view.screen(p.apply(c.at(piece.t.1))))
    piece.points = pts
    piece.sag = sag
  }
  pieces
}

///|
/// The pieces with runs of pieces too small to see (`tiny`), whose own box is still too small, joined to a
/// neighbour of the same visibility, or, when that would flip visibility, the piece before running on over
/// them (else the piece after). A track of only such pieces is kept: that is a short edge.
fn without_tiny(pieces : Array[Piece], tiny : (Pair) -> Bool) -> Array[Piece] {
  if pieces.all(piece => tiny(piece.t)) {
    return pieces
  }
  let merged : Array[Piece] = []
  let mut pending : Double? = None
  let mut i = 0
  while i < pieces.length() {
    let piece = pieces[i]
    i += 1
    if pending is Some(t0) {
      piece.t = (t0.fmin(piece.t.0), piece.t.1)
      pending = None
    }
    if !tiny(piece.t) {
      merged.push(piece)
      continue
    }
    let run = [piece]
    while i < pieces.length() && tiny(pieces[i].t) {
      run.push(pieces[i])
      i += 1
    }
    let span = (piece.t.0, run[run.length() - 1].t.1)
    if !tiny(span) {
      merged.append(run)
      continue
    }
    let vis = piece.visibility
    let one_vis = run.all(item => item.visibility == vis)
    match merged.last() {
      Some(prev) if one_vis && prev.visibility == vis =>
        prev.t = (prev.t.0.fmin(span.0), prev.t.1.fmax(span.1))
      last =>
        if one_vis && i < pieces.length() && pieces[i].visibility == vis {
          pending = Some(span.0)
        } else if last is Some(prev) {
          prev.t = (prev.t.0, prev.t.1.fmax(span.1))
        } else {
          pending = Some(span.0)
        }
    }
  }
  merged
}

///|
/// Where an arc's screen image `centre + U cos t + V sin t`, seen edge-on, is furthest from its centre: at
/// this angle plus any number of half turns. `None` for anything else. The rotation alone: a far translation
/// would round the directions.
fn fold_base(c : C3, p : Placement, view : View) -> Double? {
  guard c is Arc(x~, y~, r~, ..) else { return None }
  let u = view.screen(p.world_dir(x.scale(r.0)))
  let v = view.screen(p.world_dir(y.scale(r.1)))
  let long = if @det.hypot(u.0, u.1) >= @det.hypot(v.0, v.1) { u } else { v }
  let len = @det.hypot(long.0, long.1)
  let cross = (u.0 * v.1 - u.1 * v.0).abs()
  if !(len > 0.0 && cross <= 1.0e-12 * len * len) {
    return None
  }
  let along = (w : Pair) => (w.0 * long.0 + w.1 * long.1) / len
  Some(@det.atan2(along(v), along(u)))
}

///|
/// Where an arc seen edge-on turns back on screen, inside `range`.
fn fold_cuts(c : C3, range : Pair, p : Placement, view : View) -> Array[Double] {
  guard fold_base(c, p, view) is Some(base) else { return [] }
  let lo = range.0.fmin(range.1)
  let hi = range.0.fmax(range.1)
  if !(finite(lo) && finite(hi)) || hi - lo > 4.0 * PI {
    return []
  }
  let first = ((lo - base) / PI).ceil()
  Array::makei(6, k => base + (first + k.to_double()) * PI).filter(t => {
    t > lo && t < hi
  })
}

///|
/// Cuts the hidden pieces of an arc seen edge-on where it turns back on screen and where the other run has
/// an end. Two parts of the line it folds onto are then either the same place or apart, so `cover` can drop
/// the second of a pair. A cut that would leave a part too small to see (`tiny`) is not made.
fn split_folded(
  pieces : Array[Piece],
  c : C3,
  p : Placement,
  view : View,
  tiny : (Pair) -> Bool,
) -> Array[Piece] {
  guard fold_base(c, p, view) is Some(base) else { return pieces }
  // The turns are at base + k pi, and t and 2 base - t are one place.
  let marks = [(base, PI)]
  let mut lo = infinity
  for piece in pieces {
    if piece.visibility == Hidden {
      marks.push((2.0 * base - piece.t.0, TAU))
      marks.push((2.0 * base - piece.t.1, TAU))
      lo = lo.fmin(piece.t.0)
    }
  }
  // An arc is at most one turn, so three periods of any mark hold it.
  let all = []
  for m in marks {
    let (at, period) = m
    let first = ((lo - at) / period).ceil()
    for k in 0..<3 {
      let t = at + (first + k.to_double()) * period
      if finite(t) {
        all.push(t)
      }
    }
  }
  all.sort_by(total_cmp)
  let out = []
  for piece in pieces {
    if piece.visibility != Hidden {
      out.push(piece)
      continue
    }
    let (start, end) = piece.t
    let mut from = start
    for cut in all {
      if cut > start && cut < end && !tiny((from, cut)) && !tiny((cut, end)) {
        out.push(Piece::new((from, cut), Hidden, piece.accuracy))
        from = cut
      }
    }
    piece.t = (from, end)
    out.push(piece)
  }
  out
}

///|
fn vec2_of(p : Pair) -> Vec2 {
  { x: p.0, y: p.1, }
}

///|
/// A piece's points joined by chords.
fn chords(piece : Piece) -> (Array[@values.Seg2], CurveAccuracy) {
  let segs = []
  for i in 1..<piece.points.length() {
    segs.push(
      @values.Seg2::Line(
        a=vec2_of(piece.points[i - 1]),
        b=vec2_of(piece.points[i]),
      ),
    )
  }
  (segs, Sampled(piece.sag))
}

///|
/// A piece's screen geometry: a line for a straight source, exact conic arcs for a circle or ellipse (an
/// orthographic projection is affine, so it maps them to ellipses exactly), chords between its exact points
/// otherwise.
fn piece_geometry(
  t : Track,
  piece : Piece,
  p : Placement,
  view : View,
) -> (Array[@values.Seg2], CurveAccuracy) {
  let c = t.curve
  let s = (q : Vec3) => vec2_of(view.screen(p.apply(q)))
  if !(t.acc is Analytic) {
    return chords(piece)
  }
  if c is Line(..) {
    return ([Line(a=s(c.at(piece.t.0)), b=s(c.at(piece.t.1)))], Analytic)
  }
  // A circle or ellipse: o + u cos(a) + v sin(a), at the piece's angles.
  guard turning(t, piece) is Some((o, u, v, a0, a1)) else {
    return chords(piece)
  }
  // Seen edge-on it is an exact straight line.
  let u2 = view.screen(p.world_dir(u))
  let v2 = view.screen(p.world_dir(v))
  let u2_len2 = u2.0 * u2.0 + u2.1 * u2.1
  let v2_len2 = v2.0 * v2.0 + v2.1 * v2.1
  let scale2 = u2_len2 + v2_len2
  if scale2 > 0.0 && (u2.0 * v2.1 - u2.1 * v2.0).abs() <= 1.0e-12 * scale2 {
    let basis = if u2_len2 >= v2_len2 { u2 } else { v2 }
    if @det.hypot(basis.0, basis.1) > 0.0 {
      return match edge_on(s(o), u2, v2, basis, a0, a1) {
        Some(line) => ([line], Analytic)
        None => chords(piece)
      }
    }
  }
  let count = @cmp.maximum(
    ((a1 - a0).abs() / FRAC_PI_2).ceil().fmax(1.0).to_int(),
    1,
  )
  let at = (a : Double) => o + u.scale(@det.cos(a)) + v.scale(@det.sin(a))
  let out = []
  let n = count.to_double()
  for k in 0..<count {
    let b0 = a0 + (a1 - a0) * k.to_double() / n
    let b1 = a0 + (a1 - a0) * (k + 1).to_double() / n
    let m = 0.5 * (b0 + b1)
    let h = 0.5 * (b1 - b0)
    let w = @det.cos(h)
    if w <= 1.0e-12 {
      return chords(piece)
    }
    let off = u.scale(@det.cos(m)) + v.scale(@det.sin(m))
    out.push(
      @values.Seg2::Conic(
        a=s(at(b0)),
        apex=s(o + vec3(off.x / w, off.y / w, off.z / w)),
        b=s(at(b1)),
        w~,
      ),
    )
  }
  (out, Analytic)
}

///|
/// The centre, two half-diameters and the angles from start to end of a piece of a circle or ellipse, turned
/// the way the piece turns; `None` for another curve, or a piece whose way of turning can't be certified.
fn turning(t : Track, piece : Piece) -> (Vec3, Vec3, Vec3, Double, Double)? {
  let c = t.curve
  if c is Arc(o~, x~, y~, r~, ..) {
    return Some((o, x.scale(r.0), y.scale(r.1), piece.t.0, piece.t.1))
  }
  guard as_circle(c, 1.0e-9) is Some((o, normal, r)) else { return None }
  guard (c.at(t.range.0) - o).normalized() is Some(e1) else { return None }
  let u = e1.scale(r)
  let v = normal.cross(e1).scale(r)
  let angle = (x : Double) => {
    let w = c.at(x) - o
    @det.atan2(w.dot(v), w.dot(u))
  }
  let wrap = (d : Double) => rem_euclid(d + PI, TAU) - PI
  let (t0, t1) = piece.t
  let span = (t.range.1 - t.range.0).abs()
  let a0 = angle(t0)
  let ends = angle(t1) - a0
  let dir = match c.turn_sign((t0, t1), o, u, v) {
    Some(d) if d != 0.0 => d
    // It does not turn at all: a point-like piece, unless its ends differ.
    Some(_) if wrap(ends).abs() <= 1.0e-9 => 1.0
    _ => return None
  }
  let mut turn = rem_euclid(dir * ends, TAU)
  let whole = t0 <= t.range.0 + 1.0e-12 * span &&
    t1 >= t.range.1 - 1.0e-12 * span &&
    c.at(t.range.0).dist(c.at(t.range.1)) <= 1.0e-9 * u.len()
  if whole && (turn < 1.0e-9 || turn > TAU - 1.0e-9) {
    turn = TAU
  }
  Some((o, u, v, a0, a0 + dir * turn))
}

///|
/// The straight line a circle or ellipse seen edge-on covers between the angles `a0` and `a1`; `None` when
/// the angles can't be followed.
fn edge_on(
  o : Vec2,
  u : Pair,
  v : Pair,
  basis : Pair,
  a0 : Double,
  a1 : Double,
) -> @values.Seg2? {
  if !(finite(a0) && finite(a1)) {
    return None
  }
  let len = @det.hypot(basis.0, basis.1)
  let dir = (basis.0 / len, basis.1 / len)
  let cu = u.0 * dir.0 + u.1 * dir.1
  let cv = v.0 * dir.0 + v.1 * dir.1
  let amp = @det.hypot(cu, cv)
  let phi = @det.atan2(cv, cu)
  let along = (a : Double) => cu * @det.cos(a) + cv * @det.sin(a)
  let at = (t : Double) => vec2_of((o.x + dir.0 * t, o.y + dir.1 * t))
  let (lo, hi) = if a0 <= a1 { (a0, a1) } else { (a1, a0) }
  let s0 = along(a0)
  let s1 = along(a1)
  let mut s_min = if s0 <= s1 { s0 } else { s1 }
  let mut s_max = if s0 <= s1 { s1 } else { s0 }
  if hi - lo >= TAU {
    s_min = -amp
    s_max = amp
  } else if hi - lo > 2.0e-12 {
    let lo_k = ((lo - phi) / PI).floor()
    let hi_k = ((hi - phi) / PI).ceil()
    if !(finite(lo_k) && finite(hi_k) && hi_k >= lo_k && hi_k - lo_k <= 4.0) {
      return None
    }
    for step in 0..<=(hi_k - lo_k).to_int() {
      let e = phi + (lo_k + step.to_double()) * PI
      if e > lo && e < hi {
        let se = along(e)
        s_min = s_min.fmin(se)
        s_max = s_max.fmax(se)
      }
    }
  }
  let (a, b) = if s0 <= s1 {
    (at(s_min), at(s_max))
  } else {
    (at(s_max), at(s_min))
  }
  Some(Line(a~, b=if s_max - s_min <= 1.0e-12 * amp { a } else { b }))
}

///|
/// `accuracy` of a curve drawn on a surface that may lie `bound` from what its face is.
fn widened(accuracy : CurveAccuracy, bound : Double) -> CurveAccuracy {
  if !(bound > 0.0) {
    return accuracy
  }
  match accuracy {
    Analytic => Bounded(bound)
    Bounded(d) => Bounded(d + bound)
    Sampled(d) => Sampled(d + bound)
  }
}

///|
fn shift_seg(g : @values.Seg2, d : Pair) -> @values.Seg2 {
  let m = (v : Vec2) => vec2_of((v.x + d.0, v.y + d.1))
  match g {
    Line(a~, b~) => Line(a=m(a), b=m(b))
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=m(center), radius~, start~, sweep~)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=m(p0), p1=m(p1), p2=m(p2), p3=m(p3))
    Conic(a~, apex~, b~, w~) => Conic(a=m(a), apex=m(apex), b=m(b), w~)
    Bezier(points) => Bezier(points.map(m))
  }
}

///|
/// A run of an edge-on curve along its line, and the piece that lies most along it.
type Span = (Double, Double, Piece)

///|
/// The union of the runs, those closer than `tol` joined.
fn union_of(list : Array[Span], tol : Double) -> Array[Span] {
  stable_sort(list, (x, y) => total_cmp(x.0, y.0))
  let out : Array[(Double, Double, Piece, Double)] = []
  for s in list {
    let (lo, hi, piece) = s
    match out.last() {
      Some(run) if lo <= run.1 + tol => {
        let (piece, most) = if hi - lo > run.3 {
          (piece, hi - lo)
        } else {
          (run.2, run.3)
        }
        out[out.length() - 1] = (run.0, run.1.fmax(hi), piece, most)
      }
      _ => out.push((lo, hi, piece, hi - lo))
    }
  }
  out.map(r => (r.0, r.1, r.2))
}

///|
/// The runs less every run of `above`, parts no longer than `tol` dropped.
fn less(runs : Array[Span], above : Array[Span], tol : Double) -> Array[Span] {
  let out = []
  for r in runs {
    let mut rest = [(r.0, r.1)]
    for a in above {
      let next = []
      for part in rest {
        let (l, h) = part
        let cut = if a.1 <= l || a.0 >= h {
          [(l, h)]
        } else {
          [(l, a.0.fmax(l)), (a.1.fmin(h), h)]
        }
        for c in cut {
          if c.1 - c.0 > tol {
            next.push(c)
          }
        }
      }
      rest = next
    }
    for part in rest {
      out.push((part.0, part.1, r.2))
    }
  }
  out
}

///|
/// A circle or ellipse seen edge-on is one straight line on paper, where a point is the image of two points
/// of the curve and is drawn as the more visible of them. The line's uncovered pieces are laid on it as
/// intervals, joined per visibility (Visible over Uncertain over Hidden, each less the ones above it), and
/// drawn as one piece per run. A line that is not one straight line of uncovered segments is left alone.
fn join_edge_on(line : Line, tol : Double) -> Unit {
  let open : Array[(Piece, Vec2, Vec2)] = []
  for piece in line.pieces {
    if piece.covered {
      continue
    }
    guard piece.geometry is [Line(a~, b~)] else { return }
    open.push((piece, a, b))
  }
  if open.length() < 2 {
    return
  }
  // The line they lie on: through the longest segment, the last of equals.
  let len = (a : Vec2, b : Vec2) => @det.hypot(b.x - a.x, b.y - a.y)
  let mut longest = open[0]
  for o in open {
    if total_cmp(len(o.1, o.2), len(longest.1, longest.2)) >= 0 {
      longest = o
    }
  }
  let (_, a, b) = longest
  let length = len(a, b)
  if !(length > tol) {
    return
  }
  let dir = ((b.x - a.x) / length, (b.y - a.y) / length)
  let along = (q : Vec2) => (q.x - a.x) * dir.0 + (q.y - a.y) * dir.1
  let off = (q : Vec2) => ((q.x - a.x) * dir.1 - (q.y - a.y) * dir.0).abs()
  let visible = []
  let uncertain = []
  let hidden = []
  for o in open {
    let (piece, p, q) = o
    if off(p) > tol || off(q) > tol {
      return
    }
    let s0 = along(p)
    let s1 = along(q)
    let span = (s0.fmin(s1), s0.fmax(s1), piece)
    match piece.visibility {
      Visible => visible.push(span)
      Uncertain => uncertain.push(span)
      Hidden => hidden.push(span)
    }
  }
  let visible = union_of(visible, tol)
  let uncertain = less(union_of(uncertain, tol), visible, tol)
  let hidden = less(union_of(hidden, tol), visible + uncertain, tol)
  let at = (s : Double) => (a.x + dir.0 * s, a.y + dir.1 * s)
  let pieces = line.pieces.filter(p => p.covered)
  for s in visible + uncertain + hidden {
    let p = at(s.0)
    let q = at(s.1)
    pieces.push({
      ..s.2,
      geometry: [Line(a=vec2_of(p), b=vec2_of(q))],
      points: [p, q],
      sag: 0.0,
    })
  }
  stable_sort(pieces, (x, y) => total_cmp(x.t.0, y.t.0))
  line.pieces = pieces
}

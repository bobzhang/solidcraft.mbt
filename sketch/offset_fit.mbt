// Fitting the kept stretches of a plain offset with curves proven within the tolerance.
// Ported from `fit_run`, `fit_arc`, `hermite_run`, `exact_run` and their helpers in
// `crates/sketch/src/freeform_offset/trim.rs`.

///|
/// The source parameter below which a piece at the end of a kept stretch is too short to
/// be fitted on its own.
const SLIVER : Double = 1.0e-6

///|
/// One output curve.
priv enum OutCurve {
  /// `nodes` are the points the spline runs through, or with `knots` the control points
  /// of the cubic B-spline over those knots.
  Spline(
    nodes~ : Array[@values.Vec2],
    cubics~ : Array[Cubic],
    periodic~ : Bool,
    knots~ : Array[Double]?,
  )
  Arc(
    center~ : @values.Vec2,
    start~ : @values.Vec2,
    end~ : @values.Vec2,
    sweep~ : Double,
  )
  Line(start~ : @values.Vec2, end~ : @values.Vec2)
}

///|
fn OutCurve::ends(self : OutCurve) -> (@values.Vec2, @values.Vec2) {
  match self {
    Spline(nodes~, ..) => (nodes[0], nodes[nodes.length() - 1])
    Arc(start~, end~, ..) | Line(start~, end~) => (start, end)
  }
}

///|
/// How many points the curve holds, for a spline.
fn OutCurve::size(self : OutCurve) -> Int32 {
  match self {
    Spline(nodes~, ..) => nodes.length()
    _ => 2147483647
  }
}

///|
/// Whether a sketch curve of `kind` can hold this one, and so be moved to it in place.
fn OutCurve::fits(self : OutCurve, kind : CurveKind) -> Bool {
  match (self, kind) {
    (Spline(..), Spline(..)) | (Arc(..), Arc(..)) | (Line(..), Line(..)) => true
    _ => false
  }
}

///|
/// Whether it fits `kind` with the very points `kind` holds.
fn OutCurve::fits_points(self : OutCurve, kind : CurveKind) -> Bool {
  match (self, kind) {
    (Spline(nodes~, knots~, ..), Spline(pts~, control~, ..)) =>
      nodes.length() == pts.length() && (knots is Some(_)) == control
    _ => self.fits(kind)
  }
}

///|
/// The sketch spline of a fit over these points, with knots of its own: the fit may be a
/// cached one.
fn spline_kind(
  pts : Array[Int32],
  periodic : Bool,
  knots : Array[Double]?,
) -> CurveKind {
  match knots {
    Some(knots) =>
      CurveKind::spline(pts, control=true, nurbs={
        knots: knots.copy(),
        weights: [],
      })
    None => CurveKind::spline(pts, periodic~)
  }
}

///|
/// How a kept stretch is fitted.
#derive(Eq)
priv enum FitMode {
  /// Every run a spline through nodes, as offsets were made once: a design saved then
  /// gets the curves it holds again, point for point.
  Legacy
  /// The offset of a line is a line and that of an arc an arc. An open free-form run is
  /// one cubic B-spline on the source's pieces.
  Exact
}

///|
/// A fitted stretch: its curves in order, and what is at its ends.
priv struct FittedArc {
  outs : Array[OutCurve]
  start : ArcEnd
  end : ArcEnd
}

///|
/// Part of a piece of the plain offset, by its index. In a list of spans, `piece` is
/// the place in the run instead.
priv struct Stretch {
  piece : Int32
  from : Double
  to : Double
}

///|
/// The pieces a kept stretch runs over.
fn PlainOffset::stretches(
  self : PlainOffset,
  arc : KeptArc,
) -> Array[Stretch] raise SketchError {
  let count = self.pieces.length()
  let out : Array[Stretch] = []
  let mut u = arc.a
  while u < arc.b - 1.0e-12 {
    if out.length() > count + 1 {
      raise Invalid("offset arc walk did not terminate")
    }
    let base = u.floor()
    let next = fmin(base + 1.0, arc.b)
    let piece = (base.to_int() % count + count) % count
    out.push({ piece, from: u - base, to: next - base, })
    u = next
  }
  // The neighbour's span covers a sliver at either end when both are moved pieces. The
  // end node is still placed exactly on the crossing.
  let sliver = (s : Stretch, beside : Stretch) => {
    s.to - s.from < SLIVER && self.is_seg(s.piece) && self.is_seg(beside.piece)
  }
  if out is [first, second, ..] && sliver(first, second) {
    out.remove(0) |> ignore
  }
  if out is [.., before, last] && sliver(last, before) {
    out.pop() |> ignore
  }
  if out.is_empty() || out.any(s => !(s.to > s.from)) {
    raise Invalid("offset arc is too short to fit")
  }
  out
}

///|
/// The source pieces of a run without corners.
fn PlainOffset::run_segs(
  self : PlainOffset,
  run : Array[Stretch],
) -> Array[@values.Seg2] raise SketchError {
  run.map(s => {
    match self.pieces.get(s.piece) {
      Some(Seg(seg)) => seg
      _ => raise SketchError::Invalid("offset run changed kind")
    }
  })
}

///|
/// The spans with each failed one halved, `failing` in rising order; `None` where one
/// cannot be.
fn halve_failing(
  spans : Array[Stretch],
  failing : Array[Int32],
) -> Array[Stretch]? {
  let refined = []
  let mut next = 0
  for i, s in spans {
    if failing.get(next) == Some(i) {
      next += 1
      let mid = (s.from + s.to) / 2.0
      if !(mid > s.from && mid < s.to) {
        return None
      }
      refined.push({ ..s, to: mid, })
      refined.push({ ..s, from: mid, })
    } else {
      refined.push(s)
    }
  }
  Some(refined)
}

///|
/// Try `prove` for a span; the error when it is refused.
fn refusal_of(prove : () -> Unit raise SketchError) -> SketchError? {
  prove() catch {
    error => return Some(error)
  }
  None
}

///|
fn far_from_offset() -> SketchError {
  Invalid("offset spline is farther from the offset than its tolerance")
}

///|
/// Whether a span is proven either way `certify` can. `failure` becomes the last error.
fn certify_either(
  h : Homogeneous,
  c : Cubic,
  d : Double,
  work : Ref[Int32],
  failure : Ref[SketchError],
) -> Bool {
  for align_midpoints in [false, true] {
    let refused = refusal_of(() => {
      certify(h, c, d, { tolerance: FIT_TOLERANCE, align_midpoints, }, work)
    })
    match refused {
      None => return true
      Some(error) => failure.val = error
    }
  }
  false
}

///|
/// Fit one run of moved pieces with a spline through nodes, from `first` to `last`. It
/// starts from a few even spans for each piece and halves only those not proven, until
/// all are: sharp bends get dense nodes, the rest stays sparse.
///
/// A fit with `fewer_than` nodes or more is of no use to the caller. Spans are only ever
/// halved, so the fit stops there with an error.
fn PlainOffset::fit_run(
  self : PlainOffset,
  run : Array[Stretch],
  first : @values.Vec2,
  last : @values.Vec2,
  work : Ref[Int32],
  periodic~ : Bool,
  divisions~ : Int32,
  fewer_than? : Int32,
) -> OutCurve raise SketchError {
  let segs = self.run_segs(run)
  let exact = segs.map(Homogeneous::of)
  // A periodic fit needs three distinct samples before it returns to its first point.
  let divisions = if periodic && run.length() == 1 { 4 } else { divisions }
  let mut spans : Array[Stretch] = []
  let n = divisions.to_double()
  for k, s in run {
    for j in 0..<divisions {
      spans.push({
        piece: k,
        from: s.from + (s.to - s.from) * j.to_double() / n,
        to: s.from + (s.to - s.from) * (j + 1).to_double() / n,
      })
    }
  }
  let failure = Ref(SketchError::Invalid("offset arc could not be fitted"))
  for _ in 0..<32 {
    if fewer_than is Some(cap) && spans.length() + 1 >= cap {
      raise Invalid(
        "the offset fit through nodes holds no fewer points than the other fit",
      )
    }
    if spans.length() + 1 >= MAX_SPLINE_POINTS {
      raise Invalid(
        "the offset needs too many spline nodes to stay within \{OFFSET_TOLERANCE} mm: \{failure.val.text()}",
      )
    }
    let nodes = [first]
    for i, s in spans {
      let mut node = normal_point(segs[s.piece], s.to, self.d)
      // The node of a joint joined directly is midway between the two pieces' ends.
      if spans.get(i + 1) is Some(next) && next.piece != s.piece {
        let start = normal_point(segs[next.piece], next.from, self.d)
        node = node.lerp(start, 0.5)
      }
      nodes.push(node)
    }
    nodes[nodes.length() - 1] = last
    let cubics = fit_cubics(nodes, periodic)
    if cubics.length() != spans.length() {
      raise Invalid("offset arc fit has a mismatched span count")
    }
    let failing = []
    let mut near = first
    for i, s in spans {
      let h = exact[s.piece].range(s.from, s.to)
      let c = cubics[i]
      if disproven(h, c, self.d, FIT_TOLERANCE) {
        failure.val = far_from_offset()
        failing.push(i)
        near = c.p0
        continue
      }
      if !certify_either(h, c, self.d, work, failure) {
        failing.push(i)
        near = c.p0
      }
      if work.val == 0 {
        raise Invalid("offset certificate work limit exceeded")
      }
    }
    if failing.is_empty() {
      return Spline(nodes~, cubics~, periodic~, knots=None)
    }
    guard halve_failing(spans, failing) is Some(refined) else {
      raise Invalid(
        "the offset could not be fitted within \{OFFSET_TOLERANCE} mm near (\{decimals(near.x, 3)}, \{decimals(near.y, 3)}): \{failure.val.text()}",
      )
    }
    spans = refined
  }
  raise failure.val
}

///|
/// Fit one kept stretch: a curve for each run of moved pieces, an exact arc for each
/// corner. `held` are the curves an offset made again holds for this stretch, in order
/// (none for a new one). A run held as a spline stays a spline.
fn PlainOffset::fit_arc(
  self : PlainOffset,
  arc : KeptArc,
  crossings : Array[Crossing],
  mode : FitMode,
  held : ArrayView[CurveKind],
  work : Ref[Int32],
) -> FittedArc raise SketchError {
  let pieces = self.stretches(arc)
  let at = (end : ArcEnd, u) => {
    match end {
      Crossing(i) => or_invalid(crossings.get(i), "offset crossing vanished").at
      Free | Seam => self.point(u)
    }
  }
  let first = at(arc.start, arc.a)
  let last = at(arc.end, arc.b)
  // A run ends at a corner. In a new offset it also ends where a line or an arc meets a
  // piece of another kind smoothly, so that it keeps its form.
  let splits = (a : Stretch, b : Stretch) => {
    let kind = self.kind(a.piece)
    self.is_corner(b.piece) ||
    (
      mode == Exact &&
      (kind != self.kind(b.piece) || (kind == Line && a.piece != b.piece))
    )
  }
  let outs = []
  let mut start = 0
  let mut node = first
  while start < pieces.length() {
    let corner = match self.pieces[pieces[start].piece] {
      Corner(at~, sweep~, ..) => Some((at, sweep))
      Seg(_) => None
    }
    let mut end = start + 1
    while end < pieces.length() &&
          corner is None &&
          !splits(pieces[end - 1], pieces[end]) {
      end += 1
    }
    let run = pieces[start:end].to_owned()
    let tail = pieces[end - 1]
    // Runs share their node. Next to a corner it lies exactly on the corner's arc; two
    // runs that meet without one share the point midway between their ends.
    let next = match pieces.get(end) {
      None => last
      Some(following) => {
        let starts = self.piece_point(following.piece, following.from)
        if corner is Some(_) || self.is_corner(following.piece) {
          starts
        } else {
          self.piece_point(tail.piece, tail.to).lerp(starts, 0.5)
        }
      }
    }
    let out = match corner {
      Some((center, sweep)) =>
        OutCurve::Arc(
          center~,
          start=node,
          end=next,
          sweep=sweep * (tail.to - tail.from),
        )
      None => {
        let whole = arc.start == Seam &&
          arc.end == Seam &&
          start == 0 &&
          end == pieces.length()
        self.fit_open_or_whole(
          run,
          node,
          next,
          mode,
          held.get(outs.length()),
          work,
          whole~,
        )
      }
    }
    outs.push(out)
    node = next
    start = end
  }
  { outs, start: arc.start, end: arc.end, }
}

///|
/// Fit a run without corners; `whole` when it is all of a closed offset.
fn PlainOffset::fit_open_or_whole(
  self : PlainOffset,
  run : Array[Stretch],
  first : @values.Vec2,
  last : @values.Vec2,
  mode : FitMode,
  held : CurveKind?,
  work : Ref[Int32],
  whole~ : Bool,
) -> OutCurve raise SketchError {
  if mode == Exact &&
    !(held is Some(Spline(..))) &&
    self.exact_run(run, first, last) is Some(out) {
    return out
  }
  if mode == Legacy || whole {
    return self.fit_run(run, first, last, work, periodic=whole, divisions=2)
  }
  let hermite = () => {
    Some(self.hermite_run(run, first, last, work)) catch {
      _ => None
    }
  }
  let through = fewer_than => {
    Some(
      self.fit_run(
        run,
        first,
        last,
        work,
        periodic=false,
        divisions=1,
        fewer_than?,
      ),
    ) catch {
      _ => None
    }
  }
  // An offset made again keeps the form of the spline it holds where that can be fitted.
  let kept = match held {
    Some(Spline(control=true, ..)) => hermite()
    Some(Spline(control=false, ..)) => through(None)
    _ => None
  }
  if kept is Some(out) {
    return out
  }
  // Otherwise the form that holds fewer points. The fit through nodes stops once it
  // cannot be that one.
  let a = hermite()
  match (a, through(a.map(o => o.size()))) {
    (Some(a), Some(b)) => if b.size() < a.size() { b } else { a }
    (Some(out), None) | (None, Some(out)) => out
    (None, None) =>
      self.fit_run(run, first, last, work, periodic=false, divisions=2)
  }
}

///|
/// A run as one cubic B-spline on the source's own pieces. Each span is the cubic with
/// the exact offset's points and derivatives at its ends, from one span for each source
/// piece, and only spans not proven are halved.
fn PlainOffset::hermite_run(
  self : PlainOffset,
  run : Array[Stretch],
  first : @values.Vec2,
  last : @values.Vec2,
  work : Ref[Int32],
) -> OutCurve raise SketchError {
  let segs = self.run_segs(run)
  let exact = segs.map(Homogeneous::of)
  // The point and the derivative of the exact offset.
  let jet = (seg, t) => {
    let (v, k) = velocity_and_curvature(seg, t)
    let along = 1.0 - self.d * k
    // Inside a fold the offset runs backwards: that is no span of this curve.
    if !(along > 0.0) {
      raise SketchError::Invalid("offset runs backwards over a fold")
    }
    (normal_point(seg, t, self.d), v.scale(along))
  }
  let mut spans = run.mapi((k, s) => { ..s, piece: k, })
  let failure = Ref(SketchError::Invalid("offset arc could not be fitted"))
  // The cubics already proven, by the span: a cubic depends only on its span's ends, so
  // one that is kept is proven once.
  let proven : Map[(Int32, UInt64, UInt64), Cubic] = Map([])
  for _ in 0..<32 {
    let count = spans.length()
    if 3 * count + 1 >= MAX_SPLINE_POINTS {
      raise Invalid(
        "the offset needs too many control points to stay within \{OFFSET_TOLERANCE} mm: \{failure.val.text()}",
      )
    }
    let nodes = [first]
    let velocities = []
    for i, s in spans {
      let (start, v0) = jet(segs[s.piece], s.from)
      let (end, v1) = jet(segs[s.piece], s.to)
      if i > 0 && spans[i - 1].piece != s.piece {
        nodes[i] = nodes[i].lerp(start, 0.5)
      }
      nodes.push(end)
      velocities.push((v0, v1))
    }
    nodes[count] = last
    let cubics : Array[Cubic] = []
    let failing = []
    for i, s in spans {
      let (v0, v1) = velocities[i]
      let third = (s.to - s.from) / 3.0
      let (p0, p3) = (nodes[i], nodes[i + 1])
      let cubic : Cubic = {
        p0,
        p1: p0 + v0.scale(third),
        p2: p3 - v1.scale(third),
        p3,
      }
      cubics.push(cubic)
      let key = (
        s.piece,
        s.from.reinterpret_as_uint64(),
        s.to.reinterpret_as_uint64(),
      )
      if proven.get(key) == Some(cubic) {
        continue
      }
      let h = exact[s.piece].range(s.from, s.to)
      if disproven(h, cubic, self.d, FIT_TOLERANCE) {
        failure.val = far_from_offset()
        failing.push(i)
        continue
      }
      // The proof by chords is the cheaper one, and does where the curves bend a lot but
      // little of them; the other where the fit is close over a long span.
      if certify_either(h, cubic, self.d, work, failure) ||
        refusal_of(() => certify_hermite(h, cubic, self.d, FIT_TOLERANCE, work))
        is None {
        proven[key] = cubic
      } else {
        failing.push(i)
      }
      if work.val == 0 {
        raise Invalid("offset certificate work limit exceeded")
      }
    }
    if failing.is_empty() {
      return bspline_of(spans, cubics)
    }
    guard halve_failing(spans, failing) is Some(refined) else {
      raise failure.val
    }
    spans = refined
  }
  raise failure.val
}

///|
/// Whether a span is certainly farther than `tolerance` from the exact offset, so that no
/// proof can succeed: a point of the offset at its middle or a quarter from an end is
/// farther from all of the cubic. Such a span is halved at once.
fn disproven(
  h : Homogeneous,
  cubic : Cubic,
  distance : Double,
  tolerance : Double,
) -> Bool {
  for u in [0.5, 0.25, 0.75] {
    let p = h.split(u).0.normal_end(true, distance) catch { _ => continue }
    if beyond(p, cubic, tolerance) {
      return true
    }
  }
  false
}

///|
/// Whether `p` is farther than `tolerance`, and rounding, from every point of the cubic:
/// each half lies in the box of its control points, so a box that far away clears it.
/// False where the halving does not tell.
fn beyond(p : @values.Vec2, cubic : Cubic, tolerance : Double) -> Bool {
  let far = tolerance + 1.0e-9
  let stack = [(cubic, 0)]
  while stack.pop() is Some((c, depth)) {
    let { lo, hi, } = Corners::around(c.points())
    let gap = @values.vec2(
      fmax(fmax(lo.x - p.x, p.x - hi.x), 0.0),
      fmax(fmax(lo.y - p.y, p.y - hi.y), 0.0),
    )
    if gap.len() > far {
      continue
    }
    if c.p0.dist(p) <= far || c.p3.dist(p) <= far || depth >= 16 {
      return false
    }
    let (a, b) = c.halves()
    stack.push((a, depth + 1))
    stack.push((b, depth + 1))
  }
  true
}

///|
/// The proven cubics of `spans` as one clamped cubic B-spline over the spans' lengths:
/// a triple knot where two meet, a double one where they meet with one derivative. The
/// node there then follows from the control points beside it, and is left out.
fn bspline_of(spans : Array[Stretch], cubics : Array[Cubic]) -> OutCurve {
  let lengths = spans.map(s => s.to - s.from)
  let mut largest = 0.0
  for c in cubics {
    for p in c.points() {
      largest = fmax(fmax(largest, p.x.abs()), p.y.abs())
    }
  }
  let scale = 1.0 + largest
  let controls = [cubics[0].p0]
  let knots = [0.0, 0.0, 0.0, 0.0]
  let mut u = 0.0
  for i, c in cubics {
    controls.push(c.p1)
    controls.push(c.p2)
    u += lengths[i]
    let mut times = 4
    if cubics.get(i + 1) is Some(next) {
      let (h0, h1) = (lengths[i], lengths[i + 1])
      let smooth = (c.p2.scale(h1) + next.p1.scale(h0)).scale(1.0 / (h0 + h1))
      times = if smooth.dist(c.p3) <= 1.0e-9 * scale { 2 } else { 3 }
    }
    if times > 2 {
      controls.push(c.p3)
    }
    for _ in 0..<times {
      knots.push(u)
    }
  }
  Spline(nodes=controls, cubics~, periodic=false, knots=Some(knots))
}

///|
/// The offset of a run that is all one source line, or all one source arc, as that line
/// or an arc about the same centre. `None` for any other run, and where an end is not on
/// the exact offset up to rounding: such a run is fitted.
fn PlainOffset::exact_run(
  self : PlainOffset,
  run : Array[Stretch],
  first : @values.Vec2,
  last : @values.Vec2,
) -> OutCurve? {
  let kind = self.kind(run[0].piece)
  if run.any(s => self.kind(s.piece) != kind) {
    return None
  }
  let rounding = 1.0e-9 * (1.0 + fmax(first.len(), last.len()))
  if !(first.dist(last) > 1.0e3 * rounding) {
    return None
  }
  match kind {
    Free => None
    Line => {
      guard run is [s] && self.pieces[s.piece] is Seg(Line(..) as seg) else {
        return None
      }
      let ends = Some(
        (normal_point(seg, 0.0, self.d), normal_point(seg, 1.0, self.d)),
      ) catch {
        _ => None
      }
      guard ends is Some((a, b)) && (b - a).normalized() is Some(along) else {
        return None
      }
      let off = (p : @values.Vec2) => (p - a).cross(along).abs()
      if off(first) <= rounding &&
        off(last) <= rounding &&
        (last - first).dot(along) > 0.0 {
        Some(Line(start=first, end=last))
      } else {
        None
      }
    }
    Circle(center~, radius~, ccw~) => {
      // The offset runs the source's way round as long as it stays on the source's side
      // of the centre.
      let along = if ccw { radius - self.d } else { radius + self.d }
      if !(along > 1.0e3 * rounding) ||
        (center.dist(first) - along).abs() > rounding ||
        (center.dist(last) - along).abs() > rounding {
        return None
      }
      let between = (p : @values.Vec2, q : @values.Vec2) => {
        let (u, v) = (p - center, q - center)
        @det.atan2(u.cross(v), u.dot(v))
      }
      let turn = between(first, last)
      let sweep = if ccw && turn <= 0.0 {
        turn + @values.TAU
      } else if !ccw && turn >= 0.0 {
        turn - @values.TAU
      } else {
        turn
      }
      // The source turns at most once round within one run.
      let mut turned = 0.0
      for s in run {
        if self.pieces[s.piece] is Seg(Conic(a~, b~, ..)) {
          turned += between(a, b).abs() * (s.to - s.from)
        }
      }
      if (sweep.abs() - turned).abs() < 0.5 {
        Some(Arc(center~, start=first, end=last, sweep~))
      } else {
        None
      }
    }
  }
}

///|
/// Every piece simple by itself, and no two meeting but at a node they share.
fn verify_trimmed(fitted : Array[FittedArc]) -> Unit raise SketchError {
  let prims = []
  for arc in fitted {
    for out in arc.outs {
      match out {
        Spline(cubics~, ..) => cubics.each(c => prims.push(Prim::Cubic(c)))
        Line(start~, end~) =>
          prims.push(
            Cubic({
              p0: start,
              p1: start.lerp(end, 1.0 / 3.0),
              p2: start.lerp(end, 2.0 / 3.0),
              p3: end,
            }),
          )
        Arc(center~, start~, end~, sweep~) => {
          let pending = [
            Prim::Arc(
              center~,
              radius=center.dist(start),
              start=(start - center).angle(),
              sweep~,
              p0=start,
              p1=end,
            ),
          ]
          while pending.pop() is Some(prim) {
            if prim is Arc(sweep~, ..) && sweep.abs() > PI / 4.0 {
              let (a, b) = prim.halves()
              pending.push(b)
              pending.push(a)
            } else {
              prims.push(prim)
            }
          }
        }
      }
    }
  }
  if prims.any(p => !p.locally_simple()) {
    raise Invalid("trimmed offset spline cannot be certified locally simple")
  }
  pairs_apart(prims, { left: MAX_PAIR_WORK, calls: Ref(0), })
}

// The plain offset of a chain of curves: every exact piece moved along its normal, and an
// arc about each corner. Ported from `Raw` and what goes with it in
// `crates/sketch/src/freeform_offset/trim.rs`.

///|
/// The most samples of the plain offset its crossings are looked for with.
const MAX_SAMPLES : Int32 = 32768

///|
/// The widest gap between consecutive curves of a chain.
const SNAP : Double = OFFSET_TOLERANCE / 8.0

///|
/// How far a source end whose speed vanishes (a Bézier handle without length) may bulge
/// from the straight line that replaces it. Such an end has infinite curvature and no
/// normal that can be proven, so its tail becomes its chord; the fits are proven to what
/// this leaves of the tolerance.
const TAIL : Double = OFFSET_TOLERANCE / 4.0

///|
const FIT_TOLERANCE : Double = OFFSET_TOLERANCE - TAIL

///|
/// Joints whose two offset ends are at most this far apart (a kink of a fraction of a
/// degree) are joined directly, not round a corner arc. The shared node sits midway.
const KINK : Double = OFFSET_TOLERANCE * 0.8

///|
/// One piece of the plain offset.
priv enum OffsetSrc {
  /// An exact source piece, moved along its normal.
  Seg(@values.Seg2)
  /// A corner of the source: the offset turns about `at`, from the displacement `from`
  /// through `sweep` radians (backwards at an inner corner, where trimming takes it off).
  Corner(at~ : @values.Vec2, from~ : @values.Vec2, sweep~ : Double)
}

///|
/// What a source piece was drawn as.
#derive(Eq)
priv enum SrcKind {
  Free
  /// Its offset is the parallel line.
  Line
  /// At most a quarter turn of a source arc of this circle: its offset is an arc about
  /// the same centre.
  Circle(center~ : @values.Vec2, radius~ : Double, ccw~ : Bool)
}

///|
/// The plain offset of a chain, by a parameter `u`: a piece's index and the parameter on
/// it.
priv struct PlainOffset {
  pieces : Array[OffsetSrc]
  /// A line or an arc keeps its form in the offset; everything else, corners and bridges
  /// between pieces too, is free-form.
  kinds : Array[SrcKind]
  /// The place in the chain of the curve each piece comes from, or comes after.
  curves : Array[Int32]
  d : Double
  closed : Bool
}

///|
fn rotate(v : @values.Vec2, angle : Double) -> @values.Vec2 {
  v.scale(@det.cos(angle)) + v.perp().scale(@det.sin(angle))
}

///|
fn PlainOffset::span(self : PlainOffset) -> Double {
  self.pieces.length().to_double()
}

///|
/// The piece at `u` and the parameter on it.
fn PlainOffset::locate(
  self : PlainOffset,
  u : Double,
) -> (Int32, Double) raise SketchError {
  let count = self.pieces.length()
  if !@values.is_finite(u) || count == 0 {
    raise Invalid("offset parameter out of range")
  }
  let n = self.span()
  let u = if self.closed { rem_euclid(u, n) } else { clamp(u, 0.0, n) }
  let i = u.floor().to_int()
  let i = if i > count - 1 { count - 1 } else { i }
  (i, clamp(u - i.to_double(), 0.0, 1.0))
}

///|
/// Whether piece `i` is a moved source piece, not a corner.
fn PlainOffset::is_seg(self : PlainOffset, i : Int32) -> Bool {
  self.pieces.get(i) is Some(Seg(_))
}

///|
fn PlainOffset::is_corner(self : PlainOffset, i : Int32) -> Bool {
  self.pieces.get(i) is Some(Corner(..))
}

///|
fn PlainOffset::kind(self : PlainOffset, i : Int32) -> SrcKind {
  self.kinds.get(i).unwrap_or(Free)
}

///|
fn PlainOffset::piece_point(
  self : PlainOffset,
  i : Int32,
  t : Double,
) -> @values.Vec2 raise SketchError {
  match self.pieces.get(i) {
    Some(Seg(seg)) => normal_point(seg, t, self.d)
    Some(Corner(at~, from~, sweep~)) => at + rotate(from, sweep * t)
    None => raise Invalid("offset piece out of range")
  }
}

///|
fn PlainOffset::point(
  self : PlainOffset,
  u : Double,
) -> @values.Vec2 raise SketchError {
  let (i, t) = self.locate(u)
  self.piece_point(i, t)
}

///|
/// The point of the source the offset is taken from at `u`.
fn PlainOffset::source(
  self : PlainOffset,
  u : Double,
) -> @values.Vec2 raise SketchError {
  let (i, t) = self.locate(u)
  match self.pieces[i] {
    Seg(seg) => seg.point_at(t)
    Corner(at~, ..) => at
  }
}

///|
/// The velocity and the signed curvature of a source piece.
fn velocity_and_curvature(
  seg : @values.Seg2,
  t : Double,
) -> (@values.Vec2, Double) raise SketchError {
  let (v, a) = velocity_and_acceleration(seg, t)
  let speed = v.len()
  if !(speed > 1.0e-12) || !@values.is_finite(speed) {
    raise Invalid("offset source has a stationary tangent")
  }
  (v, v.cross(a) / @det.powi(speed, 3))
}

///|
fn velocity_and_acceleration(
  seg : @values.Seg2,
  t : Double,
) -> (@values.Vec2, @values.Vec2) raise SketchError {
  let zero = @values.vec2_zero
  match seg.derivatives(t, 2) {
    Some(d) => (d.get(0).unwrap_or(zero), d.get(1).unwrap_or(zero))
    None => raise Invalid("nonfinite offset derivative")
  }
}

///|
/// The signed curvature of the source at `u`; `None` on a corner.
fn PlainOffset::curvature(
  self : PlainOffset,
  u : Double,
) -> Double? raise SketchError {
  let (i, t) = self.locate(u)
  match self.pieces[i] {
    Seg(seg) => Some(velocity_and_curvature(seg, t).1)
    Corner(..) => None
  }
}

///|
/// The velocity of the plain offset: the source's scaled by `1 - d k`, so backwards
/// inside a fold.
fn PlainOffset::velocity(
  self : PlainOffset,
  u : Double,
) -> @values.Vec2 raise SketchError {
  let (i, t) = self.locate(u)
  match self.pieces[i] {
    Seg(seg) => {
      let (v, k) = velocity_and_curvature(seg, t)
      v.scale(1.0 - self.d * k)
    }
    Corner(from~, sweep~, ..) => rotate(from, sweep * t).perp().scale(sweep)
  }
}

///|
/// How far apart two parameters are, the short way round a closed chain.
fn PlainOffset::gap(self : PlainOffset, a : Double, b : Double) -> Double {
  let g = (a - b).abs()
  if self.closed {
    fmin(g, self.span() - g)
  } else {
    g
  }
}

///|
/// The plain offset of the curves of a chain, in order, each walked forwards or
/// backwards.
fn PlainOffset::of_chain(
  sk : Sketch,
  order : Array[(Int32, Bool)],
  d : Double,
) -> PlainOffset raise SketchError {
  if order.is_empty() || !@values.is_finite(d) || d.abs() < 1.0e-9 {
    raise Invalid("invalid offset")
  }
  let segs = []
  let seg_kinds = []
  let seg_curves = []
  // Counted to the end of the chain also past the limit: the refusal says how many
  // pieces it has.
  let mut count = 0
  for place, entry in order {
    let (curve, forward) = entry
    let pieces = sk.exact_pieces(curve)
    if pieces.is_empty() {
      raise Invalid("offset source has a curve with no exact pieces")
    }
    let pieces = if forward { pieces } else { walked_back(pieces) }
    for piece in pieces {
      let kind = match piece {
        Line(..) => SrcKind::Line
        Arc(center~, radius~, sweep~, ..) =>
          Circle(center~, radius~, ccw=sweep > 0.0)
        _ => Free
      }
      let exact = quarter_turns(piece)
      count += exact.length()
      if count <= MAX_PIECES {
        for seg in exact {
          segs.push(seg)
          seg_kinds.push(kind)
          seg_curves.push(place)
        }
      }
    }
  }
  if count > MAX_PIECES {
    raise too_many_pieces(count, order.length())
  }
  if segs.is_empty() {
    raise Invalid("offset source has no pieces")
  }
  // The joints as given, before any tail is replaced.
  let ends = segs.map(s => (s.point_at(0.0), s.point_at(1.0)))
  let segs = segs.map(resolve_stationary_ends)
  let last = segs.length() - 1
  let closed = ends[0].0.dist(ends[last].1) <= SNAP
  let raw : PlainOffset = { pieces: [], kinds: [], curves: [], d, closed, }
  for i, seg in segs {
    let place = seg_curves[i]
    raw.push(Seg(seg), seg_kinds[i], place)
    if i == last && !closed {
      continue
    }
    let j = if i == last { 0 } else { i + 1 }
    let next = segs[j]
    let joint = ends[i].1
    let next_start = ends[j].0
    if joint.dist(next_start) > SNAP {
      raise Invalid("the offset chain has a gap between consecutive curves")
    }
    // Replaced tails and any gap are bridged by straight lines through the joints as
    // given, so the chain has no gap. One shorter than what a sketch calls the same
    // point is no piece: a line that short has no tangent.
    let mut previous = seg
    let mut from = seg.point_at(1.0)
    for p in [joint, next_start, next.point_at(0.0)] {
      if from.dist(p) > 1.0e-9 {
        let line : @values.Seg2 = Line(a=from, b=p)
        raw.push_corner(previous, line, place)
        raw.push(Seg(line), Free, place)
        previous = line
        from = p
      }
    }
    raw.push_corner(previous, next, place)
  }
  raw
}

///|
fn PlainOffset::push(
  self : PlainOffset,
  piece : OffsetSrc,
  kind : SrcKind,
  place : Int32,
) -> Unit {
  self.pieces.push(piece)
  self.kinds.push(kind)
  self.curves.push(place)
}

///|
/// Add the corner between two source pieces, unless they meet smoothly enough to be
/// joined directly.
fn PlainOffset::push_corner(
  self : PlainOffset,
  a : @values.Seg2,
  b : @values.Seg2,
  place : Int32,
) -> Unit raise SketchError {
  guard a.derivative(1.0).normalized() is Some(ta) &&
    b.derivative(0.0).normalized() is Some(tb) else {
    raise Invalid("offset source has a stationary tangent")
  }
  let sweep = @det.atan2(ta.cross(tb), ta.dot(tb))
  if sweep.abs() > PI - 1.0e-6 {
    raise Invalid("the offset source turns back on itself at a joint")
  }
  if self.d.abs() * 2.0 * @det.sin(sweep.abs() / 2.0) > KINK {
    let from = ta.perp().scale(self.d)
    self.push(Corner(at=a.point_at(1.0), from~, sweep~), Free, place)
  }
}

///|
/// Source pieces the proof understands: arcs as exact rational quadratics of at most a
/// quarter turn each, everything else as it is.
fn quarter_turns(seg : @values.Seg2) -> Array[@values.Seg2] raise SketchError {
  match seg {
    Arc(center~, radius~, start~, sweep~) => {
      if !(radius > 1.0e-9) ||
        !@values.is_finite(sweep) ||
        !(sweep.abs() > 1.0e-12) {
        raise Invalid("degenerate arc in offset source")
      }
      let parts = fmax((sweep.abs() / (PI / 2.0)).ceil(), 1.0).to_int()
      let step = sweep / parts.to_double()
      Array::makei(parts, k => {
        let a0 = start + step * k.to_double()
        let half = step / 2.0
        let w = @det.cos(half)
        Conic(
          a=center + from_angle(a0).scale(radius),
          apex=center + from_angle(a0 + half).scale(radius / w),
          b=center + from_angle(a0 + step).scale(radius),
          w~,
        )
      })
    }
    // Shorter than what a sketch calls the same point, a line is the gap between two
    // pieces that meet: it has no tangent.
    Line(a~, b~) if a.dist(b) < 1.0e-9 => []
    other => [other]
  }
}

///|
/// How far the piece strays from its chord between `eps` from an end and that end.
fn tail_bulge(seg : @values.Seg2, at_end : Bool, eps : Double) -> Double {
  let at = (eps : Double) => if at_end { 1.0 - eps } else { eps }
  let p = seg.point_at(at(eps))
  let chord = seg.point_at(at(0.0)) - p
  let mut worst = 0.0
  for k in 1..<32 {
    let r = seg.point_at(at(eps * k.to_double() / 32.0)) - p
    let along = clamp(r.dot(chord) / fmax(chord.len2(), 1.0e-300), 0.0, 1.0)
    worst = fmax(worst, (r - chord.scale(along)).len())
  }
  worst
}

///|
/// Cut off the longest tail that bulges at most `TAIL` from its chord at each end where
/// the piece's speed vanishes. The chain bridges it with that chord.
fn resolve_stationary_ends(
  seg : @values.Seg2,
) -> @values.Seg2 raise SketchError {
  let scale = seg.length()
  if !(scale > 1.0e-9) || !@values.is_finite(scale) {
    raise Invalid("offset source has a degenerate piece")
  }
  let mut seg = seg
  for at_end in [false, true] {
    if seg.derivative(if at_end { 1.0 } else { 0.0 }).len() > 1.0e-6 * scale {
      continue
    }
    // The bulge grows with the tail.
    let mut lo = 0.0
    let mut hi = 0.25
    if tail_bulge(seg, at_end, hi) <= TAIL {
      lo = hi
    } else {
      for _ in 0..<60 {
        let mid = (lo + hi) / 2.0
        if tail_bulge(seg, at_end, mid) <= TAIL {
          lo = mid
        } else {
          hi = mid
        }
      }
    }
    let cut = if at_end { 1.0 - lo } else { lo }
    if !(lo > 0.0) || !(seg.derivative(cut).len() > 1.0e-6 * scale) {
      raise Invalid(
        "offset source has a stationary end that cannot be resolved",
      )
    }
    let (before, after) = seg.split_at(cut)
    seg = if at_end { before } else { after }
  }
  seg
}

///|
/// Whether the plain offset folds at one of 33 even points of each piece: the distance
/// is at least the radius of the bend there on the offset's side. A fold between the
/// points is not looked for.
fn PlainOffset::folds_at_a_sample(self : PlainOffset) -> Bool {
  let per = 32
  for j in 0..<=(self.pieces.length() * per) {
    let u = fmin(j.to_double() / per.to_double(), self.span())
    let k = self.curvature(u) catch { _ => None }
    if k is Some(k) && self.d * k >= 1.0 {
      return true
    }
  }
  false
}

///|
/// The tightest bend on the offset's side that the distance is larger than: its radius,
/// the point of the source there and the parameter.
fn PlainOffset::tightest_fold(
  self : PlainOffset,
  us : Array[Double],
) -> (Double, @values.Vec2, Double)? {
  let mut worst = None
  for u in us {
    let k = self.curvature(u) catch { _ => None }
    guard k is Some(k) && self.d * k >= 1.0 else { continue }
    let radius = 1.0 / k.abs()
    if worst is Some((least, _, _)) && !(radius < least) {
      continue
    }
    worst = Some((radius, self.source(u), u)) catch { _ => worst }
  }
  worst
}

///|
/// The parameters the plain offset is sampled at: even ones, and more wherever it turns
/// sharply or back between two, so that a small fold is not stepped over.
fn PlainOffset::samples(self : PlainOffset) -> Array[Double] {
  let count = self.pieces.length()
  let per = MAX_SAMPLES / 4 / (if count > 0 { count } else { 1 })
  let per = if per < 16 { 16 } else if per > 512 { 512 } else { per }
  let out : Array[Double] = []
  let add = (u : Double) => if out.last() != Some(u) { out.push(u) }
  let direction = (u : Double) => {
    self.velocity(u).normalized() catch {
      _ => None
    }
  }
  let mut budget = MAX_SAMPLES
  for j in 0..<(count * per) {
    let a = j.to_double() / per.to_double()
    let b = (j + 1).to_double() / per.to_double()
    add(a)
    // Halve depth first, so that the samples come out in order.
    let stack = [(a, b, 0)]
    while stack.pop() is Some((lo, hi, depth)) {
      let turn = match (direction(lo), direction(hi)) {
        (Some(p), Some(q)) => @det.atan2(p.cross(q), p.dot(q)).abs()
        _ => @double.infinity
      }
      if turn <= 0.35 || depth >= 16 || budget == 0 {
        if lo > a {
          add(lo)
        }
        continue
      }
      budget -= 1
      let mid = (lo + hi) / 2.0
      stack.push((mid, hi, depth + 1))
      stack.push((lo, mid, depth + 1))
    }
  }
  add(self.span())
  out
}

///|
/// The plain offset or its source at each of the parameters.
fn PlainOffset::points(
  self : PlainOffset,
  us : Array[Double],
) -> Array[@values.Vec2] raise SketchError {
  us.map(u => self.point(u))
}

///|
fn PlainOffset::sources(
  self : PlainOffset,
  us : Array[Double],
) -> Array[@values.Vec2] raise SketchError {
  us.map(u => self.source(u))
}

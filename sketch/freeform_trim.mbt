// Offsets of free-form curves and chains that a single linked spline cannot follow.
// Ported from the `Sketch` part of `crates/sketch/src/freeform_offset/trim.rs`.
//
// Where the distance is larger than a bend's radius, the plain normal offset turns back
// on itself and makes a small loop, and distant parts of a curve can cross the same way.
// A chain of curves also has corners. The offset here is the parallel boundary: the plain
// offset of every piece, joined round each corner by an arc about it, keeping only the
// points no point of the source is nearer to than the distance. The kept stretches meet
// at the plain offset's own crossings, in sharp corners.

///|
/// What an offset of a free-form curve made.
#derive(Eq, Debug)
pub(all) enum FreeformOffsetOutput {
  /// One spline that follows its source.
  Linked(Int32)
  /// Curves that meet where the plain offset's loops were trimmed off. Nothing links them
  /// to the source.
  Unlinked(Array[Int32])
}

///|
/// The fits of the last chain offsets made again. A sketch is solved over and over, and
/// a chain offset whose source and distance did not change gives the very same curves.
priv struct FitCache {
  entries : Array[(Array[UInt64], Array[FittedArc])]
  /// How many fits were not found.
  fits : Ref[Int32]
}

///|
/// Enough for the chain offsets of a few open sketches; the oldest goes first.
const MAX_CACHED_FITS : Int32 = 64

///|
let fit_cache : FitCache = { entries: [], fits: Ref(0), }

///|
fn FitCache::get(self : FitCache, key : Array[UInt64]) -> Array[FittedArc]? {
  for i = self.entries.length() - 1; i >= 0; i = i - 1 {
    if self.entries[i].0 == key {
      return Some(self.entries[i].1)
    }
  }
  None
}

///|
fn FitCache::put(
  self : FitCache,
  key : Array[UInt64],
  fitted : Array[FittedArc],
) -> Unit {
  self.entries.retain(e => e.0 != key)
  if self.entries.length() >= MAX_CACHED_FITS {
    self.entries.remove(0) |> ignore
  }
  self.entries.push((key, fitted))
}

///|
/// Everything making a chain offset again reads: the plain offset, bit for bit, how many
/// sources it runs over, and the forms of the curves it holds.
fn PlainOffset::rebuild_key(
  self : PlainOffset,
  sources : Int32,
  held : Array[CurveKind],
) -> Array[UInt64] {
  let key = []
  let int = (n : Int32) => key.push(n.to_int64().reinterpret_as_uint64())
  let num = (x : Double) => key.push(x.reinterpret_as_uint64())
  let flag = b => int(if b { 1 } else { 0 })
  let vec = (p : @values.Vec2) => {
    num(p.x)
    num(p.y)
  }
  num(self.d)
  flag(self.closed)
  int(sources)
  int(self.pieces.length())
  for piece in self.pieces {
    match piece {
      Seg(Line(a~, b~)) => {
        int(0)
        vec(a)
        vec(b)
      }
      Seg(Arc(center~, radius~, start~, sweep~)) => {
        int(1)
        vec(center)
        num(radius)
        num(start)
        num(sweep)
      }
      Seg(Cubic(p0~, p1~, p2~, p3~)) => {
        int(2)
        vec(p0)
        vec(p1)
        vec(p2)
        vec(p3)
      }
      Seg(Conic(a~, apex~, b~, w~)) => {
        int(3)
        vec(a)
        vec(apex)
        vec(b)
        num(w)
      }
      Seg(Bezier(p)) => {
        int(4)
        int(p.length())
        p.each(vec)
      }
      Corner(at~, from~, sweep~) => {
        int(5)
        vec(at)
        vec(from)
        num(sweep)
      }
    }
  }
  for kind in self.kinds {
    match kind {
      Free => int(0)
      Line => int(1)
      Circle(center~, radius~, ccw~) => {
        int(2)
        vec(center)
        num(radius)
        flag(ccw)
      }
    }
  }
  int(held.length())
  for kind in held {
    match kind {
      Line(..) => int(0)
      Circle(..) => int(1)
      Arc(..) => int(2)
      Ellipse(..) => int(3)
      Conic(..) => int(4)
      Spline(pts~, control~, degree~, periodic~, nurbs~, ..) => {
        int(5)
        int(pts.length())
        flag(control)
        int(degree)
        flag(periodic)
        flag(nurbs is Some(_))
      }
    }
  }
  key
}

///|
/// The one stretch of an open smooth plain offset with nothing to trim, fitted whole and
/// proven simple.
fn PlainOffset::fit_smooth(
  self : PlainOffset,
  held : Array[CurveKind],
) -> Array[FittedArc] raise SketchError {
  if self.closed || self.has_corner() {
    raise Invalid("the offset is not one smooth open run")
  }
  let arc : KeptArc = { a: 0.0, b: self.span(), start: Free, end: Free, }
  let fitted = [self.fit_arc(arc, [], Exact, held, Ref(MAX_OFFSET_WORK))]
  verify_trimmed(fitted)
  fitted
}

///|
fn PlainOffset::has_corner(self : PlainOffset) -> Bool {
  self.pieces.any(p => p is Corner(..))
}

///|
/// The curves the trimmed offset is made of: the stretches kept between its crossings,
/// each fitted and proven. An open offset whose end comes back too near the source folds
/// there and cannot be fitted whole: it is fitted between its ends cut back.
fn PlainOffset::kept_curves(
  self : PlainOffset,
  us : Array[Double],
  crossings : Array[Crossing],
  mode : FitMode,
  held : Array[CurveKind],
) -> Array[FittedArc] raise SketchError {
  let src = self.sources(us)
  let between = ends => {
    let arcs = self.kept_arcs(crossings, us, src, ends)
    let work = Ref(MAX_OFFSET_WORK)
    let mut made = 0
    let fitted = []
    for arc in arcs {
      let from = if made < held.length() { made } else { held.length() }
      let arc = self.fit_arc(arc, crossings, mode, held[from:], work)
      made += arc.outs.length()
      fitted.push(arc)
    }
    verify_trimmed(fitted)
    fitted
  }
  between((0.0, self.span())) catch {
    error => {
      guard self.free_ends(us, src, crossings) is Some(ends) else {
        raise error
      }
      between(ends) catch {
        _ => raise error
      }
    }
  }
}

///|
/// The error, with the bend the offset folds over when it does and the curve of the
/// chain that has it.
fn Sketch::explain_fold(
  self : Sketch,
  order : Array[(Int32, Bool)],
  raw : PlainOffset,
  us : Array[Double],
  error : SketchError,
) -> SketchError {
  guard raw.tightest_fold(us) is Some((radius, at, u)) else { return error }
  let piece = raw.locate(u).0 catch { _ => -1 }
  let curve = if raw.curves.get(piece) is Some(place) &&
    order.get(place) is Some((curve, _)) &&
    self.curves.get(curve) is Some(curve) {
    " of \{curve.id}"
  } else {
    ""
  }
  Invalid(
    "the offset distance \{decimals(raw.d.abs(), 4)} mm is larger than the tightest bend on that side\{curve} (radius \{decimals(radius, 4)} mm near (\{decimals(at.x, 3)}, \{decimals(at.y, 3)})), and the offset could not be trimmed there: \{error.text()}",
  )
}

///|
/// Offset a free-form curve, walked forwards or backwards, to its left. An open smooth
/// curve whose plain offset neither folds nor crosses itself gets it as one compact
/// spline. It is not linked: keep it with its source by `record_freeform_chain_offset`,
/// so that it is made again when the source or the distance changes. A closed smooth one
/// gets the linked offset. Where the plain offset folds or crosses itself its loops are
/// trimmed off, and the outer corners of the curve's own are rounded.
pub fn Sketch::offset_freeform(
  self : Sketch,
  source : Int32,
  forward : Bool,
  distance : Double,
) -> FreeformOffsetOutput raise SketchError {
  let order = [(source, forward)]
  let raw = Some(PlainOffset::of_chain(self, order, distance)) catch {
    _ => None
  }
  // A plain offset that folds runs backwards there, which no compact fit is proven for.
  // A fold between the samples, or a crossing, fails the fit's proof.
  if raw is Some(raw) && !raw.folds_at_a_sample() {
    let curves = Some(self.add_smooth_offset(raw)) catch { _ => None }
    if curves is Some(curves) {
      return Unlinked(curves)
    }
  }
  let plain = try self.add_freeform_offset(source, forward, distance) catch {
    error => error
  } noraise {
    output => return Linked(output)
  }
  guard raw is Some(raw) else { raise plain }
  let us = raw.samples()
  let trimmed = self.add_trimmed_offset(
    raw,
    us,
    // Like a chain's, a corner of the curve itself is rounded where it is outer.
    require_crossing=!raw.has_corner(),
  ) catch {
    error => raise self.explain_fold(order, raw, us, error)
  }
  match trimmed {
    Some(curves) => Unlinked(curves)
    None => raise self.explain_fold(order, raw, us, plain)
  }
}

///|
/// Add the offset of an open smooth curve, whole.
fn Sketch::add_smooth_offset(
  self : Sketch,
  raw : PlainOffset,
) -> Array[Int32] raise SketchError {
  let fitted = raw.fit_smooth([])
  let curves = self.add_fitted(fitted, 0)
  // The solve that follows makes the curve again in the form it was made in, which is
  // this very fit.
  let held = curves.map(c => self.curves[c].kind)
  fit_cache.put(raw.rebuild_key(1, held), fitted)
  curves
}

///|
/// Offset a chain of curves, in order, each walked forwards or backwards: every piece's
/// normal offset, joined round the corners by arcs and trimmed where it folds or crosses.
/// The curves made are plain ones, not linked to the chain.
pub fn Sketch::offset_freeform_chain(
  self : Sketch,
  order : Array[(Int32, Bool)],
  distance : Double,
) -> Array[Int32] raise SketchError {
  let raw = PlainOffset::of_chain(self, order, distance)
  let us = raw.samples()
  let curves = self.add_trimmed_offset(raw, us, require_crossing=false) catch {
    error => raise self.explain_fold(order, raw, us, error)
  }
  or_invalid(curves, "offset chain produced nothing")
}

///|
/// Add the trimmed offset; `None` when a crossing is required and there is nothing to
/// trim.
fn Sketch::add_trimmed_offset(
  self : Sketch,
  raw : PlainOffset,
  us : Array[Double],
  require_crossing~ : Bool,
) -> Array[Int32]? raise SketchError {
  let crossings = raw.crossings(us, raw.points(us))
  if crossings.is_empty() &&
    require_crossing &&
    raw.free_ends(us, raw.sources(us), crossings) is None {
    return None
  }
  let fitted = raw.kept_curves(us, crossings, Exact, [])
  Some(self.add_fitted(fitted, crossings.length()))
}

///|
/// Add the curves of a fitted offset, its stretches meeting at its `crossings` crossings.
/// Its points are its own, and fixed: a drag must not bend it away from the distance it
/// was proven for.
fn Sketch::add_fitted(
  self : Sketch,
  fitted : Array[FittedArc],
  crossings : Int32,
) -> Array[Int32] raise SketchError {
  let candidate = self.copy()
  let corners : Array[Int32?] = Array::make(crossings, None)
  let outputs = []
  let shared = (end : ArcEnd, at) => {
    match end {
      Crossing(i) =>
        match corners[i] {
          Some(p) => p
          None => {
            let p = candidate.add_point(at)
            corners[i] = Some(p)
            p
          }
        }
      Free | Seam => candidate.add_point(at)
    }
  }
  for arc in fitted {
    guard arc.outs is [first, ..] else { raise Invalid("empty offset arc") }
    let arc_start = shared(arc.start, first.ends().0)
    let mut node = arc_start
    for k, out in arc.outs {
      let (_, end_at) = out.ends()
      let end = if k + 1 < arc.outs.length() {
        candidate.add_point(end_at)
      } else if arc.end == Seam {
        arc_start
      } else {
        shared(arc.end, end_at)
      }
      let kind : CurveKind = match out {
        Spline(nodes~, periodic~, knots~, ..) => {
          let pts = [node]
          for i in 1..<(nodes.length() - 1) {
            pts.push(candidate.add_point(nodes[i]))
          }
          pts.push(end)
          spline_kind(pts, periodic, knots)
        }
        Arc(center~, sweep~, ..) => {
          let c = candidate.add_point(center)
          // A sketch arc runs counter-clockwise from `a` to `b`.
          if sweep >= 0.0 {
            Arc(c~, a=node, b=end)
          } else {
            Arc(c~, a=end, b=node)
          }
        }
        Line(..) => Line(a=node, b=end)
      }
      outputs.push(candidate.add_curve(kind))
      node = end
    }
  }
  for i in self.points.length()..<candidate.points.length() {
    candidate.points[i].fixed = true
  }
  self.become(candidate)
  outputs
}

///|
/// The kinds of the curves a chain offset holds.
fn Sketch::held_kinds(
  self : Sketch,
  record : FreeformChainOffset,
) -> Array[CurveKind] raise SketchError {
  record.outputs.map(id => {
    or_invalid(self.curve_by_id(id), "an offset output vanished").1.kind
  })
}

///|
/// Make a trimmed chain offset again at its distance, moving the curves it made: their
/// ids stay, so a profile of them is still found.
fn Sketch::rebuild_freeform_chain_offset(
  self : Sketch,
  record : FreeformChainOffset,
) -> Unit raise SketchError {
  let order = record.sources.map(s => {
    (or_invalid(self.curve_index(s.0), "an offset source vanished"), s.1)
  })
  let raw = PlainOffset::of_chain(self, order, record.distance)
  let held = self.held_kinds(record)
  let key = raw.rebuild_key(order.length(), held)
  if fit_cache.get(key) is Some(fitted) {
    self.move_chain_outputs(record, fitted)
    return
  }
  fit_cache.fits.val += 1
  let (fitted, settled) = raw.fit_again(order.length(), held)
  fit_cache.put(key, fitted)
  self.move_chain_outputs(record, fitted)
  // The curves may hold more or fewer points now. Where the fit is the one this form
  // gives too, the next solve finds it under that form.
  if settled {
    let now = raw.rebuild_key(order.length(), self.held_kinds(record))
    if now != key {
      fit_cache.put(now, fitted)
    }
  }
}

///|
/// The plain offset fitted with curves in the forms of the `held` ones, and whether
/// curves held in the forms of these would get these very curves again. That is so for one
/// open smooth curve fitted whole: the fit tries the held form first.
fn PlainOffset::fit_again(
  self : PlainOffset,
  sources : Int32,
  held : Array[CurveKind],
) -> (Array[FittedArc], Bool) raise SketchError {
  let matches = (fitted : Array[FittedArc]?, points) => {
    guard fitted is Some(fitted) else { return false }
    let mut i = 0
    for arc in fitted {
      for out in arc.outs {
        guard held.get(i) is Some(kind) &&
          (if points { out.fits_points(kind) } else { out.fits(kind) }) else {
          return false
        }
        i += 1
      }
    }
    i == held.length()
  }
  // A fold fails the whole fit's proof and a crossing the proof that it is simple; either
  // is then looked for below.
  if sources == 1 && held.length() == 1 {
    let exact = Some(self.fit_smooth(held)) catch { _ => None }
    if exact is Some(fitted) && matches(exact, false) {
      return (fitted, true)
    }
  }
  let us = self.samples()
  let crossings = self.crossings(us, self.points(us))
  let exact = Some(self.kept_curves(us, crossings, Exact, held)) catch {
    _ => None
  }
  if exact is Some(fitted) && matches(exact, true) {
    return (fitted, false)
  }
  // A design saved before lines and arcs kept their form holds splines there.
  let mut refused = None
  let legacy = Some(self.kept_curves(us, crossings, Legacy, [])) catch {
    error => {
      refused = Some(error)
      None
    }
  }
  if legacy is Some(fitted) && matches(legacy, true) {
    return (fitted, false)
  }
  if exact is Some(fitted) && matches(exact, false) {
    return (fitted, false)
  }
  if legacy is Some(fitted) && matches(legacy, false) {
    return (fitted, false)
  }
  raise refused.unwrap_or(shape_changed())
}

///|
fn shape_changed() -> SketchError {
  Invalid(
    "the offset's shape changed at this distance; break the offset and make it again",
  )
}

///|
/// Move the curves of a chain offset to its fit, in order.
fn Sketch::move_chain_outputs(
  self : Sketch,
  record : FreeformChainOffset,
  fitted : Array[FittedArc],
) -> Unit raise SketchError {
  let mut index = 0
  for arc in fitted {
    for k, out in arc.outs {
      let id = or_invalid(
        record.outputs.get(index),
        "an offset output vanished",
      )
      let (_, curve) = or_invalid(
        self.curve_by_id(id),
        "an offset output vanished",
      )
      // Every start point but the first is the end of the curve before, which set it. A
      // closed chain's last curve ends where the first one starts.
      let seam = k + 1 == arc.outs.length() && arc.end == Seam
      self.move_chain_output(curve, out, index == 0, !seam)
      index += 1
    }
  }
}

///|
/// Move one curve of a trimmed offset to where it is now. Its points keep their ids.
/// `set_start` and `set_end` tell whether the point at each end is its own to place.
fn Sketch::move_chain_output(
  self : Sketch,
  curve : Curve,
  out : OutCurve,
  set_start : Bool,
  set_end : Bool,
) -> Unit raise SketchError {
  let (start, end) = out.ends()
  let place = (from, to) => {
    if set_start {
      self.hold_point(from, start)
    }
    if set_end {
      self.hold_point(to, end)
    }
  }
  match (curve.kind, out) {
    (Spline(pts~, ..), Spline(nodes~, periodic~, knots~, ..)) => {
      guard pts is [first, ..] && pts is [.., last] else {
        raise Invalid("an offset output has no points")
      }
      // The curve keeps the points it has and takes new ones where the fit needs more.
      // Points it no longer needs stay in the sketch, as in the original.
      let inner = nodes.length() - 2
      let points = [first]
      for i in 1..<=inner {
        let p = if i + 1 < pts.length() {
          pts[i]
        } else {
          self.add_point(nodes[i])
        }
        self.hold_point(p, nodes[i])
        points.push(p)
      }
      points.push(last)
      place(first, last)
      curve.kind = spline_kind(points, periodic, knots)
    }
    (Line(a~, b~), Line(..)) => place(a, b)
    (Arc(c~, a~, b~), Arc(center~, sweep~, ..)) => {
      self.hold_point(c, center)
      // A sketch arc runs counter-clockwise from `a` to `b`.
      if sweep >= 0.0 {
        place(a, b)
      } else {
        place(b, a)
      }
    }
    _ => raise shape_changed()
  }
}

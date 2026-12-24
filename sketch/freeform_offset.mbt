// Free-form offsets with a certificate of their distance along the whole curve.
// Ported from `crates/sketch/src/freeform_offset.rs`.

///|
/// An offset of one free-form curve, fitted as a spline that stays linked to it.
#derive(Eq, Debug)
pub(all) struct FreeformOffset {
  source : String
  output : String
  forward : Bool
  distance : Double
  /// How many equal parts, a power of two, each exact piece of the source is cut
  /// into: the points of the fit keep their parts.
  divisions : Int32
  pieces : Int32
  closed : Bool
  tolerance : Double
  certificate : Int32
}

///|
/// A trimmed offset of a chain with a free-form curve in it: ordinary curves, kept with
/// the sources they were made from, so that the distance that drives them makes them
/// again when it changes. The curves keep their ids through that.
#derive(Eq, Debug)
pub(all) struct FreeformChainOffset {
  /// The sources, in the order they are walked, each with whether it runs forwards.
  sources : Array[(String, Bool)]
  /// The curves the offset made, in the order they were made.
  outputs : Array[String]
  /// The signed distance the offset runs at.
  distance : Double
}

///|
pub fn FreeformChainOffset::copy(
  self : FreeformChainOffset,
) -> FreeformChainOffset {
  { ..self, sources: self.sources.copy(), outputs: self.outputs.copy(), }
}

///|
/// Whether the curve `id` is made by a free-form offset. Its points are the offset's,
/// which making it again puts back, so it is not edited on its own.
pub fn Sketch::is_freeform_offset_output(self : Sketch, id : String) -> Bool {
  self.freeform_offsets.any(o => o.output == id) ||
  self.freeform_chain_offsets.any(o => o.outputs.contains(id))
}

///|
/// Whether the curve `id` is the source of a linked free-form offset, which keeps a
/// point for each part of its source and so refuses an edit that adds or removes
/// pieces. The offset of a chain is fitted again from whatever its sources became.
pub fn Sketch::is_linked_freeform_offset_source(
  self : Sketch,
  id : String,
) -> Bool {
  self.freeform_offsets.any(o => o.source == id)
}

///|
/// Whether the sketch holds a free-form offset of either kind, which a solve makes
/// again.
pub fn Sketch::has_freeform_offsets(self : Sketch) -> Bool {
  !self.freeform_offsets.is_empty() || !self.freeform_chain_offsets.is_empty()
}

///|
/// The most exact pieces offset together.
const MAX_PIECES : Int32 = 256

///|
const MAX_ASSOCIATIONS : Int32 = 128

///|
/// The most curves one trimmed chain offset is made of, and the most sources it has.
const MAX_CHAIN_SOURCES : Int32 = 512

///|
/// The most times a span is looked at while one offset, or every linked one of a sketch,
/// is proven.
const MAX_OFFSET_WORK : Int32 = 1048576

///|
/// The refusal of an offset of `curves` curves with `pieces` exact pieces in all: how
/// many there are, the limit, and how to get under it.
fn too_many_pieces(pieces : Int32, curves : Int32) -> SketchError {
  let refit = "Fit Spline Within Tolerance, `sketch.spline.fit_tolerance`"
  if curves > 1 {
    Invalid(
      "offset: the chain has \{pieces} pieces in all, and at most \{MAX_PIECES} can be offset together. If Chain is on, turn it off to offset only the selected curves. If it is already off, pick fewer curves. You can also refit the splines with fewer points (\{refit})",
    )
  } else {
    Invalid(
      "offset: the curve has \{pieces} pieces, at most \{MAX_PIECES} can be offset; refit it with fewer points first (\{refit})",
    )
  }
}

///|
/// What an error says, as the original writes it into another one.
fn SketchError::text(self : SketchError) -> String {
  match self {
    Unknown(id) => "unknown sketch entity `\{id}`"
    WrongKind(id, why) => "`\{id}` is the wrong kind of entity for this: \{why}"
    Duplicate(id) => "duplicate id `\{id}`"
    Invalid(why) => "invalid value: \{why}"
    TooLarge =>
      "sketch is too large (at most \{max_points()} points or curves); simplify the drawing, split it across sketches or raise Preferences > Sketch > Largest sketch (up to \{CEILING_POINTS}) — changing scale does not reduce how many curves it has"
  }
}

///|
/// Whether two cubics that follow each other lie on either side of a line through the
/// point they share.
fn separates_joint(a : Cubic, b : Cubic) -> Bool {
  let joint = a.p3
  let direction = a.p3 - a.p0 + (b.p3 - b.p0)
  joint.dist(b.p0) < 1.0e-7 &&
  [a.p0, a.p1, a.p2].all(p => (p - joint).dot(direction) < -1.0e-18) &&
  [b.p1, b.p2, b.p3].all(p => (p - joint).dot(direction) > 1.0e-18)
}

///|
/// Prove that the fit through `points` does not meet itself. Each cubic's derivative
/// controls lie ahead along its chord, so it does not cross itself, neighbours are told
/// apart at their joint, and the hulls of the others are separated. What is close or
/// unclear is refused.
fn verify_simple(
  points : Array[@values.Vec2],
  cubics : Array[Cubic],
  closed : Bool,
) -> Unit raise SketchError {
  for c in cubics {
    let chord = c.p3 - c.p0
    if [c.p1 - c.p0, c.p2 - c.p1, c.p3 - c.p2].any(d => d.dot(chord) <= 1.0e-18) {
      raise Invalid("offset spline cannot be certified locally simple")
    }
  }
  let n = cubics.length()
  for i in 1..<n {
    if !separates_joint(cubics[i - 1], cubics[i]) {
      raise Invalid("offset junction cannot be certified simple")
    }
  }
  if closed && n > 0 && !separates_joint(cubics[n - 1], cubics[0]) {
    raise Invalid("offset seam cannot be certified simple")
  }
  let controls = cubics.map(c => c.points())
  let boxes = controls.map(Span2::hull)
  let apart = (a : Range, b : Range) => a.hi < b.lo || b.hi < a.lo
  for i in 0..<n {
    for j in (i + 2)..<n {
      if (closed && i == 0 && j + 1 == n) ||
        apart(boxes[i].x, boxes[j].x) ||
        apart(boxes[i].y, boxes[j].y) {
        continue
      }
      let separated = [points[i + 1] - points[i], points[j + 1] - points[j]].any(d => {
          let across = d.perp()
          apart(
            Range::hull(controls[i], p => p.dot(across)),
            Range::hull(controls[j], p => p.dot(across)),
          )
        },
      )
      if !separated {
        raise Invalid("offset self-intersection or ambiguous close contact")
      }
    }
  }
}

///|
/// The exact pieces of a free-form curve; `None` for a line, an arc or a circle, and
/// where a point of it is missing.
fn Sketch::freeform_pieces(self : Sketch, ci : Int32) -> Array[@values.Seg2]? {
  guard self.curves.get(ci) is Some(curve) &&
    curve.kind.is_freeform() &&
    curve.kind.point_ids().all(p => self.point(p) is Some(_)) else {
    return None
  }
  match self.exact_pieces(ci) {
    [] => None
    pieces => Some(pieces)
  }
}

///|
/// The pieces of a curve walked the other way.
fn walked_back(pieces : Array[@values.Seg2]) -> Array[@values.Seg2] {
  pieces.rev().map(p => p.reversed())
}

///|
/// `n` is a power of two from 1 to 256.
fn divides(n : Int32) -> Bool {
  n <= 256 && power_of_two(n)
}

///|
/// An offset of one curve: the points its spline runs through, and what it was made from.
priv struct Fitted1 {
  points : Array[@values.Vec2]
  pieces : Int32
  closed : Bool
}

///|
/// The offset of `source` fitted with `divisions` spans for each of its pieces, proven
/// within `tolerance` and free of crossings.
fn Sketch::offset_geometry(
  self : Sketch,
  source : Int32,
  forward : Bool,
  d : Double,
  divisions : Int32,
  tolerance : Double,
  periodic : Bool,
  work : Ref[Int32],
) -> Fitted1 raise SketchError {
  if work.val == 0 {
    raise Invalid("offset transaction certificate work limit exceeded")
  }
  guard self.freeform_pieces(source) is Some(pieces) else {
    raise Invalid("offset source changed shape")
  }
  let count = pieces.length()
  if count > MAX_PIECES ||
    !divides(divisions) ||
    count * divisions >= MAX_SPLINE_POINTS ||
    !@values.is_finite(d) ||
    d.abs() < 1.0e-9 ||
    !@values.is_finite(tolerance) ||
    tolerance <= 0.0 ||
    tolerance > OFFSET_TOLERANCE {
    raise Invalid("invalid or excessive certified offset")
  }
  let pieces = if forward { pieces } else { walked_back(pieces) }
  let points : Array[@values.Vec2] = []
  let restricted = []
  for piece in pieces {
    let whole = Homogeneous::of(piece)
    let first = normal_point(piece, 0.0, d)
    match points.last() {
      Some(p) =>
        if p.dist(first) > 1.0e-7 {
          raise Invalid("free-form offset has a nonsmooth source junction")
        }
      None => points.push(first)
    }
    for i in 0..<divisions {
      let a = i.to_double() / divisions.to_double()
      let b = (i + 1).to_double() / divisions.to_double()
      restricted.push(whole.range(a, b))
      points.push(normal_point(piece, b, d))
    }
  }
  let last = points.length() - 1
  let closed = pieces[0].point_at(0.0).dist(pieces[count - 1].point_at(1.0)) <
    1.0e-7
  if closed {
    if points[0].dist(points[last]) > 1.0e-7 {
      raise Invalid("free-form closed offset has a nonsmooth seam")
    }
    points[last] = points[0]
  }
  let cubics = fit_cubics(points, periodic && closed)
  let allowance = if work.val < 65536 { work.val } else { 65536 }
  let budget = Ref(allowance)
  // Each span stands on its own proof, and either correspondence gives it. The one by
  // parameter only holds where the cubic keeps the source's speed; elsewhere it would
  // ask for far more points than the distance needs.
  let mut refused = None
  for i, h in restricted {
    guard i < cubics.length() else { break }
    let prove = align_midpoints => {
      certify(h, cubics[i], d, { tolerance, align_midpoints, }, budget)
    }
    prove(false) catch {
      _ =>
        prove(true) catch {
          error => {
            let piece = i / divisions
            // Counted from the start of the source, also when it is walked backwards.
            let span = if forward { piece + 1 } else { count - piece }
            refused = Some(self.refused_span(source, span, error))
            break
          }
        }
    }
  }
  work.val -= allowance - budget.val
  if refused is Some(error) {
    raise error
  }
  verify_simple(points, cubics, closed)
  { points, pieces: count, closed, }
}

///|
/// The error of a proof, with the span of the curve it failed on.
fn Sketch::refused_span(
  self : Sketch,
  source : Int32,
  span : Int32,
  error : SketchError,
) -> SketchError {
  guard error is Invalid(reason) && self.curves.get(source) is Some(curve) else {
    return error
  }
  let ends = if curve.kind is Spline(pts~, control=false, ..) &&
    pts.get(span - 1) is Some(a) &&
    pts.get(span) is Some(b) &&
    self.points.get(a) is Some(a) &&
    self.points.get(b) is Some(b) {
    " (from `\{a.id}` to `\{b.id}`)"
  } else {
    ""
  }
  Invalid("\{reason} on span \{span} of `\{curve.id}`\{ends}")
}

///|
/// Refuse a sketch too large to check who owns the points of its offsets.
fn Sketch::check_offset_sketch_size(self : Sketch) -> Unit raise SketchError {
  if self.points.length() > 100000 || self.curves.length() > 100000 {
    raise Invalid("offset sketch exceeds ownership validation limit")
  }
}

///|
/// How many times the curves of the sketch use each point.
fn Sketch::point_uses(self : Sketch) -> Array[Int32] raise SketchError {
  let uses = Array::make(self.points.length(), 0)
  let mut references = 0
  for curve in self.curves {
    if curve.kind is Spline(pts~, ..) && pts.length() > MAX_SPLINE_POINTS {
      raise Invalid("offset sketch contains an excessive spline")
    }
    for p in curve.kind.point_ids() {
      references += 1
      if references > 1000000 {
        raise Invalid("offset point ownership work limit exceeded")
      }
      if p >= 0 && p < uses.length() {
        uses[p] += 1
      }
    }
  }
  uses
}

///|
/// Whether the record's own numbers are possible.
fn FreeformOffset::plausible(self : FreeformOffset) -> Bool {
  id_ok(self.source) &&
  id_ok(self.output) &&
  self.source != self.output &&
  (self.certificate == 1 || self.certificate == 2) &&
  self.pieces > 0 &&
  self.pieces <= MAX_PIECES &&
  divides(self.divisions) &&
  self.pieces * self.divisions < MAX_SPLINE_POINTS &&
  @values.is_finite(self.distance) &&
  self.distance.abs() >= 1.0e-9 &&
  @values.is_finite(self.tolerance) &&
  self.tolerance > 0.0 &&
  self.tolerance <= OFFSET_TOLERANCE
}

///|
/// The points of the spline `kind` when it is one this offset makes.
fn FreeformOffset::nodes(
  self : FreeformOffset,
  kind : CurveKind,
) -> Array[Int32]? {
  if kind is Spline(pts~, control=false, degree=3, periodic~, ..) &&
    periodic == (self.certificate == 2) &&
    (self.certificate != 2 || self.closed) &&
    pts.length() == self.pieces * self.divisions + 1 {
    Some(pts)
  } else {
    None
  }
}

///|
/// Check the records of the linked offsets and who owns their points, without looking at
/// any geometry.
pub fn Sketch::validate_freeform_offsets(
  self : Sketch,
) -> Unit raise SketchError {
  if self.freeform_offsets.is_empty() {
    return
  }
  if self.freeform_offsets.length() > MAX_ASSOCIATIONS {
    raise Invalid("too many associative free-form offsets")
  }
  self.check_offset_sketch_size()
  let uses = self.point_uses()
  let outputs : Set[String] = Set([])
  for record in self.freeform_offsets {
    if !record.plausible() || outputs.contains(record.output) {
      raise Invalid("invalid cyclic or unbounded offset association")
    }
    outputs.insert(record.output)
    if self.freeform_offsets.any(o => {
        o.output == record.source && !outputs.contains(o.output)
      }) {
      raise Invalid("invalid cyclic or unbounded offset association")
    }
    let (_, source) = or_invalid(
      self.curve_by_id(record.source),
      "offset source vanished",
    )
    if !source.kind.is_freeform() {
      raise Invalid("offset source changed shape")
    }
    let (_, output) = or_invalid(
      self.curve_by_id(record.output),
      "offset output vanished",
    )
    guard record.nodes(output.kind) is Some(pts) &&
      pts.all(p => {
        self.points.get(p) is Some({ fixed: true, link: None, .. }) &&
        uses[p] == 1
      }) else {
      raise Invalid("invalid offset output point roles")
    }
  }
}

///|
/// Check the records of the trimmed chain offsets, without looking at any geometry.
pub fn Sketch::validate_freeform_chain_offsets(
  self : Sketch,
) -> Unit raise SketchError {
  if self.freeform_chain_offsets.is_empty() {
    return
  }
  if self.freeform_chain_offsets.length() > MAX_ASSOCIATIONS {
    raise Invalid("too many associative trimmed chain offsets")
  }
  self.check_offset_sketch_size()
  let curves = self.curves_by_id()
  let outputs : Set[String] = Set([])
  for record in self.freeform_chain_offsets {
    if record.sources.is_empty() ||
      record.sources.length() > MAX_CHAIN_SOURCES ||
      record.outputs.is_empty() ||
      record.outputs.length() > MAX_CHAIN_SOURCES ||
      !@values.is_finite(record.distance) ||
      record.distance.abs() < 1.0e-9 {
      raise Invalid("invalid trimmed chain offset association")
    }
    for source in record.sources {
      if !id_ok(source.0) {
        raise Invalid("invalid trimmed chain offset source")
      }
      if !curves.contains(source.0) {
        raise Invalid("trimmed chain offset source vanished")
      }
    }
    for id in record.outputs {
      if !id_ok(id) || outputs.contains(id) {
        raise Invalid("invalid trimmed chain offset output")
      }
      outputs.insert(id)
      if !curves.contains(id) {
        raise Invalid("trimmed chain offset output vanished")
      }
    }
  }
}

///|
/// Keep what a trimmed offset was made from, the curves it made and the distance it runs
/// at, which drives it: the offset is made again from the sources when it changes.
pub fn Sketch::record_freeform_chain_offset(
  self : Sketch,
  sources : Array[(Int32, Bool)],
  outputs : Array[Int32],
  distance : Double,
) -> Unit raise SketchError {
  if self.freeform_chain_offsets.length() >= MAX_ASSOCIATIONS {
    raise Invalid("too many associative trimmed chain offsets")
  }
  let id = (i, missing) => or_invalid(self.curves.get(i), missing).id
  self.freeform_chain_offsets.push({
    sources: sources.map(s => (id(s.0, "offset source vanished"), s.1)),
    outputs: outputs.map(i => id(i, "offset output vanished")),
    distance,
  })
}

///|
/// Add the offset of a free-form curve as one spline that follows it, the source walked
/// forwards or backwards and the distance to the left. Its spans are halved until the
/// offset is proven within the tolerance. The new curve's index.
pub fn Sketch::add_freeform_offset(
  self : Sketch,
  source : Int32,
  forward : Bool,
  distance : Double,
) -> Int32 raise SketchError {
  if self.freeform_offsets.length() >= MAX_ASSOCIATIONS {
    raise Invalid("too many associative free-form offsets")
  }
  let source_id = or_invalid(self.curves.get(source), "missing offset source").id
  let count = or_invalid(
    self.freeform_pieces(source),
    "offset source changed shape",
  ).length()
  if count > MAX_PIECES {
    raise too_many_pieces(count, 1)
  }
  let mut result = None
  let mut failure = SketchError::Invalid("offset subdivision limit exceeded")
  let work = Ref(MAX_OFFSET_WORK)
  for divisions = 1
      divisions <= 256 && count * divisions < MAX_SPLINE_POINTS
      divisions = divisions * 2 {
    let made = self.offset_geometry(
      source,
      forward,
      distance,
      divisions,
      OFFSET_TOLERANCE,
      true,
      work,
    ) catch {
      error => {
        failure = error
        continue
      }
    }
    result = Some((divisions, made))
    break
  }
  guard result is Some((divisions, { points, pieces, closed, })) else {
    raise failure
  }
  let candidate = self.copy()
  let pts = points.map(p => candidate.add_point(p))
  for i in pts {
    candidate.points[i].fixed = true
  }
  let output = candidate.add_curve(CurveKind::spline(pts, periodic=closed))
  candidate.freeform_offsets.push({
    source: source_id,
    output: candidate.curves[output].id,
    forward,
    distance,
    divisions,
    pieces,
    closed,
    tolerance: OFFSET_TOLERANCE,
    certificate: if closed {
      2
    } else {
      1
    },
  })
  self.become(candidate)
  output
}

///|
/// Make every linked offset again from where its source is.
fn Sketch::refresh_freeform_offsets(self : Sketch) -> Unit raise SketchError {
  if self.freeform_offsets.is_empty() {
    return
  }
  self.validate_freeform_offsets()
  let candidate = self.copy()
  let work = Ref(MAX_OFFSET_WORK)
  for index in 0..<candidate.freeform_offsets.length() {
    candidate.refresh_freeform_offset(index, work)
  }
  self.become(candidate)
}

///|
/// How many equal parts a record's source pieces are cut into now: fewer where the
/// source is an offset that has more pieces than it had.
fn Sketch::divisions_now(
  self : Sketch,
  record : FreeformOffset,
  count : Int32,
) -> Int32 raise SketchError {
  if count == record.pieces {
    return record.divisions
  }
  if !self.freeform_offsets.any(o => o.output == record.source) ||
    count < record.pieces ||
    count % record.pieces != 0 {
    raise Invalid(
      "offset source topology changed outside its refinement lineage",
    )
  }
  let ratio = count / record.pieces
  if !power_of_two(ratio) {
    raise Invalid("offset source refinement has incompatible point roles")
  }
  let divisions = record.divisions / ratio
  if divisions < 1 {
    1
  } else {
    divisions
  }
}

///|
fn power_of_two(n : Int32) -> Bool {
  n > 0 && (n & (n - 1)) == 0
}

///|
fn Sketch::refresh_freeform_offset(
  self : Sketch,
  index : Int32,
  work : Ref[Int32],
) -> Unit raise SketchError {
  let record = self.freeform_offsets[index]
  let (source, _) = or_invalid(
    self.curve_by_id(record.source),
    "offset source vanished",
  )
  let (output, curve) = or_invalid(
    self.curve_by_id(record.output),
    "offset output vanished",
  )
  let count = or_invalid(
    self.freeform_pieces(source),
    "offset source changed shape",
  ).length()
  let mut divisions = self.divisions_now(record, count)
  let mut made = None
  while made is None {
    made = Some(
      self.offset_geometry(
        source,
        record.forward,
        record.distance,
        divisions,
        record.tolerance,
        record.certificate == 2,
        work,
      ),
    ) catch {
      error => {
        if divisions >= 256 || count * (divisions * 2) >= MAX_SPLINE_POINTS {
          raise Invalid(
            "offset refinement limit reached while certifying its chain: \{error.text()}",
          )
        }
        divisions *= 2
        None
      }
    }
  }
  guard made is Some({ points, pieces, closed, }) else { return }
  if closed != record.closed {
    raise Invalid("offset source topology changed")
  }
  guard record.nodes(curve.kind) is Some(old) else {
    raise Invalid("offset output was edited; break its association first")
  }
  // The points there were keep their place along the source, and their ids. New ones go
  // in between, so what is dimensioned stays dimensioned.
  let old_spans = record.pieces * record.divisions
  let spans = pieces * divisions
  if spans % old_spans != 0 || !power_of_two(spans / old_spans) {
    raise Invalid(
      "offset refinement would change existing normalized point roles",
    )
  }
  let factor = spans / old_spans
  let pts = points.mapi((role, at) => {
    if role % factor == 0 {
      old[role / factor]
    } else {
      self.add_point(at)
    }
  })
  for role, i in pts {
    self.hold_point(i, points[role])
  }
  self.curves[output].kind = CurveKind::spline(
    pts,
    periodic=record.certificate == 2,
  )
  self.freeform_offsets[index] = { ..record, divisions, pieces, }
}

///|
/// Hold a point of an offset where the offset now runs.
fn Sketch::hold_point(self : Sketch, i : Int32, at : @values.Vec2) -> Unit {
  if self.points.get(i) is Some(p) {
    p.pos = at
    p.fixed = true
  }
}

///|
/// Make every trimmed chain offset again at its distance. The curves it made keep their
/// ids.
fn Sketch::refresh_freeform_chain_offsets(
  self : Sketch,
) -> Unit raise SketchError {
  if self.freeform_chain_offsets.is_empty() {
    return
  }
  self.validate_freeform_chain_offsets()
  let candidate = self.copy()
  for record in self.freeform_chain_offsets {
    candidate.rebuild_freeform_chain_offset(record)
  }
  self.become(candidate)
}

///|
/// Give every other curve that took a point of a linked offset (a line drawn from an
/// open offset's end) its own point there, coincident with it: the offset stays the only
/// owner of its points, and the curve follows it. The ids of the constraints added.
pub fn Sketch::detach_offset_points(
  self : Sketch,
) -> Array[String] raise SketchError {
  let added = []
  if self.freeform_offsets.is_empty() {
    return added
  }
  let outputs = Set(self.freeform_offsets.map(o => o.output))
  let nodes : Set[Int32] = Set([])
  for c in self.curves {
    if outputs.contains(c.id) {
      c.kind.point_ids().each(p => nodes.insert(p))
    }
  }
  let taken = []
  for i, c in self.curves {
    if !outputs.contains(c.id) {
      for p in c.kind.point_ids() {
        if nodes.contains(p) {
          taken.push((i, p))
        }
      }
    }
  }
  for entry in taken {
    let (ci, node) = entry
    let at = or_invalid(self.point(node), "offset output point vanished")
    let own = self.add_point(at)
    let curve = self.curves[ci]
    curve.kind = curve.kind.map_points(p => if p == node { own } else { p })
    added.push(self.add_constraint(Coincident(p=node, q=own)))
  }
  added
}

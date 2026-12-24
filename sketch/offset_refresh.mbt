// Placing the curves of offsets again after their sources or distances changed.
// Ported from `refresh_offsets`, `refresh_analytic_offsets`, `cut_to_joints` and
// `crosses_itself` in `crates/sketch/src/offset.rs`.

///|
fn source_changed() -> SketchError {
  Invalid("an offset source vanished or changed shape")
}

///|
/// The value, or the error of an offset whose sources are not what they were.
fn[T] still(x : T?) -> T raise SketchError {
  match x {
    Some(x) => x
    None => raise source_changed()
  }
}

///|
/// Place the curves of every offset at its distance from where its sources are now,
/// the distances taken from their dimensions first. When one cannot be, the sketch
/// stays as it was.
pub fn Sketch::refresh_offsets(self : Sketch) -> Unit raise SketchError {
  if self.offsets.is_empty() && !self.has_freeform_offsets() {
    return
  }
  let candidate = self.copy()
  candidate.take_offset_distances()
  candidate.refresh_analytic_offsets()
  candidate.refresh_freeform_offsets()
  candidate.refresh_freeform_chain_offsets()
  // After the lines are put back on their exact parallels: a fitted neighbour can
  // still miss one by more than a profile joins.
  candidate.join_tangent_offset_contacts()
  // An offset that follows a joined line was made before the line's end moved. The
  // analytic ones are not made again: that would put the line back.
  candidate.refresh_freeform_offsets()
  candidate.refresh_freeform_chain_offsets()
  self.become(candidate)
}

///|
/// Which offset of a sketch.
#derive(Eq)
priv enum OffsetIndex {
  Analytic(Int32)
  Linked(Int32)
  Chain(Int32)
}

///|
/// The offset that made the curve `output`.
fn Sketch::offset_of_output(self : Sketch, output : String) -> OffsetIndex? {
  if self.offsets.search_by(o => o.owns_output(output)) is Some(i) {
    Some(Analytic(i))
  } else if self.freeform_offsets.search_by(o => o.output == output) is Some(i) {
    Some(Linked(i))
  } else if self.freeform_chain_offsets.search_by(o => {
      o.outputs.contains(output)
    })
    is Some(i) {
    Some(Chain(i))
  } else {
    None
  }
}

///|
/// Give each offset the distance its dimension asks for.
fn Sketch::take_offset_distances(self : Sketch) -> Unit raise SketchError {
  let dimensioned = []
  for constraint in self.constraints {
    guard constraint.kind is OffsetDistance(output~, value~, reverse~) else {
      continue
    }
    self.validate(constraint.kind)
    let offset = or_invalid(
      self.offset_of_output(output),
      "missing offset dimension association",
    )
    if dimensioned.contains(offset) {
      raise Invalid("an offset must have exactly one distance dimension")
    }
    dimensioned.push(offset)
    if constraint.driven {
      if !(offset is Analytic(i) && self.driven_offset(i) is Some(_)) {
        raise Invalid(
          "only an offset of lines, arcs or a circle, not of a rounded convex outline or a spline, can have a driven distance",
        )
      }
      continue
    }
    let distance = if reverse { -value } else { value }
    match offset {
      Analytic(i) => self.offsets[i].distance = distance
      Linked(i) =>
        self.freeform_offsets[i] = { ..self.freeform_offsets[i], distance, }
      Chain(i) =>
        self.freeform_chain_offsets[i] = {
          ..self.freeform_chain_offsets[i],
          distance,
        }
    }
  }
}

///|
/// Wider than a profile's join (1e-4 mm) and wider than the offset fit (0.002 mm).
/// Twice a few millimetres, the other side of an outline, stays outside it.
const MAX_CONTACT_GAP : Double = 0.05

///|
/// How far a fitted offset may lie from the exact one (mm).
pub const OFFSET_TOLERANCE : Double = 0.002

///|
/// Pull a tangent line's offset onto the offset of the curve it ends on.
///
/// The line is not in that curve's chain (it meets it in the middle), so the two
/// offsets do not share an endpoint. A fitted copy of the curve is allowed to miss the
/// line's exact parallel by the offset fit, which is wider than the gap a profile
/// still treats as one point. When the miss is small, the line's free end moves onto
/// the fitted copy. A miss as wide as the line standing on the other side is left
/// alone.
fn Sketch::join_tangent_offset_contacts(self : Sketch) -> Unit {
  let tangents : Array[(Int32, Int32)] = []
  for c in self.constraints {
    if c is { driven: false, kind: Tangent(a~, b~), .. } {
      tangents.push((a, b))
    }
  }
  if tangents.is_empty() {
    return
  }
  // Where each end goes, and how far it was off.
  let moves : Map[Int32, (@values.Vec2, Double)] = Map([])
  for c in self.constraints {
    guard c is { driven: false, kind: PointOnCurve(p=contact, c=host), .. } &&
      self.curves.get(host) is Some(on) else {
      continue
    }
    let mut spur = None
    for i, curve in self.curves {
      if i != host &&
        curve.kind.ends() is Some((a, b)) &&
        (a == contact || b == contact) &&
        tangents.any(t => t == (i, host) || t == (host, i)) {
        spur = Some(curve)
        break
      }
    }
    guard spur is Some(spur) else { continue }
    let host_outputs = self.offset_outputs_of(on.id)
    if host_outputs.is_empty() {
      continue
    }
    for index, offset in self.offsets {
      if offset.topology is None &&
        offset.sources.search_by(s => s.0 == spur.id) is Some(place) &&
        offset.outputs.get(place) is Some(output) &&
        !self.offset_is_driven(index) &&
        self.tangent_offset_end(
          output,
          spur,
          offset.sources[place].1,
          contact,
          host_outputs,
        )
        is Some((end, at, gap)) {
        match moves.get(end) {
          Some((_, best)) if !(gap < best) => ()
          _ => moves[end] = (at, gap)
        }
      }
    }
  }
  for p, move_ in moves {
    self.points[p].pos = move_.0
  }
}

///|
/// The free end of the offset line `output` of the line `spur` that matches its end
/// `contact`, the place on `host_outputs` it should be at, and how far off it is;
/// `None` where it stays.
fn Sketch::tangent_offset_end(
  self : Sketch,
  output : String,
  spur : Curve,
  forward : Bool,
  contact : Int32,
  host_outputs : Array[Int32],
) -> (Int32, @values.Vec2, Double)? {
  guard self.curve_by_id(output) is Some((_, curve)) &&
    !curve.fixed &&
    // A line's offset keeps as its start the first point along the walk.
    curve.kind is Line(a~, b~) &&
    spur.kind is Line(a=source_a, b=source_b) else {
    return None
  }
  let (walk_start, walk_end) = if forward {
    (source_a, source_b)
  } else {
    (source_b, source_a)
  }
  let end = if contact == walk_start {
    a
  } else if contact == walk_end {
    b
  } else {
    return None
  }
  let mut users = 0
  for c in self.curves {
    if c.kind.uses(end) {
      users += 1
    }
  }
  guard users == 1 &&
    self.point(end) is Some(pos) &&
    pos.is_finite() &&
    self.closest_on_curves(host_outputs, pos) is Some((gap, on)) &&
    self.point(a) is Some(pa) &&
    self.point(b) is Some(pb) else {
    return None
  }
  // Only a fitted miss: the nearest point of the other offset lies within the fit of
  // this line. A separate offset on the other side is farther, and moving to it would
  // pull the line across its source.
  let along = pb - pa
  if along.len() <= 1.0e-9 {
    return None
  }
  let toward = on - pos
  let off_the_line = toward.len() *
    @det.sin(@geom.Vec2Geom::angle_between(along, toward))
  if gap < MAX_CONTACT_GAP && off_the_line <= OFFSET_TOLERANCE && on.is_finite() {
    Some((end, on, gap))
  } else {
    None
  }
}

///|
/// The curves of every offset made from the curve `source`.
fn Sketch::offset_outputs_of(self : Sketch, source : String) -> Array[Int32] {
  let ids = []
  for offset in self.offsets {
    if offset.follows(source) {
      ids.append(offset.outputs)
    }
  }
  for offset in self.freeform_offsets {
    if offset.source == source {
      ids.push(offset.output)
    }
  }
  for offset in self.freeform_chain_offsets {
    if offset.sources.any(s => s.0 == source) {
      ids.append(offset.outputs)
    }
  }
  ids.filter_map(id => self.curve_index(id))
}

///|
/// The nearest point of `curves` to `at`, and how far it is.
fn Sketch::closest_on_curves(
  self : Sketch,
  curves : Array[Int32],
  at : @values.Vec2,
) -> (Double, @values.Vec2)? {
  let mut best : (Double, @values.Vec2)? = None
  for curve in curves {
    for piece in self.exact_pieces(curve) {
      let p = piece.point_at(piece.closest_param(at))
      let d = at.dist(p)
      if @values.is_finite(d) && !(best is Some((least, _)) && d >= least) {
        best = Some((d, p))
      }
    }
  }
  best
}

///|
fn Sketch::refresh_analytic_offsets(self : Sketch) -> Unit raise SketchError {
  // Built when an offset first needs it, and again after a convex offset, the only
  // step here that adds or removes curves.
  let mut curve_at : Map[String, Int32]? = None
  for index in 0..<self.offsets.length() {
    // An offset the solve reads has its points placed by it.
    let pinned = !self.offset_is_solved(index)
    if pinned && self.refresh_convex_offset(index) {
      curve_at = None
      continue
    }
    let at = match curve_at {
      Some(at) => at
      None => {
        let at = self.curves_by_id()
        curve_at = Some(at)
        at
      }
    }
    self.refresh_analytic_offset(self.offsets[index], at, pinned)
  }
}

///|
/// A piece of an outline: its shape, its two ends, and for an arc whether the chain
/// follows it forward (anticlockwise).
priv struct Piece {
  shape : Shape
  a : @values.Vec2
  b : @values.Vec2
  ccw : Bool?
}

///|
/// The arc about `c` from `a` to `b`, anticlockwise when `ccw`.
fn Piece::arc(
  c : @values.Vec2,
  r : Double,
  a : @values.Vec2,
  b : @values.Vec2,
  ccw : Bool,
) -> Piece {
  let (from, to) = if ccw { (a, b) } else { (b, a) }
  let start = (from - c).angle()
  let sweep = rem_euclid((to - c).angle() - start, @values.TAU)
  { shape: Round(c~, r~, start~, sweep~), a, b, ccw: Some(ccw), }
}

///|
/// Where the piece starts and ends the way the chain runs, for one whose ends are
/// those of the drawn curve.
fn Piece::walked(self : Piece) -> (@values.Vec2, @values.Vec2) {
  if self.ccw == Some(false) {
    (self.b, self.a)
  } else {
    (self.a, self.b)
  }
}

///|
/// Which way the piece of an offset runs at `p`: a line along itself, an arc
/// anticlockwise round its centre when it follows its source forward.
fn Piece::direction(self : Piece, p : @values.Vec2) -> @values.Vec2 {
  match (self.shape, self.ccw) {
    (Line(a~, b~), _) => b - a
    (Round(c~, ..), Some(true)) => (p - c).perp()
    (Round(c~, ..), Some(false)) => (c - p).perp()
    _ => @values.vec2_zero
  }
}

///|
/// The source `kind` and its copy at `distance`; `None` for a circle, whose copy is
/// `out` with another radius, set here.
fn Sketch::offset_piece(
  self : Sketch,
  kind : CurveKind,
  forward : Bool,
  distance : Double,
  out : () -> Curve raise SketchError,
) -> (Piece, Piece)? raise SketchError {
  match kind {
    Line(a~, b~) => {
      let (a, b) = (still(self.point(a)), still(self.point(b)))
      let (a, b) = if forward { (a, b) } else { (b, a) }
      let n = still((b - a).normalized()).perp().scale(distance)
      Some(
        (
          { shape: Line(a~, b~), a, b, ccw: None, },
          { shape: Line(a=a + n, b=b + n), a: a + n, b: b + n, ccw: None, },
        ),
      )
    }
    Arc(c~, a~, b~) => {
      let c = still(self.point(c))
      let (a, b) = (still(self.point(a)), still(self.point(b)))
      let radius = c.dist(a)
      let start = (a - c).angle()
      let sweep = rem_euclid((b - c).angle() - start, @values.TAU)
      let source : Piece = {
        shape: Round(c~, r=radius, start~, sweep~),
        a,
        b,
        ccw: Some(forward),
      }
      let r = radius - (if forward { distance } else { -distance })
      if r <= 1.0e-9 {
        raise Invalid("the offset collapses an arc")
      }
      let a = c + still((a - c).normalized()).scale(r)
      let b = c + still((b - c).normalized()).scale(r)
      let (a, b) = if forward { (a, b) } else { (b, a) }
      Some(
        (
          source,
          {
            shape: Round(c~, r~, start=0.0, sweep=@values.TAU),
            a,
            b,
            ccw: Some(forward),
          },
        ),
      )
    }
    Circle(c~, r~) => {
      still(self.point(c)) |> ignore
      let r = r - distance
      if r <= 1.0e-9 {
        raise Invalid("the offset collapses a circle")
      }
      let out = out()
      guard out.kind is Circle(c~, ..) else { raise source_changed() }
      out.kind = Circle(c~, r~)
      None
    }
    _ => raise source_changed()
  }
}

///|
/// A round of an offset: an arc of the offset distance about the point where two
/// sources touch.
priv struct OffsetRound {
  centre : @values.Vec2
  a : Int32
  b : Int32
}

///|
/// An offset as its sources make it: the sources, their copies uncut, and the rounds
/// by the piece before them.
priv struct OffsetLayout {
  closed : Bool
  distance : Double
  outline : Array[Piece]
  pieces : Array[Piece]
  rounds : Map[Int32, OffsetRound]
}

///|
/// The way two uncut copies meet nearest `guess`, first; NaN last.
fn nearest_first(
  found : Array[@values.Vec2],
  guess : @values.Vec2,
) -> Array[@values.Vec2] {
  match found {
    [p, q] => {
      let (dp, dq) = (p.dist(guess), q.dist(guess))
      if dq < dp || (dp.is_nan() && !dq.is_nan()) {
        [q, p]
      } else {
        found
      }
    }
    _ => found
  }
}

///|
/// Refuse an offset that left out the copy of a short line, because the copies of the
/// pieces beside it met before its own started, once that copy has room.
///
/// The line is still drawn, between two sources that do not touch. While it stays run
/// over, the pieces beside it meet at their crossing as they did. With room for its
/// copy (a smaller distance, a longer line) that crossing lies outside the outline.
fn Sketch::check_left_out_lines(
  self : Sketch,
  o : OffsetLayout,
) -> Unit raise SketchError {
  let n = o.pieces.length()
  for i in 0..<(if o.closed { n } else { n - 1 }) {
    let j = (i + 1) % n
    // Where source `i` ends and source `j` starts, the way the chain runs.
    let e = o.outline[i].walked().1
    let s = o.outline[j].walked().0
    guard line_copy(e, s, o.distance) is Some((ca, cb)) else { continue }
    fn near(p : Int32, q : @values.Vec2) {
      self.point(p) is Some(at) && at.dist(q) <= 1.0e-6
    }

    let drawn = e.dist(s) > 1.0e-6 &&
      self.curves.any(c => {
        c.kind is Line(a~, b~) &&
        ((near(a, e) && near(b, s)) || (near(a, s) && near(b, e)))
      })
    if !drawn {
      continue
    }
    let (x, y) = (o.pieces[i], o.pieces[j])
    let copy = Shape::Line(a=ca, b=cb)
    if nearest_first(intersections(x.shape, copy), (x.b + ca).scale(0.5))
      is [ja, ..] &&
      nearest_first(intersections(y.shape, copy), (y.a + cb).scale(0.5))
      is [jb, ..] &&
      runs_along(ja, jb, e, s, 1.0e-7) {
      raise Invalid(
        "a short line this offset left out has room for a copy now: delete the offset and make it again to follow the whole outline",
      )
    }
  }
}

///|
/// Where piece `i` ends and piece `j` starts: one point where they meet, or the two
/// ends of a round between them.
fn OffsetLayout::joint(
  self : OffsetLayout,
  i : Int32,
  j : Int32,
) -> (@values.Vec2, @values.Vec2) raise SketchError {
  let (x, y) = (self.pieces[i], self.pieces[j])
  if self.rounds.contains(i) {
    return (x.b, y.a)
  }
  if x.b.dist(y.a) < 1.0e-6 {
    return (x.b, x.b)
  }
  let guess = (x.b + y.a).scale(0.5)
  // Where the sources touch, as two tangent arcs do at a dog bone's notch, both
  // crossings are as far from the corner and rounding chose one. The pieces overlap
  // there: they meet where both are cut short, not where both run on and cross into a
  // loop.
  fn cut_short(p : @values.Vec2) {
    (p - x.b).dot(x.direction(x.b)) < 0.0 &&
    (p - y.a).dot(y.direction(y.a)) > 0.0
  }

  match nearest_first(intersections(x.shape, y.shape), guess) {
    [p, q, ..] if (q.dist(guess) - p.dist(guess)).abs() <=
      1.0e-9 * (1.0 + p.dist(q)) &&
      !cut_short(p) &&
      cut_short(q) => (q, q)
    [p, ..] => (p, p)
    [] => raise Invalid("the offset curves no longer meet")
  }
}

///|
/// The rounds of an offset: the outputs past the sources' own, each an arc about the
/// point where two sources touch and their copies move apart.
fn Sketch::offset_rounds(
  self : Sketch,
  offset : OffsetChain,
  outline : Array[Piece],
  curve_at : Map[String, Int32],
  ends_at : Array[Int32],
) -> Map[Int32, OffsetRound] raise SketchError {
  let rounds : Map[Int32, OffsetRound] = Map([])
  let n = outline.length()
  for k in offset.sources.length()..<offset.outputs.length() {
    let curve = self.curves[still(curve_at.get(offset.outputs[k]))]
    guard curve.kind is Arc(c~, a~, b~) &&
      ends_at.search(c) is Some(i) &&
      i < n &&
      (offset.closed || i + 1 < n) &&
      outline[i].b.dist(outline[(i + 1) % n].a) <= 1.0e-6 &&
      !rounds.contains(i) else {
      raise source_changed()
    }
    rounds[i] = { centre: still(self.point(c)), a, b, }
  }
  rounds
}

///|
/// Move a point an offset places, and fix it where no solve does.
fn Sketch::place_offset_point(
  self : Sketch,
  p : Int32,
  at : @values.Vec2,
  pinned : Bool,
) -> Unit {
  if self.points.get(p) is Some(point) {
    point.pos = at
    point.fixed = pinned
  }
}

///|
fn Sketch::refresh_analytic_offset(
  self : Sketch,
  offset : OffsetChain,
  curve_at : Map[String, Int32],
  pinned : Bool,
) -> Unit raise SketchError {
  let count = offset.sources.length()
  let made = offset.outputs.length()
  if made < count ||
    made > 2 * count ||
    count > 10_000 ||
    !@values.is_finite(offset.distance) {
    raise Invalid("damaged offset chain")
  }
  fn curve(id : String) -> Curve raise SketchError {
    self.curves[still(curve_at.get(id))]
  }

  let outline : Array[Piece] = []
  let pieces : Array[Piece] = []
  // The point each source ends at, the way the chain runs.
  let ends_at = []
  for entry in offset.sources {
    let (id, forward) = entry
    let kind = curve(id).kind
    if kind is (Line(a~, b~) | Arc(a~, b~, ..)) {
      ends_at.push(if forward { b } else { a })
    }
    if self.offset_piece(kind, forward, offset.distance, () => {
        curve(still(offset.outputs.get(0)))
      })
      is Some((source, copy)) {
      outline.push(source)
      pieces.push(copy)
    }
  }
  if pieces.is_empty() {
    return
  }
  let n = pieces.length()
  let uncut : OffsetLayout = {
    closed: offset.closed,
    distance: offset.distance,
    outline,
    pieces,
    rounds: Map([]),
  }
  self.check_left_out_lines(uncut)
  let o = {
    ..uncut,
    rounds: self.offset_rounds(offset, outline, curve_at, ends_at),
  }
  let joints = []
  if offset.closed {
    joints.push(o.joint(n - 1, 0))
  } else {
    joints.push((pieces[0].a, pieces[0].a))
  }
  for i in 0..<(n - 1) {
    joints.push(o.joint(i, i + 1))
  }
  if !offset.closed {
    joints.push((pieces[n - 1].b, pieces[n - 1].b))
  }
  if offset.closed &&
    !crosses_itself(outline, true) &&
    crosses_itself(o.cut_to_joints(joints), false) {
    raise Invalid("the offset curves would cross")
  }
  fn after(i : Int32) {
    if offset.closed {
      (i + 1) % n
    } else {
      i + 1
    }
  }

  for i in 0..<n {
    guard o.rounds.get(i) is Some(round) else { continue }
    let (end, start) = joints[after(i)]
    // A round turns about its centre the way the copies run past it: clockwise for a
    // copy to the left, anticlockwise for one to the right.
    let (at_a, at_b) = if offset.distance < 0.0 {
      (end, start)
    } else {
      (start, end)
    }
    self.place_offset_point(round.a, at_a, pinned)
    self.place_offset_point(round.b, at_b, pinned)
  }
  for i in 0..<count {
    let (pa, pb) = match curve(offset.outputs[i]).kind {
      Line(a~, b~) => (a, b)
      Arc(a~, b~, ..) => if offset.sources[i].1 { (a, b) } else { (b, a) }
      _ => raise source_changed()
    }
    // Test the actual extent. A constrained end can still be beyond the corner when
    // the end aligned with the source would have reached it.
    let shape = still(pieces.get(i)).shape
    let a = if offset.has_free_ends() && i == 0 {
      shape.project(still(self.point(pa)))
    } else {
      joints[i].1
    }
    let b = if offset.has_free_ends() && i + 1 == count {
      shape.project(still(self.point(pb)))
    } else {
      joints[after(i)].0
    }
    if shape is Line(a=p, b=q) && (b - a).dot(q - p) <= 1.0e-9 {
      raise Invalid("the offset curves would cross")
    }
    self.place_offset_point(pa, a, pinned)
    self.place_offset_point(pb, b, pinned)
  }
}

///|
/// The pieces of a closed offset outline, each cut to its joints: a line between them,
/// an arc from one to the other the way its source runs. A joint is where one piece
/// ends and the next starts; where they differ, a round joins them.
fn OffsetLayout::cut_to_joints(
  self : OffsetLayout,
  joints : Array[(@values.Vec2, @values.Vec2)],
) -> Array[Piece] {
  let n = self.pieces.length()
  let cut = []
  for i, piece in self.pieces {
    let a = joints[i].1
    let (b, next) = joints[(i + 1) % n]
    cut.push(
      match (piece.shape, self.outline[i].ccw) {
        (Round(c~, r~, ..), Some(ccw)) => Piece::arc(c, r, a, b, ccw)
        _ => { shape: Line(a~, b~), a, b, ccw: None, }
      },
    )
    if self.rounds.get(i) is Some(round) {
      cut.push(
        Piece::arc(
          round.centre,
          self.distance.abs(),
          b,
          next,
          self.distance < 0.0,
        ),
      )
    }
  }
  cut
}

///|
/// A box: left, bottom, right, top.
priv struct Bounds {
  x0 : Double
  y0 : Double
  x1 : Double
  y1 : Double
}

///|
fn Piece::bounds(self : Piece) -> Bounds {
  match self.shape {
    Line(a~, b~) =>
      {
        x0: fmin(a.x, b.x),
        y0: fmin(a.y, b.y),
        x1: fmax(a.x, b.x),
        y1: fmax(a.y, b.y),
      }
    Round(c~, r~, ..) => { x0: c.x - r, y0: c.y - r, x1: c.x + r, y1: c.y + r, }
  }
}

///|
/// Whether a gap of more than `tol` lies between the boxes, along x or y.
fn Bounds::apart(self : Bounds, o : Bounds, tol : Double) -> Bool {
  self.x1 < o.x0 - tol ||
  o.x1 < self.x0 - tol ||
  self.y1 < o.y0 - tol ||
  o.y1 < self.y0 - tol
}

///|
/// For each box the later ones that can overlap it in x, in order, found by a sweep
/// over the boxes sorted by their left side with the very test of `apart`, so that it
/// only skips pairs that test would skip. Boxes that are not finite have every later
/// one.
fn sweep_partners(boxes : Array[Bounds], tol : Double) -> Array[Array[Int32]] {
  let n = boxes.length()
  let finite = @values.is_finite(tol) &&
    boxes.all(b => {
      [b.x0, b.y0, b.x1, b.y1].all(v => @values.is_finite(v)) &&
      b.x0 <= b.x1 &&
      b.y0 <= b.y1
    })
  if !finite {
    return Array::makei(n, i => Array::makei(n - 1 - i, k => i + 1 + k))
  }
  let partners = Array::makei(n, _ => [])
  let order = Array::makei(n, i => i)
  order.sort_by((i, j) => {
    let (p, q) = (boxes[i].x0, boxes[j].x0)
    if p < q {
      -1
    } else if p > q {
      1
    } else {
      i.compare(j)
    }
  })
  for k, i in order {
    for m in (k + 1)..<n {
      let j = order[m]
      if !(boxes[i].x1 >= boxes[j].x0 - tol) {
        break
      }
      if i < j {
        partners[i].push(j)
      } else {
        partners[j].push(i)
      }
    }
  }
  partners.each(p => p.sort())
  partners
}

///|
/// The tolerances of `crosses_itself`: how near two places are one, and how far from a
/// shared end a crossing counts. From the outline's own size, plus the coordinates'
/// rounding.
fn crossing_tolerances(outline : Array[Piece]) -> (Double, Double) {
  let mut x0 = @double.max_value
  let mut y0 = @double.max_value
  let mut x1 = @double.min_value
  let mut y1 = @double.min_value
  let mut reach = 0.0
  for piece in outline {
    for p in [piece.a, piece.b] {
      x0 = fmin(x0, p.x)
      y0 = fmin(y0, p.y)
      x1 = fmax(x1, p.x)
      y1 = fmax(y1, p.y)
      reach = fmax(fmax(reach, p.x.abs()), p.y.abs())
    }
  }
  let extent = fmax(fmax(x1 - x0, y1 - y0), 1.0e-9)
  (1.0e-9 * extent + 1.0e-12 * reach, 1.0e-6 * extent + 1.0e-12 * reach)
}

///|
/// Whether two pieces of an outline cross, or lie along each other. Neighbours meet at
/// their shared end, where a tangent pair's crossings are rounding noise. With
/// `with_ends`, meeting at all counts.
fn Piece::crosses(
  self : Piece,
  o : Piece,
  tol : Double,
  near : Double,
  with_ends : Bool,
) -> Bool {
  let shared = [self.a, self.b].filter(p => {
    fmin(p.dist(o.a), p.dist(o.b)) <= tol
  })
  if with_ends && !shared.is_empty() {
    return true
  }
  fn on(piece : Piece, p : @values.Vec2) {
    piece.shape.param_on(p, tol) is Some(_) ||
    (with_ends && (piece.a.dist(p) <= tol || piece.b.dist(p) <= tol))
  }

  if intersections(self.shape, o.shape).any(p => {
      on(self, p) &&
      on(o, p) &&
      (with_ends || shared.all(s => s.dist(p) > near))
    }) {
    return true
  }
  // Two lines along one another: no crossing point, but they overlap.
  if self.shape is Line(a~, b~) &&
    o.shape is Line(a=c, b=d) &&
    (b - a).normalized() is Some(u) {
    fn off(p : @values.Vec2) {
      ((p - a).x * u.y - (p - a).y * u.x).abs()
    }

    let (sc, sd) = ((c - a).dot(u), (d - a).dot(u))
    let (s0, s1) = (fmin(sc, sd), fmax(sc, sd))
    return off(c) <= tol &&
      off(d) <= tol &&
      fmin(s1, a.dist(b)) - fmax(s0, 0.0) > near
  }
  false
}

///|
/// Whether a closed outline of lines and arcs crosses itself away from the ends its
/// pieces share: two of its pieces cross, or two lines lie along each other. With
/// `touching`, pieces that aren't neighbours meeting at all count too (an outline
/// split where it crosses itself only touches itself there). A simple outline whose
/// offset crosses itself is refused, not drawn as a loop: an inward offset wider than
/// a neck of the shape pinches it into two, which one outline can't be (an outline
/// that already crosses or touches itself, a figure eight, keeps its crossing offset).
/// Outlines of more than 1000 pieces aren't checked.
fn crosses_itself(outline : Array[Piece], touching : Bool) -> Bool {
  let n = outline.length()
  if n < 2 || n > 1000 {
    return false
  }
  let (tol, near) = crossing_tolerances(outline)
  let boxes = outline.map(p => p.bounds())
  for i, partners in sweep_partners(boxes, tol) {
    for j in partners {
      if boxes[i].apart(boxes[j], tol) {
        continue
      }
      let neighbours = j == i + 1 || (i == 0 && j == n - 1)
      if outline[i].crosses(outline[j], tol, near, touching && !neighbours) {
        return true
      }
    }
  }
  false
}

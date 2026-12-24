// Ported from crates/engine/src/drawing_view_exact.rs and crates/engine/src/drawing_view_lines.rs:
// the lines of a view's bodies on paper. The original draws bodies its exact lines can't (free
// surfaces, mesh bodies) from their meshes; this port refuses those by name.

///|
/// The chord a view's curves are cut to unless asked, in paper millimetres.
const CHORD_MM : Double = 0.01

///|
/// The deepest halving of a curve into chords.
const MAX_HALVINGS : Int32 = 12

///|
/// The length on paper below which a whole stroke is no edge but a crossing's spur.
const MIN_PAPER_STROKE_MM : Double = 1.0e-4

///|
/// A body's geometry as the views of a sheet share it: which of its edges are drawn, and what
/// the hidden lines prepared of it.
pub struct Shape {
  brep : @brep.Brep
  joins : Array[@counts.EdgeJoin]
  /// Prepared for views that hide tangent edges, and for those that show them.
  priv mut hiding : @hlr.Prepared?
  priv mut showing : @hlr.Prepared?
}

///|
/// A body's geometry ready for views. `split_lines` are the lines its faces were split along on
/// purpose.
pub fn Shape::of(
  brep : @brep.Brep,
  split_lines : ArrayView[Array[Vec3]],
) -> Shape raise DrawingError {
  let joins = @counts.edge_joins(brep, @tess.body_size(brep), split_lines) catch {
    e => raise Invalid(e.message())
  }
  { brep, joins, hiding: None, showing: None, }
}

///|
/// Whether a view draws edge `e`, and whether it is a tangent edge.
fn Shape::edge(self : Shape, e : Int32, tangent_edges : Bool) -> (Bool, Bool) {
  guard self.joins.get(e) is Some(join) else { return (false, false) }
  let tangent = !join.seam && join.tangent
  (!join.seam && (tangent_edges || !tangent), tangent)
}

///|
/// The body prepared for hidden lines, or why its exact lines can't be drawn.
fn Shape::prepared(
  self : Shape,
  name : String,
  tangent_edges : Bool,
) -> @hlr.Prepared raise DrawingError {
  let kept = if tangent_edges { self.showing } else { self.hiding }
  if kept is Some(prepared) {
    return prepared
  }
  let made = @hlr.prepare_unless_freeform(
    @hlr.HlrBody::of_brep(self.brep),
    options(),
  ) catch {
    e => raise NotYet("a view of the body \"\{name}\": \{e.message()}")
  }
  guard made is Some(prepared) &&
    prepared.freeform_faces.is_empty() &&
    prepared.unsupported_trims.is_empty() else {
    raise NotYet(
      "a view of the body \"\{name}\", which has faces the exact lines can't draw (free surfaces)",
    )
  }
  if tangent_edges {
    self.showing = Some(prepared)
  } else {
    // Left out of the body too, so that none covers a line it lies on.
    let left_out = []
    for e in 0..<self.joins.length() {
      let (drawn, tangent) = self.edge(e, false)
      if tangent && !drawn {
        left_out.push(e)
      }
    }
    prepared.omit_edges(left_out)
    self.hiding = Some(prepared)
  }
  prepared
}

///|
fn options() -> @hlr.Options {
  { ..@hlr.Options::new(), tangent_edges: true, freeform: false, }
}

///|
/// A body in a view: its geometry and where it stands.
pub(all) struct ViewBody {
  name : String
  shape : Shape
  /// The images of the axes and the shift.
  rotation : (Vec3, Vec3, Vec3)
  translation : Vec3
}

///|
/// One source's lines in a view.
pub struct ViewLine {
  /// The body's index among those of the view.
  body : Int32
  source : @hlr.Source
  pieces : Array[ViewPiece]
}

///|
/// A run of a line at one visibility, on paper.
pub struct ViewPiece {
  /// Visible or hidden; a piece whose visibility can't be told is drawn as visible.
  hidden : Bool
  /// Paper millimetres, end to end: lines and arcs.
  path : Array[Seg2]
  accuracy : @hlr.CurveAccuracy
}

///|
/// A view's lines.
pub struct ViewLines {
  lines : Array[ViewLine]
  /// Pieces drawn where another source lay too.
  covered : Int32
  /// Pieces whose visibility couldn't be told.
  uncertain : Int32
}

///|
/// The lines of `bodies` in the view `frame` places on paper.
pub fn view_lines(
  bodies : Array[ViewBody],
  frame : ViewFrame,
  hidden~ : Bool,
  tangent_edges~ : Bool,
  chord~ : Double = CHORD_MM,
) -> ViewLines raise DrawingError {
  let shapes : Array[Shape] = []
  let defs : Array[@hlr.Prepared] = []
  let scene : Array[@hlr.Placement] = []
  for b in bodies {
    let at = match shapes.search_by(s => physical_equal(s, b.shape)) {
      Some(at) => at
      None => {
        defs.push(b.shape.prepared(b.name, tangent_edges))
        shapes.push(b.shape)
        shapes.length() - 1
      }
    }
    scene.push({ body: at, rotation: b.rotation, translation: b.translation, })
  }
  if scene.is_empty() {
    return { lines: [], covered: 0, uncertain: 0, }
  }
  let basis = frame.basis
  let view : @hlr.View = { x: basis.x, y: basis.y, d: basis.y.cross(basis.x), }
  // The hidden lines measure x and y from the world's origin, the plane from its own.
  guard Similarity2::new(
      1.0,
      0.0,
      vec2(-basis.origin.dot(basis.x), -basis.origin.dot(basis.y)),
    )
    is Some(shift) else {
    raise view_error("a view's position is finite")
  }
  let found = @hlr.hidden_lines(defs, scene, view, options()) catch {
    e => raise NotYet("this view's exact lines: \{e.message()}")
  }
  // An edge drawn that the hidden lines don't have (a seam split on purpose, a curve cut along
  // a jog) is drawn from the mesh by the original.
  let seen = bodies.map(b => Array::make(b.shape.joins.length(), false))
  for line in found.lines {
    if line.source is Edge(edge~, ..) && edge < seen[line.placement].length() {
      seen[line.placement][edge] = true
    }
  }
  for i, b in bodies {
    for e in 0..<b.shape.joins.length() {
      if b.shape.edge(e, tangent_edges).0 && !seen[i][e] {
        raise NotYet(
          "a view of the body \"\{b.name}\", whose edge \{e} the exact lines don't hold",
        )
      }
    }
  }
  let mut covered = 0
  let mut uncertain = 0
  let mut pieces_in_all = 0
  let lines : Array[ViewLine] = []
  for line in found.lines {
    let source : @hlr.Source = match line.source {
      Edge(edge~, ..) => {
        let (drawn, tangent) = bodies[line.placement].shape.edge(
          edge, tangent_edges,
        )
        if !drawn {
          continue
        }
        Edge(edge~, tangent~)
      }
      silhouette => silhouette
    }
    let pieces : Array[ViewPiece] = []
    for piece in line.pieces {
      if piece.covered {
        covered += 1
        continue
      }
      let is_hidden = piece.visibility is Hidden
      if is_hidden && !hidden {
        continue
      }
      if piece.visibility is Uncertain {
        uncertain += 1
      }
      let (path, accuracy) = on_paper(
        piece.geometry.map(seg => seg.similar(shift)),
        piece.accuracy,
        frame,
        chord,
      )
      pieces.push({ hidden: is_hidden, path, accuracy, })
    }
    if !pieces.is_empty() {
      pieces_in_all += pieces.length()
      lines.push({ body: line.placement, source, pieces, })
    }
  }
  require(
    pieces_in_all <= MAX_RECORDS,
    "the view has more than \{MAX_RECORDS} line pieces: show fewer bodies or none of the hidden lines",
  )
  // Each body's lines together, in the bodies' order.
  let sorted = []
  for i in 0..<bodies.length() {
    for line in lines {
      if line.body == i {
        sorted.push(line)
      }
    }
  }
  { lines: sorted, covered, uncertain, }
}

///|
/// Whether an arc's numbers fit a paper scene wherever its view sits; true of other pieces.
fn paper_arc_fits(seg : Seg2) -> Bool {
  guard seg is Arc(..) else { return true }
  seg.check(MAX_COORDINATE_MM - MAX_SIDE_MM) catch {
    _ => return false
  }
  true
}

///|
/// A piece's geometry on paper as lines and arcs, and how close they are. A conic that is a
/// circle's arc becomes that arc, one seen edge-on the line it covers, another chords within
/// `chord`.
fn on_paper(
  geometry : Array[Seg2],
  accuracy : @hlr.CurveAccuracy,
  frame : ViewFrame,
  chord : Double,
) -> (Array[Seg2], @hlr.CurveAccuracy) {
  let path : Array[Seg2] = []
  let mut flattened = false
  let mut proven = true
  for seg in geometry {
    match frame.seg_to_paper(seg) {
      Line(..) as seg => joined(path, seg)
      Arc(..) as seg =>
        if paper_arc_fits(seg) {
          joined(path, seg)
        } else {
          flattened = true
          proven = flatten_arc(seg, chord, 0, path) && proven
        }
      Conic(a~, apex~, b~, w~) as seg => {
        let exact = match circular(a, apex, b, w) {
          Some(arc) if paper_arc_fits(arc) => Some([arc])
          _ => edge_on(a, apex, b, w)
        }
        match exact {
          Some(segs) =>
            for s in segs {
              joined(path, s)
            }
          None => {
            flattened = true
            proven = conic_chords(seg, chord, 0, path) && proven
          }
        }
      }
      other => {
        flattened = true
        proven = false
        let points = other.polyline(chord)
        for i in 1..<points.length() {
          path.push(Line(a=points[i - 1], b=points[i]))
        }
      }
    }
  }
  let accuracy = accuracy.scaled(frame.scale.factor())
  if !flattened {
    return (path, accuracy)
  }
  let accuracy : @hlr.CurveAccuracy = match (accuracy, proven) {
    (Analytic, true) => Bounded(chord)
    (Bounded(off), true) => Bounded(off + chord)
    (Analytic, false) => Sampled(chord)
    (Bounded(off) | Sampled(off), _) => Sampled(off + chord)
  }
  (path, accuracy)
}

///|
/// Chords of an arc too large for a paper scene, added to `path`; false when some chord is
/// further than `chord` from it.
fn flatten_arc(
  seg : Seg2,
  chord : Double,
  depth : Int32,
  path : Array[Seg2],
) -> Bool {
  guard seg is Arc(sweep~, ..) else {
    path.push(seg)
    return true
  }
  let (a, b) = (seg.start(), seg.end())
  let near = sweep.abs() <= PI &&
    seg.point_at(0.5).dist(a.lerp(b, 0.5)) <= chord
  if near || depth >= MAX_HALVINGS {
    path.push(Line(a~, b~))
    return near
  }
  let (first, second) = seg.split_half()
  let one = flatten_arc(first, chord, depth + 1, path)
  flatten_arc(second, chord, depth + 1, path) && one
}

///|
/// Chords of a conic added to `path`: one with positive weights lies in its control triangle,
/// so a chord is no further from it than the apex is from the chord.
fn conic_chords(
  seg : Seg2,
  chord : Double,
  depth : Int32,
  path : Array[Seg2],
) -> Bool {
  guard seg is Conic(a~, apex~, b~, ..) else {
    path.push(seg)
    return true
  }
  let along = b - a
  let t = if along.len2() > 0.0 {
    fmin(fmax((apex - a).dot(along) / along.len2(), 0.0), 1.0)
  } else {
    0.0
  }
  let off = apex.dist(a + along.scale(t))
  if off <= chord || depth >= MAX_HALVINGS {
    path.push(Line(a~, b~))
    return off <= chord
  }
  let (first, second) = seg.split_half()
  let one = conic_chords(first, chord, depth + 1, path)
  conic_chords(second, chord, depth + 1, path) && one
}

///|
/// `seg` added to the end of `path`, joined to the arc before it when it goes on along its
/// circle.
fn joined(path : Array[Seg2], seg : Seg2) -> Unit {
  if path.last() is Some(Arc(center~, radius~, start~, sweep~)) &&
    seg is Arc(center=c, radius=r, start=s, sweep=turn) {
    let on = rem_euclid(start + sweep - s, TAU)
    let on = fmin(on, TAU - on)
    if finite(sweep) &&
      finite(turn) &&
      sweep * turn > 0.0 &&
      c.dist(center) <= radius * 1.0e-9 &&
      (r - radius).abs() <= radius * 1.0e-9 &&
      on <= 1.0e-9 &&
      joined_sweep(sweep, turn) is Some(whole) {
      path[path.length() - 1] = Arc(center~, radius~, start~, sweep=whole)
      return
    }
  }
  path.push(seg)
}

///|
/// The sweep of two arcs that go on in one way; within 1e-9 of a whole turn it is one exactly.
fn joined_sweep(sweep : Double, turn : Double) -> Double? {
  let sum = sweep + turn
  // One step of the numbers at a whole turn more: `(2π ± 1e-9) - 2π` rounds just past 1e-9.
  let near_full = 1.0e-9 + 8.881784197001252e-16
  if (sum.abs() - TAU).abs() <= near_full {
    Some(signum(sum) * TAU)
  } else if sum.abs() < TAU {
    Some(sum)
  } else {
    None
  }
}

///|
/// The circle's arc the conic is, or `None` when it is another conic: its legs are equal, and
/// its weight is the cosine of the angle each makes with the chord.
fn circular(a : Vec2, apex : Vec2, b : Vec2, w : Double) -> Seg2? {
  let leg = apex - a
  let chord = b - a
  let length = leg.len()
  let across = chord.len()
  if !(length > 0.0 && across > 0.0 && w > 0.0 && w < 1.0) ||
    ((b - apex).len() - length).abs() > 1.0e-9 * length {
    return None
  }
  let half = @det.acos(w)
  let turn = leg.perp().dot(chord)
  if (@det.atan2(turn.abs(), leg.dot(chord)) - half).abs() > 1.0e-9 {
    return None
  }
  let radius = length / @det.tan(half)
  let side = if turn >= 0.0 { 1.0 } else { -1.0 }
  let center = a + leg.perp().scale(side * radius / length)
  let arc : Seg2 = Arc(
    center~,
    radius~,
    start=(a - center).angle(),
    sweep=side * 2.0 * half,
  )
  if arc.end().dist(b) <= 1.0e-9 * (radius + across) {
    Some(arc)
  } else {
    None
  }
}

///|
/// The straight path a conic seen edge-on draws, by way of the interval's end where the arc
/// turns back beyond both its ends; `None` for any other conic.
fn edge_on(a : Vec2, apex : Vec2, b : Vec2, w : Double) -> Array[Seg2]? {
  let eps = 2.220446049250313e-16
  let scale = [a, apex, b].iter().fold(init=1.0, (s, p) => fmax(s, p.len()))
  let roundoff = 64.0 * eps * scale
  let image = @fit.linear_image(
    [a, apex, b],
    2,
    [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    [1.0, w, 1.0],
    roundoff,
  ) catch {
    _ => return None
  }
  guard image is Some((low, high)) else { return None }
  let span = [apex, b].iter().fold(init=1.0, (s, p) => fmax(s, a.dist(p)))
  let tolerance = 4.0 * fmax(8192.0 * eps * span, 1.0e-10) + 2.0 * roundoff
  if low.dist(high) <= tolerance {
    return None
  }
  let beyond = (p : Vec2) => a.dist(p) + p.dist(b) - a.dist(b)
  let mut turn : Vec2? = None
  for p in [low, high] {
    // (the later one of two as far)
    if beyond(p) > tolerance && !(turn is Some(q) && beyond(q) > beyond(p)) {
      turn = Some(p)
    }
  }
  let ends = match turn {
    Some(turn) => [a, turn, b]
    None => [a, b]
  }
  let path : Array[Seg2] = []
  for i in 1..<ends.length() {
    let seg : Seg2 = Line(a=ends[i - 1], b=ends[i])
    if seg.length() > tolerance {
      path.push(seg)
    }
  }
  if path.is_empty() {
    None
  } else {
    Some(path)
  }
}

///|
/// `seg`, or nothing where it has no length to draw; an arc too short to sweep is its chord.
fn drawable(seg : Seg2) -> Seg2? {
  match seg {
    Arc(sweep~, ..) if sweep.abs() < 1.0e-9 =>
      drawable(Line(a=seg.start(), b=seg.end()))
    Line(a~, b~) if a == b => None
    _ => Some(seg)
  }
}

///|
/// A piece as one stroke, closed when it ends where it starts; nothing when it is too short to
/// show.
fn stroke(
  piece : ViewPiece,
  width : Double,
  dashes : Array[Double]?,
) -> (Array[Seg2], Bool, Double, Dashes?)? {
  let path = piece.path.filter_map(drawable)
  let length = sum(path.map(seg => seg.length()))
  if !(finite(length) && length >= MIN_PAPER_STROKE_MM) {
    // An arc too short to sweep is still its chord.
    guard piece.path is [Arc(radius~, sweep~, ..)] &&
      finite(radius) &&
      finite(sweep) &&
      (radius.abs() < EPS || sweep.abs() < EPS) else {
      return None
    }
  }
  guard path.get(0) is Some(first) && path.last() is Some(last) else {
    return None
  }
  let closed = last.end().dist(first.start()) <= EPS && !(path is [Line(..)])
  Some((path, closed, width, dashes.map(lengths => { lengths, phase: 0.0, })))
}

///|
/// How far a run of dashes has gone along pieces that go on from each other
/// (`cad_geom::path::DashPhase`).
priv struct DashPhase {
  mut phase : Double
  mut end : Vec2?
}

///|
/// The phase at the start of a piece of `length` from `start` to `end`.
fn DashPhase::advance(
  self : DashPhase,
  start : Vec2,
  end : Vec2,
  closed : Bool,
  length : Double,
  period : Double,
) -> Double {
  let cell = (p : Vec2) => {
    Some((steps(SVG_STEPS, p.x), steps(SVG_STEPS, p.y))) catch {
      _ => None
    }
  }
  let connected = !closed &&
    self.end is Some(before) &&
    (
      before.dist(start) <= EPS ||
      (cell(before) is Some(p) && cell(start) is Some(q) && p == q)
    )
  let phase = if connected { self.phase } else { 0.0 }
  self.phase = 0.0
  self.end = None
  let next = rem_euclid(phase + length, period)
  if !finite(next) {
    return 0.0
  }
  self.phase = next
  if !closed {
    self.end = Some(end)
  }
  phase
}

///|
/// A view's lines as strokes: the hidden ones dashed and narrow, then the visible ones wide.
/// With each stroke goes the index of the line it draws.
pub fn ViewLines::strokes(
  self : ViewLines,
  group : LineGroup,
) -> Array[(Item, Int32)] {
  let out : Array[(Item, Int32)] = []
  let pattern = group.hidden_dashes()
  for at, line in self.lines {
    let run : DashPhase = { phase: 0.0, end: None, }
    for piece in line.pieces {
      if !piece.hidden {
        run.phase = 0.0
        run.end = None
        continue
      }
      guard stroke(piece, group.narrow(), Some(pattern))
        is Some((path, closed, width, _)) else {
        continue
      }
      let phase = run.advance(
        path[0].start(),
        path[path.length() - 1].end(),
        closed,
        sum(path.map(seg => seg.length())),
        sum(pattern),
      )
      out.push(
        (
          Stroke(
            path~,
            closed~,
            width~,
            pattern=Some({ lengths: pattern, phase, }),
          ),
          at,
        ),
      )
    }
  }
  for at, line in self.lines {
    for piece in line.pieces {
      if !piece.hidden &&
        stroke(piece, group.wide(), None) is Some((path, closed, width, _)) {
        out.push((Stroke(path~, closed~, width~, pattern=None), at))
      }
    }
  }
  out
}

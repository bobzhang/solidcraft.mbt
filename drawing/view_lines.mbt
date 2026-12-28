// Ported from crates/engine/src/drawing_view_exact.rs and crates/engine/src/drawing_view_lines.rs:
// the lines of a view's bodies on paper. A body whose exact lines can't be drawn (free surfaces)
// is drawn from its mesh, and so is every body such a one may stand in front of.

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
/// The length on paper (a thin line's width) below which a run that can't be told visible or
/// hidden is hidden where its line is hidden on both sides of it: the point where a rim just
/// touches the line of sight. (Not in the original.)
const MAX_DOUBTFUL_MM : Double = 0.25

///|
/// Under this length such a run is a dot no one sees, left as the original draws it.
const MIN_DOUBTFUL_MM : Double = 1.0e-3

///|
/// A body's geometry as the views of a sheet share it: which of its edges are drawn, and what
/// the hidden lines prepared of it.
pub struct Shape {
  brep : @brep.Brep
  joins : Array[@counts.EdgeJoin]
  priv splits : ArrayView[Array[Vec3]]
  /// Prepared for views that hide tangent edges, and for those that show them.
  priv mut hiding : Result[@hlr.Prepared, Fallback]?
  priv mut showing : Result[@hlr.Prepared, Fallback]?
  /// The mesh last asked for, by its chord, and the same made ready for searching.
  priv mut mesh : (Double, @tess.BodyMesh)?
  priv mut part : (Double, MeshPart)?
  /// The points of its display mesh.
  priv mut rough : Array[Vec3]?
  /// The edges of its display mesh.
  priv mut edge_lines : Array[Array[Vec3]]
  /// Of a body cut along a line with turns.
  priv mut steps : StepJoins?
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
  {
    brep,
    joins,
    splits: split_lines,
    hiding: None,
    showing: None,
    mesh: None,
    part: None,
    rough: None,
    edge_lines: [],
    steps: None,
  }
}

///|
/// Whether a view draws edge `e`, and whether it is a tangent edge.
fn Shape::edge(self : Shape, e : Int32, tangent_edges : Bool) -> (Bool, Bool) {
  guard self.joins.get(e) is Some(join) else { return (false, false) }
  if self.steps is Some(steps) && steps.omitted.contains(e) {
    return (false, false)
  }
  let tangent = !join.seam && join.tangent
  (!join.seam && (tangent_edges || !tangent), tangent)
}

///|
/// The body prepared for hidden lines, or why its exact lines can't be drawn.
fn Shape::prepared(
  self : Shape,
  tangent_edges : Bool,
) -> Result[@hlr.Prepared, Fallback] {
  let kept = if tangent_edges { self.showing } else { self.hiding }
  if kept is Some(prepared) {
    return prepared
  }
  let made : Result[@hlr.Prepared, Fallback] = try
    @hlr.prepare_unless_freeform(@hlr.HlrBody::of_brep(self.brep), options())
  catch {
    _ => Err(Unread)
  } noraise {
    Some(prepared) if prepared.freeform_faces.is_empty() &&
      prepared.unsupported_trims.is_empty() => Ok(prepared)
    _ => Err(Unsupported)
  }
  if made is Ok(prepared) && self.steps is Some(steps) {
    prepared.omit_edges(steps.omitted)
    prepared.clip_outlines(steps.clips)
    for e, ranges in steps.partial {
      // One the hidden lines don't have as a line is drawn from the mesh.
      if !prepared.restrict_line_edge(e, ranges) {
        prepared.omit_edges([e])
      }
    }
    // The depth along a curve changes unevenly: it is cut as the mesh has it.
    prepared.omit_edges(steps.bent.keys().collect())
  }
  if tangent_edges {
    self.showing = Some(made)
  } else {
    if made is Ok(prepared) {
      // Left out of the body too, so that none covers a line it lies on.
      let left_out = []
      for e in 0..<self.joins.length() {
        let (drawn, tangent) = self.edge(e, false)
        if tangent && !drawn {
          left_out.push(e)
        }
      }
      prepared.omit_edges(left_out)
    }
    self.hiding = Some(made)
  }
  made
}

///|
fn options() -> @hlr.Options {
  { ..@hlr.Options::new(), tangent_edges: true, freeform: false, }
}

///|
/// A body in a view: its geometry and where it stands.
pub(all) struct ViewBody {
  name : String
  /// Its name as the app lists it, with its occurrences where it isn't the first.
  title : String
  shape : Shape
  /// The images of the axes and the shift.
  rotation : (Vec3, Vec3, Vec3)
  translation : Vec3
  /// A reference part: drawn thin round the others, and hiding none of them.
  reference : Bool
  /// The threads noted on it, in its own place.
  threads : Array[ViewThread]
}

///|
/// How a view draws reference parts.
pub(all) struct ReferenceLook {
  /// Their hidden lines are drawn.
  hidden : Bool
  /// They hide the other parts behind them.
  hides_model : Bool
  /// How far the view's box goes from the other parts' towards the one that holds these too.
  shown_percent : Double
}

///|
/// One source's lines in a view.
pub struct ViewLine {
  /// The body's index among those of the view.
  body : Int32
  reference : Bool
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
  /// Per body, why its lines come from its mesh; nothing when they are exact.
  from_mesh : Array[Fallback?]
  /// Edges of exact bodies that came from the mesh all the same.
  split_edges : Int32
  /// The lines of the threads noted on the bodies.
  threads : Array[ThreadPiece]
}

///|
/// What drew the view's bodies: `hidden_lines`, `mesh_projection` or both.
pub fn ViewLines::provenance(self : ViewLines) -> String {
  let meshed = self.from_mesh.filter(why => why is Some(_)).length()
  if meshed == self.from_mesh.length() && meshed > 0 {
    "mesh_projection"
  } else if meshed > 0 || self.split_edges > 0 {
    "hidden_lines_and_mesh_projection"
  } else {
    "hidden_lines"
  }
}

///|
/// The lines of `bodies` in the view `frame` places on paper. Beside other parts, the lines of
/// reference parts end at the box of the view on its plane.
pub fn view_lines(
  bodies : Array[ViewBody],
  frame : ViewFrame,
  hidden~ : Bool,
  tangent_edges~ : Bool,
  chord~ : Double = CHORD_MM,
  references? : (ReferenceLook, Aabb2),
) -> ViewLines raise DrawingError {
  let lines = lines_of_bodies(
    bodies,
    frame,
    hidden~,
    tangent_edges~,
    chord~,
    references?,
  )
  { ..lines, threads: threads_in_view(bodies, frame, lines.lines, chord), }
}

///|
/// The same without the lines of threads.
fn lines_of_bodies(
  bodies : Array[ViewBody],
  frame : ViewFrame,
  hidden~ : Bool,
  tangent_edges~ : Bool,
  chord~ : Double,
  references? : (ReferenceLook, Aabb2),
) -> ViewLines raise DrawingError {
  let all = Array::makei(bodies.length(), i => i)
  let parts = all.filter(i => bodies[i].reference)
  let model = all.filter(i => !bodies[i].reference)
  guard references is Some((look, shows)) && !parts.is_empty() else {
    return lines_among(
      bodies,
      all,
      _ => true,
      frame,
      hidden~,
      tangent_edges~,
      chord~,
      clip=None,
    )
  }
  let own = lines_among(
    bodies,
    if look.hides_model {
      all
    } else {
      model
    },
    i => !bodies[i].reference,
    frame,
    hidden~,
    tangent_edges~,
    chord~,
    clip=None,
  )
  // Theirs come first, so that one on another part's line keeps all of it.
  let theirs = lines_among(
    bodies,
    [..parts, ..model],
    i => bodies[i].reference,
    frame,
    hidden=look.hidden,
    tangent_edges~,
    chord~,
    clip=if model.is_empty() { None } else { Some(shows) },
  )
  let lines = [..own.lines, ..theirs.lines]
  require(
    lines.iter().fold(init=0, (n, l) => n + l.pieces.length()) <= MAX_RECORDS,
    "the view has more than \{MAX_RECORDS} line pieces: \{SIMPLIFY_VIEW}",
  )
  {
    lines,
    covered: own.covered + theirs.covered,
    uncertain: own.uncertain + theirs.uncertain,
    from_mesh: all.map(i => {
      if bodies[i].reference {
        theirs.from_mesh[i]
      } else {
        own.from_mesh[i]
      }
    }),
    split_edges: own.split_edges + theirs.split_edges,
    threads: [],
  }
}

///|
/// The lines of the bodies `wanted` takes, tested against every body of `among` (indices into
/// `all`), and cut to `clip` on the view's plane.
fn lines_among(
  all : Array[ViewBody],
  among : Array[Int32],
  wanted : (Int32) -> Bool,
  frame : ViewFrame,
  hidden~ : Bool,
  tangent_edges~ : Bool,
  chord~ : Double,
  clip~ : Aabb2?,
) -> ViewLines raise DrawingError {
  let bodies = among.map(i => all[i])
  let wanted = among.map(wanted)
  let model_chord = chord / frame.scale.factor()
  if !(finite(model_chord) && model_chord >= MIN_MODEL_CHORD_MM) {
    let least = MIN_MODEL_CHORD_MM * frame.scale.factor()
    raise Invalid(
      "at \{frame.scale} a chord_mm of \{chord} asks the mesh for chords finer than \{MIN_MODEL_CHORD_MM} mm: give chord_mm \{least} or more",
    )
  }
  if !wanted.contains(true) {
    return {
      lines: [],
      covered: 0,
      uncertain: 0,
      from_mesh: all.map(_ => None),
      split_edges: 0,
      threads: [],
    }
  }
  let basis = frame.basis
  let prepared = bodies.map(b => b.shape.prepared(tangent_edges))
  let from_mesh = drawn_from_mesh(bodies, prepared, basis, model_chord)
  // The scene of the exact lines: every body they can read, those drawn from their meshes only
  // to hide what is behind them.
  let shapes : Array[Shape] = []
  let defs : Array[@hlr.Prepared] = []
  let scene : Array[@hlr.Placement] = []
  let members : Array[Int32] = []
  for i, b in bodies {
    guard prepared[i] is Ok(def) else { continue }
    let at = match shapes.search_by(s => physical_equal(s, b.shape)) {
      Some(at) => at
      None => {
        defs.push(def)
        shapes.push(b.shape)
        shapes.length() - 1
      }
    }
    members.push(i)
    scene.push({ body: at, rotation: b.rotation, translation: b.translation, })
  }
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
  let exact = from_mesh.mapi((i, why) => wanted[i] && why is None)
  let found = if !exact.contains(true) {
    []
  } else {
    @hlr.hidden_lines_of(
      defs,
      scene,
      members.map(i => exact[i]),
      view,
      options(),
    ).lines catch {
      _ => {
        for i, why in from_mesh {
          if why is None {
            from_mesh[i] = Some(Refused)
          }
        }
        []
      }
    }
  }
  // An edge drawn that the hidden lines don't have (a seam split on purpose, a curve cut along
  // a jog) is drawn from the mesh.
  let seen = bodies.map(b => Array::make(b.shape.joins.length(), false))
  for line in found {
    let body = members[line.placement]
    if line.source is Edge(edge~, ..) && edge < seen[body].length() {
      seen[body][edge] = true
    }
  }
  let split : Array[(Int32, Int32)] = []
  for i, b in bodies {
    if wanted[i] && from_mesh[i] is None {
      for e in 0..<b.shape.joins.length() {
        if b.shape.edge(e, tangent_edges).0 && !seen[i][e] {
          split.push((i, e))
        }
      }
    }
  }
  let mut covered = 0
  let mut uncertain = 0
  let mut pieces_in_all = 0
  let lines : Array[ViewLine] = []
  for line in found {
    let body = members[line.placement]
    if !wanted[body] || from_mesh[body] is Some(_) {
      continue
    }
    let source : @hlr.Source = match line.source {
      Edge(edge~, ..) => {
        let (drawn, tangent) = bodies[body].shape.edge(edge, tangent_edges)
        if !drawn {
          continue
        }
        Edge(edge~, tangent~)
      }
      silhouette => silhouette
    }
    let pieces : Array[ViewPiece] = []
    let paper = (piece : @hlr.Piece) => {
      on_paper(
        piece.geometry.map(seg => seg.similar(shift)),
        piece.accuracy,
        frame,
        chord,
      )
    }
    let settled = settled_hidden(
      line.pieces.map(p => if p.covered { None } else { Some(p.visibility) }),
      k => paper(line.pieces[k]).0,
    )
    for k, piece in line.pieces {
      if piece.covered {
        covered += 1
        continue
      }
      let is_hidden = piece.visibility is Hidden || settled[k]
      if is_hidden && !hidden {
        continue
      }
      if piece.visibility is Uncertain && !settled[k] {
        uncertain += 1
      }
      guard clip is Some(area) else {
        let (path, accuracy) = paper(piece)
        pieces.push({ hidden: is_hidden, path, accuracy, })
        continue
      }
      let on_plane = piece.geometry.map(seg => seg.similar(shift))
      for run in clipped(on_plane, area, model_chord) {
        let (path, accuracy) = on_paper(run, piece.accuracy, frame, chord)
        pieces.push({ hidden: is_hidden, path, accuracy, })
      }
    }
    if !pieces.is_empty() {
      pieces_in_all += pieces.length()
      lines.push({ body, reference: bodies[body].reference, source, pieces, })
    }
  }
  let from_meshes = from_mesh.mapi((i, why) => wanted[i] && why is Some(_))
  if !split.is_empty() || from_meshes.contains(true) {
    let (more, over) = meshed(
      bodies, frame, hidden, tangent_edges, model_chord, from_meshes, split, clip,
    )
    covered += over
    for line in more {
      pieces_in_all += line.pieces.length()
      lines.push(line)
    }
  }
  require(
    pieces_in_all <= MAX_RECORDS,
    "the view has more than \{MAX_RECORDS} line pieces: \{SIMPLIFY_VIEW}",
  )
  // Each body's lines together, in the bodies' order.
  let sorted = []
  for i in 0..<bodies.length() {
    for line in lines {
      if line.body == i {
        sorted.push({ ..line, body: among[i], })
      }
    }
  }
  let why = all.map(_ => None)
  for i, at in among {
    why[at] = from_mesh[i]
  }
  {
    lines: sorted,
    covered,
    uncertain,
    from_mesh: why,
    split_edges: split.length(),
    threads: [],
  }
}

///|
/// The part of the line from `a` to `b` inside `area`.
fn within(a : Vec2, b : Vec2, area : Aabb2) -> (Vec2, Vec2)? {
  let mut lo = 0.0
  let mut hi = 1.0
  for
    side in [
      (a.x - area.min.x, b.x - area.min.x),
      (area.max.x - a.x, area.max.x - b.x),
      (a.y - area.min.y, b.y - area.min.y),
      (area.max.y - a.y, area.max.y - b.y),
    ] {
    let (f0, f1) = side
    if f0 < 0.0 && f1 < 0.0 {
      return None
    }
    if (f0 < 0.0) != (f1 < 0.0) {
      let at = f0 / (f0 - f1)
      if f0 < 0.0 {
        lo = fmax(lo, at)
      } else {
        hi = fmin(hi, at)
      }
    }
    if !(hi > lo) {
      return None
    }
  }
  Some((a + (b - a).scale(lo), a + (b - a).scale(hi)))
}

///|
/// The parts of `path`, on the view's plane, inside `area`, each run end to end. A piece inside
/// stays as it is and a line is cut where it crosses; another curve is cut on its chords, and an
/// arc's part then drawn on its circle.
fn clipped(
  path : Array[Seg2],
  area : Aabb2,
  chord : Double,
) -> Array[Array[Seg2]] {
  let holds = (p : Vec2) => {
    p.x >= area.min.x &&
    p.x <= area.max.x &&
    p.y >= area.min.y &&
    p.y <= area.max.y
  }
  let runs : Array[Array[Seg2]] = []
  // Whether the last part kept reached the end of its piece.
  let mut going = false
  for seg in path {
    let inside = match seg {
      Line(..) | Arc(..) => {
        let b = seg.bounds()
        holds(b.min) && holds(b.max)
      }
      Conic(a~, apex~, b~, ..) => holds(a) && holds(apex) && holds(b)
      _ => false
    }
    if inside {
      if going && runs.last() is Some(run) {
        run.push(seg)
      } else {
        runs.push([seg])
      }
      going = true
      continue
    }
    let seg = match seg {
      Conic(a~, apex~, b~, w~) => circular(a, apex, b, w).unwrap_or(seg)
      _ => seg
    }
    let points = if seg is Line(a~, b~) { [a, b] } else { seg.polyline(chord) }
    let kept : Array[(Array[Vec2], Bool)] = []
    let mut ends = false
    for k in 1..<points.length() {
      let (a, b) = (points[k - 1], points[k])
      ends = false
      guard within(a, b, area) is Some((p, q)) && p.dist(q) > EPS else {
        continue
      }
      if kept.last() is Some((run, _)) &&
        run.last() is Some(last) &&
        last.dist(p) <= EPS {
        run.push(q)
      } else {
        kept.push(([p, q], k == 1 && p.dist(a) <= EPS))
      }
      ends = q.dist(b) <= EPS
    }
    for part in kept {
      let (points, starts) = part
      let part = if seg is Arc(..) &&
        on_arc(seg, points, false, chord, 0.0) is Some((arc, _)) {
        [arc]
      } else {
        Array::makei(points.length() - 1, i => {
          Seg2::Line(a=points[i], b=points[i + 1])
        })
      }
      if going && starts && runs.last() is Some(run) {
        run.append(part)
      } else {
        runs.push(part)
      }
      going = false
    }
    going = ends
  }
  runs
}

///|
/// Which of a line's pieces, end to end, are short runs of doubt between hidden ones
/// (`MAX_DOUBTFUL_MM`). `seen` is `None` for a piece another one covers. A closed line goes on from its last piece to its first.
fn settled_hidden(
  seen : Array[@hlr.Visibility?],
  paper : (Int32) -> Array[Seg2],
) -> Array[Bool] {
  let n = seen.length()
  let out = Array::make(n, false)
  let doubt = (k : Int32) => seen[k] is Some(Uncertain)
  if !seen.any(v => v is Some(Uncertain)) ||
    !seen.any(v => v is (Some(Hidden) | None)) {
    return out
  }
  let paths = seen.mapi((k, _) => paper(k))
  let end = (k : Int32, last : Bool) => {
    let path = paths[k]
    match (if last { path.last() } else { path.get(0) }) {
      Some(seg) =>
        Some(if last { @geom.seg_end(seg) } else { @geom.seg_start(seg) })
      None => None
    }
  }
  // Whether piece `b` starts where piece `a` ends.
  let meet = (a : Int32, b : Int32) => {
    match (end(a, true), end(b, false)) {
      (Some(p), Some(q)) => p.dist(q) <= MIN_PAPER_STROKE_MM
      _ => false
    }
  }
  for k in 0..<n {
    if !doubt(k) || out[k] {
      continue
    }
    let run = [k]
    let sides = [false, false]
    for way in 0..<2 {
      let mut at = k
      while run.length() <= n {
        let next = if way == 0 { (at + 1) % n } else { (at + n - 1) % n }
        if next == k ||
          !(if way == 0 { meet(at, next) } else { meet(next, at) }) {
          break
        }
        if !doubt(next) {
          sides[way] = seen[next] is (Some(Hidden) | None)
          break
        }
        run.push(next)
        at = next
      }
    }
    let mut length = 0.0
    for i in run {
      for seg in paths[i] {
        length += match seg {
          Line(a~, b~) => a.dist(b)
          Arc(radius~, sweep~, ..) => radius * sweep.abs()
          _ => @double.infinity
        }
      }
    }
    if sides[0] &&
      sides[1] &&
      length >= MIN_DOUBTFUL_MM &&
      length < MAX_DOUBTFUL_MM {
      for i in run {
        out[i] = true
      }
    }
  }
  out
}

///|
/// Per body, why it is drawn from its mesh: its exact lines can't be drawn, or one drawn from its
/// mesh may hide it, which the exact lines can't see.
fn drawn_from_mesh(
  bodies : Array[ViewBody],
  prepared : Array[Result[@hlr.Prepared, Fallback]],
  basis : Plane,
  chord : Double,
) -> Array[Fallback?] raise DrawingError {
  let from_mesh : Array[Fallback?] = prepared.map(made => {
    match made {
      Ok(_) => None
      Err(why) => Some(why)
    }
  })
  let outside = from_mesh.map(why => why is Some(_))
  if outside.contains(true) && outside.contains(false) {
    let boxes = ViewBoxes::new(bodies, basis, chord)
    for i in 0..<bodies.length() {
      for j in 0..<bodies.length() {
        if from_mesh[i] is None && outside[j] && boxes.may_hide(j, i) {
          from_mesh[i] = Some(InFront)
        }
      }
    }
  }
  from_mesh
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
/// The strokes of the threads of reference parts or of the others, hidden or visible: a limit line as
/// wide as the part's edges, a root line thin.
fn ViewLines::thread_strokes(
  self : ViewLines,
  group : LineGroup,
  reference~ : Bool,
  hidden~ : Bool,
  width~ : Double,
) -> Array[(Item, Int32?)] {
  self.threads.filter_map(one => {
    guard one.reference == reference && one.hidden == hidden else {
      return None
    }
    let width = if one.limit { width } else { fmin(group.narrow(), width) }
    let pattern = if hidden { Some(group.hidden_dashes()) } else { None }
    let piece : ViewPiece = { hidden, path: [one.seg], accuracy: Analytic, }
    guard stroke(piece, width, pattern) is Some((path, closed, width, _)) else {
      return None
    }
    Some(
      (
        Stroke(
          path~,
          closed~,
          width~,
          pattern=pattern.map(lengths => { lengths, phase: 0.0, }),
        ),
        None,
      ),
    )
  })
}

///|
/// A view's lines as strokes: the hidden ones dashed and narrow, then the visible ones wide, those
/// of reference parts narrow.
/// With each stroke goes the index of the line it draws; none for a thread's.
pub fn ViewLines::strokes(
  self : ViewLines,
  group : LineGroup,
) -> Array[(Item, Int32?)] {
  let out : Array[(Item, Int32?)] = []
  let pattern = group.hidden_dashes()
  let all = self.lines.mapi((at, line) => (at, line))
  for reference in [true, false] {
    for one in all {
      let (at, line) = one
      if line.reference != reference {
        continue
      }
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
            Some(at),
          ),
        )
      }
    }
    out.append(
      self.thread_strokes(group, reference~, hidden=true, width=group.narrow()),
    )
  }
  for reference in [true, false] {
    let width = if reference { group.narrow() } else { group.wide() }
    for one in all {
      let (at, line) = one
      if line.reference != reference {
        continue
      }
      for piece in line.pieces {
        if !piece.hidden &&
          stroke(piece, width, None) is Some((path, closed, width, _)) {
          out.push((Stroke(path~, closed~, width~, pattern=None), Some(at)))
        }
      }
    }
    out.append(self.thread_strokes(group, reference~, hidden=false, width~))
  }
  out
}

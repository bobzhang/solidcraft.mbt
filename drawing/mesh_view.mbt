// Ported from crates/engine/src/drawing_view_lines.rs (`meshed` and what it uses): the lines the
// meshes of a view's bodies give, joined end to end, with the edges that are circles seen face-on
// as arcs.

///|
/// Why a body's lines come from its mesh instead of its exact faces.
#derive(Eq, @debug.Debug)
pub(all) enum Fallback {
  /// A face the exact lines don't draw: a free surface, or a boundary they can't chart.
  Unsupported
  /// The body's record couldn't be read for them.
  Unread
  /// A body drawn from its mesh may stand in front of it.
  InFront
  /// The exact lines refused the view as a whole.
  Refused
}

///|
/// The body's mesh at `chord`, kept for the next view that asks for the same.
fn Shape::mesh(
  self : Shape,
  name : String,
  chord : Double,
) -> @tess.BodyMesh raise DrawingError {
  if self.mesh is Some((at, mesh)) && at == chord {
    return mesh
  }
  let mesh = @tess.tessellate(
    self.brep,
    Tolerance(@mesh.MeshTolerance::display(chord)),
  ) catch {
    e =>
      raise NotYet(
        "a view of the body \"\{name}\", which can't be meshed: \{e.message()}",
      )
  }
  require(!mesh.triangles.is_empty(), "\{name} has no surface to mesh")
  self.mesh = Some((chord, mesh))
  self.part = None
  mesh
}

///|
/// The body's mesh at `chord` made ready for searching with the tolerance `eps`.
fn Shape::mesh_part(
  self : Shape,
  name : String,
  chord : Double,
  eps : Double,
) -> MeshPart raise DrawingError {
  let mesh = self.mesh(name, chord)
  if self.part is Some((at, part)) && at == eps {
    return part
  }
  let part = MeshPart::new(mesh, eps)
  self.part = Some((eps, part))
  part
}

///|
/// Which pairs of faces have every edge between them among the `drawn` ones.
fn Shape::drawn_joins(
  self : Shape,
  drawn : Array[Bool],
) -> Map[(Int32, Int32), Bool] {
  let joins : Map[(Int32, Int32), Bool] = Map([])
  for e, edge in self.brep.edges {
    let faces : Array[Int32] = []
    for u in edge.uses {
      if !faces.contains(u.face) {
        faces.push(u.face)
      }
    }
    if faces is [f, g] {
      let pair = if f < g { (f, g) } else { (g, f) }
      joins[pair] = joins.get(pair).unwrap_or(true) && drawn[e]
    }
  }
  // The mesh mustn't draw the lines left out as outlines.
  if self.steps is Some(steps) {
    for pair in steps.faces {
      joins[pair] = true
    }
  }
  joins
}

///|
/// The points of the body's display mesh, which a view is centred by and which tell first where
/// the body is.
fn Shape::rough(self : Shape, name : String) -> Array[Vec3] raise DrawingError {
  if self.rough is Some(points) {
    return points
  }
  let mesh = @tess.tessellate(self.brep, Display(Normal)) catch {
    e =>
      raise NotYet(
        "a view of the body \"\{name}\", which can't be meshed: \{e.message()}",
      )
  }
  self.rough = Some(mesh.positions)
  self.edge_lines = mesh.edges
  mesh.positions
}

///|
/// The points of the body's display mesh along each of its edges.
fn Shape::edge_lines(
  self : Shape,
  name : String,
) -> Array[Array[Vec3]] raise DrawingError {
  ignore(self.rough(name))
  self.edge_lines
}

///|
/// How far the body may reach past the points of its display mesh.
fn Shape::rough_error(self : Shape) -> Double {
  let flat = self.brep.faces
    .iter()
    .all(f => f.surface is (Plane(..) | PlaneThrough(..))) &&
    self.brep.edges.iter().all(e => e.parameters() is Line(..))
  if flat {
    0.0
  } else {
    2.0 * @tess.DisplayQuality::Normal.chord(@tess.body_size(self.brep))
  }
}

///|
/// The box in space of these points of the body, wider by `more` on every side.
fn ViewBody::world_box(
  self : ViewBody,
  points : Array[Vec3],
  more : Double,
) -> Box {
  let (cx, cy, cz) = self.rotation
  let box = Box::empty()
  for p in points {
    box.add(cx.scale(p.x) + cy.scale(p.y) + cz.scale(p.z) + self.translation)
  }
  box.x0 -= more
  box.y0 -= more
  box.z0 -= more
  box.x1 += more
  box.y1 += more
  box.z1 += more
  box
}

///|
/// A box in space as the view boxes it: across, up, and along the line of sight away from the
/// viewer.
fn Box::on_view(self : Box, basis : Plane) -> Box {
  let d = basis.y.cross(basis.x)
  let out = Box::empty()
  for x in [self.x0, self.x1] {
    for y in [self.y0, self.y1] {
      for z in [self.z0, self.z1] {
        let c = vec3(x, y, z)
        out.add(vec3(c.dot(basis.x), c.dot(basis.y), c.dot(d)))
      }
    }
  }
  out
}

///|
/// Where the bodies of a view are, as far as it needs to know: their meshes at the view's chord
/// tell exactly, but take long, and their display meshes nearly always tell enough.
priv struct ViewBoxes {
  bodies : Array[ViewBody]
  basis : Plane
  chord : Double
  /// Inside the bodies' true boxes, and around them.
  inner : Array[Box]
  outer : Array[Box]
  exact : Array[Box?]
}

///|
fn ViewBoxes::new(
  bodies : Array[ViewBody],
  basis : Plane,
  chord : Double,
) -> ViewBoxes raise DrawingError {
  let inner = []
  let outer = []
  for b in bodies {
    let points = b.shape.rough(b.name)
    let error = b.shape.rough_error()
    inner.push(b.world_box(points, 0.0).on_view(basis))
    outer.push(b.world_box(points, error).on_view(basis))
  }
  { bodies, basis, chord, inner, outer, exact: bodies.map(_ => None), }
}

///|
fn ViewBoxes::exact(self : ViewBoxes, i : Int32) -> Box raise DrawingError {
  if self.exact[i] is Some(box) {
    return box
  }
  let b = self.bodies[i]
  let box = b
    .world_box(b.shape.mesh(b.name, self.chord).positions, 0.0)
    .on_view(self.basis)
  self.exact[i] = Some(box)
  box
}

///|
/// Whether some of body `other` may hide some of body `mine`.
fn ViewBoxes::may_hide(
  self : ViewBoxes,
  other : Int32,
  mine : Int32,
) -> Bool raise DrawingError {
  if may_hide(self.inner[other], self.inner[mine]) {
    return true
  }
  if !may_hide(self.outer[other], self.outer[mine]) {
    return false
  }
  may_hide(self.exact(other), self.exact(mine))
}

///|
/// Which bodies' meshes the lines of the `wanted` ones ask for: theirs, and those of the bodies
/// that may hide them, the boxes wider by `more`.
fn ViewBoxes::needed(
  self : ViewBoxes,
  wanted : Array[Bool],
  more : Double,
) -> Array[Bool] {
  let around = self.outer.map(box => box.grown(more))
  wanted.mapi((i, want) => {
    want ||
    (0)
    .until(wanted.length())
    .any(j => wanted[j] && may_hide(around[i], around[j]))
  })
}

///|
/// Whether some of the body boxed `other` may hide some of the one boxed `mine`.
fn may_hide(other : Box, mine : Box) -> Bool {
  other.x0 < mine.x1 &&
  mine.x0 < other.x1 &&
  other.y0 < mine.y1 &&
  mine.y0 < other.y1 &&
  other.z0 < mine.z1
}

///|
/// The lines the meshes of `bodies` give for the bodies `from_mesh` marks and for the edges of
/// `split` (body and edge), each tested against the mesh of every body that can touch it on the
/// view; and how many were drawn where another lay too.
fn meshed(
  bodies : Array[ViewBody],
  frame : ViewFrame,
  hidden : Bool,
  tangent_edges : Bool,
  chord : Double,
  from_mesh : Array[Bool],
  split : Array[(Int32, Int32)],
  clip : Aabb2?,
) -> (Array[ViewLine], Int32) raise DrawingError {
  let boxes = ViewBoxes::new(bodies, frame.basis, chord)
  let all = Box::empty()
  for b in bodies {
    all.join(b.world_box(b.shape.rough(b.name), 0.0))
  }
  let eps = scene_eps(all)
  // The others can neither hide the lines asked for nor lie on them.
  let needed = boxes.needed(
    from_mesh.mapi((i, meshed) => meshed || split.iter().any(s => s.0 == i)),
    all.diagonal() * 1.0e-6,
  )
  let shapes : Array[Shape] = []
  let parts = []
  let placements : Array[MeshPlacement] = []
  for i, b in bodies {
    if !needed[i] {
      continue
    }
    let part = match shapes.search_by(s => physical_equal(s, b.shape)) {
      Some(at) => at
      None => {
        parts.push(b.shape.mesh_part(b.name, chord, eps))
        shapes.push(b.shape)
        shapes.length() - 1
      }
    }
    let drawn = b.shape.joins.mapi((e, _) => b.shape.edge(e, tangent_edges).0)
    placements.push({
      body: i,
      part,
      rotation: b.rotation,
      translation: b.translation,
      drawn,
      joins: b.shape.drawn_joins(drawn),
      steps: b.shape.steps,
    })
  }
  let scene : MeshScene = { parts, placements, eps, }
  let found = scene.lines(FlatView::on(frame.basis), hidden)
  let kept = (owner : Owner) => {
    from_mesh[owner.placement] ||
    (!owner.silhouette && split.contains((owner.placement, owner.index)))
  }
  let mine = found.filter_map(line => {
    guard kept(line.owner) else { return None }
    match clip {
      Some(area) =>
        within(line.a, line.b, area).map(p => { ..line, a: p.0, b: p.1, })
      None => Some(line)
    }
  })
  let covered = mine.filter(line => line.covered).length()
  // Each owner's stretches, in the order they came.
  let order = Array::makei(mine.length(), i => i)
  order.sort_by((i, j) => {
    let by = mine[i].owner.order(mine[j].owner)
    if by != 0 {
      by
    } else {
      i.compare(j)
    }
  })
  // The merging drops what is no longer than its tolerance, so two stretches that meet can each
  // stop that short of the corner.
  let join = 2.0 * eps
  let accuracy = @hlr.CurveAccuracy::Sampled(0.0).scaled(frame.scale.factor())
  let out : Array[ViewLine] = []
  let mut from = 0
  while from < order.length() {
    let owner = mine[order[from]].owner
    let stretches = []
    while from < order.length() && mine[order[from]].owner == owner {
      stretches.push(mine[order[from]])
      from += 1
    }
    let runs = end_to_end(stretches, join)
    let body = bodies[owner.placement]
    let arc = if !owner.silhouette && runs.iter().any(r => r.1.length() > 2) {
      body.face_on_arc(owner.index, frame.basis, chord)
    } else {
      None
    }
    let pieces = runs.map(run => {
      let (is_hidden, points) = run
      if arc is Some(arc) &&
        on_arc(arc, points, runs.length() == 1, chord, join)
        is Some((part, whole)) {
        let seg = frame.seg_to_paper(part)
        if paper_arc_fits(seg) {
          let accuracy : @hlr.CurveAccuracy = if whole {
            Analytic
          } else {
            accuracy
          }
          return ({ hidden: is_hidden, path: [seg], accuracy, } : ViewPiece)
        }
      }
      let path = []
      for i in 1..<points.length() {
        path.push(frame.seg_to_paper(Line(a=points[i - 1], b=points[i])))
      }
      { hidden: is_hidden, path, accuracy, }
    })
    let source : @hlr.Source = if owner.silhouette {
      Silhouette(face=owner.index)
    } else {
      Edge(
        edge=owner.index,
        tangent=body.shape.edge(owner.index, tangent_edges).1,
      )
    }
    out.push({
      body: owner.placement,
      reference: body.reference,
      source,
      pieces,
    })
  }
  (out, covered)
}

///|
/// One source's stretches joined end to end where they meet, within `join`, at one visibility.
/// They come in any order and either way round.
fn end_to_end(
  stretches : Array[FlatLine],
  join : Double,
) -> Array[(Bool, Array[Vec2])] {
  // The ends by where they are; two far places may share a number, which the distance tells.
  let step = join * 4.0
  let number = (v : Double) => (v % 1073741824.0).to_int()
  let cell = (p : Vec2) => ((p.x / step).floor(), (p.y / step).floor())
  let ends : Map[(Int32, Int32), Array[(Int32, Bool)]] = Map([])
  let put = (p : Vec2, i : Int32, at_b : Bool) => {
    let (x, y) = cell(p)
    let key = (number(x), number(y))
    match ends.get(key) {
      Some(there) => there.push((i, at_b))
      None => ends[key] = [(i, at_b)]
    }
  }
  for i, s in stretches {
    put(s.a, i, false)
    put(s.b, i, true)
  }
  let used = Array::make(stretches.length(), false)
  // An unused stretch with an end at `p`, by its other end.
  let next = (p : Vec2, hidden : Bool) => {
    let (cx, cy) = cell(p)
    for dx in -1..<2 {
      for dy in -1..<2 {
        let key = (number(cx + dx.to_double()), number(cy + dy.to_double()))
        guard ends.get(key) is Some(there) else { continue }
        for one in there {
          let (i, at_b) = one
          let s = stretches[i]
          let (here, other) = if at_b { (s.b, s.a) } else { (s.a, s.b) }
          if s.hidden == hidden && !used[i] && here.dist(p) <= join {
            used[i] = true
            return Some(other)
          }
        }
      }
    }
    None
  }
  let runs = []
  for i, s in stretches {
    if used[i] {
      continue
    }
    used[i] = true
    let forward = [s.a, s.b]
    while next(forward[forward.length() - 1], s.hidden) is Some(p) {
      forward.push(p)
    }
    let backward = []
    while next(backward.last().unwrap_or(forward[0]), s.hidden) is Some(p) {
      backward.push(p)
    }
    let points = backward.rev()
    points.append(forward)
    runs.push((s.hidden, points))
  }
  runs
}

///|
/// The part of `arc` (an edge's own curve on the view's plane) that `points` run along, and
/// whether it is all of the edge; `only` says that they are the edge's one run. Nothing when a
/// point lies further from the circle than chords of `chord` may.
fn on_arc(
  arc : Seg2,
  points : Array[Vec2],
  only : Bool,
  chord : Double,
  join : Double,
) -> (Seg2, Bool)? {
  guard arc is Arc(center~, radius~, start~, sweep~) &&
    points.get(0) is Some(first) &&
    points.last() is Some(last) else {
    return None
  }
  let near = 2.0 * chord + radius * 1.0e-9
  if !(radius > 0.0 && sweep != 0.0) ||
    points.iter().any(p => (p.dist(center) - radius).abs() > near) {
    return None
  }
  let sense = signum(sweep)
  // How far round from the arc's start, in its own sense.
  let along = (p : Vec2) => {
    rem_euclid(
      (@det.atan2(p.y - center.y, p.x - center.x) - start) * sense,
      TAU,
    )
  }
  if only && points.length() > 2 && first.dist(last) <= near {
    // One closed run: the whole circle.
    return if (sweep.abs() - TAU).abs() <= 1.0e-9 {
      Some((arc, true))
    } else {
      None
    }
  }
  let (a, b) = (along(first), along(last))
  let forward = rem_euclid(b - a, TAU)
  // The run's middle point says which way round it goes; two points take the shorter way.
  let ahead = if points.length() > 2 {
    rem_euclid(along(points[points.length() / 2]) - a, TAU) <= forward
  } else {
    forward <= TAU - forward
  }
  let (from, span) = if ahead { (a, forward) } else { (b, TAU - forward) }
  let whole = only &&
    fmin(from, TAU - from) * radius <= join &&
    (span - sweep.abs()).abs() * radius <= 2.0 * join
  if whole {
    return Some((arc, true))
  }
  let begins = rem_euclid(start + sense * from + PI, TAU) - PI
  Some((Arc(center~, radius~, start=begins, sweep=sense * span), false))
}

///|
/// An edge seen face-on, or along the axis of a cylinder it lies on, as one arc on the view's
/// plane; nothing when it is no such arc. The original reads the circle from the edge's curve;
/// for curves other than circles this port reads it from the points of the edge's mesh, which lie
/// on the curve, to the same tolerance.
fn ViewBody::face_on_arc(
  self : ViewBody,
  e : Int32,
  basis : Plane,
  chord : Double,
) -> Seg2? raise DrawingError {
  guard self.shape.brep.edges.get(e) is Some(edge) else { return None }
  let (cx, cy, cz) = self.rotation
  let turned = (v : Vec3) => cx.scale(v.x) + cy.scale(v.y) + cz.scale(v.z)
  let on_plane = (p : Vec3) => {
    let d = turned(p) + self.translation - basis.origin
    vec2(d.dot(basis.x), d.dot(basis.y))
  }
  let normal = basis.x.cross(basis.y)
  let size = @tess.body_size(self.shape.brep)
  let tol = fmax(size * 1.0e-7, 1.0e-9) * 10.0
  let (t0, t1) = edge.interval
  match edge.parameters() {
    Line(..) | Polyline(..) => return None
    Circle(frame~, radius~) => {
      let axis = turned(frame.x_axis.cross(frame.y_axis))
      if axis.cross(normal).len() * radius <= tol {
        let center = on_plane(frame.origin)
        let (sin, cos) = @det.sin_cos(t0)
        let first = on_plane(
          frame.origin +
          frame.x_axis.scale(radius * cos) +
          frame.y_axis.scale(radius * sin),
        )
        let sweep = (t1 - t0) * signum(axis.dot(normal))
        let sweep = if (sweep.abs() - TAU).abs() <= 1.0e-9 {
          signum(sweep) * TAU
        } else {
          sweep
        }
        return Some(
          Arc(center~, radius~, start=(first - center).angle(), sweep~),
        )
      }
      return None
    }
    _ => ()
  }
  guard self.shape.mesh(self.name, chord).edges.get(e) is Some(samples) &&
    samples.length() >= 4 else {
    return None
  }
  let points = samples.map(on_plane)
  for u in edge.uses {
    guard self.shape.brep.faces.get(u.face) is Some(face) &&
      face.surface is Cylinder(frame~, radius~) else {
      continue
    }
    let axis = turned(frame.x_axis.cross(frame.y_axis))
    if radius > tol && axis.cross(normal).len() * fmax(size, 1.0) <= tol * 0.1 {
      let depth = turned(frame.origin) + self.translation - basis.origin
      let center = vec2(depth.dot(basis.x), depth.dot(basis.y))
      if arc_through(points, center, radius, tol) is Some(arc) {
        return Some(arc)
      }
    }
  }
  // Another curve in a plane parallel to the view, all of it on the circle through three of it.
  let depths = samples.map(p => (turned(p) + self.translation).dot(normal))
  if depths.iter().any(d => !((d - depths[0]).abs() <= tol)) {
    return None
  }
  let n = points.length() - 1
  let closed = points[0].dist(points[n]) <= tol
  let (p, q, r) = if closed {
    (points[0], points[n / 3], points[2 * n / 3])
  } else {
    (points[0], points[n / 2], points[n])
  }
  let (u, v) = (q - p, r - p)
  let twice = 2.0 * cross2(u, v)
  if !(twice.abs() > 1.0e-12 * u.len2()) {
    return None
  }
  let center = p +
    vec2(
      (v.y * u.len2() - u.y * v.len2()) / twice,
      (u.x * v.len2() - v.x * u.len2()) / twice,
    )
  let radius = center.dist(p)
  if !finite(radius) || radius > 1.0e6 {
    return None
  }
  arc_through(points, center, radius, tol)
}

///|
/// The arc of a circle that `points` run along one way round, each within `tol` of it.
fn arc_through(
  points : Array[Vec2],
  center : Vec2,
  radius : Double,
  tol : Double,
) -> Seg2? {
  let mut sweep = 0.0
  for i, p in points {
    if !((p.dist(center) - radius).abs() <= tol) {
      return None
    }
    if i > 0 {
      let turn = (p - center).angle() - (points[i - 1] - center).angle()
      let turn = rem_euclid(turn + PI, TAU) - PI
      if turn.abs() * radius <= tol * 1.0e-3 {
        continue
      }
      if sweep * turn < 0.0 {
        return None
      }
      sweep += turn
    }
  }
  if (sweep.abs() - TAU).abs() * radius <= tol {
    sweep = signum(sweep) * TAU
  }
  if sweep == 0.0 || sweep.abs() > TAU {
    return None
  }
  Some(Arc(center~, radius~, start=(points[0] - center).angle(), sweep~))
}

// Half and stepped sections. Ported from crates/doc/src/drawing/cutting_line.rs (`kept`,
// `closed_within`, `planes`), crates/doc/src/eval.rs (`offset_section`),
// crates/feature-drawing/src/section_reach.rs and `offset_joins` of
// crates/engine/src/drawing_view_hatch.rs: a body cut by the region a line with turns keeps, and
// the lines of the turns that aren't drawn where the cut goes on past them.

///|
/// Depths along the cut, from the first cutting plane's start.
type Depths = (Double, Double)

///|
/// What a body cut along a line with turns draws otherwise than its edges say.
priv struct StepJoins {
  /// Edges that aren't drawn, and those drawn in part, by the fractions along them.
  omitted : Array[Int32]
  partial : Map[Int32, Array[(Double, Double)]]
  /// The depths each curve that is drawn in part is drawn at: from the point, along the direction.
  bent : Map[Int32, Array[(Double, Double)]]
  origin : Vec3
  axis : Vec3
  clips : Array[@hlr.OutlineClip]
  /// The faces that meet in such edges.
  faces : Array[(Int32, Int32)]
}

///|
/// The points of a cutting line with each inner piece no longer than `tol` closed: the leg after it
/// goes on in the line of the leg before.
fn closed_steps(points : Array[Vec2], tol : Double) -> Array[Vec2] {
  let out = points.copy()
  let mut i = 1
  while i + 1 < out.length() {
    let d = out[i] - out[i - 1]
    if i >= 2 && @det.hypot(d.x, d.y) <= tol {
      out[i + 1] = out[i + 1] - d
      ignore(out.remove(i))
      i -= 1
    } else {
      i += 1
    }
  }
  let straight : Array[Vec2] = []
  for p in out {
    if straight is [.., before, last] {
      let u = last - before
      let v = p - last
      let across = (u.x * v.y - u.y * v.x) /
        fmax(@det.hypot(u.x, u.y), @double.min_positive)
      if u.x * v.x + u.y * v.y > 0.0 && across.abs() <= tol {
        ignore(straight.pop())
      }
    }
    straight.push(p)
  }
  straight
}

///|
/// The line a body of tolerance `tol` is cut along.
fn CuttingLine::closed_within(
  self : CuttingLine,
  tol : Double,
) -> CuttingLine raise DrawingError {
  let points = closed_steps(self.points, tol)
  if points == self.points {
    return self
  }
  let kind : SectionKind = if points.length() == 2 { Full } else { self.kind }
  CuttingLine::new(kind, points, self.left) catch {
    e =>
      raise Invalid(
        "a cutting line with its steps no longer than the body's tolerance closed is no longer a cutting line: \{e.message()}",
      )
  }
}

///|
/// Each piece's cutting plane: through it and the parent's normal, its own normal towards the
/// arrows. Those of the legs have even numbers, those of the steps odd ones.
fn CuttingLine::planes(
  self : CuttingLine,
  parent : Plane,
) -> Array[Plane] raise DrawingError {
  let planes = []
  for i in 1..<self.points.length() {
    planes.push(
      { ..self, points: [self.points[i - 1], self.points[i]], }.first_plane(
        parent,
      ),
    )
  }
  planes
}

///|
/// Where the ray from `from` along `way` leaves the square of half side `half` about `centre`, and
/// how far round the square that is, anticlockwise from its lower right corner.
fn leaves_square(
  from : Vec2,
  way : Vec2,
  centre : Vec2,
  half : Double,
) -> (Vec2, Double) raise DrawingError {
  guard way.normalized() is Some(way) else {
    raise Invalid("a cutting line's segment is too short")
  }
  let reach = (p : Double, w : Double, c : Double) => {
    if w > 0.0 {
      (c + half - p) / w
    } else if w < 0.0 {
      (c - half - p) / w
    } else {
      @double.infinity
    }
  }
  let across = reach(from.x, way.x, centre.x)
  let up = reach(from.y, way.y, centre.y)
  let at = from + way.scale(fmin(across, up)) - centre
  let (point, round) = if across <= up {
    if way.x > 0.0 {
      (vec2(half, at.y), half + at.y)
    } else {
      (vec2(-half, at.y), 5.0 * half - at.y)
    }
  } else if way.y > 0.0 {
    (vec2(at.x, half), 3.0 * half - at.x)
  } else {
    (vec2(at.x, -half), 7.0 * half + at.x)
  }
  require(point.is_finite(), "a cutting line's region is finite")
  (centre + point, round)
}

///|
/// The corners of a region that holds what lies in `around` on the arrows' side of the line and
/// nothing on the other: the line carried on to a square round it all, closed along the square.
fn CuttingLine::kept(
  self : CuttingLine,
  around : Aabb2,
) -> Array[Vec2] raise DrawingError {
  // With the kept side on its left.
  let chain = if self.left { self.points.copy() } else { self.points.rev() }
  let mut all = around
  for p in chain {
    all = all.union({ min: p, max: p, })
  }
  let centre = (all.min + all.max).scale(0.5)
  let half = (all.max - all.min).len() + 1.0
  let n = chain.length()
  let (start, start_round) = leaves_square(
    chain[0],
    chain[0] - chain[1],
    centre,
    half,
  )
  let (end, end_round) = leaves_square(
    chain[n - 1],
    chain[n - 1] - chain[n - 2],
    centre,
    half,
  )
  let ahead = (at : Double) => rem_euclid(at - end_round, 8.0 * half)
  let span = ahead(start_round)
  let corners = [
    (ahead(2.0 * half), vec2(half, half)),
    (ahead(4.0 * half), vec2(-half, half)),
    (ahead(6.0 * half), vec2(-half, -half)),
    (ahead(8.0 * half), vec2(half, -half)),
  ].filter(c => c.0 > 0.0 && c.0 < span)
  corners.sort_by((a, b) => a.0.compare(b.0))
  [start, ..chain, end, ..corners.map(c => centre + c.1)]
}

///|
/// The sorted union of spans, joining those apart by `tol` at most.
fn covered_spans(spans : Array[Depths], tol : Double) -> Array[Depths] {
  spans.sort_by((a, b) => a.0.compare(b.0))
  let out : Array[Depths] = []
  for span in spans {
    if out.last() is Some(last) && span.0 <= last.1 + tol {
      out[out.length() - 1] = (last.0, fmax(last.1, span.1))
    } else {
      out.push(span)
    }
  }
  out
}

///|
/// What two sorted unions of spans share.
fn shared_spans(a : Array[Depths], b : Array[Depths]) -> Array[Depths] {
  let mut i = 0
  let mut j = 0
  let out = []
  while i < a.length() && j < b.length() {
    let lo = fmax(a[i].0, b[j].0)
    let hi = fmin(a[i].1, b[j].1)
    if lo < hi {
      out.push((lo, hi))
    }
    if a[i].1 <= b[j].1 {
      i += 1
    } else {
      j += 1
    }
  }
  out
}

///|
/// What of a span a sorted union leaves, but for gaps of `tol` or less.
fn uncovered_spans(
  span : Depths,
  covered : Array[Depths],
  tol : Double,
) -> Array[Depths] {
  let (lo, hi) = span
  let mut cursor = lo
  let out = []
  for one in covered {
    if one.1 <= lo || one.0 >= hi {
      continue
    }
    if one.0 > cursor + tol {
      out.push((cursor, one.0))
    }
    cursor = fmax(cursor, one.1)
  }
  if hi > cursor + tol {
    out.push((cursor, hi))
  }
  out
}

///|
/// The point and the normal of a flat face's surface.
fn flat_face(face : @brep.Face) -> (Vec3, Vec3)? {
  match face.surface {
    Plane(origin~, u_axis~, v_axis~) => Some((origin, u_axis.cross(v_axis)))
    PlaneThrough(origin~, u_point~, v_point~) =>
      Some((origin, (u_point - origin).cross(v_point - origin)))
    _ => None
  }
}

///|
/// Whether a flat face lies in `plane`.
fn lies_in(face : @brep.Face, plane : Plane, tol : Double) -> Bool {
  let normal = plane.x.cross(plane.y)
  flat_face(face) is Some((origin, way)) &&
  (origin - plane.origin).dot(normal).abs() <= tol &&
  way.cross(normal).len() <= 1.0e-9 * way.len()
}

///|
/// An edge between a step's face and another.
priv struct StepEdge {
  edge : Int32
  faces : (Int32, Int32)
  /// The depths of a straight edge's ends.
  depths : Depths?
  /// Of an edge on a leg: whether that is the leg after the step.
  after : Bool?
  /// Whether the cut made it.
  made : Bool
}

///|
/// What is left of the body on the arrows' side of a line with turns.
fn ViewBody::cut_steps(
  self : ViewBody,
  line : CuttingLine,
  parent : Plane,
) -> CutPart raise DrawingError {
  let (cx, cy, cz) = self.rotation
  let own = (v : Vec3) => vec3(cx.dot(v), cy.dot(v), cz.dot(v))
  let parent : Plane = {
    origin: own(parent.origin - self.translation),
    x: own(parent.x),
    y: own(parent.y),
  }
  let brep = self.shape.brep
  let line = line.closed_within(brep.tolerance)
  let planes = line.planes(parent)
  guard @geom.points_bounds(self.shape.rough(self.name)) is Some((lo, hi)) else {
    raise Invalid("the view's source has no bodies")
  }
  let error = self.shape.rough_error()
  let centre = (lo + hi).scale(0.5)
  let half = (hi - lo).scale(0.5) + vec3(error, error, error)
  let span = (axis : Vec3) => {
    half.dot(vec3(axis.x.abs(), axis.y.abs(), axis.z.abs()))
  }
  let tol = plane_tolerance(@tess.body_size(brep))
  // A body that only touches the legs is shown whole, and nothing of it is hatched.
  let mut crossed = false
  for i = 0; i < planes.length(); i = i + 2 {
    let normal = planes[i].x.cross(planes[i].y)
    if (centre - planes[i].origin).dot(normal) - span(normal) < -tol {
      crossed = true
    }
  }
  let fail = (why : String) => {
    NotYet("cutting the body \"\{self.name}\" (\{why})")
  }
  let at = to_local(parent, centre)
  let reach = vec2(span(parent.x), span(parent.y))
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon(
      line.kept({ min: at - reach, max: at + reach, }),
    ),
    holes: [],
  }
  let normal = parent.x.cross(parent.y)
  let depth = (centre - parent.origin).dot(normal)
  let half_depth = span(normal) + 1.0
  let tool = @extrude.extrude_region(
    parent,
    region,
    depth - half_depth,
    depth + half_depth,
  ) catch {
    Invalid(why) | Failed(why) => raise fail(why)
  }
  let made = @boolean.boolean(brep, tool.brep, Intersection) catch {
    e => raise fail(e.message())
  }
  guard made.body is Some(part) else { return Gone }
  // Each face the cut made by the number of its plane.
  let on_plane : Array[Int32?] = Array::make(part.faces.length(), None)
  let caps = []
  let walls = []
  for i, face in part.faces {
    let from = made.origins[i].faces
    let which = planes.search_by(plane => lies_in(face, plane, tol))
    if !from.is_empty() && from.iter().all(f => f.0 == 1) {
      on_plane[i] = which
      if which is Some(k) && k % 2 == 0 {
        caps.push(i)
      }
    } else if which is Some(_) {
      if from.iter().any(f => f.0 == 1) {
        raise NotYet("a cut along a flat face of the body \"\{self.name}\"")
      }
      walls.push(i)
    }
  }
  for i in walls {
    for use_ in edge_uses(part.faces[i]) {
      if part.edges[use_.0].uses.any(u => on_plane[u.face] is Some(_)) {
        raise NotYet("a cut along a flat face of the body \"\{self.name}\"")
      }
    }
  }
  if !crossed {
    return if caps.is_empty() {
      Whole
    } else {
      Part(Shape::of(part, self.shape.splits), [])
    }
  }
  let shape = Shape::of(part, self.shape.splits)
  let depths = {
    let y = planes[0].y
    let mid = (centre - planes[0].origin).dot(y)
    (mid - span(y), mid + span(y))
  }
  shape.steps = Some(step_joins(brep, part, planes, on_plane, depths, tol))
  Part(shape, caps)
}

///|
/// Whether the piece of a line from `a` to `b` lies on an edge the uncut body has. A round edge of
/// its own in the plane of a step can't be told from one the cut made.
fn on_own_edge(
  brep : @brep.Brep,
  a : Vec3,
  b : Vec3,
  straight : Bool,
  plane : Plane,
  tol : Double,
) -> Bool raise DrawingError {
  let normal = plane.x.cross(plane.y)
  let flat = (p : Vec3) => (p - plane.origin).dot(normal).abs() <= tol
  for edge in brep.edges {
    match edge.curve {
      Line(start~, end~) =>
        if straight {
          let d = end - start
          let len = d.len()
          let near = (p : Vec3) => {
            let t = (p - start).dot(d) / (len * len)
            t >= -tol / len &&
            t <= 1.0 + tol / len &&
            (p - start - d.scale(t)).len() <= tol
          }
          if len > 0.0 && near(a) && near(b) {
            return true
          }
        }
      curve =>
        if !straight {
          let lies = match curve {
            Circle(frame~, ..) | Ellipse(frame~, ..) =>
              flat(frame.origin) &&
              flat(frame.origin + frame.x_axis) &&
              flat(frame.origin + frame.y_axis)
            SurfaceIntersection(leader~, ..) => hull(leader).all(flat)
            curve => hull(curve).all(flat)
          }
          if lies {
            raise NotYet("a step of a cut along a round edge")
          }
        }
    }
  }
  false
}

///|
/// The lines of the turns that aren't drawn: where the cut of the leg before a step and that of the
/// leg after it both reach the step, the section goes on past it.
fn step_joins(
  uncut : @brep.Brep,
  part : @brep.Brep,
  planes : Array[Plane],
  on_plane : Array[Int32?],
  all_depths : Depths,
  tol : Double,
) -> StepJoins raise DrawingError {
  let first = planes[0]
  let joins : StepJoins = {
    omitted: [],
    partial: Map([]),
    bent: Map([]),
    origin: first.origin,
    axis: first.y,
    clips: [],
    faces: [],
  }
  let depth = (p : Vec3) => (p - first.origin).dot(first.y)
  let tolerance = part.tolerance
  let by_step : Map[Int32, Array[StepEdge]] = Map([])
  for e, edge in part.edges {
    guard faces_of(edge) is [f, g] else { continue }
    let odd = (k : Int32?) => k is Some(k) && k % 2 == 1
    let (step, leg) = match (on_plane[f], on_plane[g]) {
      (Some(a) as x, y) if odd(x) && !odd(y) => (a, y)
      (x, Some(b) as y) if odd(y) && !odd(x) => (b, x)
      _ => continue
    }
    guard planes.get(step + 1) is Some(next) else { continue }
    let start = part.vertices[edge.vertices.0].point
    let end = part.vertices[edge.vertices.1].point
    let straight = edge.curve is Line(..)
    let mut depths : Depths? = None
    if leg is Some(_) || straight {
      let (a, b) = (depth(start), depth(end))
      // Seen end on it draws nothing.
      if (b - a).abs() <= tolerance {
        continue
      }
      depths = Some((a, b))
    }
    let plane = planes[step]
    let after = leg.map(_ => {
      (start - plane.origin).dot(plane.x) >
      0.5 * (next.origin - plane.origin).dot(plane.x)
    })
    let one : StepEdge = {
      edge: e,
      faces: (f, g),
      depths,
      after,
      made: !on_own_edge(uncut, start, end, straight, plane, tol),
    }
    match by_step.get(step) {
      Some(edges) => edges.push(one)
      None => by_step[step] = [one]
    }
  }
  for step, edges in by_step {
    let side = (after : Bool) => {
      covered_spans(
        edges.filter_map(e => {
          if e.after == Some(after) && e.depths is Some((a, b)) {
            Some((fmin(a, b), fmax(a, b)))
          } else {
            None
          }
        }),
        tolerance,
      )
    }
    let covered = shared_spans(side(false), side(true))
    if covered.is_empty() {
      continue
    }
    // A round face that touches the step's plane shows an outline there too.
    let plane = planes[step]
    let shift = depth(plane.origin)
    if @hlr.OutlineClip::new(
        plane.origin,
        planes[step + 1].origin,
        first.y,
        covered.map(c => (c.0 - shift, c.1 - shift)),
        tolerance,
      )
      is Some(clip) {
      joins.clips.push(clip)
    }
    for one in edges {
      if !one.made {
        continue
      }
      let (a, b) = one.depths.unwrap_or(all_depths)
      let span = (fmin(a, b), fmax(a, b))
      let kept = uncovered_spans(span, covered, tolerance)
      if kept == [span] {
        continue
      }
      if kept.is_empty() {
        joins.omitted.push(one.edge)
      } else {
        let along = (h : Double) => fmin(fmax((h - a) / (b - a), 0.0), 1.0)
        if one.depths is None {
          joins.bent[one.edge] = kept
        } else if a < b {
          joins.partial[one.edge] = kept.map(k => (along(k.0), along(k.1)))
        } else {
          joins.partial[one.edge] = kept
            .rev()
            .map(k => (along(k.1), along(k.0)))
        }
      }
      joins.faces.push(one.faces)
    }
  }
  joins
}

///|
/// The parts of the straight piece from `a` to `b` of edge `e` that are drawn.
fn StepJoins::shown_of(
  self : StepJoins,
  e : Int32,
  a : Vec3,
  b : Vec3,
) -> Array[(Vec3, Vec3)] {
  guard self.bent.get(e) is Some(kept) else { return [(a, b)] }
  let s = (a - self.origin).dot(self.axis)
  let t = (b - self.origin).dot(self.axis)
  let out = []
  for span in kept {
    let (lo, hi) = span
    if hi < fmin(s, t) || lo > fmax(s, t) {
      continue
    }
    let mut from = 0.0
    let mut to = 1.0
    if s != t {
      let (p, q) = ((lo - s) / (t - s), (hi - s) / (t - s))
      from = fmax(from, fmin(p, q))
      to = fmin(to, fmax(p, q))
    }
    if from < to {
      out.push((a + (b - a).scale(from), a + (b - a).scale(to)))
    }
  }
  out
}

///|
/// Where the hatch lines of a stepped cut start: the middle of the widest gap between the heights
/// of the outlines' corners over the lines' direction, so that no line runs close by a corner.
fn hatch_origin(
  corners : Array[Vec2],
  angle : Double,
  spacing : Double,
) -> Vec2 {
  let normal = vec2(@det.cos(angle), @det.sin(angle)).perp()
  let heights = corners.filter_map(p => {
    let h = rem_euclid(normal.x * p.x + normal.y * p.y, spacing)
    if finite(h) {
      Some(h)
    } else {
      None
    }
  })
  heights.sort_by((a, b) => a.compare(b))
  let mut widest = @double.neg_infinity
  let mut phase = 0.0
  for i, a in heights {
    let b = if i + 1 < heights.length() {
      heights[i + 1]
    } else {
      heights[0] + spacing
    }
    if b - a >= widest {
      widest = b - a
      phase = rem_euclid((a + b) * 0.5, spacing)
    }
  }
  vec2(normal.x * phase, normal.y * phase)
}

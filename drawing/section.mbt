// Ported from crates/engine/src/drawing_view.rs (`sectioned`) and
// crates/engine/src/drawing_view_hatch.rs: the bodies a section view draws, cut by its plane, and
// the hatching of the faces the cut makes. A cut along a flat face of a body is refused: which part
// of the cut's face was there before can't be told apart yet.

///|
/// The spacing of the hatch lines, in narrow lines' widths.
const SPACING_LINES : Double = 10.0

///|
/// Each hatch number's spacing, as a share of the usual one.
let hatch_spacings : FixedArray[Double] = [1.0, 0.6, 1.6]

///|
/// How closely a cut face's edges are followed for its hatch lines, and for the decisions made on
/// it, in paper millimetres.
const HATCH_FLATTEN_MM : Double = 0.05

///|
const HATCH_OUTLINE_MM : Double = 0.01

///|
const CUTS_NOTHING : String = "the cutting line doesn't cross any part of the parent view: draw it across the view"

///|
/// Said of a saved section view that shows nothing any more.
const KEEPS_NOTHING : String = "its cutting line keeps none of the parts"

///|
/// The most cuts whose bodies are kept.
const MAX_KEPT_CUTS : Int32 = 8

///|
/// What a section view is cut by: a line on its parent's plane, and the plane its first piece cuts
/// along. What lies on the side of its normal is kept.
#derive(Eq, @debug.Debug)
struct Cut {
  line : CuttingLine
  parent : Plane
  plane : Plane
}

///|
/// What a cut leaves of a body.
priv enum CutPart {
  Whole
  Gone
  /// Its geometry, and which of its faces the cut made and are hatched.
  Part(Shape, Array[Int32])
  Refused(DrawingError)
}

///|
fn Cut::key(self : Cut) -> String {
  let { origin, x, y, } = self.plane
  let points = if self.line.kind is Full {
    []
  } else {
    self.line.points.map(p => [p.x, p.y]).flatten()
  }
  [origin.x, origin.y, origin.z, x.x, x.y, x.z, y.x, y.y, y.z, ..points]
  .map(v => v.to_string())
  .join(",")
}

///|
/// Body `i` as the cut leaves it, worked out once.
fn Bodies::cut_part(self : Bodies, i : Int32, cut : Cut) -> CutPart {
  let key = "\{i};\{cut.key()}"
  if self.cut_parts.get(key) is Some(part) {
    return part
  }
  let body = self.bodies[i]
  let part = try {
    match cut.line.kind {
      _ if body.reference => Whole
      Full => body.cut(cut.plane)
      _ => body.cut_steps(cut.line, cut.parent)
    }
  } catch {
    e => Refused(e)
  }
  self.cut_parts[key] = part
  part
}

///|
/// Whether the cut goes through a body, or can't be told to.
fn Bodies::crossed_by(self : Bodies, cut : Cut) -> Bool {
  for i in 0..<self.bodies.length() {
    if self.cut_part(i, cut) is (Part(_, _) | Refused(_)) {
      return true
    }
  }
  false
}

///|
/// The bodies as the cut leaves them, worked out once. Those it doesn't go through are whole. What dimensions and notes look up stays the
/// whole design's, with what the cut takes away.
fn Bodies::cut(self : Bodies, cut : Cut) -> Bodies raise DrawingError {
  let key = cut.key()
  if self.cuts.get(key) is Some(kept) {
    return kept
  }
  let bodies = []
  let caps = []
  for i, b in self.bodies {
    let (shape, faces) = match self.cut_part(i, cut) {
      Gone => continue
      Refused(why) => raise why
      Whole => (b.shape, [])
      Part(shape, faces) => (shape, faces)
    }
    bodies.push({ ..b, shape, })
    caps.push(faces)
  }
  if !self.bodies.all(b => b.reference) && bodies.all(b => b.reference) {
    raise Invalid(KEEPS_NOTHING)
  }
  let made = {
    ..self,
    stepped: !(cut.line.kind is Full),
    meshes: Ref(None),
    bodies,
    caps,
    drawn: Map([]),
    cuts: Map([]),
    cut_parts: Map([]),
  }
  if self.cuts.length() >= MAX_KEPT_CUTS {
    self.cuts.clear()
    self.cut_parts.clear()
  }
  self.cuts[key] = made
  made
}

///|
/// The length two points on a cut's plane may be apart and still count as one, on a body this large.
fn plane_tolerance(size : Double) -> Double {
  fmax(size * 1.0e-7, 1.0e-9) * 10.0
}

///|
/// What is left of the body on the side of `world`'s normal.
fn ViewBody::cut(self : ViewBody, world : Plane) -> CutPart raise DrawingError {
  // The plane as the body lies in its own coordinates.
  let (cx, cy, cz) = self.rotation
  let own = (v : Vec3) => vec3(cx.dot(v), cy.dot(v), cz.dot(v))
  let plane : Plane = {
    origin: own(world.origin - self.translation),
    x: own(world.x),
    y: own(world.y),
  }
  let normal = plane.x.cross(plane.y)
  let height = (p : Vec3) => (p - plane.origin).dot(normal)
  let points = self.shape.rough(self.name)
  guard @geom.points_bounds(points) is Some((lo, hi)) else {
    raise Invalid("the view's source has no bodies")
  }
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  for p in points {
    let h = height(p)
    low = fmin(low, h)
    high = fmax(high, h)
  }
  let brep = self.shape.brep
  let tol = plane_tolerance(@tess.body_size(brep))
  // The mesh's points may lie inside a curved body by this much.
  let error = self.shape.rough_error()
  if high + error <= tol {
    return Gone
  }
  if low - error >= -tol {
    return Whole
  }
  let fail = (why : String) => {
    NotYet("cutting the body \"\{self.name}\" (\{why})")
  }
  let centre = (lo + hi).scale(0.5)
  let size = (hi - lo).len() + 2.0 * error
  let reach = (size + (plane.origin - centre).len()) * 2.0 + size
  let c = vec2(
    (centre - plane.origin).dot(plane.x),
    (centre - plane.origin).dot(plane.y),
  )
  let square : @values.Region2 = {
    outer: @values.Loop2::polygon([
      vec2(c.x - reach, c.y - reach),
      vec2(c.x + reach, c.y - reach),
      vec2(c.x + reach, c.y + reach),
      vec2(c.x - reach, c.y + reach),
    ]),
    holes: [],
  }
  let tool = @extrude.extrude_region(plane, square, 0.0, reach) catch {
    Invalid(why) | Failed(why) => raise fail(why)
  }
  let made = @boolean.boolean(brep, tool.brep, Intersection) catch {
    e => raise fail(e.message())
  }
  guard made.body is Some(part) else { return Gone }
  let caps = []
  // The body's own faces on the plane, which were there before the cut and get no hatching.
  let walls = []
  for i, face in part.faces {
    let from = made.origins[i].faces
    if !from.is_empty() && from.iter().all(f => f.0 == 1) {
      caps.push(i)
      continue
    }
    let on = match face.surface {
      Plane(origin~, u_axis~, v_axis~) => Some((origin, u_axis.cross(v_axis)))
      PlaneThrough(origin~, u_point~, v_point~) =>
        Some((origin, (u_point - origin).cross(v_point - origin)))
      _ => None
    }
    if on is Some((origin, way)) &&
      height(origin).abs() <= tol &&
      way.cross(normal).len() <= 1.0e-9 * way.len() {
      walls.push(i)
      if from.iter().any(f => f.0 == 1) {
        raise NotYet("a cut along a flat face of the body \"\{self.name}\"")
      }
    }
  }
  // The line where such a face meets the cut would have to be drawn.
  let edges = (i : Int32) => {
    let out = []
    for ring in part.faces[i].loops {
      if ring is Edges(edges~) {
        out.append(edges.map(e => e.edge))
      }
    }
    out
  }
  let cut_edges = Map([])
  for i in caps {
    for e in edges(i) {
      cut_edges[e] = true
    }
  }
  if walls.iter().any(i => edges(i).iter().any(e => cut_edges.contains(e))) {
    raise NotYet("a cut along a flat face of the body \"\{self.name}\"")
  }
  if caps.is_empty() {
    return Whole
  }
  Part(Shape::of(part, self.shape.splits), caps)
}

///|
/// The outlines of the faces the cut made, on the view's paper, and the hatching over them: solid
/// faces first, then thin lines.
fn Bodies::hatching(
  self : Bodies,
  frame : ViewFrame,
  group : LineGroup,
) -> Array[Item] raise DrawingError {
  let names = []
  let regions : Array[Array[@values.Region2]] = []
  let gaps = []
  for i, b in self.bodies {
    guard self.caps.get(i) is Some(faces) && !faces.is_empty() else { continue }
    names.push(b.title)
    regions.push(faces.map(f => b.cap(f, frame)))
    gaps.push(
      plane_tolerance(@tess.body_size(b.shape.brep)) * frame.scale.factor(),
    )
  }
  let outlines = regions.map(of => {
    let out = []
    for region in of {
      for ring in region.loops() {
        for side in ring.polyline(HATCH_OUTLINE_MM).edges() {
          out.push(side)
        }
      }
    }
    out
  })
  let picked = choose_hatches(names.map(hatch_seed), outlines)
  let fills = []
  let lines = []
  for i, of in regions {
    let spacing = SPACING_LINES * group.narrow() * hatch_spacings[picked[i] / 2]
    let angle = if picked[i] % 2 == 1 { 3.0 * (PI / 4.0) } else { PI / 4.0 }
    if of.iter().all(r => 2.0 * r.inradius(HATCH_OUTLINE_MM) < spacing) {
      for region in of {
        fills.push(Item::Fill(region.loops().map(l => close_ring(l, gaps[i]))))
      }
      continue
    }
    // The faces of a stepped cut share lines that keep clear of their corners.
    let origin = if self.stepped {
      let all = []
      for region in of {
        for ring in region.loops() {
          all.append(corners(ring))
        }
      }
      hatch_origin(all, angle, spacing)
    } else {
      vec2(0.0, 0.0)
    }
    for region in of {
      let rings = region.loops().map(corners)
      let across = (rings : Array[Array[Vec2]]) => {
        hatch_lines(rings, angle, origin, spacing)
      }
      // An outline of too many points is followed by fewer, as closely; the original leaves such
      // a cut without its lines.
      let marks = across(rings) catch {
        NoHatch(_) =>
          across(rings.map(thinned)) catch {
            NoHatch(why) =>
              raise NotYet(
                "hatching the cut of the body \"\{names[i]}\" (\{why})",
              )
          }
      }
      for mark in marks {
        lines.push(
          Item::Stroke(
            path=[mark],
            closed=false,
            width=group.narrow(),
            pattern=None,
          ),
        )
      }
    }
  }
  fills.append(lines)
  fills
}

///|
/// The corners a loop is followed by with straight sides.
fn corners(ring : @values.Loop2) -> Array[Vec2] {
  let points = []
  for p in ring.polyline(HATCH_FLATTEN_MM) {
    if !(points.last() == Some(p)) {
      points.push(p)
    }
  }
  if points.length() > 1 && points.last() == points.get(0) {
    ignore(points.pop())
  }
  points
}

///|
/// The corners without those that lie within half of what the outline is followed to of the line
/// past them.
fn thinned(points : Array[Vec2]) -> Array[Vec2] {
  let n = points.length()
  let out = []
  let mut from = 0
  while from < n {
    out.push(points[from])
    let mut to = from + 1
    let a = points[from]
    while to + 1 <= n && to - from < 256 {
      let b = points[(to + 1) % n]
      let way = b - a
      let size = way.len()
      let near = (p : Vec2) => {
        let along = (p - a).dot(way) / size
        cross(p - a, way).abs() / size <= HATCH_FLATTEN_MM / 2.0 &&
        along >= 0.0 &&
        along <= size
      }
      guard size > EPS && (from + 1).until(to + 1).all(i => near(points[i])) else {
        break
      }
      to += 1
    }
    from = to
  }
  if out.length() < 3 {
    points
  } else {
    out
  }
}

///|
/// The loop with gaps of up to `gap` between its pieces bridged.
fn close_ring(ring : @values.Loop2, gap : Double) -> Array[Seg2] {
  let segs = ring.segs
  let out = []
  for i, seg in segs {
    out.push(seg)
    let a = seg.end()
    let b = segs[(i + 1) % segs.length()].start()
    let between = (b - a).len()
    if between > EPS && between <= gap {
      out.push(Line(a~, b~))
    }
  }
  out
}

///|
/// Face `f` of the body on the view's paper, its outline first.
fn ViewBody::cap(
  self : ViewBody,
  f : Int32,
  frame : ViewFrame,
) -> @values.Region2 raise DrawingError {
  let rings : Array[@values.Loop2] = []
  for ring in self.shape.brep.faces[f].loops {
    guard ring is Edges(edges~) else { continue }
    let segs = []
    for use_ in edges {
      let along = self.flat_edge(use_.edge, frame)
      if use_.forward {
        segs.append(along)
      } else {
        segs.append(along.rev().map(s => s.reversed()))
      }
    }
    rings.push({ segs, })
  }
  let mut outline = -1
  let mut largest = -1.0
  for i, ring in rings {
    let area = ring.signed_area().abs()
    if area >= largest {
      largest = area
      outline = i
    }
  }
  guard outline >= 0 else {
    raise Invalid("a cut face of the body \"\{self.name}\" has no outline")
  }
  let holes = []
  for i, ring in rings {
    if i != outline {
      holes.push(ring.ccw().reversed())
    }
  }
  { outer: rings[outline].ccw(), holes, }
}

///|
/// Edge `e`, which lies in a plane the view looks square at, on paper, from its first vertex.
fn ViewBody::flat_edge(
  self : ViewBody,
  e : Int32,
  frame : ViewFrame,
) -> Array[Seg2] raise DrawingError {
  let (cx, cy, cz) = self.rotation
  let turned = (v : Vec3) => cx.scale(v.x) + cy.scale(v.y) + cz.scale(v.z)
  let { origin, x, y, } = frame.basis
  let way = (v : Vec3) => {
    let v = turned(v)
    vec2(v.dot(x), v.dot(y))
  }
  let on_plane = (p : Vec3) => {
    let p = turned(p) + self.translation - origin
    vec2(p.dot(x), p.dot(y))
  }
  let edge = self.shape.brep.edges[e]
  let (t0, t1) = edge.interval
  let segs : Array[Seg2] = match edge.curve {
    Line(..) => {
      let ends = edge.vertices
      let at = (v : Int32) => on_plane(self.shape.brep.vertices[v].point)
      [Line(a=at(ends.0), b=at(ends.1))]
    }
    Circle(frame=at, radius~) if edge.nurbs is None => {
      let (u, v) = (way(at.x_axis), way(at.y_axis))
      let turn = if cross(u, v) >= 0.0 { 1.0 } else { -1.0 }
      let mut start = u.angle() + turn * t0
      while start > PI {
        start -= TAU
      }
      while start <= -PI {
        start += TAU
      }
      [Arc(center=on_plane(at.origin), radius~, start~, sweep=turn * (t1 - t0))]
    }
    Ellipse(frame=at, radii~) if edge.nurbs is None => {
      let centre = on_plane(at.origin)
      let u = way(at.x_axis).scale(radii.0)
      let v = way(at.y_axis).scale(radii.1)
      let point = (a : Double, k : Double) => {
        centre + (u.scale(@det.cos(a)) + v.scale(@det.sin(a))).scale(k)
      }
      let count = ((t1 - t0) / (PI / 2.0) - 1.0e-9).ceil().to_int()
      let count = if count < 1 { 1 } else { count }
      let step = (t1 - t0) / count.to_double()
      let w = @det.cos(step / 2.0)
      let conics = Array::makei(count, i => {
        let a = t0 + step * i.to_double()
        Seg2::Conic(
          a=point(a, 1.0),
          apex=point(a + step / 2.0, 1.0 / w),
          b=point(a + step, 1.0),
          w~,
        )
      })
      if count == 1 {
        conics
      } else {
        // As the spline of several pieces the original reads it as.
        let n = (2 * count + 1) * SPLINE_SAMPLES
        chords(n, i => {
          let at = i.to_double() / n.to_double() * count.to_double()
          let k = imin(at.floor().to_int(), count - 1)
          conics[k].point_at(at - k.to_double())
        })
      }
    }
    _ =>
      match flat_spline(edge.parameters(), on_plane) {
        Some(spline) => {
          let tol = plane_tolerance(@tess.body_size(self.shape.brep))
          let label = match edge.curve {
            Circle(frame=at, radius~) => Some((on_plane(at.origin), radius))
            _ => None
          }
          spline.segs(t0, t1, label, tol)
        }
        None => {
          let chord = HATCH_OUTLINE_MM / 2.0 / frame.scale.factor()
          let points = @tess.curve_points(
            edge.parameters(),
            edge.interval,
            @mesh.MeshTolerance::chord(chord),
          ) catch {
            e =>
              raise NotYet(
                "hatching the cut of the body \"\{self.name}\" (\{e.message()})",
              )
          }
          chords(points.length() - 1, i => on_plane(points[i]))
        }
      }
  }
  let out = []
  for seg in segs {
    let seg = seg.similar(frame.map)
    if paper_arc_fits(seg) {
      out.push(seg)
    } else {
      ignore(flatten_arc(seg, HATCH_OUTLINE_MM, 0, out))
    }
  }
  out
}

///|
/// How many points a spline is followed by for each of its control points, and at most.
const SPLINE_SAMPLES : Int32 = 8

///|
const MAX_SPLINE_SAMPLES : Int32 = 1024

///|
/// Straight sides through the points 0 to `n`.
fn chords(n : Int32, at : (Int32) -> Vec2) -> Array[Seg2] {
  let points = Array::makei(n + 1, at)
  Array::makei(n, i => Seg2::Line(a=points[i], b=points[i + 1]))
}

///|
/// A spline on a plane: its control points, each times its weight, and their weights.
priv struct FlatSpline {
  knots : Array[Double]
  points : Array[(Vec2, Double)]
  rational : Bool
}

///|
fn flat_spline(curve : @brep.Curve, on_plane : (Vec3) -> Vec2) -> FlatSpline? {
  let made : FlatSpline = match curve {
    Spline(knots~, points~) =>
      { knots, points: points.map(p => (on_plane(p), 1.0)), rational: false, }
    RationalSpline(knots~, homogeneous~) =>
      {
        knots,
        points: homogeneous.map(h => {
          (on_plane(vec3(h.x / h.w, h.y / h.w, h.z / h.w)).scale(h.w), h.w)
        }),
        rational: true,
      }
    _ => return None
  }
  let degree = made.degree()
  if degree < 1 || made.points.length() <= degree {
    return None
  }
  Some(made)
}

///|
fn FlatSpline::degree(self : FlatSpline) -> Int32 {
  self.knots.length() - self.points.length() - 1
}

///|
/// The spline's blossom in the knot span round `t`, one argument for each degree: with all of them
/// alike the point there. Times its weight, and the weight.
fn FlatSpline::blossom(
  self : FlatSpline,
  t : Double,
  arguments : (Int32) -> Double,
) -> (Vec2, Double) {
  let degree = self.degree()
  let mut span = degree
  while span + 1 < self.points.length() && self.knots[span + 1] <= t {
    span += 1
  }
  let d = Array::makei(degree + 1, i => self.points[span - degree + i])
  for r in 1..<=degree {
    let t = arguments(r - 1)
    for j = degree; j >= r; j = j - 1 {
      let lo = self.knots[span - degree + j]
      let hi = self.knots[span + 1 + j - r]
      let k = if hi > lo { (t - lo) / (hi - lo) } else { 0.0 }
      let (a, u) = d[j - 1]
      let (b, v) = d[j]
      d[j] = (a.scale(1.0 - k) + b.scale(k), u * (1.0 - k) + v * k)
    }
  }
  d[degree]
}

///|
fn FlatSpline::point(self : FlatSpline, t : Double) -> Vec2 {
  let (p, w) = self.blossom(t, _ => t)
  p.scale(1.0 / w)
}

///|
/// The spline from `t0` to `t1`, between which it has no knot, as the one curve it is there. A
/// piece of an ellipse stays a spline, as in the original.
fn FlatSpline::one_piece(self : FlatSpline, t0 : Double, t1 : Double) -> Seg2? {
  let degree = self.degree()
  let middle = (t0 + t1) / 2.0
  let made = Array::makei(degree + 1, k => {
    self.blossom(middle, i => if i < k { t1 } else { t0 })
  })
  let points = made.map(c => c.0.scale(1.0 / c.1))
  let own = self.rational &&
    made.iter().any(c => (c.1 / made[0].1 - 1.0).abs() > 1.0e-12)
  match points {
    [p0, p1, p2, p3] if !own => Some(Cubic(p0~, p1~, p2~, p3~))
    [a, apex, b] if !own => Some(Conic(a~, apex~, b~, w=1.0))
    _ => None
  }
}

///|
/// The spline from `t0` to `t1`: as an arc where it is one within `tol`, `label` its circle when it
/// is known for one, else by straight sides.
fn FlatSpline::segs(
  self : FlatSpline,
  t0 : Double,
  t1 : Double,
  label : (Vec2, Double)?,
  tol : Double,
) -> Array[Seg2] {
  let inside = self.knots.iter().filter(k => k > t0 && k < t1).count()
  let n = imin(
    (self.degree() + 1 + inside) * SPLINE_SAMPLES,
    MAX_SPLINE_SAMPLES,
  )
  let at = (i : Int32) => {
    self.point(t0 + (t1 - t0) * (i.to_double() / n.to_double()))
  }
  let sides = chords(n, at)
  let plain = () => {
    if inside == 0 && self.one_piece(t0, t1) is Some(seg) {
      [seg]
    } else {
      sides
    }
  }
  let circle = match label {
    Some(circle) => Some(circle)
    None if self.rational => {
      let (a, b, c) = (at(0), at(n * 5 / 16), at(n * 11 / 16))
      let (u, v) = (b - a, c - a)
      let d = 2.0 * cross(u, v)
      if d.abs() > 1.0e-9 * u.len() * v.len() {
        let out = (v.perp().scale(-u.dot(u)) + u.perp().scale(v.dot(v))).scale(
          1.0 / d,
        )
        Some((a + out, out.len()))
      } else {
        None
      }
    }
    None => None
  }
  guard circle is Some((center, radius)) else { return plain() }
  let mut sweep = 0.0
  for side in sides {
    guard side is Line(a~, b~) &&
      ((a - center).len() - radius).abs() <= tol &&
      ((b - center).len() - radius).abs() <= tol else {
      return plain()
    }
    let (p, q) = (a - center, b - center)
    sweep += @det.atan2(cross(p, q), p.dot(q))
  }
  if sweep.abs() * radius < tol {
    return plain()
  }
  [Arc(center~, radius~, start=(at(0) - center).angle(), sweep~)]
}

///|
/// Whether a point of the uncut bodies is on the side that is kept, the cut included.
fn Cut::keeps(self : Cut, p : Vec3) -> Bool raise DrawingError {
  let near = 1.0e-6
  if self.line.kind is Full {
    return (p - self.plane.origin).dot(self.plane.x.cross(self.plane.y)) >=
      -near
  }
  // Towards the arrows a little, off the cut itself.
  let q = to_local(self.parent, p) + self.line.first_way().1.scale(near)
  let corners = self.line.kept({ min: q, max: q, })
  let mut inside = false
  for i, a in corners {
    let b = corners[(i + 1) % corners.length()]
    if (a.y > q.y) != (b.y > q.y) &&
      q.x < a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x) {
      inside = !inside
    }
  }
  inside
}

///|
/// The drawing with a section view of view `parent`, cut along the line from `from` to `to` on the
/// sheet, and the new view's id. With `left` the side to the left of the line is kept and looked at.
/// With no place it goes beside its parent, the way its arrows point, clear of the other views.
pub fn Drawing::add_section(
  self : Drawing,
  parent : UInt64,
  from : Vec2,
  to : Vec2,
  left : Bool,
  position : Vec2?,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  self.add_section_along(parent, Full, [from, to], left, position, bodies, ids)
}

///|
/// The drawing with a section view of view `parent` cut along a line through `points` on the sheet:
/// a full section's has 2, a half section's 3 with a square corner, a stepped one's 4 or more, all
/// corners square and all legs running the same way.
pub fn Drawing::add_section_along(
  self : Drawing,
  parent : UInt64,
  kind : SectionKind,
  points : Array[Vec2],
  left : Bool,
  position : Vec2?,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.view(parent) is Some(of) else {
    raise Invalid("no view \{encode_id(parent)}")
  }
  self.can_project_from(parent)
  require(
    of.rotation == 0.0,
    "not supported yet: a section, auxiliary, looking or detail view of a turned view",
  )
  let resolved = self.resolve(parent)
  let own = self.source_bodies(resolved, () => Ok(bodies))
  let parent_centre = self.view_centre(parent)
  let map = own.view_frame(resolved, parent_centre).map
  let line = CuttingLine::new(kind, points.map(p => map.unapply(p)), left)
  let id = self.new_id(ids)
  let of_kind : Json = {
    "section": { "parent": id_json(parent), "line": line.to_json() },
  }
  let make = (at : Vec2) => {
    self.with_views([
      view_json(id, of.sheet, of_kind, At(at), Json::object(Map([]))),
    ])
  }
  let staged = make(parent_centre)
  if staged.resolve(id).cut is Some(cut) && !own.crossed_by(cut) {
    raise Invalid(CUTS_NOTHING)
  }
  let ours = staged.boundary(id, bodies)
  let at = match position {
    Some(at) => at
    None => {
      let theirs = Aabb2::from_iter(
        ({
          let b = self.boundary(parent, bodies)
          [b.min, b.max, ..points]
        }).iter(),
      )
      let side = line.side(self.projection)
      let usual = beside_centre(Side(side), theirs, ours, parent_centre)
      let others = self.views.filter_map(v => {
        guard v.sheet == of.sheet else { return None }
        Some(self.boundary(v.id, bodies)) catch {
          _ => None
        }
      })
      guard self.sheet(of.sheet) is Some(sheet) else {
        raise Invalid("no sheet \{encode_id(of.sheet)}")
      }
      let toward = match side {
        Left => vec2(-1.0, 0.0)
        Right => vec2(1.0, 0.0)
        Above => vec2(0.0, 1.0)
        Below => vec2(0.0, -1.0)
      }
      usual +
      self
      .room(sheet)
      .shift(shifted(ours, usual - parent_centre), theirs, others, toward)
    }
  }
  (make(at).give_letter(id), id)
}

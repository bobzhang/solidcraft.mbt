// Exact convex parallel boundaries whose corners keep their ids while the offset has
// no room for them. Ported from `crates/sketch/src/offset_topology.rs`.
//
// A closed boundary of lines and arcs that meet tangent and turn one way only has an
// exact offset. An arc whose radius the distance uses up retires: its two neighbours
// meet in one point, and the arc comes back under its id when there is room again.

///|
const MAX_TOPOLOGIES : Int32 = 128

///|
const MAX_ROLES : Int32 = 512

///|
const MAX_TOTAL_ROLES : Int32 = 20_000

///|
const MAX_TOPOLOGY_WORK : Int32 = 262_144

///|
#derive(Eq, Debug)
pub(all) enum OffsetRoleKind {
  Line
  Arc
}

///|
/// The flags a retired curve had, for when it comes back.
#derive(Eq, Debug)
pub(all) struct OffsetRoleFlags {
  construction : Bool
  centerline : Bool
  reversed : Bool
  fixed : Bool
  infinite : Bool
}

///|
fn OffsetRoleFlags::none() -> OffsetRoleFlags {
  {
    construction: false,
    centerline: false,
    reversed: false,
    fixed: false,
    infinite: false,
  }
}

///|
fn OffsetRoleFlags::of(curve : Curve) -> OffsetRoleFlags {
  {
    construction: curve.construction,
    centerline: curve.centerline,
    reversed: curve.reversed,
    fixed: curve.fixed,
    infinite: curve.infinite,
  }
}

///|
/// The part a curve of the offset plays: one for each source, by ids.
#derive(Eq, Debug)
pub(all) struct OffsetRole {
  mut output : String
  kind : OffsetRoleKind
  /// The points it starts and ends at, the way the chain runs.
  mut start : String
  mut end : String
  /// It has no room now, and is no curve of the sketch.
  mut retired : Bool
  mut flags : OffsetRoleFlags
}

///|
#derive(Eq, Debug)
pub(all) struct OffsetTopology {
  version : Int32
  mut id : String
  mut roles : Array[OffsetRole]
}

///|
/// What `add_convex_offset` made: the association's id and the curves'.
#derive(Eq, Debug)
pub(all) struct OffsetCreated {
  association : String
  curves : Array[String]
}

///|
pub fn OffsetTopology::copy(self : OffsetTopology) -> OffsetTopology {
  { ..self, roles: self.roles.map(r => { ..r, }), }
}

///|
/// Whether the association keeps `id` for itself or for one of its curves.
fn OffsetTopology::reserves(self : OffsetTopology, id : String) -> Bool {
  self.id == id || self.roles.any(r => r.output == id)
}

///|
priv struct ConvexArc {
  centre : @values.Vec2
  radius : Double
  start : Double
  sweep : Double
  centre_index : Int32
}

///|
priv struct ConvexSource {
  a : @values.Vec2
  b : @values.Vec2
  arc : ConvexArc?
}

///|
priv struct ConvexBoundary {
  source : Array[ConvexSource]
  /// 1 anticlockwise, -1 clockwise.
  orientation : Double
  pad : Double
}

///|
priv struct ConvexSpan {
  mut a : @values.Vec2
  mut b : @values.Vec2
  arc : ConvexArc?
  retired : Bool
}

///|
/// The value, or the refusal `message`.
fn[T] or_invalid(x : T?, message : String) -> T raise SketchError {
  match x {
    Some(x) => x
    None => raise Invalid(message)
  }
}

///|
fn from_angle(a : Double) -> @values.Vec2 {
  let (sin, cos) = @det.sin_cos(a)
  @values.vec2(cos, sin)
}

///|
fn ConvexSource::tangent(
  self : ConvexSource,
  end : Bool,
  orientation : Double,
) -> @values.Vec2? {
  match self.arc {
    Some(arc) =>
      ((if end { self.b } else { self.a }) - arc.centre)
      .normalized()
      .map(r => r.perp().scale(orientation))
    None => (self.b - self.a).normalized()
  }
}

///|
fn ConvexArc::has_angle(self : ConvexArc, angle : Double) -> Bool {
  rem_euclid(angle - self.start, @values.TAU) <= self.sweep + 1.0e-12
}

///|
/// The most `v` reaches along a direction of the arc.
fn ConvexArc::max_dot(self : ConvexArc, v : @values.Vec2) -> Double {
  let value = fmax(
    v.dot(from_angle(self.start)),
    v.dot(from_angle(self.start + self.sweep)),
  )
  if self.has_angle(v.angle()) {
    fmax(value, v.len())
  } else {
    value
  }
}

///|
/// The furthest `output` lies from the centre of `source` along a normal of it.
fn ConvexArc::against(output : ConvexArc, source : ConvexArc) -> Double {
  let delta = output.centre - source.centre
  let candidates = [source.start, source.start + source.sweep]
  for theta in [output.start, output.start + output.sweep, delta.angle()] {
    if source.has_angle(theta) {
      candidates.push(theta)
    }
  }
  for phi in [output.start, output.start + output.sweep] {
    let theta = (delta + from_angle(phi).scale(output.radius)).angle()
    if source.has_angle(theta) {
      candidates.push(theta)
    }
  }
  let mut most = @double.neg_infinity
  for theta in candidates {
    let n = from_angle(theta)
    most = fmax(most, delta.dot(n) + output.radius * output.max_dot(n))
  }
  most
}

///|
/// The sources as one closed convex boundary without corners, or `None` when they are
/// not one.
fn Sketch::convex_boundary(
  self : Sketch,
  sources : Array[(String, Bool)],
) -> ConvexBoundary? raise SketchError {
  let n = sources.length()
  if n < 3 || n > MAX_ROLES {
    return None
  }
  let seen : Map[String, Unit] = Map([])
  let source : Array[ConvexSource] = []
  for entry in sources {
    let (id, forward) = entry
    if seen.contains(id) {
      raise Invalid("duplicate convex offset source")
    }
    seen[id] = ()
    let (_, curve) = or_invalid(self.curve_by_id(id), "offset source vanished")
    let get = (i : Int32) => {
      or_invalid(self.point(i), "offset source point vanished")
    }
    let piece : ConvexSource = match curve.kind {
      Line(a~, b~) => {
        let (a, b) = (get(a), get(b))
        if forward {
          { a, b, arc: None, }
        } else {
          { a: b, b: a, arc: None, }
        }
      }
      Arc(c~, a~, b~) => {
        let (centre, a, b) = (get(c), get(a), get(b))
        let radius = centre.dist(a)
        let start = (a - centre).angle()
        let sweep = rem_euclid((b - centre).angle() - start, @values.TAU)
        if !@values.is_finite(radius) ||
          radius <= 1.0e-9 ||
          sweep <= 1.0e-9 ||
          (centre.dist(b) - radius).abs() > 1.0e-6 {
          return None
        }
        let arc : ConvexArc? = Some({
          centre,
          radius,
          start,
          sweep,
          centre_index: c,
        })
        if forward {
          { a, b, arc, }
        } else {
          { a: b, b: a, arc, }
        }
      }
      _ => return None
    }
    if !piece.a.is_finite() ||
      !piece.b.is_finite() ||
      piece.a.dist(piece.b) <= 1.0e-9 {
      return None
    }
    source.push(piece)
  }
  let origin = source[0].a
  let mut scale = 1.0
  for p in source {
    scale = fmax(fmax(scale, p.a.dist(origin)), p.b.dist(origin))
  }
  let pad = 1.0e-7 + 256.0 * EPSILON * scale
  if !@values.is_finite(pad) || pad >= 0.002 {
    raise Invalid("convex offset coordinate precision exceeds certificate")
  }
  let mut area = 0.0
  for i, piece in source {
    if piece.b.dist(source[(i + 1) % n].a) > pad {
      return None
    }
    area += match piece.arc {
      Some(arc) => {
        let forward = sources[i].1
        @profile.Seg2Geom::area_term(
          @values.Seg2::Arc(
            center=arc.centre - origin,
            radius=arc.radius,
            start=if forward { arc.start } else { arc.start + arc.sweep },
            sweep=if forward { arc.sweep } else { -arc.sweep },
          ),
        )
      }
      None => (piece.a - origin).cross(piece.b - origin) * 0.5
    }
  }
  if !@values.is_finite(area) || area.abs() <= pad * scale {
    return None
  }
  let orientation = if area > 0.0 { 1.0 } else { -1.0 }
  let mut turn = 0.0
  let mut lines = 0
  for i, piece in source {
    if piece.arc is Some(arc) {
      // Every arc turns the way the boundary does.
      if (orientation > 0.0) != sources[i].1 {
        return None
      }
      turn += arc.sweep
    } else {
      lines += 1
    }
    let end = or_invalid(
      piece.tangent(true, orientation),
      "singular offset tangent",
    )
    let next = or_invalid(
      source[(i + 1) % n].tangent(false, orientation),
      "singular offset tangent",
    )
    if end.dot(next) < 1.0 - 1.0e-8 || end.cross(next).abs() > 1.0e-6 {
      return None
    }
  }
  // A regular closed boundary without corners, whose curvature keeps its sign and that
  // turns exactly once, is a simple convex boundary. Loops and sharp sources are not.
  if lines < 3 || (turn - @values.TAU).abs() > 1.0e-6 {
    return None
  }
  Some({ source, orientation, pad, })
}

///|
/// Whether `add_convex_offset` can offset the sources.
pub fn Sketch::convex_offset_supported(
  self : Sketch,
  sources : Array[(String, Bool)],
) -> Bool raise SketchError {
  self.convex_boundary(sources) is Some(_)
}

///|
/// The sources' copies at the distance, with the ends they have before they are cut.
fn ConvexBoundary::copies(
  self : ConvexBoundary,
  distance : Double,
) -> Array[ConvexSpan] raise SketchError {
  let inset = distance * self.orientation
  let spans : Array[ConvexSpan] = []
  for piece in self.source {
    spans.push(
      match piece.arc {
        Some(arc) => {
          let arc = { ..arc, radius: arc.radius - inset, }
          if arc.radius <= 1.0e-9 {
            { a: piece.a, b: piece.b, arc: Some(arc), retired: true, }
          } else {
            let at = (p : @values.Vec2) => {
              let out = or_invalid(
                (p - arc.centre).normalized(),
                "singular offset arc",
              )
              arc.centre + out.scale(arc.radius)
            }
            { a: at(piece.a), b: at(piece.b), arc: Some(arc), retired: false, }
          }
        }
        None => {
          let shift = or_invalid(
              (piece.b - piece.a).normalized(),
              "singular offset line",
            )
            .perp()
            .scale(distance)
          { a: piece.a + shift, b: piece.b + shift, arc: None, retired: false, }
        }
      },
    )
  }
  spans
}

///|
/// Where the active span `i` meets the next active one `j`. The arc that retired
/// between them, if one did, is put there.
fn ConvexBoundary::junction(
  self : ConvexBoundary,
  spans : Array[ConvexSpan],
  i : Int32,
  j : Int32,
) -> @values.Vec2 raise SketchError {
  let n = spans.length()
  let (a, b) = (spans[i], spans[j])
  let next = (i + 1) % n
  if next == j {
    if a.b.dist(b.a) > self.pad {
      raise Invalid("offset tangent junction no longer meets")
    }
    return a.b
  }
  let retired = spans[next]
  if (next + 1) % n != j ||
    !retired.retired ||
    a.arc is Some(_) ||
    b.arc is Some(_) ||
    !(retired.arc is Some(x) && !(x.sweep >= PI - 1.0e-8)) {
    raise Invalid(
      "offset arc extinction requires two adjacent straight supports",
    )
  }
  let (u, v) = (a.b - a.a, b.b - b.a)
  let cross = u.cross(v)
  if cross.abs() <= 1.0e-10 * u.len() * v.len() {
    raise Invalid("ambiguous offset extinction junction")
  }
  let q = a.a + u.scale((b.a - a.a).cross(v) / cross)
  if !q.is_finite() || q.x.abs() >= 1.0e9 || q.y.abs() >= 1.0e9 {
    raise Invalid("unbounded offset extinction junction")
  }
  retired.a = q
  retired.b = q
  q
}

///|
/// How far the span reaches past the support line or arc of a source, and how far it
/// may.
fn ConvexBoundary::support(
  self : ConvexBoundary,
  span : ConvexSpan,
  source : ConvexSource,
  inset : Double,
) -> (Double, Double) raise SketchError {
  match source.arc {
    Some(arc) => {
      let maximum = match span.arc {
        Some(output) => output.against(arc)
        None =>
          fmax(
            arc.max_dot(span.a - arc.centre),
            arc.max_dot(span.b - arc.centre),
          )
      }
      (maximum, arc.radius - inset)
    }
    None => {
      let normal = or_invalid(
          (source.b - source.a).normalized(),
          "singular source support",
        )
        .perp()
        .scale(-self.orientation)
      let maximum = match span.arc {
        Some(arc) =>
          (arc.centre - source.a).dot(normal) + arc.radius * arc.max_dot(normal)
        None =>
          fmax((span.a - source.a).dot(normal), (span.b - source.a).dot(normal))
      }
      (maximum, -inset)
    }
  }
}

///|
/// The offset of the boundary, a span for each source, proven to stay at its distance
/// from the whole of it.
fn ConvexBoundary::build(
  self : ConvexBoundary,
  distance : Double,
) -> Array[ConvexSpan] raise SketchError {
  if !@values.is_finite(distance) ||
    distance.abs() <= 1.0e-9 ||
    distance.abs() >= 1.0e9 {
    raise Invalid("invalid convex offset distance")
  }
  let spans = self.copies(distance)
  let active = []
  for i, s in spans {
    if !s.retired {
      active.push(i)
    }
  }
  if active.length() < 3 {
    raise Invalid("the convex offset region disappears")
  }
  for position, i in active {
    let j = active[(position + 1) % active.length()]
    let joint = self.junction(spans, i, j)
    spans[i].b = joint
    spans[j].a = joint
  }
  let inset = distance * self.orientation
  let mut work = 0
  for index, span in spans {
    if span.retired {
      continue
    }
    if span.a.dist(span.b) <= self.pad {
      raise Invalid("the convex offset region disappears")
    }
    if span.arc is None {
      let source = self.source[index]
      if (span.b - span.a).dot(source.b - source.a) <=
        self.pad * source.a.dist(source.b) {
        raise Invalid("offset line is overrun by its neighbours")
      }
    }
    for source in self.source {
      work += 1
      if work > MAX_TOPOLOGY_WORK {
        raise Invalid("convex offset certificate work limit")
      }
      let (maximum, limit) = self.support(span, source, inset)
      if !@values.is_finite(maximum) || maximum > limit + self.pad {
        raise Invalid(
          "convex offset fails whole-boundary normal support certificate",
        )
      }
    }
  }
  spans
}

///|
/// The curve a span is, between two points of the sketch.
fn ConvexSpan::curve_kind(
  self : ConvexSpan,
  forward : Bool,
  a : Int32,
  b : Int32,
) -> CurveKind {
  match self.arc {
    Some(arc) =>
      if forward {
        Arc(c=arc.centre_index, a~, b~)
      } else {
        Arc(c=arc.centre_index, a=b, b=a)
      }
    None => Line(a~, b~)
  }
}

///|
/// Offset a closed convex boundary of lines and arcs without corners: `sources` in
/// order, each with whether the chain runs along it forwards, `distance` to the left
/// (negative: to the right).
pub fn Sketch::add_convex_offset(
  self : Sketch,
  sources : Array[(String, Bool)],
  distance : Double,
) -> OffsetCreated raise SketchError {
  let candidate = self.copy()
  let boundary = or_invalid(
    candidate.convex_boundary(sources),
    "offset source is not a closed convex G1 analytic boundary",
  )
  let spans = boundary.build(distance)
  if candidate.topology_count() >= MAX_TOPOLOGIES {
    raise TooLarge
  }
  let association = candidate.next_id("o")
  // One node for each joint of the sources. A retired arc keeps both of its own, each
  // still used by the line beside it.
  let nodes = []
  for span in spans {
    let point = candidate.add_point(span.a)
    candidate.points[point].fixed = true
    nodes.push(point)
  }
  let roles : Array[OffsetRole] = []
  let outputs = []
  for i, span in spans {
    let (a, b) = (nodes[i], nodes[(i + 1) % nodes.length()])
    let (kind, prefix) : (OffsetRoleKind, String) = if span.arc is Some(_) {
      (Arc, "a")
    } else {
      (Line, "l")
    }
    let output = candidate.next_id(prefix)
    if !span.retired {
      candidate.push_offset_curve(
        output,
        span.curve_kind(sources[i].1, a, b),
        OffsetRoleFlags::none(),
      )
      outputs.push(output)
    }
    roles.push({
      output,
      kind,
      start: candidate.points[a].id,
      end: candidate.points[b].id,
      retired: span.retired,
      flags: OffsetRoleFlags::none(),
    })
  }
  candidate.offsets.push({
    sources: sources.copy(),
    outputs: outputs.copy(),
    distance,
    closed: true,
    free_ends: false,
    topology: Some({ version: 1, id: association, roles, }),
  })
  candidate.validate_offset_topologies()
  self.become(candidate)
  { association, curves: outputs, }
}

///|
fn Sketch::topology_count(self : Sketch) -> Int32 {
  let mut n = 0
  for o in self.offsets {
    if o.topology is Some(_) {
      n += 1
    }
  }
  n
}

///|
fn Sketch::push_offset_curve(
  self : Sketch,
  id : String,
  kind : CurveKind,
  flags : OffsetRoleFlags,
) -> Unit {
  self.curves.push({
    ..Curve::of(id, kind),
    construction: flags.construction,
    reversed: flags.reversed,
    fixed: flags.fixed,
    infinite: flags.infinite,
    centerline: flags.centerline,
  })
}

///|
/// The roles of an offset made before it had any: one for each curve, as it is.
fn Sketch::legacy_topology(
  self : Sketch,
  record : OffsetChain,
  boundary : ConvexBoundary,
) -> OffsetTopology raise SketchError {
  if record.outputs.length() != record.sources.length() {
    raise Invalid("damaged legacy offset correspondence")
  }
  let roles : Array[OffsetRole] = []
  for i, output in record.outputs {
    let (_, curve) = or_invalid(
      self.curve_by_id(output),
      "missing legacy offset output",
    )
    let source = boundary.source[i]
    let (a, b, kind) : (Int32, Int32, OffsetRoleKind) = match
      (curve.kind, source.arc) {
      (Line(a~, b~), None) => (a, b, Line)
      (Arc(c~, a~, b~), Some(arc)) if arc.centre_index == c =>
        if record.sources[i].1 {
          (a, b, Arc)
        } else {
          (b, a, Arc)
        }
      _ => raise Invalid("legacy offset output changed role")
    }
    let node = (p : Int32) => {
      or_invalid(self.points.get(p), "missing legacy offset node").id
    }
    roles.push({
      output,
      kind,
      start: node(a),
      end: node(b),
      retired: false,
      flags: OffsetRoleFlags::of(curve),
    })
  }
  { version: 1, id: self.next_id("o"), roles, }
}

///|
/// Take out the curves of arcs that have no room any more. Nothing may refer to them.
fn Sketch::retire_offset_arcs(
  self : Sketch,
  topology : OffsetTopology,
  spans : Array[ConvexSpan],
) -> Unit raise SketchError {
  let retiring : Map[String, Unit] = Map([])
  for i, role in topology.roles {
    if spans[i].retired && !role.retired {
      let (_, curve) = or_invalid(
        self.curve_by_id(role.output),
        "missing retiring curve",
      )
      role.flags = OffsetRoleFlags::of(curve)
      retiring[role.output] = ()
    }
  }
  if retiring.is_empty() {
    return
  }
  let dead = i => retiring.contains(self.curves[i].id)
  let map = renumber(self.curves.length(), dead)
  let kinds = self.constraints.map(c => {
    c.kind.remap(p => Some(p), i => new_number(map, i))
  })
  if kinds.any(k => k is None) {
    raise Invalid("an extinguished offset arc is referenced by a constraint")
  }
  if self.offsets.any(r => r.sources.any(s => retiring.contains(s.0))) ||
    self.freeform_offsets.any(r => retiring.contains(r.source)) {
    raise Invalid(
      "an extinguished offset arc is retained by a dependent association",
    )
  }
  self.curves = self.curves.filter(c => !retiring.contains(c.id))
  for i, kind in kinds {
    if kind is Some(kind) {
      self.constraints[i].kind = kind
    }
  }
}

///|
/// Place offset `index` when its sources are a closed convex boundary without corners;
/// false when they are not and it never was one.
fn Sketch::refresh_convex_offset(
  self : Sketch,
  index : Int32,
) -> Bool raise SketchError {
  let record = or_invalid(self.offsets.get(index), "missing offset association")
  if !record.closed {
    return false
  }
  guard self.convex_boundary(record.sources) is Some(boundary) else {
    if record.topology is Some(_) {
      raise Invalid("topology-aware offset source is no longer convex G1")
    }
    return false
  }
  let spans = boundary.build(record.distance)
  let topology = match record.topology {
    Some(t) => t.copy()
    None => self.legacy_topology(record, boundary)
  }
  if topology.roles.length() != spans.length() {
    raise Invalid("damaged convex offset role count")
  }
  self.retire_offset_arcs(topology, spans)
  let outputs = []
  for i, role in topology.roles {
    let span = spans[i]
    let end = (id : String) => {
      or_invalid(self.point_index(id), "missing reserved offset endpoint")
    }
    let (a, b) = (end(role.start), end(role.end))
    for place in [(a, span.a), (b, span.b)] {
      let p = self.points[place.0]
      p.pos = place.1
      p.fixed = true
    }
    if !span.retired {
      let kind = span.curve_kind(record.sources[i].1, a, b)
      if self.curve_by_id(role.output) is Some((_, curve)) {
        curve.kind = kind
      } else {
        if !role.retired {
          raise Invalid("active offset output vanished")
        }
        if self.points.any(p => p.id == role.output) ||
          self.constraints.any(c => c.id == role.output) ||
          self.links.any(l => l.id == role.output) ||
          self.wires.any(w => w.id == role.output) {
          raise Invalid("retired offset identity was stolen")
        }
        self.push_offset_curve(role.output, kind, role.flags)
      }
      outputs.push(role.output)
    }
    role.retired = span.retired
  }
  record.outputs = outputs
  record.topology = Some(topology)
  self.validate_offset_topologies()
  true
}

///|
/// The curves of the association `id`.
pub fn Sketch::offset_boundary(
  self : Sketch,
  id : String,
) -> Array[String] raise SketchError {
  match self.offsets.filter(r => r.topology is Some(t) && t.id == id) {
    [record] => record.outputs.copy()
    [] => raise Invalid("unknown offset boundary association")
    _ => raise Invalid("ambiguous offset boundary association")
  }
}

///|
fn Sketch::match_offset_boundary(
  self : Sketch,
  ids : Array[String],
  reserved : Bool,
) -> String? raise SketchError {
  let requested : Map[String, Unit] = Map([])
  ids.each(id => requested[id] = ())
  if ids.is_empty() || requested.length() != ids.length() {
    raise Invalid("duplicate or empty offset boundary selection")
  }
  let mut found = None
  for record in self.offsets {
    guard record.topology is Some(topology) else { continue }
    let expected : Map[String, Unit] = Map([])
    if reserved {
      topology.roles.each(r => expected[r.output] = ())
    } else {
      record.outputs.each(id => expected[id] = ())
    }
    if expected.length() == requested.length() &&
      ids.all(id => expected.contains(id)) {
      if found is Some(_) {
        raise Invalid("ambiguous offset boundary selection")
      }
      found = Some(topology.id)
    }
  }
  found
}

///|
/// The association whose curves are exactly `ids`.
pub fn Sketch::offset_boundary_for_curves(
  self : Sketch,
  ids : Array[String],
) -> String? raise SketchError {
  self.match_offset_boundary(ids, false)
}

///|
/// The association whose curves, those retired among them, are exactly `ids`.
pub fn Sketch::offset_boundary_for_reserved_curves(
  self : Sketch,
  ids : Array[String],
) -> String? raise SketchError {
  self.match_offset_boundary(ids, true)
}

///|
/// End the association that `output` names, or is a curve or a source of: its curves
/// stay where they are as plain geometry, with centres of their own. The curves, or
/// `None` when there is no such association.
pub fn Sketch::break_offset_topology(
  self : Sketch,
  output : String,
) -> Array[String]? raise SketchError {
  guard self.offsets.search_by(r => {
      r.topology is Some(t) &&
      (t.reserves(output) || r.follows(output) || r.outputs.contains(output))
    })
    is Some(index) else {
    return None
  }
  let candidate = self.copy()
  candidate.refresh_offsets()
  let record = or_invalid(
    candidate.offsets.get(index),
    "missing offset association",
  )
  let owned = []
  let centres = []
  let released = candidate.curves.filter(c => record.outputs.contains(c.id))
  for c in released {
    match c.kind {
      Line(a~, b~) => {
        owned.push(a)
        owned.push(b)
      }
      Arc(c~, a~, b~) => {
        owned.push(a)
        owned.push(b)
        centres.push(c)
      }
      _ => ()
    }
  }
  // Arcs share their centres with their sources: each gets one of its own, so that
  // they stay where they are when the source moves.
  centres.sort()
  centres.dedup()
  let detached : Map[Int32, Int32] = Map([])
  for centre in centres {
    let position = or_invalid(
      candidate.point(centre),
      "missing offset arc centre",
    )
    detached[centre] = candidate.add_point(position)
  }
  for curve in released {
    if curve.kind is Arc(c~, a~, b~) && detached.get(c) is Some(c) {
      curve.kind = Arc(c~, a~, b~)
    }
  }
  candidate.offsets.remove(index) |> ignore
  candidate.constraints.retain(c => {
    !(c.kind is OffsetDistance(output~, ..) && record.owns_output(output))
  })
  for point in owned {
    if point > 0 &&
      point < candidate.points.length() &&
      candidate.curves.all(c => {
        !c.kind.uses(point) || record.outputs.contains(c.id)
      }) {
      candidate.points[point].fixed = false
    }
  }
  self.become(candidate)
  Some(record.outputs)
}

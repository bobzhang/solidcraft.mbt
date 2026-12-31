// The paths of sweeps, pipes and lofts: chains of sketch curves, 3D curves and the edges of a
// body. Ported from `path_entry`, `ReadFrames`, `path_with_frame`, `path_curves`, `wire_piece`,
// `path_points`, `path_segments_at` and `edge_path_segments` of `crates/doc/src/eval.rs`, and
// `path_segs` and `point_path_points` of `crates/kernel-solidcore/src/point_path.rs`; the
// geometry is `loft`'s and `dress`'s.

///|
/// A curve of a path: its sketch as the feature sees it, and its id.
priv struct PathCurve {
  ss : Solved
  id : String
  /// Its 3D curve, and how that is moved to where the feature sees it.
  wire : (@sketch.WireRecord, Placement)?
}

///|
/// A path to follow.
priv enum Route {
  /// Along the curves of sketches, on their planes.
  Drawn(Array[@dress.PathPiece])
  /// Along curves in space.
  Spatial(Array[@geom.PathSpan])
}

///|
/// Which components' places a feature reads curves through.
priv enum Seen {
  /// Where they are now.
  Live
  /// Where they were when it was made, when these are all under one ancestor with it.
  AsMade(Array[UInt64])
}

///|
fn Document::owner_of(self : Document, sketch : UInt64) -> UInt64 {
  match self.feature(sketch) {
    Some(from) => from.component
    None => 0
  }
}

///|
/// How the component `owner` stands in `f`'s (`ReadFrames::relative`).
fn Document::read_placement(
  self : Document,
  f : Feature,
  owner : UInt64,
  seen : Seen,
) -> Placement? raise Failure {
  if seen is AsMade(owners) && field(f.fields, "profile_frame") is Some(_) {
    let ancestor = self.common_ancestor(f.component, owners.get(0).unwrap_or(0))
    if owners.all(o => self.common_ancestor(f.component, o) == ancestor) {
      return self.profile_placement(f, owner)
    }
  }
  self.live_placement(f, owner)
}

///|
/// The sketch `id` as `f` reads it.
fn Run::read_sketch(
  self : Run,
  f : Feature,
  id : UInt64,
  seen : Seen,
) -> (Solved, Placement) raise Failure {
  let own = self.sketch_for(f, id, own=true)
  match self.document.read_placement(f, self.document.owner_of(id), seen) {
    Some(placement) => (own.placed(placement), placement)
    None => (own, Placement::identity())
  }
}

///|
/// The curves `entries` name, each a sketch and an id.
fn Run::read_curves(
  self : Run,
  f : Feature,
  entries : Array[(UInt64, String)],
  seen : Seen,
) -> Array[PathCurve] raise Failure {
  let sketches : Map[UInt64, (Solved, Placement)] = Map([])
  let out = []
  for entry in entries {
    let (sketch, id) = entry
    let (ss, by) = match sketches.get(sketch) {
      Some(read) => read
      None => {
        let read = self.read_sketch(f, sketch, seen)
        sketches[sketch] = read
        read
      }
    }
    let wire = match ss.sketch.wires.search_by(w => w.id == id) {
      None => None
      Some(k) => {
        let wire = ss.sketch.wires[k]
        let in_world = wire.is_in_world() catch { e => raise wire_failure(e) }
        let by = if in_world {
          let here = self.document.component_transform(f.component)
          guard here.inverse() is Some(back) else {
            raise Invalid("path consumer frame is not invertible")
          }
          back
        } else {
          by
        }
        Some((wire, by))
      }
    }
    out.push({ ss, id, wire, })
  }
  out
}

///|
fn wire_failure(e : @sketch.SketchError) -> Failure {
  match e {
    Invalid(why) => Invalid(why)
    _ => Invalid("damaged design: a 3D curve can't be read")
  }
}

///|
/// The exact pieces of a drawn curve of a path.
fn PathCurve::drawn(
  self : PathCurve,
) -> (@values.Plane, Array[@values.Seg2]) raise Failure {
  path_curve(self.ss, self.id, round=true)
}

///|
/// One curve of a path in space.
priv struct PathPart {
  /// Its segments; none of a curve known only by its points.
  spans : Array[@geom.PathSpan]
  /// The points it is shown by.
  points : Array[@values.Vec3]
}

///|
fn PathCurve::part(self : PathCurve) -> PathPart raise Failure {
  guard self.wire is Some((wire, by)) else {
    let (plane, segs) = self.drawn()
    let spans = segs.map(s => @geom.PathSpan::of_sketch(plane, s))
    return { spans, points: @loft.rail_through(spans), }
  }
  let path = wire.path() catch { e => raise wire_failure(e) }
  let mut shown : Array[@values.Vec3]? = None
  let spans : Array[@geom.PathSpan] = match path {
    Arc(start~, center~, normal~, sweep~) =>
      [Arc(a=start, center~, axis=normal, angle=sweep)]
    Control(knots~, points~) => curve_spans(Spline(knots~, points~), (0.0, 1.0))
    Fit(spans~, points~) => {
      shown = Some(points)
      spans.map(s => {
        guard @geom.SpaceBezier::cubic(s.0, s.1, s.2, s.3) is Some(b) else {
          raise Failure::Invalid("the 3D sketch spline is not finite")
        }
        @geom.PathSpan::Bezier(b)
      })
    }
    Exact(pieces) => {
      let out = []
      for piece in pieces {
        let curve = @brep.Curve::from_json(piece.0) catch {
          e => raise Invalid("damaged design: a 3D curve: \{e}")
        }
        out.append(curve_spans(curve, piece.1))
      }
      out
    }
    Points(points) => {
      shown = Some(points)
      []
    }
  }
  if by.is_identity() {
    return {
      spans,
      points: match shown {
        Some(points) => points
        None => @loft.rail_through(spans)
      },
    }
  }
  let spans = spans.map(s => {
    guard s.mapped(p => by.point(p), v => by.vector(v)) is Some(s) else {
      raise Failure::NotCovered("a path along a curve moved like this")
    }
    s
  })
  {
    spans,
    points: match shown {
      Some(points) => points.map(p => by.point(p))
      None => @loft.rail_through(spans)
    },
  }
}

///|
/// The curve as segments in space; one known by its points as the lines between them.
fn PathCurve::spans(self : PathCurve) -> Array[@geom.PathSpan] raise Failure {
  spans_of([self.part()])
}

///|
fn curve_spans(
  c : @brep.Curve,
  interval : (Double, Double),
) -> Array[@geom.PathSpan] raise Failure {
  @loft.curve_path(c, interval) catch {
    e => raise loft_failure(e, "a path:")
  }
}

///|
fn PathPart::reversed(self : PathPart) -> PathPart {
  { spans: self.spans.rev().map(s => s.reversed()), points: self.points.rev(), }
}

///|
/// The curves end to end from the end nearest `start`, when one of them is a 3D curve; `None`
/// when they are all drawn on planes.
fn spatial_parts(
  curves : Array[PathCurve],
  start : @values.Vec3,
) -> Array[PathPart]? raise Failure {
  if !curves.any(c => c.wire is Some(_)) {
    return None
  }
  let parts = curves.map(c => c.part())
  let ends = parts.map(p => {
    guard p.points.get(0) is Some(a) && p.points.last() is Some(b) else {
      raise Failure::Invalid("a curve of the path has no points")
    }
    (a, b)
  })
  let order = @loft.chain_order(ends, start) catch {
    Invalid(why) => raise Invalid(why)
    e => raise loft_failure(e, "a path:")
  }
  Some(
    order.map(step => {
      if step.1 {
        parts[step.0].reversed()
      } else {
        parts[step.0]
      }
    }),
  )
}

///|
/// The parts as segments: a curve known by its points as the lines between them, from where the
/// part before it ended.
fn spans_of(parts : Array[PathPart]) -> Array[@geom.PathSpan] raise Failure {
  let out : Array[@geom.PathSpan] = []
  for part in parts {
    if !part.spans.is_empty() {
      out.append(part.spans)
      continue
    }
    let points = part.points.copy()
    if !points.all(p => p.is_finite()) {
      raise Invalid("the sweep path has a bad point")
    }
    if out.last() is Some(before) && !points.is_empty() {
      points[0] = before.end()
    }
    for i in 1..<points.length() {
      let (a, b) = (points[i - 1], points[i])
      if (b - a).len() > 1.0e-9 {
        out.push(Line(a~, b~))
      }
    }
  }
  out
}

///|
/// The parts as one line of points.
fn shown_points_of(parts : Array[PathPart]) -> Array[@values.Vec3] {
  let out = []
  for part in parts {
    out.append(
      if out.is_empty() {
        part.points
      } else {
        part.points[1:].to_owned()
      },
    )
  }
  out
}

///|
/// Curves drawn on planes end to end from the end nearest `start`.
fn drawn_chain(
  curves : Array[PathCurve],
  start : @values.Vec3,
  doing : String,
) -> Array[@dress.PathPiece] raise Failure {
  let drawn = curves.map(c => c.drawn())
  @dress.chain_path(drawn, start) catch {
    e => raise dress_failure(e, doing)
  }
}

///|
/// The path along `curves` from the end nearest `start`; a closed one begins where the plane
/// `profile` crosses it there.
fn route_of(
  curves : Array[PathCurve],
  start : @values.Vec3,
  doing : String,
  profile? : @values.Plane,
) -> Route raise Failure {
  if spatial_parts(curves, start) is Some(parts) {
    return Spatial(spans_of(parts))
  }
  let path = drawn_chain(curves, start, doing)
  Drawn(
    match profile {
      Some(profile) => @loft.begun_at_profile(path, profile, start)
      None => path
    },
  )
}

///|
/// The path along the picked edges of the body `name`.
fn Run::edge_route(
  self : Run,
  f : Feature,
  name : String,
  start : @values.Vec3,
  profile? : @values.Plane,
) -> Route raise Failure {
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  if !body.not_final.is_empty() || body.name_note is Some(_) {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  if self.document.root.get("body_offsets") is Some(Object(offsets)) &&
    offsets.get(name) is Some(_) {
    raise NotCovered("a path along a body moved in its component")
  }
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("a path along the edges of a mesh")
  }
  guard points_in(f.fields.get("path_edges")) is Some(picks) else {
    raise Invalid("damaged design: `path_edges` is not a list of points")
  }
  if picks.is_empty() {
    raise Invalid("the path needs at least one edge")
  }
  let by = self.seen_from(f, body)
  self.say_of_ends_at(brep, picks.map(p => into_body(by, p)))
  let brep = if by.is_identity() { brep } else { moved_brep(brep, by) }
  Spatial(
    @loft.edge_path(brep, picks, start, profile?) catch {
      Invalid(why) if why.has_prefix("no edge near") ||
        why.has_prefix("the picked edges") ||
        why.has_prefix("pick 1 to") =>
        raise Invalid("the path's edges: invalid input: \{why}")
      Invalid(why) if why.has_prefix("the path's edges have") =>
        raise Invalid(why)
      Invalid(why) => raise Invalid("the path's edge: invalid input: \{why}")
      e => raise loft_failure(e, "a path along edges:")
    },
  )
}

///|
/// Tells a path from any other.
fn Route::key(self : Route) -> String {
  match self {
    Drawn(path) =>
      path.map(p => "\{plane_key(p.plane)}|\{seg_key(p.seg)}").join("|")
    Spatial(path) => path.map(span_key).join("|")
  }
}

///|
fn span_key(s : @geom.PathSpan) -> String {
  match s {
    Line(a~, b~) => "L\{vec_key(a)},\{vec_key(b)}"
    Arc(a~, center~, axis~, angle~) =>
      "A\{vec_key(a)},\{vec_key(center)},\{vec_key(axis)},\{bits(angle)}"
    Curve(plane~, seg~) => "C\{plane_key(plane)}|\{seg_key(seg)}"
    Bezier(b) => {
      let points = b
        .ctrl()
        .map(h => "\{bits(h.x)},\{bits(h.y)},\{bits(h.z)},\{bits(h.w)}")
      "B\{points.join(";")}"
    }
  }
}

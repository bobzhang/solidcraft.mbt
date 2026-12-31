// The curves of a pipe or a profile, read from a sketch or from the edges of a body.
// Ported from `crates/doc/src/forms/pipe.rs` and `wire_path` of `crates/doc/src/eval.rs`.

///|
/// How far a chord of a profile lies from its curve at most: a quarter of 0.001 mm, as the cage is
/// fitted through points on the chords.
const SAMPLE_TOLERANCE : Double = 0.001 / 4.0

///|
/// The curves of a sketch a Form is made from when none are named: all that aren't construction, and
/// its 3D curves.
pub fn sketch_source(
  sketch : @sketch.Sketch,
  id : UInt64,
  curves : Array[String],
) -> @forms.PipeSource raise @forms.FormError {
  let curves = if curves.is_empty() {
    let all = []
    for curve in sketch.curves {
      if !curve.construction {
        all.push(curve.id)
      }
    }
    for wire in sketch.wires {
      if shown(wire).length() > 1 {
        all.push(wire.id)
      }
    }
    all
  } else {
    curves
  }
  let source : @forms.PipeSource = Sketch(sketch=id, curves~)
  source.validate()
  source
}

///|
/// How the curves of a sketch are named among those of a Form.
fn curve_key(id : UInt64, curve : String) -> String {
  "s\{id}:\{curve}"
}

///|
fn shown(
  wire : @sketch.WireRecord,
) -> Array[@values.Vec3] raise @forms.FormError {
  wire.shown_points() catch {
    e => refuse_wire(e)
  }
}

///|
fn[T] refuse_wire(e : @sketch.SketchError) -> T raise @forms.FormError {
  refuse_source(
    match e {
      Invalid(why) => why
      _ => "damaged design: a 3D curve can't be read"
    },
  )
}

///|
fn[T] refuse_source(why : String) -> T raise @forms.FormError {
  raise FormError(why)
}

///|
/// The curves of a solved sketch on `plane` as the path of a pipe, by the points they are shown with.
/// `id` is the sketch's.
pub fn sketch_path(
  sketch : @sketch.Sketch,
  plane : @values.Plane,
  id : UInt64,
  curves : Array[String],
) -> Network raise @forms.FormError {
  let edges = []
  let mut used = 0
  for name in curves {
    let points = match sketch.curve_index(name) {
      Some(i) => shown_curve(sketch, i).map(p => plane.to_world(p))
      None =>
        match sketch.wires.iter().find_first(wire => wire.id == name) {
          Some(wire) => shown(wire)
          None => refuse_source("pipe source curve `\{name}` is missing")
        }
    }
    used += points.length()
    if used > MAX_SOURCE_POINTS {
      refuse_source("pipe path sampling budget exceeded")
    }
    edges.push({ key: curve_key(id, name), points, })
  }
  Network::new(edges)
}

///|
/// The points a sketch curve is shown with.
fn shown_curve(sketch : @sketch.Sketch, i : Int32) -> Array[@values.Vec2] {
  if sketch.curves[i].kind.is_freeform() {
    return sketch.polyline(i)
  }
  let out = []
  for seg in sketch.exact_pieces(i) {
    for q in @geom.seg_polyline(seg, 1.0e-3) {
      if !(out.last() is Some(last) && q.dist(last) <= 1.0e-12) {
        out.push(q)
      }
    }
  }
  out
}

///|
/// A closed outline to extrude.
pub struct Profile {
  network : Network
  /// The smooth pieces of each curve.
  pieces : Map[String, Array[Piece]]
  /// How far the chords between the samples lie from the curves at most.
  tolerance : Double
}

///|
/// The cage of the profile extruded; see `Network::extruded`.
pub fn Profile::extruded(
  self : Profile,
  settings : @forms.ExtrudeSettings,
  toward? : @values.Vec3,
) -> @forms.Cage raise @forms.FormError {
  self.network.extruded(settings, self.pieces, self.tolerance, toward)
}

///|
/// The curves of a solved sketch on `plane` as a profile, by their exact forms. `id` is the sketch's.
pub fn sketch_profile(
  sketch : @sketch.Sketch,
  plane : @values.Plane,
  id : UInt64,
  curves : Array[String],
) -> Profile raise @forms.FormError {
  let read = Reading::new()
  for name in curves {
    let sampled = match sketch.curve_index(name) {
      Some(i) => {
        let segs = exact_curve(sketch, i)
        if segs.is_empty() {
          refuse_source(
            "Form Extrude has no exact form of the profile's curve `\{name}` to follow: draw it as a spline through points, or as a control point spline of at most degree 9 without weights",
          )
        }
        let ends = []
        for seg in segs {
          ends.push(plane.to_world(@geom.seg_point_at(seg, 0.0)))
          ends.push(plane.to_world(@geom.seg_point_at(seg, 1.0)))
        }
        if out_of_reach(ends) {
          too_far(name)
        }
        Sampled::on_plane(segs, plane, SAMPLE_TOLERANCE, read.room)
      }
      None =>
        match sketch.wires.iter().find_first(wire => wire.id == name) {
          Some(wire) =>
            match wire_spans(wire) {
              Some(spans) => along(name, spans, read.room)
              None => {
                let points = shown(wire)
                // Two points are the line between them.
                if points.length() > 2 {
                  refuse_source(
                    "Form Extrude has no exact form of the 3D sketch curve `\{name}`, which is known only as its points: draw the profile, or select the edges of a body",
                  )
                }
                Some(Sampled::polyline(points))
              }
            }
          None =>
            refuse_source(
              "the profile's curve `\{name}` is missing from its sketch",
            )
        }
    }
    read.take(curve_key(id, name), name, sampled)
  }
  read.profile()
}

///|
/// Named curves in space, such as the edges of a body, as a profile.
pub fn edge_profile(
  edges : Array[(String, Array[@geom.PathSpan])],
) -> Profile raise @forms.FormError {
  let read = Reading::new()
  for edge in edges {
    let (name, spans) = edge
    read.take(name, name, along(name, spans, read.room))
  }
  read.profile()
}

///|
/// The exact pieces of a curve; none when it has no such form.
fn exact_curve(sketch : @sketch.Sketch, i : Int32) -> Array[@values.Seg2] {
  let curve = sketch.curves[i]
  if curve.kind is Spline(control=true, degree~, ..) &&
    degree > @values.MAX_BEZIER_DEGREE {
    return []
  }
  if curve.kind is Ellipse(c~, m~, ..) &&
    !(sketch.point(c) is Some(c) &&
    sketch.point(m) is Some(m) &&
    c.dist(m) > 0.0) {
    return []
  }
  sketch.exact_pieces(i)
}

///|
/// A 3D curve as its exact segments end to end; `None` when it is known only as points.
fn wire_spans(
  wire : @sketch.WireRecord,
) -> Array[@geom.PathSpan]? raise @forms.FormError {
  let path = wire.path() catch { e => refuse_wire(e) }
  match path {
    Arc(start~, center~, normal~, sweep~) =>
      Some([Arc(a=start, center~, axis=normal, angle=sweep)])
    Control(knots~, points~) =>
      Some(curve_spans(Spline(knots~, points~), (0.0, 1.0)))
    Fit(spans~, ..) =>
      Some(
        spans.map(s => {
          guard @geom.SpaceBezier::cubic(s.0, s.1, s.2, s.3) is Some(b) else {
            refuse_source("the 3D sketch spline is not finite")
          }
          @geom.PathSpan::Bezier(b)
        }),
      )
    Exact(pieces) => {
      let out = []
      for piece in pieces {
        let curve = @brep.Curve::from_json(piece.0) catch {
          e => refuse_source("damaged design: a 3D curve: \{e}")
        }
        out.append(curve_spans(curve, piece.1))
      }
      Some(out)
    }
    Points(_) => None
  }
}

///|
fn curve_spans(
  curve : @brep.Curve,
  interval : (Double, Double),
) -> Array[@geom.PathSpan] raise @forms.FormError {
  @loft.curve_path(curve, interval) catch {
    e => refuse_source("the profile's curve can't be followed: \{e}")
  }
}

///|
/// A curve in space sampled into at most `room` points, when its spans end in reach.
fn along(
  name : String,
  spans : Array[@geom.PathSpan],
  room : Int32,
) -> Sampled? raise @forms.FormError {
  let ends = []
  for span in spans {
    ends.push(span.start())
    ends.push(span.end())
  }
  if out_of_reach(ends) {
    too_far(name)
  }
  Sampled::along(spans, SAMPLE_TOLERANCE, room)
}

///|
fn[T] too_far(name : String) -> T raise @forms.FormError {
  refuse_source(
    "the profile's curve `\{name}` lies further than 100000 mm from the origin, and Form Extrude takes curves within that",
  )
}

///|
/// The curves of a profile as they are read.
priv struct Reading {
  curves : Array[(String, Sampled)]
  /// How many points the curves read so far leave.
  mut room : Int32
}

///|
fn Reading::new() -> Reading {
  { curves: [], room: MAX_SOURCE_POINTS, }
}

///|
fn Reading::take(
  self : Reading,
  key : String,
  name : String,
  sampled : Sampled?,
) -> Unit raise @forms.FormError {
  guard sampled is Some(sampled) && sampled.points.length() <= self.room else {
    refuse_source(
      "the profile takes more than 32768 points to follow within 0.001 mm: use fewer or smaller curves",
    )
  }
  if out_of_reach(sampled.points) {
    too_far(name)
  }
  if sampled.is_short() {
    refuse_source("the profile's curve `\{name}` has no length")
  }
  self.room -= sampled.points.length()
  self.curves.push((key, sampled))
}

///|
fn Reading::profile(self : Reading) -> Profile raise @forms.FormError {
  // Two ends of a loop's curves meet in a point, and no more.
  let meeting = ends_meeting(self.curves.map(curve => curve.1))
  if meeting > 2 {
    refuse_source(
      "a Form Extrude profile is one closed loop, and \{meeting} ends of these curves meet in one point: select the curves of one outline",
    )
  }
  let pieces : Map[String, Array[Piece]] = Map([])
  let mut tolerance = 0.0
  for curve in self.curves {
    pieces[curve.0] = curve.1.pieces
    tolerance = @cmp.maximum(tolerance, curve.1.tolerance)
  }
  let network = Network::new(
    self.curves.map(curve => { key: curve.0, points: curve.1.points, }),
  ) catch {
    FormError(why) =>
      refuse_source("the profile's curves do not join into a path: \{why}")
  }
  { network, pieces, tolerance, }
}

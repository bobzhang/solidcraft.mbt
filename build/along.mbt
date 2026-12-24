// A point part of the way along an edge or a sketch curve, by its length. Ported from `along`,
// `resolve_path` and `path_at` of crates/doc/src/construct.rs for straight and round ones.

///|
/// A straight or round path.
priv enum Way {
  Straight(@values.Vec3, @values.Vec3)
  /// From the first direction towards the second, by an angle.
  Round(@values.Vec3, @values.Vec3, @values.Vec3, Double)
}

///|
fn Way::at(self : Way, t : Double) -> @values.Vec3 {
  match self {
    Straight(a, b) => a + (b - a).scale(t)
    Round(center, x, y, turn) =>
      center + (x.scale(@det.cos(turn * t)) + y.scale(@det.sin(turn * t)))
  }
}

///|
/// The point a construction point `along_path` stands at.
fn Run::point_along(
  self : Run,
  f : Feature,
  def : Map[String, Json],
) -> @values.Vec3 raise Failure {
  let t = self.value_of(def, "t", Unitless)
  let (kind, fields) = reference(def.get("path"))
  let (way, by) = match kind {
    "edge" => {
      let (_, _, edge, by) = self.picked_edge(f, fields)
      (edge_way(edge), by)
    }
    "sketch_curve" => (self.curve_way(f, fields), Placement::identity())
    _ => raise Invalid("pick an edge or sketch curve as the path")
  }
  if is_on(def, "chain") {
    raise NotCovered("a point along a chain of edges")
  }
  if !(t >= 0.0 && t <= 1.0) {
    raise Invalid(
      "t is \{shown(t)}: a point along a path is 0 (its start) to 1 (its end) of the way along it",
    )
  }
  by.point(way.at(t))
}

///|
fn edge_way(edge : @brep.Edge) -> Way raise Failure {
  let (t0, t1) = edge.interval
  let (a, b) = (curve_point(edge, t0), curve_point(edge, t1))
  match edge.curve {
    Line(..) => Straight(a, b)
    Circle(frame~, ..) => {
      let center = frame.origin
      let x = a - center
      let axis = frame.x_axis.cross(frame.y_axis)
      // Which way it runs about the axis.
      let near = curve_point(edge, t0 + (t1 - t0) * 1.0e-3) - center
      let axis = if x.cross(near).dot(axis) < 0.0 { -axis } else { axis }
      let y = axis.cross(x)
      let end = b - center
      let turn = if edge.vertices.0 == edge.vertices.1 {
        @values.TAU
      } else {
        let turn = @det.atan2(end.dot(y), end.dot(x))
        if turn <= 0.0 {
          turn + @values.TAU
        } else {
          turn
        }
      }
      Round(center, x, y, turn)
    }
    _ => raise NotCovered("a point along a curve that is no line or circle")
  }
}

///|
fn Run::curve_way(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
) -> Way raise Failure {
  let ss = self.sketch_for(f, whole(fields.get("sketch")).unwrap_or(0))
  let id = text_in(fields, "curve").unwrap_or("")
  guard ss.sketch.curve_index(id) is Some(i) else {
    if ss.sketch.has_drawn_wires() {
      raise NotCovered("a point along a 3D curve")
    }
    raise Unknown("curve `\{id}`")
  }
  let world = p => ss.plane.to_world(p)
  // A circle from its rightmost point.
  if ss.curve(id) is Some({ kind: Circle(c~, r~), .. }) &&
    ss.sketch.point(c) is Some(center) {
    let c = world(center)
    return Round(
      c,
      world({ x: center.x + r, y: center.y, }) - c,
      world({ x: center.x, y: center.y + r, }) - c,
      @values.TAU,
    )
  }
  match @sketch.line_or_arc_seg(ss.sketch, i) {
    Some(Line(a~, b~)) => Straight(world(a), world(b))
    Some(Arc(center~, radius~, start~, sweep~)) => {
      let c = world(center)
      let on = (a : Double) => {
        world({
          x: center.x + radius * @det.cos(a),
          y: center.y + radius * @det.sin(a),
        }) -
        c
      }
      let quarter = if sweep < 0.0 {
        -@values.TAU / 4.0
      } else {
        @values.TAU / 4.0
      }
      Round(c, on(start), on(start + quarter), sweep.abs())
    }
    _ => raise NotCovered("a point along a curve that is no line or circle")
  }
}

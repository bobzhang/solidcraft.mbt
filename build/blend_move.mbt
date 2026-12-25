// The definition of a rolled face moved with its body, as the kernel moves it: its supports, its
// leader and the centre of an exact round. Ported from `Rigid::blend` of
// `crates/kernel-solidcore/src/placement.rs`.

///|
/// What is refused of rolled faces.
fn unmoved() -> Failure {
  NotCovered("moving a body with blended faces")
}

///|
/// The definition moved. Seeds, offsets and the radius law are on the parameters and the normals
/// of what moves, so they stay. The offset of a face is refused, as its bound is to be proved
/// again.
fn Placement::blend(self : Placement, definition : Json) -> Json raise Failure {
  if !self.is_exact() {
    raise unmoved()
  }
  match definition {
    Object({ "procedural": Object(d), .. }) => { "procedural": self.rolled(d) }
    Object({ "exact_round": Object(d), .. }) => {
      guard d.get("inputs") is Some(Object(inputs)) &&
        spot(inputs.get("centre")) is Some(centre) else {
        raise unmoved()
      }
      let d = d.copy()
      d["supports"] = self.supports(d.get("supports"))
      if field(d, "leader") is Some(leader) {
        d["leader"] = self.leader(leader)
      }
      let inputs = inputs.copy()
      inputs["centre"] = spot_json(self.point(centre))
      d["inputs"] = Json::object(inputs)
      { "exact_round": Json::object(d) }
    }
    _ => raise unmoved()
  }
}

///|
/// A rolling ball's definition moved, its bound as it was.
fn Placement::rolled(
  self : Placement,
  d : Map[String, Json],
) -> Json raise Failure {
  guard d.get("leader") is Some(leader) else { raise unmoved() }
  let d = d.copy()
  d["supports"] = self.supports(d.get("supports"))
  d["leader"] = self.leader(leader)
  Json::object(d)
}

///|
fn Placement::supports(self : Placement, two : Json?) -> Json raise Failure {
  guard two is Some(Array([a, b])) else { raise unmoved() }
  Json::array([self.blend_support(a), self.blend_support(b)])
}

///|
fn Placement::blend_support(
  self : Placement,
  support : Json,
) -> Json raise Failure {
  match support {
    Object({ "Nurbs": Object(s), .. }) => {
      let s = s.copy()
      guard s.get("form") is Some(form) else { raise unmoved() }
      s["form"] = self.stored_net(form)
      // Without its axes a support is read from its form.
      let again = (name : String, f : (Map[String, Json]) -> Json?) => {
        if field(s, name) is Some(Object(from)) {
          match f(from) {
            Some(made) => s[name] = made
            None => s.remove(name)
          }
        }
      }
      again("revolution", r => self.support_axes(r, None))
      again("plane", p => {
        match p.get("uv_scale") {
          Some(Array([Number(u, ..), Number(v, ..)])) =>
            self.support_axes(p, Some((u, v)))
          _ => None
        }
      })
      { "Nurbs": Json::object(s) }
    }
    Object({ "Blend": Object({ "definition": Object(d), "net": net, .. }), .. }) => {
      let net = self.stored_net(net)
      let d = self.rolled(d)
      guard d is Object(fields) &&
        fields.get("bound") is Some(Number(bound, ..)) else {
        raise unmoved()
      }
      let fields = fields.copy()
      fields["bound"] = Json::number(bound + net_rounding(stored_points(net)))
      { "Blend": { "definition": Json::object(fields), "net": net } }
    }
    _ => raise unmoved()
  }
}

///|
/// What a support's form was built from, moved; `None` where its axes are no frame any more.
fn Placement::support_axes(
  self : Placement,
  from : Map[String, Json],
  uv_scale : (Double, Double)?,
) -> Json? {
  guard spot(from.get("origin")) is Some(origin) &&
    spot(from.get("x_axis")) is Some(x) &&
    spot(from.get("y_axis")) is Some(y) else {
    return None
  }
  let (x, y) = (self.vector(x), self.vector(y))
  let (x_axis, y_axis) = square_axes(x, y) catch { _ => return None }
  let out = from.copy()
  out["origin"] = spot_json(self.point(origin))
  out["x_axis"] = spot_json(x_axis)
  out["y_axis"] = spot_json(y_axis)
  if uv_scale is Some((u, v)) {
    let (u, v) = (u * x.dot(x).sqrt(), v * y.dot(y).sqrt())
    if !(@values.is_finite(u) && @values.is_finite(v) && u != 0.0 && v != 0.0) {
      return None
    }
    out["uv_scale"] = Json::array([Json::number(u), Json::number(v)])
  }
  Some(Json::object(out))
}

///|
/// The leader moved; a plane one is in some other frame.
fn Placement::leader(self : Placement, curve : Json) -> Json raise Failure {
  guard curve is Object({ "dim": Number(3.0, ..), "points_3d": True, .. }) else {
    raise unmoved()
  }
  self.stored_net(curve)
}

///|
/// A curve or a net with its control points moved, which are stored times their weights.
fn Placement::stored_net(self : Placement, net : Json) -> Json raise Failure {
  guard net is Object(fields) && fields.get("points") is Some(Array(points)) else {
    raise unmoved()
  }
  let weights = stored_weights(fields, points.length())
  let fields = fields.copy()
  fields["points"] = Json::array(
    points.mapi((i, p) => {
      guard spot(Some(p)) is Some(p) else { raise unmoved() }
      match weights {
        Some(w) => {
          let h = self.homogeneous({ x: p.x, y: p.y, z: p.z, w: w[i], })
          spot_json(@values.vec3(h.x, h.y, h.z))
        }
        None => spot_json(self.point(p))
      }
    }),
  )
  Json::object(fields)
}

///|
fn stored_weights(
  fields : Map[String, Json],
  count : Int32,
) -> Array[Double]? raise Failure {
  match field(fields, "weights") {
    None => None
    Some(Array(all)) if all.length() == count =>
      Some(
        all.map(w => {
          guard w is Number(w, ..) else { raise unmoved() }
          w
        }),
      )
    _ => raise unmoved()
  }
}

///|
/// The control points of a net with their weights.
fn stored_points(net : Json) -> Array[(@values.Vec3, Double)] raise Failure {
  guard net is Object(fields) && fields.get("points") is Some(Array(points)) else {
    raise unmoved()
  }
  let weights = stored_weights(fields, points.length())
  points.mapi((i, p) => {
    guard spot(Some(p)) is Some(p) else { raise unmoved() }
    let w = match weights {
      Some(weights) => weights[i]
      None => 1.0
    }
    (@values.vec3(p.x / w, p.y / w, p.z / w), w)
  })
}

///|
/// By how much moving a net may round it: six operations on each coordinate, divided by the least
/// weight.
fn net_rounding(points : Array[(@values.Vec3, Double)]) -> Double raise Failure {
  let mut size = 0.0
  let mut lo = @double.infinity
  let mut hi = 0.0
  for item in points {
    let (p, w) = item
    if !(w > 0.0 && @values.is_finite(w)) {
      raise unmoved()
    }
    size = fmax(size, p.dot(p).sqrt())
    lo = fmin(lo, w)
    hi = fmax(hi, w)
  }
  let nu = 6.0 * (2.220446049250313e-16 / 2.0)
  nu / (1.0 - nu) * (hi / lo) * size
}

///|
/// A moved definition whose bound takes in the rounding of the face's own net.
fn blend_widened(definition : Json, net : @brep.Surface?) -> Json raise Failure {
  guard definition is Object({ "procedural": Object(d), .. }) else {
    return definition
  }
  let points = match net {
    Some(Spline(points~, ..)) => points.flatten().map(p => (p, 1.0))
    Some(RationalSpline(homogeneous~, ..)) =>
      homogeneous
      .flatten()
      .map(h => (@values.vec3(h.x / h.w, h.y / h.w, h.z / h.w), h.w))
    _ => raise unmoved()
  }
  guard d.get("bound") is Some(Number(bound, ..)) else { raise unmoved() }
  let d = d.copy()
  d["bound"] = Json::number(bound + net_rounding(points))
  { "procedural": Json::object(d) }
}

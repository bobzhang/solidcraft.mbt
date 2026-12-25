// A finished body's record moved, scaled or reflected. Ported from
// `crates/kernel-solidcore/src/placement.rs` (`moved`, `mapped`, `reflected`),
// `rigid_plane_axes` of `solidcore/crates/solidcore-kernel/src/math.rs` and
// `Brep::canonical` of `solidcore/crates/cad-values/src/brep/part.rs`.

///|
/// How far a turn may be from orthonormal, and its determinant from 1.
const ORTHONORMAL : Double = 1.0e-9

///|
/// What kind of map a matrix is.
#derive(Eq)
priv enum MapKind {
  Rigid
  /// It scales or shears.
  Stretch
  Reflection
}

///|
/// What the map does to a record; `None` for one this package can't map.
fn Placement::map_kind(self : Placement) -> MapKind? {
  let m = self.columns
  if m.any(column => column.any(x => !@values.is_finite(x))) {
    return None
  }
  let mut orthonormal = m[0][3] == 0.0 &&
    m[1][3] == 0.0 &&
    m[2][3] == 0.0 &&
    m[3][3] == 1.0
  for i in 0..<3 {
    for j in 0..<3 {
      let want = if i == j { 1.0 } else { 0.0 }
      if (self.axis(i).dot(self.axis(j)) - want).abs() > ORTHONORMAL {
        orthonormal = false
      }
    }
  }
  let row = (r : Int32) => @values.vec3(m[0][r], m[1][r], m[2][r])
  let (a, b, c) = (row(0), row(1), row(2))
  let det = a.x * (b.y * c.z - b.z * c.y) -
    a.y * (b.x * c.z - b.z * c.x) +
    a.z * (b.x * c.y - b.y * c.x)
  if orthonormal && (det - 1.0).abs() <= ORTHONORMAL {
    Some(Rigid)
  } else if orthonormal && (det + 1.0).abs() <= ORTHONORMAL {
    Some(Reflection)
  } else if det > 0.0 {
    Some(Stretch)
  } else {
    None
  }
}

///|
/// `brep` where `by` takes it.
fn moved_brep(brep : @brep.Brep, by : Placement) -> @brep.Brep raise Failure {
  if by.columns.any(column => column.any(x => !@values.is_finite(x))) {
    raise Kernel("non-finite transform")
  }
  match by.map_kind() {
    Some(Rigid) => by.mapped(brep, Rigid)
    Some(kind) =>
      // The record itself where every piece keeps its kind; else a new one, as the kernel's
      // own transform makes it (`transformed` of `crates/kernel-solidcore/src/ops.rs`).
      try {
        let made = by.mapped(brep, kind)
        match kind {
          Reflection => canonical(made)
          Stretch => unit_planes(made)
          Rigid => made
        }
      } catch {
        NotCovered(_) => by.remade(brep)
        e => raise e
      }
    None => raise NotCovered("mirroring and scaling at once")
  }
}

///|
/// The body made anew where `self` puts it, its faces in their order.
fn Placement::remade(
  self : Placement,
  brep : @brep.Brep,
) -> @brep.Brep raise Failure {
  let row = (c : Int32) => {
    let column = self.columns[c]
    ({ x: column[0], y: column[1], z: column[2], w: column[3], } : @geom.Row4)
  }
  let made = @primitives.transform(
    {
      brep,
      origins: Array::makei(brep.faces.length(), i => {
        @primitives.FaceOrigin::Named(i.to_string())
      }),
    },
    { x: row(0), y: row(1), z: row(2), t: row(3), },
  ) catch {
    Unsupported(_) | Failed(_) =>
      raise NotCovered("mirroring or scaling a body with curved faces")
    e => raise primitive_failure(e)
  }
  for i, origin in made.origins {
    if !(origin is Named(k) && k == i.to_string()) {
      raise NotCovered("mirroring a body whose faces change places")
    }
  }
  made.brep
}

///|
/// The record mapped by `self`, its parameters and trim curves as they were.
fn Placement::mapped(
  self : Placement,
  brep : @brep.Brep,
  kind : MapKind,
) -> @brep.Brep raise Failure {
  let grow = if kind is Stretch { self.stretch() } else { 1.0 }
  if kind is Stretch && self.uniform() is Some(k) {
    return self.scaled(brep, k, grow)
  }
  let faces = []
  for f in brep.faces {
    if f.nurbs is Some(_) && kind != Rigid {
      raise NotCovered("mirroring or scaling a body with curved faces")
    }
    let nurbs = match f.nurbs {
      Some(s) => Some(self.surface(s, kind))
      None => None
    }
    let surface = match self.surface(f.surface, kind) {
      Sweep(definition~) =>
        @brep.Surface::Sweep(definition=widened(definition, nurbs))
      Blend(definition~) =>
        @brep.Surface::Blend(definition=blend_widened(definition, nurbs))
      surface => surface
    }
    faces.push({ ..f, surface, nurbs, })
  }
  let edges = []
  for e in brep.edges {
    let nurbs = match e.nurbs {
      Some(c) => Some(self.curve(c, kind))
      None => None
    }
    let curve = match e.curve {
      Circle(..) | Ellipse(..) if kind is Stretch && nurbs is Some(_) =>
        self.conic(e.curve)
      curve => self.curve(curve, kind)
    }
    let uses = if kind is Reflection && e.uses is [first, .. rest] {
      // The first use stays first; the cycle goes the other way round.
      [first, ..rest.to_owned().rev()]
    } else {
      e.uses
    }
    edges.push({ ..e, curve, nurbs, uses, tolerance: e.tolerance * grow, })
  }
  let vertices = brep.vertices.map(v => {
    (
      { point: self.point(v.point), tolerance: v.tolerance * grow, } :
      @brep.Vertex)
  })
  let shells = if kind is Reflection {
    brep.shells.map(s => {
      match s {
        Faces(faces~, wires~) =>
          @brep.Shell::Faces(
            faces=faces.map(f => { ..f, forward: !f.forward, }),
            wires~,
          )
        other => other
      }
    })
  } else {
    brep.shells
  }
  { ..brep, tolerance: brep.tolerance * grow, faces, edges, vertices, shells, }
}

///|
/// The one factor the map scales every length by, when it does no more than that and move.
fn Placement::uniform(self : Placement) -> Double? {
  let m = self.columns
  let k = m[0][0]
  if k > 0.0 &&
    m[1][1] == k &&
    m[2][2] == k &&
    [m[0][1], m[0][2], m[1][0], m[1][2], m[2][0], m[2][1]].all(x => x == 0.0) &&
    [m[0][3], m[1][3], m[2][3]].all(x => x == 0.0) &&
    m[3][3] == 1.0 {
    Some(k)
  } else {
    None
  }
}

///|
/// A trim curve with its points mapped by the linear `by`.
fn trim_mapped(
  curve : @brep.Curve2,
  by : (@values.Vec2) -> @values.Vec2,
) -> @brep.Curve2 {
  match curve {
    Spline(knots~, points~) => Spline(knots~, points=points.map(by))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => {
          let p = by(@values.vec2(h.x, h.y))
          @values.vec3(p.x, p.y, h.z)
        }),
      )
  }
}

///|
/// A face over another parametrization, its trims and its domain mapped by the linear `by`.
fn retrimmed(
  face : @brep.Face,
  surface : @brep.Surface,
  by : (@values.Vec2) -> @values.Vec2,
) -> @brep.Face {
  let ((u0, u1), (v0, v1)) = face.domain
  let corners = [(u0, v0), (u1, v0), (u0, v1), (u1, v1)].map(c => {
    by(@values.vec2(c.0, c.1))
  })
  let span = (of : (@values.Vec2) -> Double) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for c in corners {
      lo = fmin(lo, of(c))
      hi = fmax(hi, of(c))
    }
    (lo, hi)
  }
  let loops = face.loops.map(l => {
    match l {
      Edges(edges~) =>
        @brep.Loop::Edges(
          edges=edges.map(e => { ..e, pcurve: trim_mapped(e.pcurve, by), }),
        )
      other => other
    }
  })
  { ..face, surface, domain: (span(c => c.x), span(c => c.y)), loops, }
}

///|
/// The record scaled by `k`, every surface and curve of the kind it was. A coiled face and one a
/// ball rolled are the free surfaces they were laid out as.
fn Placement::scaled(
  self : Placement,
  brep : @brep.Brep,
  k : Double,
  grow : Double,
) -> @brep.Brep raise Failure {
  let frame = (f : @brep.Frame) => { ..f, origin: self.point(f.origin), }
  fn surface(s : @brep.Surface) -> @brep.Surface raise Failure {
    match s {
      Plane(origin~, u_axis~, v_axis~) =>
        // Laid out by length, as it was.
        Plane(origin=self.point(origin), u_axis~, v_axis~)
      Cylinder(frame=f, radius~) => Cylinder(frame=frame(f), radius=radius * k)
      Cone(frame=f, radius_at_origin~, half_angle~) =>
        Cone(frame=frame(f), radius_at_origin=radius_at_origin * k, half_angle~)
      Sphere(frame=f, radius~) => Sphere(frame=frame(f), radius=radius * k)
      BallPatch(center~, radius~) =>
        BallPatch(center=self.point(center), radius=radius * k)
      Torus(frame=f, major_radius~, minor_radius~, tube_start~) =>
        Torus(
          frame=frame(f),
          major_radius=major_radius * k,
          minor_radius=minor_radius * k,
          tube_start~,
        )
      s => self.surface(s, Stretch)
    }
  }

  fn curve(c : @brep.Curve) -> @brep.Curve raise Failure {
    match c {
      Circle(frame=f, radius~) => Circle(frame=frame(f), radius=radius * k)
      Ellipse(frame=f, radii~) =>
        Ellipse(frame=frame(f), radii=(radii.0 * k, radii.1 * k))
      SurfaceIntersection(surfaces~, leader~, tolerance~) =>
        SurfaceIntersection(
          surfaces=(surface(surfaces.0), surface(surfaces.1)),
          leader=curve(leader),
          tolerance=tolerance * self.stretch(),
        )
      c => self.curve(c, Stretch)
    }
  }

  let faces = []
  for f in brep.faces {
    faces.push(
      match (f.surface, f.nurbs) {
        (Sweep(_) | Blend(_), Some(net)) =>
          { ..f, surface: self.surface(net, Stretch), nurbs: None, }
        (s, Some(net)) =>
          { ..f, surface: surface(s), nurbs: Some(self.surface(net, Stretch)), }
        (Plane(..), None) =>
          retrimmed(f, surface(f.surface), p => @values.vec2(p.x * k, p.y * k))
        (Cylinder(..) | Cone(..), None) =>
          // Along the axis they are laid out by length.
          retrimmed(f, surface(f.surface), p => @values.vec2(p.x, p.y * k))
        (s, None) => { ..f, surface: surface(s), }
      },
    )
  }
  let edges = []
  for e in brep.edges {
    let nurbs = match e.nurbs {
      Some(c) => Some(curve(c))
      None => None
    }
    let (curve, tolerance) = try (curve(e.curve), e.tolerance) catch {
      NotCovered(_) as why =>
        // Where such a face meets another, the curve they were found to meet along.
        match e.curve {
          SurfaceIntersection(leader~, tolerance~, ..) =>
            (curve(leader), fmax(e.tolerance, tolerance))
          _ => raise why
        }
      why => raise why
    } noraise {
      made => made
    }
    edges.push({ ..e, curve, nurbs, tolerance: tolerance * grow, })
  }
  let vertices = brep.vertices.map(v => {
    (
      { point: self.point(v.point), tolerance: v.tolerance * grow, } :
      @brep.Vertex)
  })
  { ..brep, tolerance: brep.tolerance * grow, faces, edges, vertices, }
}

///|
/// The record with every plane laid out by length along square axes, as the steps after take a
/// plane to be.
fn unit_planes(brep : @brep.Brep) -> @brep.Brep {
  let faces = brep.faces.map(f => {
    guard f.surface is Plane(origin~, u_axis~, v_axis~) &&
      f.nurbs is None &&
      u_axis.normalized() is Some(x) &&
      (v_axis - x.scale(v_axis.dot(x))).normalized() is Some(y) else {
      return f
    }
    if u_axis == x && v_axis == y {
      return f
    }
    let (a, b, c) = (u_axis.dot(x), v_axis.dot(x), v_axis.dot(y))
    retrimmed(f, Plane(origin~, u_axis=x, v_axis=y), p => {
      @values.vec2(p.x * a + p.y * b, p.y * c)
    })
  })
  { ..brep, faces, }
}

///|
/// Whether the turn is orthonormal to rounding: only then do definitions move.
fn Placement::is_exact(self : Placement) -> Bool {
  for i in 0..<3 {
    for j in 0..<3 {
      let want = if i == j { 1.0 } else { 0.0 }
      if (self.axis(i).dot(self.axis(j)) - want).abs() >
        16.0 * 2.220446049250313e-16 {
        return false
      }
    }
  }
  true
}

///|
/// A screw sweep's definition moved: its profile and its axis. The pitch, the stations and
/// the map stay.
fn Placement::screw(self : Placement, definition : Json) -> Json raise Failure {
  let cannot = Failure::NotCovered("moving a body with coiled faces")
  guard definition is Object(fields) &&
    fields.get("profile") is Some(profile) &&
    fields.get("motion") is Some(Object(motion)) &&
    motion.get("kind") is Some(String("screw")) &&
    field(fields, "normal_offset") is None &&
    field(motion, "law") is None &&
    spot(motion.get("origin")) is Some(origin) &&
    spot(motion.get("axis")) is Some(axis) else {
    raise cannot
  }
  let profile = @brep.Curve::from_json(profile) catch { _ => raise cannot }
  let motion = motion.copy()
  motion["origin"] = spot_json(self.point(origin))
  motion["axis"] = spot_json(self.vector(axis))
  let fields = fields.copy()
  fields["profile"] = self.curve(profile, Rigid).to_json()
  fields["motion"] = Json::object(motion)
  Json::object(fields)
}

///|
fn spot(json : Json?) -> @values.Vec3? {
  match json {
    Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) =>
      Some(@values.vec3(x, y, z))
    _ => None
  }
}

///|
fn spot_json(p : @values.Vec3) -> Json {
  Json::array([Json::number(p.x), Json::number(p.y), Json::number(p.z)])
}

///|
/// A definition whose bound takes in the rounding of moving its net: six operations on each
/// coordinate, divided by the least weight.
fn widened(definition : Json, net : @brep.Surface?) -> Json raise Failure {
  guard definition is Object(fields) &&
    fields.get("bound") is Some(Number(bound, ..)) &&
    net is Some(RationalSpline(homogeneous~, ..)) else {
    raise NotCovered("moving a body with coiled faces")
  }
  let mut size = 0.0
  let mut lo = @double.infinity
  let mut hi = 0.0
  for row in homogeneous {
    for h in row {
      if !(h.w > 0.0 && @values.is_finite(h.w)) {
        raise NotCovered("moving a body with coiled faces")
      }
      let p = @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)
      size = fmax(size, p.dot(p).sqrt())
      lo = fmin(lo, h.w)
      hi = fmax(hi, h.w)
    }
  }
  let nu = 6.0 * (2.220446049250313e-16 / 2.0)
  let fields = fields.copy()
  fields["bound"] = Json::number(bound + nu / (1.0 - nu) * (hi / lo) * size)
  Json::object(fields)
}

///|
/// At least how much the map lengthens any distance.
fn Placement::stretch(self : Placement) -> Double {
  let m = self.columns
  let mut rows = 0.0
  let mut columns = 0.0
  for i in 0..<3 {
    rows = fmax(rows, m[0][i].abs() + m[1][i].abs() + m[2][i].abs())
    columns = fmax(columns, m[i][0].abs() + m[i][1].abs() + m[i][2].abs())
  }
  (rows * columns).sqrt()
}

///|
fn Placement::homogeneous(self : Placement, h : @geom.HPoint) -> @geom.HPoint {
  let r = self.vector(@values.vec3(h.x, h.y, h.z))
  let t = self.columns[3]
  { x: r.x + h.w * t[0], y: r.y + h.w * t[1], z: r.z + h.w * t[2], w: h.w, }
}

///|
/// The unit axes along `x` and in the plane of `x` and `y`.
fn square_axes(
  x : @values.Vec3,
  y : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  if !(x.is_finite() && y.is_finite()) {
    raise Kernel("non-finite transform")
  }
  let (x, y, _) = @geom.unit_ortho_vectors(x, Some(y)) catch {
    _ => raise Kernel("non-finite transform")
  }
  (x, y)
}

///|
fn Placement::frame(
  self : Placement,
  f : @brep.Frame,
) -> @brep.Frame raise Failure {
  let (x_axis, y_axis) = square_axes(
    self.vector(f.x_axis),
    self.vector(f.y_axis),
  )
  { origin: self.point(f.origin), x_axis, y_axis, }
}

///|
/// A plane's axes, each with its length, square when they were.
fn Placement::plane_axes(
  self : Placement,
  u : @values.Vec3,
  v : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  let a = @geom.vector_length(u)
  let b = @geom.vector_length(v)
  if !(u.is_finite() &&
    v.is_finite() &&
    a > 0.0 &&
    b > 0.0 &&
    @values.is_finite(a * b)) {
    raise Kernel("invalid plane axes or motion")
  }
  let mu = self.vector(u)
  let mv = self.vector(v)
  if u.dot(v).abs() > @geom.gamma(3) * a * b {
    return (mu, mv)
  }
  guard @geom.vector_unit(mv) is Some(mv) else {
    raise Kernel("invalid plane axes or motion")
  }
  let (x, y) = square_axes(mu, mv)
  (x.scale(a), y.scale(b))
}

///|
fn Placement::curve(
  self : Placement,
  c : @brep.Curve,
  kind : MapKind,
) -> @brep.Curve raise Failure {
  match c {
    Line(start~, end~) => Line(start=self.point(start), end=self.point(end))
    Circle(frame~, radius~) if kind != Stretch =>
      Circle(frame=self.frame(frame), radius~)
    Ellipse(frame~, radii~) if kind != Stretch =>
      Ellipse(frame=self.frame(frame), radii~)
    Circle(..) | Ellipse(..) =>
      raise NotCovered("scaling a body with curved faces")
    Polyline(points~) => Polyline(points=points.map(p => self.point(p)))
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => self.point(p)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => self.homogeneous(h)),
      )
    // The kernel moves an edge that is on a rolled face by its definition.
    SurfaceIntersection(surfaces=(Blend(_), _) | (_, Blend(_)), ..) =>
      raise unmoved()
    SurfaceIntersection(surfaces~, leader~, tolerance~) =>
      SurfaceIntersection(
        surfaces=(
          self.surface(surfaces.0, kind),
          self.surface(surfaces.1, kind),
        ),
        leader=self.curve(leader, kind),
        tolerance=if kind is Stretch {
          tolerance * self.stretch()
        } else {
          tolerance
        },
      )
  }
}

///|
/// The ellipse a circle or an ellipse is stretched to.
fn Placement::conic(
  self : Placement,
  c : @brep.Curve,
) -> @brep.Curve raise Failure {
  let (frame, a, b) = match c {
    Circle(frame~, radius~) => (frame, radius, radius)
    Ellipse(frame~, radii~) => (frame, radii.0, radii.1)
    _ => return c
  }
  let p = self.vector(frame.x_axis).scale(a)
  let q = self.vector(frame.y_axis).scale(b)
  let t0 = 0.5 * @det.atan2(2.0 * p.dot(q), p.dot(p) - q.dot(q))
  let (sin, cos) = @det.sin_cos(t0)
  let e1 = p.scale(cos) + q.scale(sin)
  let e2 = q.scale(cos) - p.scale(sin)
  let r1 = e1.dot(e1).sqrt()
  if !(r1 > 0.0 && @values.is_finite(r1)) {
    raise Kernel("scaling flattens the body")
  }
  let x_axis = e1.over(r1)
  let square = e2 - x_axis.scale(e2.dot(x_axis))
  let length = square.dot(square).sqrt()
  if !(length > 0.0 && @values.is_finite(length)) {
    raise Kernel("scaling flattens the body")
  }
  Ellipse(
    frame={
      origin: self.point(frame.origin),
      x_axis,
      y_axis: square.over(length),
    },
    radii=(r1, e2.dot(e2).sqrt()),
  )
}

///|
fn Placement::surface(
  self : Placement,
  s : @brep.Surface,
  kind : MapKind,
) -> @brep.Surface raise Failure {
  match s {
    Plane(origin~, u_axis~, v_axis~) => {
      let (u_axis, v_axis) = if kind is Stretch {
        (self.vector(u_axis), self.vector(v_axis))
      } else {
        self.plane_axes(u_axis, v_axis)
      }
      Plane(origin=self.point(origin), u_axis~, v_axis~)
    }
    PlaneThrough(origin~, u_point~, v_point~) =>
      if kind is Rigid {
        let (u_axis, v_axis) = self.plane_axes(
          u_point - origin,
          v_point - origin,
        )
        Plane(origin=self.point(origin), u_axis~, v_axis~)
      } else {
        PlaneThrough(
          origin=self.point(origin),
          u_point=self.point(u_point),
          v_point=self.point(v_point),
        )
      }
    Spline(u_knots~, v_knots~, points~) =>
      Spline(
        u_knots~,
        v_knots~,
        points=points.map(row => row.map(p => self.point(p))),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      RationalSpline(
        u_knots~,
        v_knots~,
        homogeneous=homogeneous.map(row => row.map(h => self.homogeneous(h))),
      )
    Blend(definition~) =>
      if kind is Rigid {
        Blend(definition=self.blend(definition))
      } else {
        raise unmoved()
      }
    Sweep(definition~) =>
      if kind is Rigid && self.is_exact() {
        Sweep(definition=self.screw(definition))
      } else {
        raise NotCovered("moving a body with coiled faces")
      }
    _ if kind != Rigid =>
      raise NotCovered("mirroring or scaling a body with curved faces")
    Cylinder(frame~, radius~) => Cylinder(frame=self.frame(frame), radius~)
    Cone(frame~, radius_at_origin~, half_angle~) =>
      Cone(frame=self.frame(frame), radius_at_origin~, half_angle~)
    Sphere(frame~, radius~) => Sphere(frame=self.frame(frame), radius~)
    BallPatch(center~, radius~) => BallPatch(center=self.point(center), radius~)
    Torus(frame~, major_radius~, minor_radius~, tube_start~) =>
      Torus(frame=self.frame(frame), major_radius~, minor_radius~, tube_start~)
    PlacedRevolution(profile~, origin~, axis~, matrix~, forward~) => {
      // The revolution's own placement is composed with the motion.
      let own : Placement = { columns: matrix.map(c => [c.x, c.y, c.z, c.w]), }
      if own.columns.length() != 4 {
        raise Kernel("invalid placement of a surface")
      }
      PlacedRevolution(
        profile~,
        origin~,
        axis~,
        matrix=self.times(own).columns.map(c => {
          ({ x: c[0], y: c[1], z: c[2], w: c[3], } : @geom.HPoint)
        }),
        forward~,
      )
    }
  }
}

///|
/// Numbers given in the order things are first met.
priv struct Renumber {
  now : Array[Int32]
  old : Array[Int32]
}

///|
fn Renumber::new(n : Int32) -> Renumber {
  { now: Array::make(n, -1), old: [], }
}

///|
fn Renumber::visit(self : Renumber, i : Int32) -> Unit raise Failure {
  match self.now.get(i) {
    Some(-1) => {
      self.now[i] = self.old.length()
      self.old.push(i)
    }
    Some(_) => ()
    None => raise Kernel("part reference outside the part")
  }
}

///|
/// The record in canonical order again after its faces were turned over: their order stays,
/// edges and vertices are numbered as the walk meets them.
fn canonical(b : @brep.Brep) -> @brep.Brep raise Failure {
  let direction = Array::make(b.faces.length(), true)
  let met = Array::make(b.faces.length(), false)
  for region in b.regions {
    for s in region.shells {
      if b.shells.get(s) is Some(Faces(faces~, ..)) {
        for f in faces {
          if met.get(f.face) == Some(false) {
            met[f.face] = true
            direction[f.face] = f.forward
          }
        }
      }
    }
  }
  let edges = Renumber::new(b.edges.length())
  let first : Map[Int32, (Int32, Int32, Int32)] = Map([])
  for k, face in b.faces {
    for li, l in face.loops {
      guard l is Edges(edges=uses) else { continue }
      let n = uses.length()
      for step in 0..<n {
        let p = if direction[k] { step } else { n - 1 - step }
        let e = uses[p].edge
        edges.visit(e)
        if first.get(e) is None {
          first[e] = (k, li, p)
        }
      }
    }
  }
  for shell in b.shells {
    match shell {
      Faces(wires~, ..) | Wire(edges=wires) =>
        for e in wires {
          edges.visit(e)
        }
      Vertex(..) => ()
    }
  }
  let vertices = Renumber::new(b.vertices.length())
  for e in edges.old {
    vertices.visit(b.edges[e].vertices.0)
    vertices.visit(b.edges[e].vertices.1)
  }
  for f in b.faces {
    for l in f.loops {
      if l is Vertex(vertex~) {
        vertices.visit(vertex)
      }
    }
  }
  for s in b.shells {
    if s is Vertex(vertex~) {
      vertices.visit(vertex)
    }
  }
  {
    ..b,
    shells: b.shells.map(s => {
      match s {
        Faces(faces~, wires~) =>
          @brep.Shell::Faces(faces~, wires=wires.map(e => edges.now[e]))
        Wire(edges=wire) => Wire(edges=wire.map(e => edges.now[e]))
        Vertex(vertex~) => Vertex(vertex=vertices.now[vertex])
      }
    }),
    faces: b.faces.map(f => {
      ..f,
      loops: f.loops.map(l => {
        match l {
          Edges(edges=uses) =>
            @brep.Loop::Edges(
              edges=uses.map(u => { ..u, edge: edges.now[u.edge], }),
            )
          Vertex(vertex~) => Vertex(vertex=vertices.now[vertex])
        }
      }),
    }),
    edges: edges.old.map(e => {
      let edge = b.edges[e]
      let at = edge.uses
        .search_by(u => Some((u.face, u.loop_, u.position)) == first.get(e))
        .unwrap_or(0)
      let n = edge.uses.length()
      {
        ..edge,
        vertices: (vertices.now[edge.vertices.0], vertices.now[edge.vertices.1]),
        uses: Array::makei(n, i => edge.uses[(i + at) % n]),
      }
    }),
    vertices: vertices.old.map(v => b.vertices[v]),
  }
}

///|
/// `self`, then `next` (`concat` of `cad_geom::affine`).
fn Placement::then(self : Placement, next : Placement) -> Placement {
  let (a, b) = (self.columns, next.columns)
  {
    columns: Array::makei(4, c => {
      Array::makei(4, row => {
        let mut sum = 0.0
        for k in 0..<4 {
          sum += a[c][k] * b[k][row]
        }
        sum
      })
    }),
  }
}

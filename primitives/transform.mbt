// Ported from kernel-solidcore/src/placement.rs and ops.rs (`transform_matrix`): a body's
// record moved, stretched or mirrored by a matrix, and cad-values/src/brep/part.rs
// (`canonical`): a record numbered again in canonical order.

///|
/// How far a matrix's columns may be from square and unit and still be a motion's.
const ORTHONORMAL : Double = 1.0e-9

///|
/// An affine map: a point's image is `x * p.x + y * p.y + z * p.z + t`.
priv struct Affine {
  matrix : @geom.Matrix
}

///|
fn Affine::direction(self : Affine, d : Vec3) -> Vec3 {
  let { x, y, z, .. } = self.matrix
  {
    x: x.x * d.x + y.x * d.y + z.x * d.z,
    y: x.y * d.x + y.y * d.y + z.y * d.z,
    z: x.z * d.x + y.z * d.y + z.z * d.z,
  }
}

///|
fn Affine::point(self : Affine, p : Vec3) -> Vec3 {
  self.direction(p) + self.matrix.t.xyz()
}

///|
/// A homogeneous control point: its weight stays as it was.
fn Affine::homogeneous(self : Affine, h : HPoint) -> HPoint {
  let r = self.direction({ x: h.x, y: h.y, z: h.z, })
  let { t, .. } = self.matrix
  { x: r.x + h.w * t.x, y: r.y + h.w * t.y, z: r.z + h.w * t.z, w: h.w, }
}

///|
/// A control point's image as the record move makes it; the kernel moves the point itself,
/// weighted again after.
fn Affine::control(self : Affine, h : HPoint, how : Mapping) -> HPoint {
  match how {
    Mirror | Similar(_) => weighted(self.point(divided(h, true)), h.w)
    _ => self.homogeneous(h)
  }
}

///|
fn Affine::determinant(self : Affine) -> Double {
  let { x: a, y: b, z: c, .. } = self.matrix
  a.x * (b.y * c.z - c.y * b.z) -
  b.x * (a.y * c.z - c.y * a.z) +
  c.x * (a.y * b.z - b.y * a.z)
}

///|
/// Whether the map keeps lengths, to rounding, its determinant `sign`: a motion for 1, a
/// mirror image for -1.
fn Affine::keeps_lengths(self : Affine, sign : Double) -> Bool {
  let { x, y, z, .. } = self.matrix
  let columns = [x.xyz(), y.xyz(), z.xyz()]
  for i, a in columns {
    for j, b in columns {
      let want = if i == j { 1.0 } else { 0.0 }
      if (a.dot(b) - want).abs() > ORTHONORMAL {
        return false
      }
    }
  }
  (self.determinant() - sign).abs() <= ORTHONORMAL
}

///|
/// The factor of a map that scales all ways alike (`transform_matrix`'s case without shear):
/// its columns square to one another and of one length.
fn Affine::similar(self : Affine) -> Double? {
  let { x, y, z, .. } = self.matrix
  let columns = [x.xyz(), y.xyz(), z.xyz()]
  let k = @geom.vector_length(columns[0])
  if !(k > EFF_ZERO) {
    return None
  }
  for i, a in columns {
    if !are_same(@geom.vector_length(a), k) {
      return None
    }
    for j, b in columns {
      if i < j && a.dot(b).abs() > EFF_ZERO * k * k {
        return None
      }
    }
  }
  Some(k)
}

///|
/// The image of a unit direction, unscaled where the map scales all ways alike.
fn Affine::turned(self : Affine, d : Vec3) -> Vec3 {
  let v = self.direction(d)
  match self.similar() {
    Some(k) if !are_same(k, 1.0) => {
      let { x, y, z, .. } = self.matrix
      let unit = (r : @geom.Row4) => over(r.xyz(), k)
      let rows : Affine = {
        matrix: @geom.Matrix::of_axes(unit(x), unit(y), unit(z), vec_zero),
      }
      rows.direction(d)
    }
    _ => v
  }
}

///|
fn Affine::frame(self : Affine, f : @brep.Frame) -> @brep.Frame? {
  if self.similar() is Some(k) && !are_same(k, 1.0) {
    return Some({
      origin: self.point(f.origin),
      x_axis: self.turned(f.x_axis),
      y_axis: self.turned(f.y_axis),
    })
  }
  let (x_axis, y_axis, _) = @geom.unit_ortho_vectors(
    self.turned(f.x_axis),
    Some(self.turned(f.y_axis)),
  ) catch {
    _ => return None
  }
  Some({ origin: self.point(f.origin), x_axis, y_axis, })
}

///|
/// A plane's axes under a map that keeps lengths: axes that were square stay square, at
/// their own lengths (`Transform::rigid_plane_axes`).
fn Affine::plane_axes(self : Affine, u : Vec3, v : Vec3) -> (Vec3, Vec3)? {
  let (a, b) = (@geom.vector_length(u), @geom.vector_length(v))
  guard finite_vec(u) && finite_vec(v) && a > 0.0 && b > 0.0 && finite(a * b) else {
    return None
  }
  let (mu, mv) = (self.turned(u), self.turned(v))
  guard finite_vec(mu) && finite_vec(mv) else { return None }
  if u.dot(v).abs() > gamma(3) * a * b {
    return Some((mu, mv))
  }
  guard @geom.vector_unit(mv) is Some(reference) else { return None }
  let (x, y, _) = @geom.unit_ortho_vectors(mu, Some(reference)) catch {
    _ => return None
  }
  Some((x.scale(a), y.scale(b)))
}

///|
/// `a` applied after `b`, the rows of a placed revolution's matrix.
fn placed_by(a : @geom.Matrix, b : Array[HPoint]) -> Array[HPoint] {
  b.map(row => {
    let one = (x : Double, y : Double, z : Double, t : Double) => {
      x * row.x + y * row.y + z * row.z + t * row.w
    }
    {
      x: one(a.x.x, a.y.x, a.z.x, a.t.x),
      y: one(a.x.y, a.y.y, a.z.y, a.t.y),
      z: one(a.x.z, a.y.z, a.z.z, a.t.z),
      w: one(a.x.w, a.y.w, a.z.w, a.t.w),
    }
  })
}

///|
/// What kind of map moves a record.
priv enum Mapping {
  /// A rigid motion: every kind of geometry stays what it is.
  Rigid
  /// A mirror image: conics stay what they are, and a round face held on its NURBS form
  /// stays round, its frame the image of the old one.
  Mirror
  /// A scale by one factor all ways, after a motion.
  Similar(Double)
  /// A stretch or shear of a body with no round face: a circle becomes an ellipse.
  Stretch
  /// A stretch or shear of a body with round faces: each becomes its NURBS form, and so does
  /// each edge held on one.
  Freed
}

///|
/// What a radius is scaled by; a stretch has no one factor.
fn Mapping::scale(self : Mapping) -> Double {
  match self {
    Similar(k) => k
    _ => 1.0
  }
}

///|
/// The curve's image; `None` for one the map cannot carry as it is.
fn Affine::curve(self : Affine, c : @brep.Curve, how : Mapping) -> @brep.Curve? {
  match c {
    Line(start~, end~) =>
      Some(Line(start=self.point(start), end=self.point(end)))
    Polyline(points~) => Some(Polyline(points=points.map(p => self.point(p))))
    Spline(knots~, points~) =>
      Some(Spline(knots=knots.copy(), points=points.map(p => self.point(p))))
    RationalSpline(knots~, homogeneous~) =>
      Some(
        RationalSpline(
          knots=knots.copy(),
          homogeneous=homogeneous.map(h => self.control(h, how)),
        ),
      )
    Circle(frame~, radius~) =>
      match how {
        Stretch | Freed => self.conic(frame, (radius, radius))
        _ =>
          self
          .frame(frame)
          .map(frame => Circle(frame~, radius=radius * how.scale()))
      }
    Ellipse(frame~, radii~) =>
      match how {
        Stretch | Freed => self.conic(frame, radii)
        _ => {
          let k = how.scale()
          self
          .frame(frame)
          .map(frame => Ellipse(frame~, radii=(radii.0 * k, radii.1 * k)))
        }
      }
    SurfaceIntersection(surfaces~, leader~, tolerance~) => {
      guard self.surface(surfaces.0, how) is Some(a) &&
        self.surface(surfaces.1, how) is Some(b) &&
        self.curve(leader, how) is Some(leader) else {
        return None
      }
      let tolerance = match how {
        Stretch | Freed => tolerance * self.stretch()
        _ => tolerance * how.scale()
      }
      Some(SurfaceIntersection(surfaces=(a, b), leader~, tolerance~))
    }
  }
}

///|
/// The ellipse a stretched circle or ellipse is, its axes the map's own.
fn Affine::conic(
  self : Affine,
  frame : @brep.Frame,
  radii : (Double, Double),
) -> @brep.Curve? {
  let p = self.direction(frame.x_axis).scale(radii.0)
  let q = self.direction(frame.y_axis).scale(radii.1)
  let t0 = 0.5 * @det.atan2(2.0 * p.dot(q), p.dot(p) - q.dot(q))
  let (sin, cos) = @det.sin_cos(t0)
  let e1 = p.scale(cos) + q.scale(sin)
  let e2 = q.scale(cos) - p.scale(sin)
  let unit = (v : Vec3) => {
    let length = v.dot(v).sqrt()
    if length > 0.0 && finite(length) {
      Some((length, v.over(length)))
    } else {
      None
    }
  }
  guard unit(e1) is Some((r1, x_axis)) else { return None }
  let along = e2.dot(x_axis)
  guard unit(e2 - x_axis.scale(along)) is Some((_, y_axis)) else { return None }
  Some(
    Ellipse(
      frame={ origin: self.point(frame.origin), x_axis, y_axis, },
      radii=(r1, e2.dot(e2).sqrt()),
    ),
  )
}

///|
/// The surface's image; `None` for one the map cannot carry as it is.
fn Affine::surface(
  self : Affine,
  s : @brep.Surface,
  how : Mapping,
) -> @brep.Surface? {
  match (s, how) {
    (Plane(origin~, u_axis~, v_axis~), Stretch | Freed) =>
      Some(
        Plane(
          origin=self.point(origin),
          u_axis=self.direction(u_axis),
          v_axis=self.direction(v_axis),
        ),
      )
    (Plane(origin~, u_axis~, v_axis~), _) => {
      guard self.plane_axes(u_axis, v_axis) is Some((u_axis, v_axis)) else {
        return None
      }
      Some(Plane(origin=self.point(origin), u_axis~, v_axis~))
    }
    (PlaneThrough(origin~, u_point~, v_point~), Rigid) => {
      guard self.plane_axes(u_point - origin, v_point - origin)
        is Some((u_axis, v_axis)) else {
        return None
      }
      // `Transform::transform_point`: the translation first
      let origin = self.matrix.apply_point(origin)
      if finite_vec(origin) {
        Some(Plane(origin~, u_axis~, v_axis~))
      } else {
        None
      }
    }
    (PlaneThrough(origin~, u_point~, v_point~), _) =>
      Some(
        PlaneThrough(
          origin=self.point(origin),
          u_point=self.point(u_point),
          v_point=self.point(v_point),
        ),
      )
    (Spline(u_knots~, v_knots~, points~), _) =>
      Some(
        Spline(
          u_knots=u_knots.copy(),
          v_knots=v_knots.copy(),
          points=points.map(row => row.map(p => self.point(p))),
        ),
      )
    (RationalSpline(u_knots~, v_knots~, homogeneous~), _) =>
      Some(
        RationalSpline(
          u_knots=u_knots.copy(),
          v_knots=v_knots.copy(),
          homogeneous=homogeneous.map(row => row.map(h => self.control(h, how))),
        ),
      )
    (Cylinder(frame~, radius~), Rigid | Similar(_)) =>
      self
      .frame(frame)
      .map(frame => Cylinder(frame~, radius=radius * how.scale()))
    (Cone(frame~, radius_at_origin~, half_angle~), Rigid | Similar(_)) =>
      self
      .frame(frame)
      .map(frame => {
        Cone(
          frame~,
          radius_at_origin=radius_at_origin * how.scale(),
          half_angle~,
        )
      })
    (Sphere(frame~, radius~), Rigid | Similar(_)) =>
      self
      .frame(frame)
      .map(frame => Sphere(frame~, radius=radius * how.scale()))
    (
      Torus(frame~, major_radius~, minor_radius~, tube_start~),
      Rigid
      | Similar(_),
    ) => {
      let k = how.scale()
      self
      .frame(frame)
      .map(frame => {
        Torus(
          frame~,
          major_radius=major_radius * k,
          minor_radius=minor_radius * k,
          tube_start~,
        )
      })
    }
    (BallPatch(center~, radius~), Rigid | Similar(_)) =>
      Some(BallPatch(center=self.point(center), radius=radius * how.scale()))
    (PlacedRevolution(profile~, origin~, axis~, matrix~, forward~), Rigid) =>
      Some(
        PlacedRevolution(
          profile~,
          origin~,
          axis~,
          matrix=placed_by(self.matrix, matrix),
          forward~,
        ),
      )
    _ => None
  }
}

///|
/// The most the map lengthens anything, bounded by its row and column sums.
fn Affine::stretch(self : Affine) -> Double {
  let { x, y, z, .. } = self.matrix
  let sum = (a : Double, b : Double, c : Double) => a.abs() + b.abs() + c.abs()
  let most = (a : Double, b : Double, c : Double) => fmax(fmax(a, b), c)
  let rows = most(sum(x.x, y.x, z.x), sum(x.y, y.y, z.y), sum(x.z, y.z, z.z))
  let columns = most(sum(x.x, x.y, x.z), sum(y.x, y.y, y.z), sum(z.x, z.y, z.z))
  (rows * columns).sqrt()
}

///|
/// The record's image, everything numbered as it was; `None` where a piece of it has no
/// image of the map's kind.
fn Affine::record(
  self : Affine,
  brep : @brep.Brep,
  how : Mapping,
) -> @brep.Brep? {
  let stretch = match how {
    Stretch | Freed => self.stretch()
    _ => how.scale()
  }
  // a scaled tolerance is no less than what a body of the new size has (`SmBrep::Transform`)
  let least = if how is Similar(k) {
    2.0 * zone_tolerance(k * extent(brep))
  } else {
    0.0
  }
  let tolerance = (t : Double) => {
    if how is Similar(_) {
      fmax(least, t * stretch)
    } else {
      t * stretch
    }
  }
  let faces = []
  for f in brep.faces {
    if f.nurbs is Some(form) && how is Mirror {
      guard self.surface(form, how) is Some(image) else { return None }
      faces.push(
        match self.mirrored_round(f.surface, form) {
          Some(surface) => { ..f, surface, nurbs: Some(image), }
          // a round or a sweep by its definition keeps only its form
          None => { ..f, surface: image, nurbs: None, }
        },
      )
      continue
    }
    if f.nurbs is Some(form) {
      if how is Stretch {
        return None
      }
      if how is Freed {
        guard self.surface(form, how) is Some(surface) else { return None }
        faces.push({ ..f, surface, nurbs: None, })
        continue
      }
    }
    guard self.surface(f.surface, how) is Some(surface) else { return None }
    if how is Similar(k) && surface is Plane(..) {
      // the axes stay unit, so the parameters grow
      let ((u0, u1), (v0, v1)) = f.domain
      faces.push({
        ..f,
        surface,
        domain: ((u0 * k, u1 * k), (v0 * k, v1 * k)),
        loops: f.loops.map(l => scaled_trims(l, k)),
      })
      continue
    }
    let nurbs = match f.nurbs {
      Some(n) => {
        guard self.surface(n, how) is Some(n) else { return None }
        Some(n)
      }
      None => None
    }
    faces.push({ ..f, surface, nurbs, })
  }
  let edges = []
  for e in brep.edges {
    if how is Freed && e.nurbs is Some(form) {
      guard self.curve(form, how) is Some(curve) else { return None }
      edges.push({ ..e, curve, nurbs: None, tolerance: tolerance(e.tolerance), })
      continue
    }
    let nurbs = match e.nurbs {
      Some(n) => {
        guard self.curve(n, how) is Some(n) else { return None }
        Some(n)
      }
      None => None
    }
    if how is (Stretch | Freed) &&
      nurbs is None &&
      e.curve is (Circle(..) | Ellipse(..)) {
      // nothing keeps the parameters the edge is trimmed by
      return None
    }
    guard self.curve(e.curve, how) is Some(curve) else { return None }
    edges.push({ ..e, curve, nurbs, tolerance: tolerance(e.tolerance), })
  }
  let vertices = brep.vertices.map(v => {
    (
      { point: self.point(v.point), tolerance: tolerance(v.tolerance), } :
      @brep.Vertex)
  })
  let own = if how is Similar(_) { least } else { brep.tolerance * stretch }
  Some({ ..brep, tolerance: own, faces, edges, vertices, })
}

///|
/// How far apart things are one for a body of a size (`size_estimate_to_zone_tol_3d`).
fn zone_tolerance(size : Double) -> Double {
  let within = (lo : Double, hi : Double) => size >= lo && size <= hi
  if within(0.5, 500.0) {
    1.0e-5
  } else if within(500.0, 50000.0) {
    1.0e-4
  } else if within(0.005, 0.5) {
    1.0e-6
  } else if within(50000.0, 5.0e6) {
    1.0e-3
  } else if within(0.00005, 0.005) {
    1.0e-7
  } else {
    let t = @det.powf(10.0, (@det.log10(size.abs()) / 2.0).floor()) * 1.0e-5
    if t > 0.0 && finite(t) {
      t
    } else {
      1.0e-5
    }
  }
}

///|
/// The diagonal of the box round a body's vertices and the control points of its edges and
/// round faces.
fn extent(brep : @brep.Brep) -> Double {
  let points = brep.vertices.map(v => v.point)
  let add = (row : Array[HPoint]) => {
    for q in row {
      points.push(euclid(q, true))
    }
  }
  for e in brep.edges {
    match e.parameters() {
      RationalSpline(homogeneous~, ..) => add(homogeneous)
      Spline(points=row, ..) => points.append(row)
      _ => ()
    }
  }
  for f in brep.faces {
    match f.parameters() {
      RationalSpline(homogeneous~, ..) =>
        for row in homogeneous {
          add(row)
        }
      Spline(points=rows, ..) =>
        for row in rows {
          points.append(row)
        }
      _ => ()
    }
  }
  let box = Bounds::of(points)
  dist(box.min, box.max)
}

///|
/// A loop on a plane whose parameters are `k` times what they were.
fn scaled_trims(l : @brep.Loop, k : Double) -> @brep.Loop {
  guard l is Edges(edges~) else { return l }
  Edges(
    edges=edges.map(u => {
      let pcurve : @brep.Curve2 = match u.pcurve {
        Spline(knots~, points~) =>
          Spline(
            knots~,
            points=points.map(p => ({ x: p.x * k, y: p.y * k, } : Vec2)),
          )
        RationalSpline(knots~, homogeneous~) =>
          RationalSpline(
            knots~,
            homogeneous=homogeneous.map(p => {
              let (x, y) = (k * (p.x / p.z), k * (p.y / p.z))
              ({ x: p.z * x, y: p.z * y, z: p.z, } : Vec3)
            }),
          )
      }
      { ..u, pcurve, }
    }),
  )
}

///|
/// The mirror image of a round face's surface, held on the form `form`: its frame's axes the
/// images of the old x and y, so its axis is against the image of the old one, and a cylinder's
/// or cone's origin at the other end of the form (`IsNurbSurfaceCone` of an inside out form,
/// `mirrored_torus`). `None` for a kind that isn't one.
fn Affine::mirrored_round(
  self : Affine,
  s : @brep.Surface,
  form : @brep.Surface,
) -> @brep.Surface? {
  let far_end = (frame : @brep.Frame) => {
    guard form is RationalSpline(homogeneous~, ..) else { return None }
    let axis = frame.x_axis.cross(frame.y_axis)
    let mut height = 0.0
    for row in homogeneous {
      for q in row {
        height = fmax(height, (divided(q, true) - frame.origin).dot(axis))
      }
    }
    self
    .frame({ ..frame, origin: frame.origin + times(axis, height), })
    .map(frame => (frame, height))
  }
  match s {
    Cylinder(frame~, radius~) =>
      far_end(frame).map(at => Cylinder(frame=at.0, radius~))
    Cone(frame~, radius_at_origin~, half_angle~) =>
      far_end(frame).map(at => {
        let radius = radius_at_origin + at.1 * @det.tan(half_angle)
        Cone(
          frame=at.0,
          radius_at_origin=fmax(radius, 0.0),
          half_angle=-half_angle,
        )
      })
    Sphere(frame~, radius~) =>
      self.frame(frame).map(frame => Sphere(frame~, radius~))
    Torus(frame~, major_radius~, minor_radius~, tube_start~) =>
      self
      .frame(frame)
      .map(frame => Torus(frame~, major_radius~, minor_radius~, tube_start~))
    BallPatch(center~, radius~) =>
      Some(BallPatch(center=self.point(center), radius~))
    _ => None
  }
}

///|
/// The mirror image: every shell's faces the other way round, numbered again.
fn mirrored(brep : @brep.Brep) -> Part? {
  let edges = brep.edges.map(e => {
    let uses = e.uses.copy()
    if uses.length() > 2 {
      let rest = uses[1:].to_owned()
      rest.rev_in_place()
      for i, u in rest {
        uses[i + 1] = u
      }
    }
    { ..e, uses, }
  })
  let shells = brep.shells.map(s => {
    match s {
      Faces(faces~, wires~) =>
        @brep.Shell::Faces(
          faces=faces.map(f => { ..f, forward: !f.forward, }),
          wires~,
        )
      other => other
    }
  })
  canonical({ ..brep, edges, shells, })
}

///|
/// A record numbered again, and which of the source's faces each of its faces is.
priv struct Part {
  brep : @brep.Brep
  faces : Array[Int32]
}

///|
/// New numbers in the order things are met.
priv struct Renumber {
  numbers : Array[Int32]
  old : Array[Int32]
}

///|
fn Renumber::new(n : Int32) -> Renumber {
  { numbers: Array::make(n, -1), old: [], }
}

///|
fn Renumber::visit(self : Renumber, i : Int32) -> Int32? {
  guard self.numbers.get(i) is Some(at) else { return None }
  if at >= 0 {
    return Some(at)
  }
  let at = self.old.length()
  self.numbers[i] = at
  self.old.push(i)
  Some(at)
}

///|
fn Renumber::get(self : Renumber, i : Int32) -> Int32? {
  match self.numbers.get(i) {
    Some(at) if at >= 0 => Some(at)
    _ => None
  }
}

///|
/// The record in canonical order (docs/native-brep.md): shells and faces as the regions list
/// them, edges as the faces' loops meet them (backwards where the face is used reversed),
/// vertices as the edges do. `None` for a reference to something that isn't there.
fn canonical(b : @brep.Brep) -> Part? {
  let shells = Renumber::new(b.shells.length())
  let faces = Renumber::new(b.faces.length())
  let direction = Array::make(b.faces.length(), true)
  let regions : Array[@brep.Region] = []
  for r in b.regions {
    let mapped = []
    for s in r.shells {
      guard shells.visit(s) is Some(at) else { return None }
      mapped.push(at)
      if b.shells.get(s) is Some(Faces(faces=uses, ..)) {
        for f in uses {
          let seen = faces.get(f.face) is Some(_)
          guard faces.visit(f.face) is Some(_) else { return None }
          if !seen {
            direction[f.face] = f.forward
          }
        }
      }
    }
    regions.push({ ..r, shells: mapped, })
  }
  let edges = Renumber::new(b.edges.length())
  let walked : Array[Array[@brep.EdgeUseRef]] = Array::makei(b.edges.length(), _ => {
    []
  })
  for k, f in faces.old {
    guard b.faces.get(f) is Some(face) else { return None }
    let forward = direction.get(f).unwrap_or(true)
    for li, l in face.loops {
      guard l is Edges(edges=uses) else { continue }
      let n = uses.length()
      for step in 0..<n {
        let position = if forward { step } else { n - 1 - step }
        guard uses.get(position) is Some(u) &&
          edges.visit(u.edge) is Some(_) &&
          walked.get(u.edge) is Some(list) else {
          return None
        }
        list.push({ face: k, loop_: li, position, upper: !u.forward, })
      }
    }
  }
  for s in shells.old {
    let wires = match b.shells.get(s) {
      Some(Faces(wires~, ..)) => wires
      Some(Wire(edges~)) => edges
      _ => []
    }
    for e in wires {
      guard edges.visit(e) is Some(_) else { return None }
    }
  }
  let vertices = Renumber::new(b.vertices.length())
  for e in edges.old {
    guard b.edges.get(e) is Some(edge) &&
      vertices.visit(edge.vertices.0) is Some(_) &&
      vertices.visit(edge.vertices.1) is Some(_) else {
      return None
    }
  }
  for f in faces.old {
    guard b.faces.get(f) is Some(face) else { return None }
    for l in face.loops {
      if l is Vertex(vertex~) {
        guard vertices.visit(vertex) is Some(_) else { return None }
      }
    }
  }
  for s in shells.old {
    if b.shells.get(s) is Some(Vertex(vertex~)) {
      guard vertices.visit(vertex) is Some(_) else { return None }
    }
  }
  renumbered(b, regions, shells, faces, edges, vertices, walked)
}

///|
/// Each item of `list` through `f`, or `None` at the first that has no image.
fn[A, B] each(list : Array[A], f : (A) -> B?) -> Array[B]? {
  let out = []
  for a in list {
    guard f(a) is Some(b) else { return None }
    out.push(b)
  }
  Some(out)
}

///|
fn renumbered(
  b : @brep.Brep,
  regions : Array[@brep.Region],
  shells : Renumber,
  faces : Renumber,
  edges : Renumber,
  vertices : Renumber,
  walked : Array[Array[@brep.EdgeUseRef]],
) -> Part? {
  guard each(shells.old, s => {
      match b.shells.get(s) {
        Some(Faces(faces=uses, wires~)) => {
          guard each(uses, f => faces.get(f.face).map(face => { ..f, face, }))
            is Some(faces) &&
            each(wires, e => edges.get(e)) is Some(wires) else {
            return None
          }
          Some(@brep.Shell::Faces(faces~, wires~))
        }
        Some(Wire(edges=wire)) =>
          each(wire, e => edges.get(e)).map(edges => @brep.Shell::Wire(edges~))
        Some(Vertex(vertex~)) =>
          vertices.get(vertex).map(vertex => @brep.Shell::Vertex(vertex~))
        None => None
      }
    })
    is Some(new_shells) &&
    each(faces.old, f => {
      guard b.faces.get(f) is Some(face) &&
        each(face.loops, l => {
          match l {
            Edges(edges=uses) =>
              each(uses, u => edges.get(u.edge).map(edge => { ..u, edge, })).map(edges => {
                  @brep.Loop::Edges(edges~)
                },
              )
            Vertex(vertex~) =>
              vertices.get(vertex).map(vertex => @brep.Loop::Vertex(vertex~))
          }
        })
        is Some(loops) else {
        return None
      }
      Some({ ..face, loops, })
    })
    is Some(new_faces) &&
    each(edges.old, e => {
      guard b.edges.get(e) is Some(edge) &&
        vertices.get(edge.vertices.0) is Some(start) &&
        vertices.get(edge.vertices.1) is Some(end) &&
        walked.get(e) is Some(walked) else {
        return None
      }
      Some({
        ..edge,
        vertices: (start, end),
        uses: part_uses(edge.uses, faces, walked),
      })
    })
    is Some(new_edges) &&
    each(vertices.old, v => b.vertices.get(v)) is Some(new_vertices) else {
    return None
  }
  Some({
    brep: {
      version: b.version,
      tolerance: b.tolerance,
      regions,
      shells: new_shells,
      faces: new_faces,
      edges: new_edges,
      vertices: new_vertices,
    },
    faces: faces.old,
  })
}

///|
/// An edge's uses in the source's order round it, from its first in the walk, where the
/// source names just the uses walked; else the walk's.
fn part_uses(
  uses : Array[@brep.EdgeUseRef],
  faces : Renumber,
  walked : Array[@brep.EdgeUseRef],
) -> Array[@brep.EdgeUseRef] {
  let kept = uses.filter_map(u => faces.get(u.face).map(face => { ..u, face, }))
  if kept.length() != walked.length() || !walked.all(w => kept.contains(w)) {
    return walked
  }
  guard walked.get(0) is Some(p) && kept.search(p) is Some(first) else {
    return kept
  }
  Array::makei(kept.length(), i => {
    kept.get((first + i) % kept.length()).unwrap_or(p)
  })
}

///|
/// The body moved by a matrix (its rows the images of x, y and z, then the translation):
/// a rotation or translation moves any body exactly, its faces and edges numbered as they
/// were. A mirror image and a scale that is the same all ways keep round faces round; another
/// stretch leaves them their NURBS form. A matrix that flattens the body is refused.
pub fn transform(
  solid : Solid,
  matrix : @geom.Matrix,
) -> Solid raise PrimitiveError {
  let { x, y, z, t, } = matrix
  let entries = [x, y, z, t].all(r => finite_vec(r.xyz()) && finite(r.w))
  if !entries {
    raise Invalid("non-finite transform")
  }
  let map : Affine = { matrix, }
  let affine = x.w == 0.0 && y.w == 0.0 && z.w == 0.0 && t.w == 1.0
  if affine && map.keeps_lengths(1.0) {
    if map.record(solid.brep, Rigid) is Some(brep) {
      return { ..solid, brep: checked(brep), }
    }
  } else if affine && map.determinant() > 0.0 {
    // flat and freely shaped faces carry any stretch; a round one stays round under a scale
    // that is the same all ways
    if map.record(solid.brep, Stretch) is Some(brep) {
      return { ..solid, brep: checked(brep), }
    }
    if map.similar() is Some(k) &&
      map.record(solid.brep, Similar(k)) is Some(brep) {
      return { ..solid, brep: checked(brep), }
    }
    if map.record(solid.brep, Freed) is Some(brep) {
      return { ..solid, brep: checked(brep), }
    }
  } else if affine && map.keeps_lengths(-1.0) {
    if map.record(solid.brep, Mirror) is Some(brep) &&
      mirrored(brep) is Some(part) &&
      each(part.faces, f => solid.origins.get(f)) is Some(origins) {
      return { brep: checked(part.brep), origins, }
    }
  } else if affine && map.determinant() < 0.0 {
    // mirrored across x first, what is left to do is a stretch
    let across = @geom.Matrix::of_axes(
      -vec_x,
      { x: 0.0, y: 1.0, z: 0.0, },
      vec_z,
      vec_zero,
    )
    let left = across.then(matrix) catch {
      _ => raise Invalid("non-finite transform")
    }
    return transform(transform(solid, across), left)
  }
  raise Unsupported("this matrix cannot be applied to this body")
}

///|
/// A record as the original takes one it has made: refused where it is not sound.
fn checked(brep : @brep.Brep) -> @brep.Brep raise PrimitiveError {
  brep.validate_built() catch {
    e => raise Invalid(e.to_string())
  }
  brep
}

///|
/// The motion that turns by `angle` radians about the line through `origin` along `axis`,
/// then moves by `translate` (`kernel::transform`).
pub fn motion(
  translate : Vec3,
  origin : Vec3,
  axis : Vec3,
  angle : Double,
) -> @geom.Matrix raise PrimitiveError {
  if !(finite_vec(translate) && finite_vec(origin) && finite(angle)) {
    raise Invalid("non-finite transform")
  }
  let a = if angle.abs() > 1.0e-12 {
    guard @geom.UnitVec3::new(axis) is Some(a) else {
      raise Invalid("rotation axis")
    }
    a.0
  } else {
    vec_z
  }
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  let t = 1.0 - c
  let x : Vec3 = {
    x: t * a.x * a.x + c,
    y: t * a.x * a.y + s * a.z,
    z: t * a.x * a.z - s * a.y,
  }
  let y : Vec3 = {
    x: t * a.x * a.y - s * a.z,
    y: t * a.y * a.y + c,
    z: t * a.y * a.z + s * a.x,
  }
  let z : Vec3 = {
    x: t * a.x * a.z + s * a.y,
    y: t * a.y * a.z - s * a.x,
    z: t * a.z * a.z + c,
  }
  let turned : Vec3 = {
    x: x.x * origin.x + y.x * origin.y + z.x * origin.z,
    y: x.y * origin.x + y.y * origin.y + z.y * origin.z,
    z: x.z * origin.x + y.z * origin.y + z.z * origin.z,
  }
  @geom.Matrix::of_axes(x, y, z, origin - turned + translate)
}

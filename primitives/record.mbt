// Ported from solidcore-convert/src/brep/record.rs with the record forms of
// solidcore-kernel/src/curve/from_parameters.rs and surface/face_surface.rs: a finished body
// as its record.

///|
fn EdgeCurve::record(self : EdgeCurve) -> (@brep.Curve, @brep.Curve?, Span) {
  match self {
    Straight(l) => {
      let v = l.vector.scale(l.scale)
      (
        Line(start=l.point, end=l.point + v),
        None,
        { lo: l.step(l.knots.lo), hi: l.step(l.knots.hi), },
      )
    }
    Round(r) =>
      (
        Circle(frame=r.frame.record(), radius=r.radius),
        Some(r.nurb.record()),
        r.nurb.span(),
      )
    Free(c) => (c.record(), None, c.span())
  }
}

///|
fn Nurb::record(self : Nurb) -> @brep.Curve {
  let plain = !self.rational || self.points.all(q => q.w == 1.0)
  if plain {
    Spline(
      knots=self.knots.copy(),
      points=self.points.map(q => ({ x: q.x, y: q.y, z: q.z, } : Vec3)),
    )
  } else {
    RationalSpline(knots=self.knots.copy(), homogeneous=self.points.copy())
  }
}

///|
/// The (u, v) curve carried from the interval `from` of its edge to the record's `to`
/// (`record_trim`).
fn Nurb::record_trim(
  self : Nurb,
  from : Span,
  to : Span,
  scale : (Double, Double),
) -> @brep.Curve2 {
  let knots = if from == to {
    self.knots.copy()
  } else {
    let s = to.length() / from.length()
    self.knots.map(t => {
      if t == from.lo {
        to.lo
      } else if t == from.hi {
        to.hi
      } else {
        to.lo + (t - from.lo) * s
      }
    })
  }
  let (su, sv) = scale
  let same = su == 1.0 && sv == 1.0
  if !self.rational || self.points.all(q => q.w == 1.0) {
    Spline(
      knots~,
      points=self.points.map(q => {
        (
          if same {
            { x: q.x, y: q.y, }
          } else {
            { x: su * q.x, y: sv * q.y, }
          } : Vec2)
      }),
    )
  } else {
    RationalSpline(
      knots~,
      homogeneous=self.points.map(q => {
        let (x, y) = (su * (q.x / q.w), sv * (q.y / q.w))
        ({ x: q.w * x, y: q.w * y, z: q.w, } : Vec3)
      }),
    )
  }
}

///|
/// The surface's record, its NURBS form, its domain and what its (u, v) are scaled by.
fn FaceSurface::record(
  self : FaceSurface,
) -> (
  @brep.Surface,
  @brep.Surface?,
  ((Double, Double), (Double, Double)),
  (Double, Double),
) {
  match self {
    Flat(s) =>
      (
        Plane(origin=s.origin, u_axis=s.x, v_axis=record_v_axis(s.x, s.y)),
        None,
        (
          (s.u.lo * s.scale_u, s.u.hi * s.scale_u),
          (s.v.lo * s.scale_v, s.v.hi * s.scale_v),
        ),
        (s.scale_u, s.scale_v),
      )
    Turned(t) => t.record()
  }
}

///|
/// A plane's v axis as crates/smlib/src/export.rs writes it: the normal crossed with u where
/// that gives the same numbers, which settles the signs of its zeros.
fn record_v_axis(x : Vec3, y : Vec3) -> Vec3 {
  let normal = @geom.unit_or_z(x.cross(y))
  let derived = normal.cross(x)
  let aligned = [normal.x, normal.y, normal.z].all(n => {
    n.abs() == 1.0 || n.abs() <= EPSILON
  })
  let agrees = (stored : Double, derived : Double) => {
    stored == derived ||
    (aligned && stored == 0.0 && derived.abs() <= EPSILON * EPSILON)
  }
  if agrees(y.x, derived.x) && agrees(y.y, derived.y) && agrees(y.z, derived.z) {
    derived
  } else {
    y
  }
}

///|
/// The body's record, its faces shell by shell in `order`, a solid's outer shell and then the
/// cavities in it; edges and vertices are numbered as the walk
/// round the faces meets them. With `facing` every surface's normal points out of the body,
/// without it every one points in and the shell uses the faces' other sides.
fn Work::record(
  self : Work,
  order : Array[Array[Int32]],
  facing : Bool,
) -> Solid? {
  let facing = facing || self.own_sides
  let edge_number = Array::make(self.edges.length(), -1)
  let vertex_number = Array::make(self.vertices.length(), -1)
  let faces : Array[@brep.Face] = []
  let origins = []
  let edges : Array[@brep.Edge] = []
  let vertices : Array[@brep.Vertex] = []
  let vertex = v => {
    guard self.vertices.get(v) is Some(w) else { return -1 }
    if vertex_number[v] < 0 {
      vertex_number[v] = vertices.length()
      vertices.push({ point: w.point, tolerance: 2.0 * w.tolerance, })
    }
    vertex_number[v]
  }
  let shells : Array[@brep.Shell] = []
  for row in order {
    let first = shells.fold(init=0, (n, s) => {
      n + (if s is Faces(faces~, ..) { faces.length() } else { 0 })
    })
    shells.push(
      Faces(
        faces=Array::makei(row.length(), i => {
          face: first + i,
          forward: facing,
        }),
        wires=[],
      ),
    )
  }
  for number, i in order.flatten() {
    guard self.faces.get(i) is Some(face) else { return None }
    let kept = self.own_sides || face.outward == facing
    let (surface, loops) = if kept {
      (face.surface, face.loops)
    } else {
      (face.surface.swapped(), face.loops.map(walked_back))
    }
    let (kind, nurbs, domain, scale) = surface.record()
    let out : Array[@brep.Loop] = []
    for l, items in loops {
      let uses : Array[@brep.OrientedEdge] = []
      // the walk is that of the side the shell uses
      for u in (if facing { items } else { items.rev() }) {
        if self.edges.get(u.edge) is Some(e) && edge_number[u.edge] < 0 {
          let (curve, form, interval) = e.curve.record()
          edge_number[u.edge] = edges.length()
          edges.push({
            curve,
            nurbs: form,
            interval: (interval.lo, interval.hi),
            vertices: (vertex(e.start), vertex(e.end)),
            tolerance: 2.0 * BODY_TOL,
            uses: [],
          })
        }
      }
      for u in items {
        guard self.edges.get(u.edge) is Some(e) && u.trim is Some(trim) else {
          return None
        }
        let (_, _, interval) = e.curve.record()
        let forward = u.along == kept
        let trim = if kept { trim } else { trim.swapped() }
        uses.push({
          edge: edge_number[u.edge],
          forward,
          pcurve: trim.record_trim(e.curve.span(), interval, scale),
        })
      }
      // the walk is that of the side the shell uses, for an edge's uses too
      for step in 0..<uses.length() {
        let position = if facing { step } else { uses.length() - 1 - step }
        guard uses.get(position) is Some(u) else { continue }
        edges[u.edge].uses.push({
          face: number,
          loop_: l,
          position,
          upper: !u.forward,
        })
      }
      out.push(Edges(edges=uses))
    }
    faces.push({ surface: kind, nurbs, domain, loops: out, })
    origins.push(face.origin)
  }
  let regions : Array[@brep.Region] = [
    { shells: [0], void_: false, },
    { shells: Array::makei(shells.length(), i => i), void_: false, },
  ]
  for i in 1..<shells.length() {
    regions.push({ shells: [i], void_: true, })
  }
  Some({
    brep: {
      version: @brep.VERSION,
      tolerance: 2.0 * BODY_TOL,
      regions,
      shells,
      faces,
      edges,
      vertices,
    },
    origins,
  })
}

///|
/// The frame of a circle or a turned face, its y axis square to the axis and x.
fn Placement::record(self : Placement) -> @brep.Frame {
  { origin: self.origin, x_axis: self.x, y_axis: self.z().cross(self.x), }
}

///|
/// A control point as the record keeps it: divided by its weight and weighted again.
fn rewritten(q : HPoint) -> HPoint {
  weighted(vec(q.x / q.w, q.y / q.w, q.z / q.w), q.w)
}

///|
fn Turned::record(
  self : Turned,
) -> (
  @brep.Surface,
  @brep.Surface?,
  ((Double, Double), (Double, Double)),
  (Double, Double),
) {
  let net = if self.swapped { self.net.transposed() } else { self.net }
  let frame = self.frame.record()
  let form : @brep.Surface = RationalSpline(
    u_knots=net.u_knots.copy(),
    v_knots=net.v_knots.copy(),
    homogeneous=net.rows.map(row => row.map(rewritten)),
  )
  let (surface, nurbs) : (@brep.Surface, @brep.Surface?) = match self.kind {
    Cylinder(radius~) => (Cylinder(frame~, radius~), Some(form))
    Cone(radius~, half_angle~) =>
      (Cone(frame~, radius_at_origin=radius, half_angle~), Some(form))
    Sphere(radius~) => (Sphere(frame~, radius~), Some(form))
    Torus(major~, minor~) =>
      (
        Torus(frame~, major_radius=major, minor_radius=minor, tube_start=0.0),
        Some(form),
      )
    // the net is the surface itself
    Swept => (form, None)
  }
  let (u, v) = (net.u(), net.v())
  (surface, nurbs, ((u.lo, u.hi), (v.lo, v.hi)), (1.0, 1.0))
}

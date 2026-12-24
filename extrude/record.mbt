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
    Circular(c) => {
      let { origin, x, y, } = c.at
      (
        Circle(frame={ origin, x_axis: x, y_axis: y, }, radius=c.radius),
        Some(c.nurb.record()),
        c.nurb.span(),
      )
    }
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
  let put = (q : HPoint) => if same { (q.x, q.y) } else { (su * q.x, sv * q.y) }
  if !self.rational || self.points.all(q => q.w == 1.0) {
    Spline(
      knots~,
      points=self.points.map(q => {
        let (x, y) = put(q)
        ({ x, y, } : Vec2)
      }),
    )
  } else {
    RationalSpline(
      knots~,
      homogeneous=self.points.map(q => {
        if same {
          { x: q.x, y: q.y, z: q.w, }
        } else {
          // a plane's trims are scaled as points, not as weighted ones
          { x: q.w * (su * (q.x / q.w)), y: q.w * (sv * (q.y / q.w)), z: q.w, }
        }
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
        Plane(origin=s.origin, u_axis=s.x, v_axis=square_plane_axis(s.x, s.y)),
        None,
        (
          (s.u.lo * s.scale_u, s.u.hi * s.scale_u),
          (s.v.lo * s.scale_v, s.v.hi * s.scale_v),
        ),
        (s.scale_u, s.scale_v),
      )
    Curved(s) => {
      let { origin, x, y, } = s.at
      let form = net(s.u_knots, s.v, s.low, s.high, s.swapped)
      let (u, v) = (s.u(), s.v)
      let (u, v) = ((u.lo, u.hi), (v.lo, v.hi))
      (
        Cylinder(frame={ origin, x_axis: x, y_axis: y, }, radius=s.radius),
        Some(form),
        if s.swapped {
          (v, u)
        } else {
          (u, v)
        },
        (1.0, 1.0),
      )
    }
    Swept(s) => {
      let form = net(s.curve.knots, s.v, s.curve.points, s.high, s.swapped)
      let (u, v) = (s.curve.span(), s.v)
      let (u, v) = ((u.lo, u.hi), (v.lo, v.hi))
      (form, None, if s.swapped { (v, u) } else { (u, v) }, (1.0, 1.0))
    }
  }
}

///|
/// The NURBS form of a wall between two rows of control points.
fn net(
  knots : Array[Double],
  v : Span,
  low : Array[HPoint],
  high : Array[HPoint],
  swapped : Bool,
) -> @brep.Surface {
  let v_knots = [v.lo, v.lo, v.hi, v.hi]
  let rows = if swapped {
    [low, high]
  } else {
    low.mapi((i, q) => [q, high[i]])
  }
  let (u_knots, v_knots) = if swapped {
    (v_knots, knots)
  } else {
    (knots, v_knots)
  }
  if rows.all(row => row.all(q => q.w == 1.0)) {
    Spline(
      u_knots=u_knots.copy(),
      v_knots=v_knots.copy(),
      points=rows.map(row => row.map(q => ({ x: q.x, y: q.y, z: q.z, } : Vec3))),
    )
  } else {
    RationalSpline(
      u_knots=u_knots.copy(),
      v_knots=v_knots.copy(),
      homogeneous=rows,
    )
  }
}

///|
/// The body's record, its faces in `order`; edges and vertices are numbered as the walk
/// round the faces meets them.
fn Work::record(self : Work, order : Array[Int32]) -> Extruded? {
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
  for number, i in order {
    guard self.faces.get(i) is Some(face) else { return None }
    let (surface, loops) = if face.outward {
      (face.surface, face.loops)
    } else {
      (face.surface.swapped(), face.loops.map(walked_back))
    }
    let (kind, nurbs, domain, scale) = surface.record()
    let out : Array[@brep.Loop] = []
    for l, items in loops {
      let uses : Array[@brep.OrientedEdge] = []
      for position, u in items {
        guard self.edges.get(u.edge) is Some(e) && u.trim is Some(trim) else {
          return None
        }
        let (curve, form, interval) = e.curve.record()
        if edge_number[u.edge] < 0 {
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
        let forward = u.along == face.outward
        let trim = if face.outward { trim } else { trim.swapped() }
        uses.push({
          edge: edge_number[u.edge],
          forward,
          pcurve: trim.record_trim(e.curve.span(), interval, scale),
        })
        edges[edge_number[u.edge]].uses.push({
          face: number,
          loop_: l,
          position,
          upper: !forward,
        })
      }
      out.push(Edges(edges=uses))
    }
    faces.push({ surface: kind, nurbs, domain, loops: out, })
    origins.push(face.origin)
  }
  Some({
    brep: {
      version: @brep.VERSION,
      tolerance: 2.0 * BODY_TOL,
      regions: [{ shells: [0], void_: false, }, { shells: [0], void_: false, }],
      shells: [
        Faces(
          faces=Array::makei(faces.length(), i => { face: i, forward: true, }),
          wires=[],
        ),
      ],
      faces,
      edges,
      vertices,
    },
    origins,
  })
}

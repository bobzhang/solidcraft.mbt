// The cavity of a straight prism open at one end, in the form the original gives it: an
// extrusion of the inset section, cut out of the body. After the prism route of
// solidcore/crates/solidcore-sweep/src/prism/shell.rs and extrude.rs; new in this port in that
// the walls come from `offset.mbt` and no boolean is run.

///|
/// A prism seen from its opened end.
priv struct PrismSides {
  /// The walls against the opened face's loop, from its last edge.
  sides : Array[Int32]
  /// The other end.
  floor : Int32
}

///|
/// The body as a prism that ends at `opened`: convex, its walls square to it, one other end.
fn prism_sides(draft : Draft, opened : Int32) -> PrismSides? raise DressError {
  let face = at(draft.faces, opened)
  guard face.surface is Plane(..) &&
    face.forward &&
    face.loops is [ring] &&
    ring.length() >= 2 &&
    ring.length() <= 64 &&
    draft.faces.length() == ring.length() + 2 else {
    return None
  }
  let (_, n) = draft.flat_face(opened)
  let sides : Array[Int32] = []
  for q in ring.rev() {
    let (a, b) = draft.edge_faces(q.edge)
    let wall = if a == opened { b } else { a }
    guard at(draft.faces, wall).loops is [l] &&
      l.length() == 4 &&
      !sides.contains(wall) else {
      return None
    }
    if draft.normal_of(wall, q.edge).dot(n).abs() > 1.0e-12 {
      return None
    }
    // a wall that bends in, or a corner that does, isn't convex
    if at(draft.faces, wall).surface is Cylinder(..) &&
      !at(draft.faces, wall).forward {
      return None
    }
    sides.push(wall)
  }
  for k in 0..<ring.length() {
    let q = at(ring, k)
    let r = at(ring, (k + 1) % ring.length())
    let (_, d) = curve_at_use(draft, q, true)
    let (_, e) = curve_at_use(draft, r, false)
    if d.cross(e).dot(n) < -1.0e-9 {
      return None
    }
  }
  let mut floor : Int32? = None
  for i in 0..<draft.faces.length() {
    if i != opened && !sides.contains(i) {
      floor = Some(i)
    }
  }
  guard floor is Some(floor) && at(draft.faces, floor).surface is Plane(..) else {
    return None
  }
  let (_, m) = draft.flat_face(floor)
  if (m + n).len() > 1.0e-12 {
    return None
  }
  Some({ sides, floor, })
}

///|
/// The point at a use's end (or start) and its unit direction there, along the loop.
fn curve_at_use(
  draft : Draft,
  use_ : DUse,
  at_end : Bool,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let e = at(draft.edges, use_.edge)
  let t = if use_.forward == at_end { e.interval.1 } else { e.interval.0 }
  let (p, d) = curve_at(e.nurbs.unwrap_or(e.curve), t)
  let d = unit_of(d)
  (p, if use_.forward { d } else { -d })
}

///|
/// The cavity rewritten as the tool the original extrudes, `tall` long from its floor: each
/// wall starts at the foot of its rim's first corner, seen along the opened face's loop. The
/// faces', edges' and vertices' places stay.
fn as_tool(
  cavity : Draft,
  opened : Int32,
  prism : PrismSides,
  tall : Double,
) -> Draft raise DressError {
  let (top, n) = cavity.flat_face(opened)
  let (low, _) = cavity.flat_face(prism.floor)
  let depth = (top - low).dot(n)
  // the frame of the extrusion on the opened face
  let lean = if n.x.abs() <= n.y.abs() && n.x.abs() <= n.z.abs() {
    v3(1.0, 0.0, 0.0)
  } else if n.y.abs() <= n.z.abs() {
    v3(0.0, 1.0, 0.0)
  } else {
    v3(0.0, 0.0, 1.0)
  }
  let x = unit_of(n.cross(lean))
  let y = n.cross(x)
  let edges = cavity.edges.copy()
  let faces = cavity.faces.copy()
  guard at(cavity.faces, opened).loops is [ring] else {
    raise Broken("a prism with a hole")
  }
  // the vertex below each corner of the rim, and the edge between them
  let below : Map[Int32, (Int32, Int32)] = Map([])
  for wall in prism.sides {
    for q in at(at(cavity.faces, wall).loops, 0) {
      let e = at(cavity.edges, q.edge)
      for ends in [e.ends, (e.ends.1, e.ends.0)] {
        if ring
          .iter()
          .any(r => (r.start(cavity) == ends.0) catch { _ => false }) &&
          !ring.iter().any(r => r.edge == q.edge) {
          below[ends.0] = (ends.1, q.edge)
        }
      }
    }
  }
  let foot = (v : Int32) => {
    guard below.get(v) is Some(x) else {
      raise Broken("a wall without its corner")
    }
    x
  }
  let drop = n.scale(-depth)
  let floor_uses : Array[DUse] = []
  let rims = ring.rev()
  for k, q in rims {
    let wall = at(prism.sides, k)
    let a = q.start(cavity)
    let b = q.end(cavity)
    let (fa, upright_a) = foot(a)
    let (fb, upright_b) = foot(b)
    let pa = at(cavity.vertices, a).point
    let pb = at(cavity.vertices, b).point
    let oa = at(cavity.vertices, fa).point
    let ob = at(cavity.vertices, fb).point
    guard place_of(at(at(cavity.faces, wall).loops, 0), r => {
        r.edge != q.edge && r.edge != upright_a && r.edge != upright_b
      })
      is Some(p) else {
      raise Broken("a wall without its foot")
    }
    let low_edge = at(at(at(cavity.faces, wall).loops, 0), p).edge
    // an upright on a round wall is measured in millimetres
    let before = at(prism.sides, (k + rims.length() - 1) % rims.length())
    let round = at(cavity.faces, wall).surface is Cylinder(..) ||
      at(cavity.faces, before).surface is Cylinder(..)
    let long = if round { 1.0 } else { tall }
    edges[upright_a] = {
      curve: Line(start=oa, end=oa + n.scale(long)),
      nurbs: None,
      interval: (0.0, depth / long),
      ends: (fa, a),
      tolerance: 2.0e-5,
    }
    let old = at(cavity.edges, q.edge)
    match at(cavity.faces, wall).surface {
      Plane(..) => {
        edges[q.edge] = {
          ..old,
          curve: Line(start=pa, end=pb),
          interval: (0.0, 1.0),
          ends: (a, b),
        }
        edges[low_edge] = {
          ..old,
          curve: Line(start=oa, end=ob),
          interval: (0.0, 1.0),
          ends: (fa, fb),
        }
      }
      _ => {
        guard old.curve is Circle(frame~, radius~) &&
          old.nurbs is Some(RationalSpline(knots~, homogeneous~)) &&
          homogeneous.length() == 3 else {
          raise NotCovered("a prism with an arc of more than one piece")
        }
        let net = if q.forward { homogeneous } else { homogeneous.rev() }
        let arc = (shift : @values.Vec3, ends : (Int32, Int32)) => {
          let center = frame.origin + shift
          let x_axis = unit_of(pa - frame.origin)
          let toward = pb - frame.origin
          let y_axis = unit_of(toward - x_axis.scale(toward.dot(x_axis)))
          let e : DEdge = {
            curve: Circle(frame={ origin: center, x_axis, y_axis, }, radius~),
            nurbs: Some(
              RationalSpline(
                knots~,
                homogeneous=net.map(h => {
                  let moved : @geom.HPoint = {
                    x: h.x + shift.x * h.w,
                    y: h.y + shift.y * h.w,
                    z: h.z + shift.z * h.w,
                    w: h.w,
                  }
                  moved
                }),
              ),
            ),
            interval: (0.0, 1.0),
            ends,
            tolerance: 2.0e-5,
          }
          e
        }
        edges[q.edge] = arc(v3(0.0, 0.0, 0.0), (a, b))
        edges[low_edge] = arc(drop, (fa, fb))
      }
    }
    floor_uses.push({
      edge: low_edge,
      forward: false,
      pcurve: straight2((0.0, 1.0), v2(0.0, 0.0), v2(1.0, 0.0)),
    })
  }
  // the walls, now that every edge is in place
  for k, q in rims {
    let wall = at(prism.sides, k)
    let a = q.start(cavity)
    let (fa, upright_a) = foot(a)
    let (_, upright_b) = foot(q.end(cavity))
    let low_edge = at(floor_uses, k).edge
    let oa = at(cavity.vertices, fa).point
    let ob = at(cavity.vertices, foot(q.end(cavity)).0).point
    let from = at(cavity.faces, wall).from
    let around_wall = (place : (Int32) -> @brep.Curve2 raise DressError) => {
      let uses : Array[DUse] = [
        { edge: q.edge, forward: false, pcurve: place(q.edge), },
        { edge: upright_a, forward: false, pcurve: place(upright_a), },
        { edge: low_edge, forward: true, pcurve: place(low_edge), },
        { edge: upright_b, forward: true, pcurve: place(upright_b), },
      ]
      uses
    }
    if at(cavity.faces, wall).surface is Plane(..) {
      let surface = @brep.Surface::Plane(
        origin=oa,
        u_axis=unit_of(ob - oa),
        v_axis=n,
      )
      faces[wall] = {
        surface,
        nurbs: None,
        domain: ((0.0, (ob - oa).len()), (0.0, tall)),
        loops: [around_wall(e => plane_pcurve(surface, at(edges, e)))],
        forward: true,
        from,
      }
      continue
    }
    guard at(edges, low_edge).curve is Circle(frame~, radius~) &&
      at(edges, low_edge).nurbs is Some(RationalSpline(homogeneous~, ..)) else {
      raise Broken("a round wall without its arc")
    }
    let to = ob - frame.origin
    let turn = @det.atan2(to.dot(frame.y_axis), to.dot(frame.x_axis))
    guard turn > 0.0 else {
      raise NotCovered("a prism with an arc over half a turn")
    }
    let long = radius * turn
    let net = homogeneous.map(h => {
      let up : @geom.HPoint = {
        x: h.x + n.x * tall * h.w,
        y: h.y + n.y * tall * h.w,
        z: h.z + n.z * tall * h.w,
        w: h.w,
      }
      [h, up]
    })
    let place = (e : Int32) => {
      let interval = at(edges, e).interval
      let (u0, v0, u1, v1) = if e == q.edge {
        (0.0, depth, long, depth)
      } else if e == low_edge {
        (0.0, 0.0, long, 0.0)
      } else if e == upright_a {
        (0.0, 0.0, 0.0, depth)
      } else {
        (long, 0.0, long, depth)
      }
      straight2(interval, v2(u0, v0), v2(u1, v1))
    }
    faces[wall] = {
      surface: Cylinder(frame~, radius~),
      nurbs: Some(
        RationalSpline(
          u_knots=[0.0, 0.0, 0.0, long, long, long],
          v_knots=[0.0, 0.0, tall, tall],
          homogeneous=net,
        ),
      ),
      domain: ((0.0, long), (0.0, depth)),
      loops: [around_wall(place)],
      forward: true,
      from,
    }
  }
  // the opened end's loop, along the new edges, and the floor on a square about the section
  let middle = @brep.Surface::Plane(origin=low, u_axis=y, v_axis=x)
  let flat = floor_uses.map(q => {
    ..q,
    pcurve: plane_pcurve(middle, at(edges, q.edge)),
  })
  let ((u0, u1), (v0, v1)) = around([flat])
  let size = 1.1 * ((u1 - u0) * (u1 - u0) + (v1 - v0) * (v1 - v0)).sqrt()
  let surface = @brep.Surface::Plane(
    origin=low +
      y.scale(0.5 * (u0 + u1) - 0.5 * size) +
      x.scale(0.5 * (v0 + v1) - 0.5 * size),
    u_axis=y,
    v_axis=x,
  )
  faces[prism.floor] = {
    surface,
    nurbs: None,
    domain: ((0.0, size), (0.0, size)),
    loops: [
      floor_uses.map(q => {
        ..q,
        pcurve: plane_pcurve(surface, at(edges, q.edge)),
      }),
    ],
    forward: true,
    from: at(cavity.faces, prism.floor).from,
  }
  let old = at(cavity.faces, opened)
  faces[opened] = {
    ..old,
    loops: [
      ring.map(q => {
        edge: q.edge,
        forward: true,
        pcurve: plane_pcurve(old.surface, at(edges, q.edge)),
      }),
    ],
  }
  { ..cavity, edges, faces, }
}

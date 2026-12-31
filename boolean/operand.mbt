// Not a port (see error.mbt): an operand's record read into the engine's own form.

///|
/// A curve with a direction on a face; `angle` is the pair of chart angles at its middle,
/// NaN when it isn't known.
priv struct Strand {
  crv : Crv
  t0 : Double
  t1 : Double
  forward : Bool
  angle : @values.Vec2
}

///|
/// One edge of an operand.
priv struct Edg {
  op : Int32
  rec : @brep.Edge
  crv : Crv
  t0 : Double
  t1 : Double
  v0 : Int32
  v1 : Int32
  box : Box
  conv : Array[ArcSpan]
  /// The faces using it.
  faces : Array[Int32]
  /// Parameters where it is cut, and the vertices there.
  cuts : Array[(Double, Int32)]
  /// Its arcs, in order, and whether each runs its way.
  pieces : Array[(Int32, Bool, Double, Double)]
}

///|
/// The parameter of the record at the engine's.
fn Edg::record(self : Edg, t : Double) -> Double {
  if self.conv.is_empty() {
    t
  } else {
    spans_param(self.conv, t).0
  }
}

///|
/// One use of an edge by a loop.
priv struct Use {
  edge : Int32
  forward : Bool
  loop_ : Int32
  position : Int32
  angle : @values.Vec2
}

///|
/// One face of an operand.
priv struct Fac {
  op : Int32
  idx : Int32
  rec : @brep.Face
  srf : Srf
  map : FaceMap
  /// The record's natural normal against the surface's gradient.
  sign : Double
  /// Whether the natural normal points out of the material.
  out : Bool
  /// Its shell in the record, how many faces that has, and whether it bounds material from
  /// the outside.
  shell : (Int32, Int32, Bool)
  loops : Array[Array[Use]]
  /// Vertex loops: poles.
  points : Array[Int32]
  box : Box
  /// The middles of the angles its surface runs over.
  middle : @values.Vec2
  mut path : Array[Array[Seg]]?
  /// Vertices of the other operand in its inside.
  inside : Array[Int32]
  /// Arcs drawn into its inside.
  drawn : Array[Int32]
}

///|
/// The outward normal at a point of the face.
fn Fac::outward(self : Fac, p : @values.Vec3) -> @values.Vec3 {
  let g = self.srf.grad(p)
  if (self.sign > 0.0) == self.out {
    g
  } else {
    -g
  }
}

///|
/// The record curve as the engine's, with its spans when its parameter isn't the angle.
fn read_curve(e : @brep.Edge) -> (Crv, Array[ArcSpan]) raise BooleanError {
  let conic = (f : @brep.Frame, a : Double, b : Double) => {
    match e.nurbs {
      None =>
        Some((Crv::Conic({ o: f.origin, x: f.x_axis, y: f.y_axis, a, b, }), []))
      Some(RationalSpline(knots~, homogeneous~)) => {
        let read = (y : @values.Vec3) => {
          arc_spans(
            knots,
            homogeneous.map(h => {
              let v = along(h.xyz(), -h.w, f.origin)
              (v.dot(f.x_axis) / a, v.dot(y) / b, h.w)
            }),
          )
        }
        match read(f.y_axis) {
          Some(s) =>
            if s[0].dir > 0.0 {
              Some((Conic({ o: f.origin, x: f.x_axis, y: f.y_axis, a, b, }), s))
            } else {
              match read(-f.y_axis) {
                Some(s) =>
                  Some(
                    (
                      Conic({ o: f.origin, x: f.x_axis, y: -f.y_axis, a, b, }),
                      s,
                    ),
                  )
                None => None
              }
            }
          None => None
        }
      }
      _ => None
    }
  }
  let found = match e.curve {
    Circle(frame~, radius~) => conic(frame, radius, radius)
    Ellipse(frame~, radii~) => conic(frame, radii.0, radii.1)
    _ => None
  }
  if found is Some(c) {
    return c
  }
  let c = match e.parameters() {
    SurfaceIntersection(leader~, ..) => leader
    c => c
  }
  match c {
    Line(start~, end~) => (Line(start, end - start), [])
    Spline(knots~, points~) =>
      match SplineCrv::read(knots, points.map(hom), false) {
        Some(s) => (Spline(s), [])
        None => raise BadOperand("a spline edge of an unusable degree")
      }
    RationalSpline(knots~, homogeneous~) =>
      match SplineCrv::read(knots, homogeneous, true) {
        Some(s) => (Spline(s), [])
        None => raise BadOperand("a spline edge of an unusable degree")
      }
    Polyline(..) => raise NotCovered("an edge that is a polyline")
    Circle(..) | Ellipse(..) | SurfaceIntersection(..) =>
      raise NotCovered("an edge whose curve has a form this engine can't read")
  }
}

///|
fn flat_point(x : Double, y : Double, w : Double) -> @geom.HPoint {
  { x, y, z: 0.0, w, }
}

///|
/// A parameter-space curve, flat in space.
fn flat_curve(c : @brep.Curve2) -> SplineCrv? {
  let (knots, ctrl, rational) = match c {
    Spline(knots~, points~) =>
      (knots, points.map(p => flat_point(p.x, p.y, 1.0)), false)
    RationalSpline(knots~, homogeneous~) =>
      (knots, homogeneous.map(p => flat_point(p.x, p.y, p.z)), true)
  }
  SplineCrv::read(knots, ctrl, rational)
}

///|
/// A parameter-space curve's point, by the curve `flat_curve` gives.
fn flat_at(c : SplineCrv?, t : Double) -> @values.Vec2 {
  guard c is Some(s) else { return @values.vec2_zero }
  let p = s.spot(t)
  { x: p.x, y: p.y, }
}

///|
/// A parameter-space curve's point.
fn curve2_at(c : @brep.Curve2, t : Double) -> @values.Vec2 {
  flat_at(flat_curve(c), t)
}

///|
/// The engine's state.
priv struct Work {
  eps : Double
  verts : Array[@values.Vec3]
  cells : Map[(Int32, Int32, Int32), Array[Int32]]
  edges : Array[Edg]
  faces : Array[Fac]
  arcs : Array[Arc]
  /// Each body's box.
  boxes : Array[Box]
  /// Faces and the vertices at which an edge of the other operand goes through them.
  pierced : Array[(Int32, Int32)]
  /// The first body's seams where they run on over the second.
  seams : Array[RunOn]
  /// Where faces of the two touch along a curve.
  touches : Array[Touch]
  /// Points half way between two vertices that lie at one point of a crossing.
  near : Array[@values.Vec3]
  /// The first face of the second operand.
  split : Int32
}

///|
fn Work::new(
  eps : Double,
  split : Int32,
  near~ : Array[@values.Vec3] = [],
) -> Work {
  {
    eps,
    verts: [],
    cells: Map([]),
    edges: [],
    faces: [],
    arcs: [],
    boxes: [],
    pierced: [],
    seams: [],
    touches: [],
    near,
    split,
  }
}

///|
const CELL : Double = 0.001

///|
/// The vertex at `p`: one there within the tolerance (and `slack`, where `p` is no better
/// known), or a new one.
fn Work::vertex(self : Work, p : @values.Vec3, slack~ : Double = 0.0) -> Int32 {
  let eps = self.eps + slack
  let cell = (x : Double) => (x / CELL).floor().to_int()
  let (x0, x1) = (cell(p.x - eps), cell(p.x + eps))
  let (y0, y1) = (cell(p.y - eps), cell(p.y + eps))
  let (z0, z1) = (cell(p.z - eps), cell(p.z + eps))
  let mut best = -1
  let mut least = eps
  for x in x0..<(x1 + 1) {
    for y in y0..<(y1 + 1) {
      for z in z0..<(z1 + 1) {
        if self.cells.get((x, y, z)) is Some(here) {
          for v in here {
            let d = self.verts[v].dist(p)
            if d <= least {
              least = d
              best = v
            }
          }
        }
      }
    }
  }
  if best >= 0 {
    return best
  }
  let v = self.verts.length()
  self.verts.push(p)
  let key = (cell(p.x), cell(p.y), cell(p.z))
  match self.cells.get(key) {
    Some(here) => here.push(v)
    None => self.cells[key] = [v]
  }
  v
}

///|
/// Two corners of a record, a real distance apart, that came to one vertex though no short edge
/// between them gives way for it: a thin body would lose its thickness there.
fn melts(b : @brep.Brep, verts : Array[Int32]) -> @values.Vec3? {
  let first : Map[Int32, Int32] = Map([])
  for i, v in verts {
    guard first.get(v) is Some(j) else {
      first[v] = i
      continue
    }
    if b.vertices[i].point.dist(b.vertices[j].point) > 1.0e-7 &&
      !b.edges
      .iter()
      .any(e => {
        let (x, y) = e.vertices
        x != y &&
        (x == i || y == i) &&
        verts.get(x) == Some(v) &&
        verts.get(y) == Some(v)
      }) {
      return Some(b.vertices[i].point)
    }
  }
  None
}

///|
/// One body, to look at: at its own tolerance, or finer where that can't tell its corners apart.
fn look_at(b : @brep.Brep) -> Work raise BooleanError {
  let read = (eps : Double) => {
    let work = Work::new(eps, b.faces.length())
    work.read(b, 0)
    work
  }
  read(dmax(b.tolerance, 2.0e-5)) catch {
    Ambiguous(_) as e => read(FINE) catch { _ => raise e }
    e => raise e
  }
}

///|
/// Reads one operand into the state.
fn Work::read(
  self : Work,
  b : @brep.Brep,
  op : Int32,
) -> Unit raise BooleanError {
  b.validate() catch {
    e => raise BadOperand(e.to_string())
  }
  let outer = Array::make(b.shells.length(), false)
  for i, r in b.regions {
    if i > 0 &&
      !r.void_ &&
      r.shells.get(0) is Some(s) &&
      s >= 0 &&
      s < outer.length() {
      outer[s] = true
    }
  }
  let forward : Array[Bool?] = Array::make(b.faces.length(), None)
  let shell_of = Array::make(b.faces.length(), (0, 0, false))
  for k, s in b.shells {
    match s {
      Faces(faces~, wires~) => {
        if !wires.is_empty() {
          raise BadOperand("a shell with loose edges in it")
        }
        for f in faces {
          if forward[f.face] is Some(_) {
            raise BadOperand("a face with material on both sides")
          }
          forward[f.face] = Some(f.forward)
          shell_of[f.face] = (k, faces.length(), outer[k])
        }
      }
      Wire(..) | Vertex(..) => raise BadOperand("a loose edge or vertex")
    }
  }
  let verts = b.vertices.map(v => self.vertex(v.point))
  if self.eps > FINE && melts(b, verts) is Some(p) {
    raise Ambiguous(
      "two corners of one body near \{show_point(p)} are closer than the tolerance",
    )
  }
  let first_edge = self.edges.length()
  let first_face = self.faces.length()
  let body = Box::new()
  for i, e in b.edges {
    let (crv, conv) = read_curve(e)
    let (t0, t1) = if conv.is_empty() {
      e.interval
    } else {
      (spans_angle(conv, e.interval.0), spans_angle(conv, e.interval.1))
    }
    if !(t0 < t1) {
      raise BadOperand("edge \{i} runs over nothing")
    }
    let slack = dmax(e.tolerance, self.eps) * 4.0
    for end in [(t0, e.vertices.0), (t1, e.vertices.1)] {
      if !(crv.at(end.0).dist(b.vertices[end.1].point) <= slack) {
        raise BadOperand("edge \{i} doesn't end at its vertex")
      }
    }
    let box = crv.bounds(t0, t1)
    body.join(box)
    self.edges.push({
      op,
      rec: e,
      crv,
      t0,
      t1,
      v0: verts[e.vertices.0],
      v1: verts[e.vertices.1],
      box,
      conv,
      faces: [],
      cuts: [],
      pieces: [],
    })
  }
  for i, f in b.faces {
    let (srf, map, sign) = read_surface(f)
    guard forward[i] is Some(out) else {
      raise BadOperand("a face in no shell")
    }
    let loops = []
    let points = []
    let box = Box::new()
    for l in f.loops {
      match l {
        Vertex(vertex~) => points.push(verts[vertex])
        Edges(edges~) => {
          let uses = []
          for k, u in edges {
            let id = first_edge + u.edge
            let e = self.edges[id]
            box.join(e.box)
            let mid = 0.5 * (e.t0 + e.t1)
            let flat = flat_curve(u.pcurve)
            let uv = flat_at(flat, e.record(mid))
            let angle = map.angle_at(uv)
            if !(srf is Other(_)) {
              let p = e.crv.at(mid)
              let off = srf.dist(p).abs()
              let slack = 4.0 * dmax(e.rec.tolerance, self.eps)
              if !(off <= slack) {
                raise BadOperand("edge \{u.edge} lies off face \{i}")
              }
              // its curve in the face's parameters tells the turn it is on: a wild one is no
              // hint
              if map.point(srf, uv) is Some(q) && !(q.dist(p) <= slack + 1.0e-2) {
                raise BadOperand(
                  "edge \{u.edge} has no such curve on face \{i}",
                )
              }
              if e.crv is Spline(_) {
                // every span, as one damaged point moves a few of them only
                let st = e.crv.stations(e.t0, e.t1, 24)
                for j in 1..<st.length() {
                  let t = 0.5 * (st[j - 1] + st[j])
                  let p = e.crv.at(t)
                  if !(srf.dist(p).abs() <= slack) {
                    raise BadOperand("edge \{u.edge} lies off face \{i}")
                  }
                  let uv = flat_at(flat, e.record(t))
                  if map.point(srf, uv) is Some(q) &&
                    !(q.dist(p) <= slack + 1.0e-2) {
                    raise BadOperand(
                      "edge \{u.edge} has no such curve on face \{i}",
                    )
                  }
                }
              }
            }
            uses.push({
              edge: id,
              forward: u.forward,
              loop_: loops.length(),
              position: k,
              angle,
            })
            if !e.faces.contains(first_face + i) {
              e.faces.push(first_face + i)
            }
          }
          loops.push(uses)
        }
      }
    }
    match srf {
      Sphere(a, r~) => {
        // the whole ball's box: a cap reaches past its rim
        let d = @values.vec3(r, r, r)
        box.add(a.o - d)
        box.add(a.o + d)
      }
      Torus(a, big~, r~) => {
        // the whole ring's box, and no more than the net's
        let hull = Box::new()
        net_box(f, hull)
        let reach = (c : Double) => {
          big * dmax((1.0 - c) * (1.0 + c), 0.0).sqrt() + r
        }
        let d = @values.vec3(reach(a.z.x), reach(a.z.y), reach(a.z.z))
        let ring = Box::new()
        ring.add(a.o - d)
        ring.add(a.o + d)
        box.join(ring.common(hull, 0.0))
      }
      Net(_) | Spun(_) | Cap(_) | Other(_) => net_box(f, box)
      _ =>
        for v in points {
          box.add(self.verts[v])
        }
    }
    body.join(box)
    let turns = map.angles()
    self.faces.push({
      op,
      idx: i,
      rec: f,
      srf,
      map,
      sign,
      out,
      shell: shell_of[i],
      loops,
      points,
      box,
      middle: {
        x: 0.5 * (turns.0.0 + turns.0.1),
        y: 0.5 * (turns.1.0 + turns.1.1),
      },
      path: None,
      inside: [],
      drawn: [],
    })
  }
  self.boxes.push(body)
}

///|
/// Adds a box that holds a surface the engine doesn't know: its control net's, or
/// everything.
fn net_box(f : @brep.Face, box : Box) -> Unit {
  let points = net_points(f)
  if points.is_empty() {
    box.add(@values.vec3(-1.0e30, -1.0e30, -1.0e30))
    box.add(@values.vec3(1.0e30, 1.0e30, 1.0e30))
  }
  for p in points {
    box.add(p)
  }
}

///|
/// The control points of a face's net: the surface lies in their hull. None when it has no
/// net.
fn net_points(f : @brep.Face) -> Array[@values.Vec3] {
  net_rows(f).flatten()
}

///|
/// The same, row by row.
fn net_rows(f : @brep.Face) -> Array[Array[@values.Vec3]] {
  let rows = match f.parameters() {
    RationalSpline(homogeneous~, ..) => homogeneous
    Spline(points~, ..) => points.map(row => row.map(hom))
    _ => return []
  }
  if rows.any(row => row.is_empty() || row.any(h => !(h.w > 0.0))) {
    return []
  }
  rows.map(row => row.map(h => h.xyz().scale(1.0 / h.w)))
}

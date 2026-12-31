// Ported from solidcore-meshfit's mesh_reconstruction/faceted.rs, topology.rs and mod.rs
// (`reconstruct`): a closed mesh as a solid of straight parts with cylinders for its arcs, or else
// one whose faces are its facets, those that lie together in a plane as one.

///|
/// The tolerance of the solid's edges and corners.
const TOLERANCE : Double = 1.0e-6

///|
/// A face narrower than this is as good as none: the solid would run back along itself.
const LEAST_WIDTH : Double = 2.0e-6

///|
/// A mesh as a solid.
pub(all) struct Faceted {
  body : @brep.Brep
  volume : Double
  /// What the mesh encloses.
  mesh_volume : Double
  /// How many separate pieces the solid has, and how many hollows inside them.
  pieces : Int32
  hollows : Int32
  /// How many of the faces are cylinders. With none, all of them are the mesh's own facets.
  round : Int32
  /// Whether it was made as straight parts, with faces in their order, not facet by facet.
  parts : Bool
  /// Whether the faces are in the original's order, which its names for them go by. Of parts put
  /// together they aren't.
  in_order : Bool
}

///|
/// What to say of the solid.
pub fn Faceted::said(self : Faceted) -> String {
  let count = (n : Int32, one : String, more : String) => {
    "\{n} \{if n == 1 { one } else { more }}"
  }
  let pieces = if self.pieces == 1 {
    ""
  } else {
    " in \{self.pieces} separate pieces"
  }
  let hollows = if self.hollows == 0 {
    ""
  } else {
    " and \{count(self.hollows, "hollow", "hollows")} inside"
  }
  if self.round > 0 {
    let flat = self.body.faces.length() - self.round
    return "\{count(flat, "flat face", "flat faces")} and \{count(self.round, "cylinder", "cylinders")}\{pieces}\{hollows}."
  }
  "\{count(self.body.faces.length(), "flat face", "flat faces")}\{pieces}\{hollows}: the mesh's own facets, those in one plane joined. What was round stays in flat strips."
}

///|
/// A part of the mesh that hangs together: its faces and triangles, and what they enclose, which is
/// less than nothing for the wall of a hollow.
priv struct Hull {
  faces : Array[Int32]
  triangles : Array[Int32]
  volume : Double
}

///|
fn Mesh::hulls(
  self : Mesh,
  edges : Map[Int64, Array[Int32]],
  flats : Flats,
) -> Array[Hull] raise Refused {
  let seen = Array::make(self.triangles.length(), false)
  let taken = Array::make(flats.normals.length(), false)
  let hulls = []
  for seed in 0..<self.triangles.length() {
    guard !seen[seed] else { continue }
    seen[seed] = true
    let triangles = [seed]
    let faces = []
    let origin = self.points[self.triangles[seed].0]
    let mut volume = 0.0
    let mut at = 0
    while at < triangles.length() {
      let i = triangles[at]
      at += 1
      let t = self.triangles[i]
      volume += (self.points[t.0] - origin).dot(
        (self.points[t.1] - origin).cross(self.points[t.2] - origin),
      )
      if !taken[flats.of[i]] {
        taken[flats.of[i]] = true
        faces.push(flats.of[i])
      }
      for s in sides(t) {
        for j in edges.get_or_default(edge(s.0, s.1), []) {
          if !seen[j] {
            seen[j] = true
            triangles.push(j)
          }
        }
      }
    }
    guard @values.is_finite(volume) && volume != 0.0 else {
      raise Refused("a closed part of the mesh encloses nothing")
    }
    faces.sort()
    hulls.push({ faces, triangles, volume: volume / 6.0, })
  }
  hulls
}

///|
/// How often the triangles go round a point: 1 inside, 0 outside.
fn Mesh::winding(self : Mesh, triangles : Array[Int32], q : Vec3) -> Double {
  let mut angle = 0.0
  for i in triangles {
    let t = self.triangles[i]
    let a = self.points[t.0] - q
    let b = self.points[t.1] - q
    let c = self.points[t.2] - q
    let (la, lb, lc) = (a.len(), b.len(), c.len())
    let over = a.dot(b.cross(c))
    let under = la * lb * lc + a.dot(b) * lc + b.dot(c) * la + c.dot(a) * lb
    angle += 2.0 * @det.atan2(over, under)
  }
  angle / (4.0 * 3.141592653589793)
}

///|
/// For each hull the hollows in it: each is in the smallest hull that goes round it.
fn Mesh::nested(
  self : Mesh,
  hulls : Array[Hull],
) -> Array[Array[Int32]] raise Refused {
  let within : Array[Array[Int32]] = Array::makei(hulls.length(), _ => [])
  let outer = []
  for i, hull in hulls {
    if hull.volume > 0.0 {
      outer.push(i)
    }
  }
  outer.sort_by((a, b) => {
    match hulls[a].volume.compare(hulls[b].volume) {
      0 => a.compare(b)
      order => order
    }
  })
  let boxes : Map[Int32, (Vec3, Vec3)] = Map([])
  if outer.length() < hulls.length() {
    for o in outer {
      let first = self.points[self.triangles[hulls[o].triangles[0]].0]
      let mut lo = first
      let mut hi = first
      for i in hulls[o].triangles {
        let t = self.triangles[i]
        for v in [t.0, t.1, t.2] {
          let p = self.points[v]
          lo = @values.vec3(lo.x.fmin(p.x), lo.y.fmin(p.y), lo.z.fmin(p.z))
          hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
        }
      }
      boxes[o] = (lo, hi)
    }
  }
  for i, hull in hulls {
    guard hull.volume < 0.0 else { continue }
    let q = self.points[self.triangles[hull.triangles[0]].0]
    let mut home = -1
    for o in outer {
      guard boxes.get(o) is Some((lo, hi)) &&
        q.x >= lo.x &&
        q.y >= lo.y &&
        q.z >= lo.z &&
        q.x <= hi.x &&
        q.y <= hi.y &&
        q.z <= hi.z else {
        continue
      }
      if self.winding(hulls[o].triangles, q).abs() > 0.5 {
        home = o
        break
      }
    }
    guard home >= 0 else {
      raise Refused(
        "a part of the mesh is inside out, and not a hollow in another part",
      )
    }
    within[home].push(i)
  }
  within
}

///|
/// Two directions in a plane.
fn axes(normal : Vec3) -> (Vec3, Vec3)? {
  let start = if normal.z.abs() > 0.9 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(0.0, 0.0, 1.0).cross(normal)
  }
  guard unit(start - normal.scale(start.dot(normal))) is Some(x) &&
    unit(normal.cross(x)) is Some(y) else {
    return None
  }
  Some((x, y))
}

///|
/// The edges of the solid so far, by their corners.
priv struct Edges {
  list : Array[@brep.Edge]
  known : Map[Int64, Int32]
}

///|
/// One face with its loops; its uses of edges are entered in `edges`.
fn Mesh::face(
  self : Mesh,
  loops : Array[Array[Int32]],
  normal : Vec3,
  number : Int32,
  edges : Edges,
) -> @brep.Face raise Refused {
  guard axes(normal) is Some((x, y)) else {
    raise Refused("a face of the mesh has no direction")
  }
  let origin = self.points[loops[0][0]]
  let flat = (v : Int32) => {
    let d = self.points[v] - origin
    @values.vec2(d.dot(x), d.dot(y))
  }
  let inf = 1.0 / 0.0
  let mut lo = @values.vec2(inf, inf)
  let mut hi = @values.vec2(-inf, -inf)
  let mut area = 0.0
  for chain in loops {
    for i, v in chain {
      let p = flat(v)
      let q = flat(chain[(i + 1) % chain.length()])
      lo = @values.vec2(lo.x.fmin(p.x), lo.y.fmin(p.y))
      hi = @values.vec2(hi.x.fmax(p.x), hi.y.fmax(p.y))
      area += (p.x * q.y - p.y * q.x) / 2.0
    }
  }
  let size = @det.hypot(hi.x - lo.x, hi.y - lo.y)
  guard lo.x < hi.x && lo.y < hi.y && area > LEAST_WIDTH * size else {
    let short = (x : Double) => (x * 1000.0).round() / 1000.0
    raise Refused(
      "the mesh has a flat face that is as good as a line, at (\{short(origin.x)}, \{short(origin.y)}, \{short(origin.z)})",
    )
  }
  let out = []
  for l, chain in loops {
    let uses : Array[@brep.OrientedEdge] = []
    for position, a in chain {
      let b = chain[(position + 1) % chain.length()]
      let i = match edges.known.get(edge(a, b)) {
        Some(i) => i
        None => {
          let i = edges.list.length()
          edges.known[edge(a, b)] = i
          edges.list.push({
            curve: Line(start=self.points[a], end=self.points[b]),
            nurbs: None,
            interval: (0.0, 1.0),
            vertices: (a, b),
            tolerance: TOLERANCE,
            uses: [],
          })
          i
        }
      }
      let forward = edges.list[i].vertices.0 == a
      edges.list[i].uses.push({
        face: number,
        loop_: l,
        position,
        upper: !forward,
      })
      let (p, q) = if forward { (flat(a), flat(b)) } else { (flat(b), flat(a)) }
      uses.push({
        edge: i,
        forward,
        pcurve: Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[p, q]),
      })
    }
    out.push(@brep.Loop::Edges(edges=uses))
  }
  {
    surface: Plane(origin~, u_axis=x, v_axis=y),
    nurbs: None,
    domain: ((lo.x, hi.x), (lo.y, hi.y)),
    loops: out,
  }
}

///|
/// A closed mesh as a solid. Where the mesh is made of outlines carried straight, corners that go
/// round an arc become a cylinder that all of them are on and whose chords stay within `tolerance`
/// of it, in mm from a millionth to 1. Else every triangle is a flat face or a part of one, together
/// with those beside it in its plane. Separate parts are pieces of one body, and a closed part
/// inside another, turned the other way, is a hollow in it.
pub fn solid(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  tolerance : Double,
) -> Faceted raise Refused {
  guard tolerance >= 1.0e-6 && tolerance <= 1.0 else {
    raise Refused("the tolerance must be from 0.000001 to 1 mm")
  }
  let mesh = weld(points, triangles, tolerance)
  if mesh.gaps(mesh.edges()) is Some(why) {
    raise Refused(why)
  }
  if mesh.shaped(tolerance) is Some((body, volume, in_order)) {
    let round = body.faces.iter().filter(f => f.surface is Cylinder(..)).count()
    return {
      body,
      volume,
      mesh_volume: mesh.volume(),
      pieces: body.regions[0].shells.length(),
      hollows: body.regions.iter().filter(r => r.void_).count(),
      round,
      parts: true,
      in_order,
    }
  }
  mesh.solid()
}

///|
fn Mesh::solid(self : Mesh) -> Faceted raise Refused {
  let edges = self.edges()
  if self.gaps(edges) is Some(why) {
    raise Refused(why)
  }
  let flats = self.flats(edges)
  let owner : Map[Int64, Int32] = Map([])
  for i, t in self.triangles {
    for s in sides(t) {
      owner[pair(s.0, s.1)] = i
    }
  }
  let members : Array[Array[Int32]] = Array::makei(flats.normals.length(), _ => {
    []
  })
  for i, face in flats.of {
    members[face].push(i)
  }
  // Shells, faces and edges are numbered as they come up: the outer shells, then the hollows.
  let hulls = self.hulls(edges, flats)
  let nested = self.nested(hulls)
  let order = []
  for i, hull in hulls {
    if hull.volume > 0.0 {
      order.push(i)
    }
  }
  let pieces = order.length()
  let regions : Array[@brep.Region] = [
    { shells: Array::makei(pieces, i => i), void_: false, },
  ]
  for piece in 0..<pieces {
    let inner = nested[order[piece]]
    let first = order.length()
    order.append(inner)
    let walls = Array::makei(inner.length(), k => first + k)
    regions.push({ shells: [piece, ..walls], void_: false, })
    for wall in walls {
      regions.push({ shells: [wall], void_: true, })
    }
  }
  let made : Edges = { list: [], known: Map([]), }
  let faces = []
  let shells : Array[@brep.Shell] = []
  // What the faces' boundaries enclose.
  let origin = self.points[0]
  let mut volume = 0.0
  for i in order {
    let sides : Array[@brep.OrientedFace] = []
    for flat in hulls[i].faces {
      let normal = flats.normals[flat]
      let loops = self.loops(self.rim(members[flat]), owner, normal)
      sides.push({ face: faces.length(), forward: true, })
      faces.push(self.face(loops, normal, faces.length(), made))
      for chain in loops {
        let first = self.points[chain[0]] - origin
        for i in 1..<(chain.length() - 1) {
          volume += first.dot(
            (self.points[chain[i]] - origin).cross(
              self.points[chain[i + 1]] - origin,
            ),
          )
        }
      }
    }
    shells.push(Faces(faces=sides, wires=[]))
  }
  volume = volume / 6.0
  let mesh_volume = self.volume()
  let size = extent(self.points)
  guard @values.is_finite(volume) &&
    mesh_volume > 0.0 &&
    volume > 0.0 &&
    (volume - mesh_volume).abs() <=
    mesh_volume * 1.0e-6 + COPLANAR * size * size else {
    raise Refused("the solid's faces don't enclose what the mesh does")
  }
  // Corners inside a flat face are none of the solid's.
  let number = Array::make(self.points.length(), -1)
  let vertices : Array[@brep.Vertex] = []
  let corner = (v : Int32) => {
    if number[v] < 0 {
      number[v] = vertices.length()
      vertices.push({ point: self.points[v], tolerance: TOLERANCE, })
    }
    number[v]
  }
  let body : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: TOLERANCE,
    regions,
    shells,
    faces,
    edges: made.list.map(e => {
      let a = corner(e.vertices.0)
      { ..e, vertices: (a, corner(e.vertices.1)), }
    }),
    vertices,
  }
  body.validate_built() catch {
    @brep.Invalid(why) =>
      raise Refused("the mesh's facets don't make a solid: \{why}")
  }
  {
    body,
    volume,
    mesh_volume,
    pieces,
    hollows: order.length() - pieces,
    round: 0,
    parts: false,
    in_order: true,
  }
}

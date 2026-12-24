// Offset surfaces: `offset_surface_with`, `picked` of
// crates/kernel-solidcore/src/surface_offset.rs and `offset_faces_joined` of
// crates/kernel-solidcore/src/surfaces.rs with their checks and messages. New in this port: the
// moving of flat faces and cylinder walls and the joining of flat ones at their corners, which
// the original leaves to SMLib; faces/sheets.mbt moves and joins the others.

///|
/// What becomes of the sharp edges between faces that move.
#derive(Eq)
pub(all) enum OffsetCorners {
  /// Each face is lengthened or cut to meet its neighbour.
  Extended
  /// Each face moves on its own.
  Apart
}

///|
/// The faces `faces` of `body` copied `distance` out along the way they face (against it when
/// negative) as a new sheet. Each face of the result is the `Offset` of the one it came from,
/// new: the original's names are `F<id>:inner(<face name>)`.
///
/// Covered: any face at a distance of zero, flat faces and walls of cylinders, cones, spheres
/// and tori at any other, sharp corners between them `Extended`;
/// spline faces that cover their nets.
pub fn offset_surface(
  body : @brep.Brep,
  faces : Array[Int32],
  distance : Double,
  tolerance~ : Double = 0.01,
  corners~ : OffsetCorners = Apart,
) -> Made raise SurfacesError {
  if !(distance.is_finite() && distance.abs() < 1.0e6) {
    raise Refused("the offset distance must be finite")
  }
  if !(tolerance.is_finite() && tolerance >= 1.0e-6 && tolerance <= 10.0) {
    raise Refused("the offset tolerance must be 0.000001…10 mm")
  }
  let picked : Array[Int32] = []
  for i in faces {
    if i < 0 || i >= body.faces.length() {
      raise Refused("no such face")
    }
    if !picked.contains(i) {
      picked.push(i)
    }
  }
  if picked.is_empty() {
    raise Refused("pick the faces to offset")
  }
  let from = (i : Int32) => {
    (
      { origins: [Offset(operand=0, face=i)], change: Generated, } :
      @brep.FaceHistory)
  }
  let net = Net::new(0.0)
  let numbers = net.add(body, i => {
    if picked.contains(i) {
      Some(from(i))
    } else {
      None
    }
  })
  if distance == 0.0 {
    return net.made()
  }
  // the faces two picked ones meet in, and how they turn there
  let of = net.regions(Map([]))
  let sharp : Map[Int32, Bool] = Map([])
  // the edges between neighbours that face different ways
  let apart : Array[Int32] = []
  if corners is Extended {
    let sides : Map[Int32, Array[(Int32, NUse)]] = Map([])
    for i, f in net.faces {
      for l in f.loops {
        for u in l {
          match sides.get(u.edge) {
            Some(list) => list.push((i, u))
            None => sides[u.edge] = [(i, u)]
          }
        }
      }
    }
    for e, list in sides {
      if list.length() < 2 {
        continue
      }
      guard list is [(i, a), (j, b)] else {
        raise NotCovered("an edge three faces share")
      }
      if i == j {
        continue
      }
      let f = at(net.faces, i)
      let g = at(net.faces, j)
      let against = (a.forward == b.forward) == (f.forward == g.forward)
      let mut turn = 0.0
      for s in at(net.edges, e).samples(8) {
        let n = f.facing(s.1)
        let m = g.facing(s.1).scale(if against { -1.0 } else { 1.0 })
        turn = fmax(turn, @det.atan2(n.cross(m).len(), n.dot(m)))
      }
      if against {
        // (whether the original takes such an edge for a sharp one isn't known here)
        if turn <= 1.0e-3 {
          raise NotCovered(
            "offsetting faces that run smoothly on and face different ways",
          )
        }
        apart.push(e)
      }
      if turn > 1.0e-3 {
        sharp[at(of, i)] = true
      }
    }
  }
  let notes = []
  let out = Net::new(net.tolerance)
  let alone = []
  let mut joined = false
  let groups : Array[Int32] = []
  for r in of {
    if !groups.contains(r) {
      groups.push(r)
    }
  }
  for r in groups {
    let mine = []
    for i, q in of {
      if q == r {
        mine.push(i)
      }
    }
    if !sharp.contains(r) {
      alone.append(mine)
      continue
    }
    // the faces' own numbers in the body, and their names as picked
    let number = (k : Int32) => {
      match at(net.faces, k).from.origins {
        [Offset(face~, ..)] => face
        _ => k
      }
    }
    let names = []
    for p in picked {
      if mine.iter().any(k => number(k) == p) {
        names.push(p.to_string())
      }
    }
    // the first edge, the faces walked as picked, whose two face different ways
    let walked = []
    for p in picked {
      for k in mine {
        if number(k) != p {
          continue
        }
        let f = at(net.faces, k)
        for l in f.loops {
          let uses = l.map(u => u.edge)
          if !f.forward {
            uses.rev_in_place()
          }
          walked.append(uses)
        }
      }
    }
    if walked.iter().find_first(e => apart.contains(e)) is Some(e) {
      let edge = match numbers.search(Some(e)) {
        Some(edge) => "the faces either side of edge \{edge}"
        None => "two neighbouring faces"
      }
      notes.push(
        "faces \{names.join(", ")} kept apart: \{edge} face different ways, so their offsets cannot be joined there; Reverse Normal on one of them joins them",
      )
      alone.append(mine)
      continue
    }
    let mitred = net.mitred(mine, distance) catch {
      NotCovered(_) => Joined(net.moved_turned(mine, distance))
      e => raise e
    }
    match mitred {
      Joined(part) => {
        joined = true
        out.join(part)
      }
      Vanishes(face, hair) => {
        let why = if hair {
          "the joined offset could not be closed: a face closes to nothing there"
        } else {
          "joined, nothing of face \{number(face)}'s offset would be left"
        }
        notes.push("faces \{names.join(", ")} kept apart: \{why}")
        alone.append(mine)
      }
    }
  }
  alone.sort()
  let loose = Net::new(net.tolerance)
  for k in alone {
    if at(net.faces, k).on_net() {
      loose.join(net.moved_skin(k, distance))
      continue
    }
    loose.join(
      net.moved_face(k, distance) catch {
        NotCovered(_) => net.moved_turned([k], distance)
        e => raise e
      },
    )
  }
  if alone.length() > 1 {
    // smooth neighbours still share their edge
    loose.sew(tolerance)
    let first : Map[Int32, Int32] = Map([])
    for i, f in loose.faces {
      for l in f.loops {
        for u in l {
          match first.get(u.edge) {
            None => first[u.edge] = i
            Some(j) =>
              if i != j && !net.share_an_edge(at(alone, i), at(alone, j)) {
                raise NotCovered("offsets of faces apart that meet one another")
              }
          }
        }
      }
    }
  }
  if joined {
    out.join(loose)
    return out.made(notes~)
  }
  loose.made(notes~)
}

///|
fn Net::share_an_edge(
  self : Net,
  i : Int32,
  j : Int32,
) -> Bool raise SurfacesError {
  let edges : Map[Int32, Bool] = Map([])
  for l in at(self.faces, i).loops {
    for u in l {
      edges[u.edge] = true
    }
  }
  at(self.faces, j).loops
  .iter()
  .any(l => l.iter().any(u => edges.contains(u.edge)))
}

///|
/// Adds all of another net's parts.
fn Net::join(self : Net, other : Net) -> Unit {
  let v = self.vertices.length()
  let e = self.edges.length()
  self.tolerance = fmax(self.tolerance, other.tolerance)
  self.vertices.append(other.vertices)
  for x in other.edges {
    self.edges.push({ ..x, ends: (x.ends.0 + v, x.ends.1 + v), })
  }
  for f in other.faces {
    self.faces.push({
      ..f,
      loops: f.loops.map(l => l.map(u => { ..u, edge: u.edge + e, })),
    })
  }
}

///|
/// The unit direction a face faces at `p`, a point of it.
fn NFace::facing(
  self : NFace,
  p : @values.Vec3,
) -> @values.Vec3 raise SurfacesError {
  let n = match self.surface {
    Plane(u_axis~, v_axis~, ..) => u_axis.cross(v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (u_point - origin).cross(v_point - origin)
    Cylinder(frame~, ..) => {
      let z = unit_of(frame.x_axis.cross(frame.y_axis))
      let d = p - frame.origin
      let out = d - z.scale(d.dot(z))
      if self.leaves_axis() {
        out
      } else {
        -out
      }
    }
    Cone(..) | Sphere(..) | Torus(..) => return self.turned_facing(p)
    s => raise NotCovered("offsetting a face on \{kind_of(s)}")
  }
  let n = unit_of(n)
  if self.forward {
    n
  } else {
    -n
  }
}

///|
/// `facing` for a cone, sphere or torus: along its distance's gradient or against it, as its
/// own parameters run.
fn NFace::turned_facing(
  self : NFace,
  p : @values.Vec3,
) -> @values.Vec3 raise SurfacesError {
  let out = (p : @values.Vec3) => {
    match self.surface {
      Sphere(frame~, ..) => p - frame.origin
      Torus(frame~, major_radius~, ..) => {
        let z = unit_of(frame.x_axis.cross(frame.y_axis))
        let d = p - frame.origin
        d - unit_of(d - z.scale(d.dot(z))).scale(major_radius)
      }
      Cone(frame~, half_angle~, ..) => {
        let z = unit_of(frame.x_axis.cross(frame.y_axis))
        let d = p - frame.origin
        unit_of(d - z.scale(d.dot(z))).scale(@det.cos(half_angle)) -
        z.scale(@det.sin(half_angle))
      }
      s => raise NotCovered("offsetting a face on \{kind_of(s)}")
    }
  }
  let ((u0, u1), (v0, v1)) = self.domain
  let (q, du, dv) = surface_at(
    self.parameters(),
    u0 * 0.6 + u1 * 0.4,
    v0 * 0.6 + v1 * 0.4,
  )
  let n = unit_of(out(p))
  if (du.cross(dv).dot(out(q)) > 0.0) == self.forward {
    n
  } else {
    -n
  }
}

///|
/// Whether a cylinder face's own parameters turn so that its normal leaves the axis: a wall
/// swept over an arc that runs clockwise has it point to the axis.
fn NFace::leaves_axis(self : NFace) -> Bool raise SurfacesError {
  guard self.surface is Cylinder(frame~, ..) else { return true }
  guard self.nurbs is Some(s) else { return true }
  let ((u0, u1), (v0, v1)) = self.domain
  let (p, du, dv) = surface_at(s, (u0 + u1) / 2.0, (v0 + v1) / 2.0)
  let z = unit_of(frame.x_axis.cross(frame.y_axis))
  let d = p - frame.origin
  du.cross(dv).dot(d - z.scale(d.dot(z))) > 0.0
}

///|
/// Where the points of a face's surface go when it moves by `d` the way it faces, and the
/// surface it becomes: an even map of all of space, flat or square to the axis.
fn NFace::carrier(
  self : NFace,
  d : Double,
) -> ((@values.Vec3) -> @values.Vec3, @brep.Surface) raise SurfacesError {
  match self.surface {
    Plane(..) | PlaneThrough(..) => {
      let h = self.facing(v3(0.0, 0.0, 0.0)).scale(d)
      (p => p + h, moved_plane(self.surface, h))
    }
    Cylinder(frame~, radius~) => {
      let to = if self.forward == self.leaves_axis() {
        radius + d
      } else {
        radius - d
      }
      if !(to > 1.0e-6 * radius) {
        raise NotCovered("moving a cylinder's wall past its axis")
      }
      let z = unit_of(frame.x_axis.cross(frame.y_axis))
      let k = to / radius
      (
        p => {
          let foot = frame.origin + z.scale((p - frame.origin).dot(z))
          foot + (p - foot).scale(k)
        },
        Cylinder(frame~, radius=to),
      )
    }
    s => raise NotCovered("offsetting a face on \{kind_of(s)}")
  }
}

///|
/// An edge carried by such a map.
fn NEdge::carried(
  self : NEdge,
  map : (@values.Vec3) -> @values.Vec3,
  ends : (Int32, Int32),
) -> NEdge raise SurfacesError {
  if self.curve is Line(start~, end~) {
    return {
      ..self,
      curve: Line(start=map(start), end=map(end)),
      nurbs: None,
      ends,
    }
  }
  let form = self.form()
  edge_along(
    { ..form, points: form.points.map(p => hp(map(plain(p)), p.w)), },
    ends,
    self.tolerance,
  )
}

///|
/// A face's spline form carried by such a map.
fn NFace::carried_net(
  self : NFace,
  map : (@values.Vec3) -> @values.Vec3,
) -> @brep.Surface? raise SurfacesError {
  match self.nurbs {
    None => None
    Some(Spline(u_knots~, v_knots~, points~)) =>
      Some(Spline(u_knots~, v_knots~, points=points.map(r => r.map(map))))
    Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) =>
      Some(
        RationalSpline(
          u_knots~,
          v_knots~,
          homogeneous=homogeneous.map(r => r.map(p => hp(map(plain(p)), p.w))),
        ),
      )
    Some(s) => raise NotCovered("offsetting a face on \{kind_of(s)}")
  }
}

///|
/// Face `k` alone, moved by `d` the way it faces.
fn Net::moved_face(
  self : Net,
  k : Int32,
  d : Double,
) -> Net raise SurfacesError {
  let f = at(self.faces, k)
  let out = Net::new(self.tolerance)
  let (map, surface) = f.carrier(d)
  let vertex : Map[Int32, Int32] = Map([])
  let edge : Map[Int32, Int32] = Map([])
  let vertex_of = (v : Int32) => {
    match vertex.get(v) {
      Some(n) => n
      None => {
        let n = out.vertices.length()
        let old = at(self.vertices, v)
        out.vertices.push({ ..old, point: map(old.point), })
        vertex[v] = n
        n
      }
    }
  }
  let loops = f.loops.map(l => {
    l.map(u => {
      let n = match edge.get(u.edge) {
        Some(n) => n
        None => {
          let e = at(self.edges, u.edge)
          let ends = (vertex_of(e.ends.0), vertex_of(e.ends.1))
          let n = out.edges.length()
          out.edges.push(e.carried(map, ends))
          edge[u.edge] = n
          n
        }
      }
      { ..u, edge: n, }
    })
  })
  out.faces.push({ ..f, surface, nurbs: f.carried_net(map), loops, })
  out
}

///|
/// The whole sheet moved by `d` the way its faces face, every vertex and edge keeping its
/// number. Faces that meet at an edge must run smoothly on from one another there.
fn Net::moved_whole(self : Net, d : Double) -> Net raise SurfacesError {
  let out = Net::new(self.tolerance)
  let vertices : Array[@brep.Vertex?] = self.vertices.map(_ => None)
  let edges : Array[NEdge?] = self.edges.map(_ => None)
  for f in self.faces {
    let (map, surface) = f.carrier(d)
    for l in f.loops {
      for u in l {
        let e = at(self.edges, u.edge)
        for v in [e.ends.0, e.ends.1] {
          let old = at(self.vertices, v)
          let point = map(old.point)
          match at(vertices, v) {
            None => put(vertices, v, Some({ ..old, point, }))
            Some(was) =>
              if was.point.dist(point) > 1.0e-6 {
                raise NotCovered("offsetting a sheet with a sharp edge")
              }
          }
        }
        let fresh = e.carried(map, e.ends)
        match at(edges, u.edge) {
          None => put(edges, u.edge, Some(fresh))
          Some(was) => {
            let there = was.samples(4)
            for i, s in fresh.samples(4) {
              if at(there, i).1.dist(s.1) > 1.0e-6 {
                raise NotCovered("offsetting a sheet with a sharp edge")
              }
            }
          }
        }
      }
    }
    out.faces.push({ ..f, surface, nurbs: f.carried_net(map), })
  }
  for i, v in vertices {
    out.vertices.push(
      match v {
        Some(v) => v
        None => at(self.vertices, i)
      },
    )
  }
  for i, e in edges {
    out.edges.push(
      match e {
        Some(e) => e
        None => at(self.edges, i)
      },
    )
  }
  out
}

///|
/// What joining the offsets of flat faces at their corners gives.
priv enum Mitred {
  Joined(Net)
  /// This face closes to nothing: by a hair, or by more.
  Vanishes(Int32, Bool)
}

///|
/// The flat faces `mine` moved by `d` as one sheet.
fn Net::mitred(
  self : Net,
  mine : Array[Int32],
  d : Double,
) -> Mitred raise SurfacesError {
  let count = self.uses()
  let normal : Map[Int32, @values.Vec3] = Map([])
  let at_vertex : Map[Int32, Array[Int32]] = Map([])
  let rims : Map[Int32, Array[(Int32, @values.Vec3)]] = Map([])
  for i in mine {
    let f = at(self.faces, i)
    guard f.surface is (Plane(..) | PlaneThrough(..)) else {
      raise NotCovered("joining the offsets of curved faces at a sharp corner")
    }
    normal[i] = f.facing(v3(0.0, 0.0, 0.0))
    for l in f.loops {
      for u in l {
        let e = at(self.edges, u.edge)
        guard e.curve is Line(..) else {
          raise NotCovered("joining offsets of faces with curved sides")
        }
        let p = at(self.vertices, e.ends.0).point
        let q = at(self.vertices, e.ends.1).point
        for v in [e.ends.0, e.ends.1] {
          match at_vertex.get(v) {
            Some(list) => if !list.contains(i) { list.push(i) }
            None => at_vertex[v] = [i]
          }
          if at(count, u.edge) == 1 {
            match rims.get(v) {
              Some(list) => list.push((i, unit_of(q - p)))
              None => rims[v] = [(i, unit_of(q - p))]
            }
          }
        }
      }
    }
  }
  let normal_of = (i : Int32) => {
    guard normal.get(i) is Some(n) else { raise Broken("a face's normal") }
    n
  }
  let place : Map[Int32, @values.Vec3] = Map([])
  for v, list in at_vertex {
    let p = at(self.vertices, v).point
    let n1 = normal_of(at(list, 0))
    let mut second : @values.Vec3? = None
    for i in list {
      let n = normal_of(i)
      if second is None && n.cross(n1).len() > 1.0e-3 {
        second = Some(n)
      }
    }
    let moved = match second {
      None => p + n1.scale(d)
      Some(n2) => {
        let c = n1.cross(n2)
        let cc = c.dot(c)
        let mut third : @values.Vec3? = None
        for i in list {
          let n = normal_of(i)
          if third is None && (n.dot(c) / cc.sqrt()).abs() > 1.0e-3 {
            third = Some(n)
          }
        }
        // the point of both planes nearest `p`
        let mitre = p + (n2.cross(c) + c.cross(n1)).scale(d / cc)
        let rim = rims.get_or_default(v, [])
        match third {
          Some(n3) => {
            if !rim.is_empty() {
              raise NotCovered("an open corner of three offsets")
            }
            let t = (d - (mitre - p).dot(n3)) / c.dot(n3)
            mitre + c.scale(t)
          }
          None => {
            let mut found : @values.Vec3? = None
            for x in rim {
              let (i, t) = x
              let start = p + normal_of(i).scale(d)
              // where the moved side meets the mitre line, both in one plane
              let w = t.cross(c)
              let ww = w.dot(w)
              if ww <= 1.0e-12 * cc {
                raise NotCovered("a side that runs along its own mitre")
              }
              let q = start + t.scale((mitre - start).cross(c).dot(w) / ww)
              match found {
                None => found = Some(q)
                Some(o) =>
                  if o.dist(q) > 1.0e-7 {
                    raise NotCovered(
                      "offsets whose sides end apart along their mitre",
                    )
                  }
              }
            }
            match found {
              Some(q) => q
              None => mitre
            }
          }
        }
      }
    }
    for i in list {
      let off = (moved - p).dot(normal_of(i)) - d
      if off.abs() > 1.0e-7 {
        raise NotCovered("a corner the offsets of more than three faces miss")
      }
    }
    place[v] = moved
  }
  let place_of = (v : Int32) => {
    guard place.get(v) is Some(p) else { raise Broken("a corner's place") }
    p
  }
  // sides that turned round
  let mut gone : (Int32, Bool)? = None
  let mut other = false
  for i in mine {
    let f = at(self.faces, i)
    let mut turned = 0
    let mut worst = 0.0
    let mut sides = 0
    for l in f.loops {
      for u in l {
        sides += 1
        let e = at(self.edges, u.edge)
        let p = at(self.vertices, e.ends.0).point
        let q = at(self.vertices, e.ends.1).point
        let way = unit_of(q - p)
        let left = (place_of(e.ends.1) - place_of(e.ends.0)).dot(way)
        if left <= 1.0e-6 {
          turned += 1
          worst = fmax(worst, -left)
        }
      }
    }
    if turned > 0 {
      if sides == 4 && turned == 2 {
        // a strip turned over whole
        if gone is None {
          gone = Some((i, worst <= 0.01))
        }
      } else {
        other = true
      }
    }
  }
  if gone is Some((i, hair)) && !other {
    return Vanishes(i, hair)
  }
  if gone is Some(_) || other {
    raise NotCovered("joined offsets that close a side to nothing")
  }
  let out = Net::new(self.tolerance)
  let vertex : Map[Int32, Int32] = Map([])
  let edge : Map[Int32, Int32] = Map([])
  for i in mine {
    let f = at(self.faces, i)
    let surface = moved_plane(f.surface, normal_of(i).scale(d))
    guard { ..f, surface, }.chart() is Flat(o, x, y) else {
      raise Broken("a flat face")
    }
    let outline = []
    let loops = f.loops.map(l => {
      let ring = []
      let uses = l.map(u => {
        let n = match edge.get(u.edge) {
          Some(n) => n
          None => {
            let e = at(self.edges, u.edge)
            let number = (v : Int32) => {
              match vertex.get(v) {
                Some(n) => n
                None => {
                  let n = out.vertices.length()
                  let old = at(self.vertices, v)
                  out.vertices.push({ ..old, point: place_of(v), })
                  vertex[v] = n
                  n
                }
              }
            }
            let ends = (number(e.ends.0), number(e.ends.1))
            let n = out.edges.length()
            out.edges.push({
              curve: Line(start=place_of(e.ends.0), end=place_of(e.ends.1)),
              nurbs: None,
              interval: (0.0, 1.0),
              ends,
              tolerance: e.tolerance,
            })
            edge[u.edge] = n
            n
          }
        }
        let pcurve = at(out.edges, n).form().on_plane(o, x, y)
        ring.push(pcurve_at(pcurve, if u.forward { 0.0 } else { 1.0 }).0)
        ({ ..u, edge: n, pcurve, } : NUse)
      })
      outline.push(ring)
      uses
    })
    if crosses_itself(outline) {
      raise NotCovered("joined offsets whose sides cross")
    }
    guard uv_box(loops) is Some(domain) else {
      raise Broken("a face with no size")
    }
    out.faces.push({ ..f, surface, nurbs: None, domain, loops, })
  }
  Joined(out)
}

///|
/// Whether straight-sided loops touch or cross one another or themselves.
fn crosses_itself(
  loops : Array[Array[@values.Vec2]],
) -> Bool raise SurfacesError {
  let sides : Array[(@values.Vec2, @values.Vec2, Int32, Int32, Int32)] = []
  for l, ring in loops {
    let n = ring.length()
    for i in 0..<n {
      sides.push((at(ring, i), at(ring, (i + 1) % n), l, i, n))
    }
  }
  for i in 0..<sides.length() {
    for j in (i + 1)..<sides.length() {
      let (a, b, l, p, n) = at(sides, i)
      let (c, d, m, q, _) = at(sides, j)
      if l == m && ((p + 1) % n == q || (q + 1) % n == p) {
        continue
      }
      // boxes apart: neither meets the other, in line or not
      if fmax(a.x, b.x) < fmin(c.x, d.x) ||
        fmax(c.x, d.x) < fmin(a.x, b.x) ||
        fmax(a.y, b.y) < fmin(c.y, d.y) ||
        fmax(c.y, d.y) < fmin(a.y, b.y) {
        continue
      }
      let s1 = (b - a).cross2(c - a) * (b - a).cross2(d - a)
      let s2 = (d - c).cross2(a - c) * (d - c).cross2(b - c)
      if s1 <= 0.0 && s2 <= 0.0 {
        return true
      }
    }
  }
  false
}

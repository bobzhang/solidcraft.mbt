// The folded sheet's faces put together. New in this port: the original hands its face
// descriptions (`FaceSpec` in crates/doc/src/sheet_surface_fold.rs) to the kernel, which sews
// them. Taken from the port's own `surfaces/net.mbt`.

///|
/// A curve in B-spline form.
priv struct Form {
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
fn hp(p : @values.Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
fn plain(p : @geom.HPoint) -> @values.Vec3 {
  v3(p.x / p.w, p.y / p.w, p.z / p.w)
}

///|
/// The arc of radius `r` round `o` from the unit direction `x` toward `y` by `sweep`, its
/// parameter the angle at every quarter turn or less.
fn arc_form(
  o : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  r : Double,
  sweep : Double,
) -> Form {
  let n = arc_spans(sweep)
  let half = sweep / (2.0 * n.to_double())
  let w = @det.cos(half)
  let at = (a : Double, r : Double) => {
    let (sin, cos) = @det.sin_cos(a)
    o + x.scale(r * cos) + y.scale(r * sin)
  }
  let knots = [0.0, 0.0, 0.0]
  let points = [hp(at(0.0, r), 1.0)]
  for i in 0..<n {
    let a = 2.0 * half * i.to_double()
    let end = if i == n - 1 { sweep } else { a + 2.0 * half }
    points.push(hp(at(a + half, r / w), w))
    points.push(hp(at(end, r), 1.0))
    knots.append([end, end])
  }
  knots.push(sweep)
  { knots, points, }
}

///|
fn arc_spans(sweep : Double) -> Int32 {
  fmax((sweep / (PI / 2.0) - 1.0e-9).ceil(), 1.0).to_int()
}

///|
/// The parameter at which `arc_form(.., sweep)` has turned by `a`.
fn arc_param(sweep : Double, a : Double) -> Double {
  let n = arc_spans(sweep)
  let step = sweep / n.to_double()
  let k = fmax(0.0, fmin((a / step).floor(), n.to_double() - 1.0))
  let from = step * k
  let off = a - from - step / 2.0
  let s = @det.tan(off / 2.0) / @det.tan(step / 4.0)
  let s = fmax(-1.0, fmin(1.0, s))
  if s >= 1.0 - 1.0e-15 && k == n.to_double() - 1.0 {
    sweep
  } else {
    from + step * (s + 1.0) / 2.0
  }
}

///|
/// The piece of the form on `[a, b]`.
fn Form::part(self : Form, a : Double, b : Double) -> Form raise SheetError {
  let p = 2
  guard (self.knots.get(0), self.knots.last()) is (Some(lo), Some(hi)) &&
    a >= lo &&
    b <= hi &&
    a < b else {
    raise Broken("an arc asked for past its ends")
  }
  if a == lo && b == hi {
    return self
  }
  let (knots, points) = @nurbs.segment(p, self.knots, self.points, a, b) catch {
    e => raise NotCovered("cutting a curve: \{e.to_string()}")
  }
  { knots, points, }
}

///|
/// The image of a form on the plane through `o` along the orthonormal `x` and `y`.
fn Form::on_plane(
  self : Form,
  o : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> @brep.Curve2 {
  RationalSpline(
    knots=self.knots,
    homogeneous=self.points.map(p => {
      let q = plain(p) - o
      v3(q.dot(x) * p.w, q.dot(y) * p.w, p.w)
    }),
  )
}

///|
/// The straight trim from `p` to `q` over `interval`.
fn uv_line(
  p : @values.Vec2,
  q : @values.Vec2,
  interval : (Double, Double),
) -> @brep.Curve2 {
  let (a, b) = interval
  Spline(knots=[a, a, b, b], points=[p, q])
}

///|
priv struct NEdge {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  ends : (Int32, Int32)
  middle : @values.Vec3
  tolerance : Double
}

///|
priv struct NUse {
  edge : Int32
  forward : Bool
  pcurve : @brep.Curve2
}

///|
/// A face, its loops counter-clockwise about its surface's own normal (holes clockwise), and
/// whether the body faces the way that normal does.
priv struct NFace {
  surface : @brep.Surface
  nurbs : @brep.Surface?
  domain : ((Double, Double), (Double, Double))
  loops : Array[Array[NUse]]
  forward : Bool
}

///|
priv struct Net {
  vertices : Array[@values.Vec3]
  edges : Array[NEdge]
  faces : Array[NFace]
  /// The corners by the cube of space they lie in.
  cubes : Map[(Int64, Int64, Int64), Array[Int32]]
  /// The edges at each corner, of the first `known` of them.
  around : Array[Array[Int32]]
  mut known : Int32
}

///|
fn Net::new() -> Net {
  { vertices: [], edges: [], faces: [], cubes: Map([]), around: [], known: 0, }
}

///|
/// How near two corners of the folded sheet are one.
const WELD : Double = 1.0e-6

///|
fn Net::vertex(self : Net, p : @values.Vec3) -> Int32 {
  // All that lies too far out to count in cubes, or nowhere, is in one.
  let cube = (x : Double) => {
    if x.abs() < 1.0e15 {
      x.floor().to_int64()
    } else {
      0L
    }
  }
  let mut found : Int32? = None
  for x in cube(p.x - WELD)..<=cube(p.x + WELD) {
    for y in cube(p.y - WELD)..<=cube(p.y + WELD) {
      for z in cube(p.z - WELD)..<=cube(p.z + WELD) {
        for i in self.cubes.get((x, y, z)).unwrap_or([]) {
          if p.dist(self.vertices[i]) <= WELD && !(found is Some(k) && k < i) {
            found = Some(i)
          }
        }
      }
    }
  }
  if found is Some(i) {
    return i
  }
  let i = self.vertices.length()
  self.vertices.push(p)
  self.around.push([])
  let key = (cube(p.x), cube(p.y), cube(p.z))
  match self.cubes.get(key) {
    Some(all) => all.push(i)
    None => self.cubes[key] = [i]
  }
  i
}

///|
/// The edge between two corners whose middle is `middle`, and whether it runs from `a`.
fn Net::find(
  self : Net,
  a : Int32,
  b : Int32,
  middle : @values.Vec3,
) -> (Int32, Bool)? {
  while self.known < self.edges.length() {
    let (from, to) = self.edges[self.known].ends
    self.around[from].push(self.known)
    if to != from {
      self.around[to].push(self.known)
    }
    self.known += 1
  }
  for i in self.around[a] {
    let e = self.edges[i]
    if ((e.ends.0 == a && e.ends.1 == b) || (e.ends.0 == b && e.ends.1 == a)) &&
      e.middle.dist(middle) <= WELD * 4.0 {
      return Some((i, e.ends.0 == a))
    }
  }
  None
}

///|
fn Net::line(
  self : Net,
  p : @values.Vec3,
  q : @values.Vec3,
) -> (Int32, Bool) raise SheetError {
  let (a, b) = (self.vertex(p), self.vertex(q))
  guard a != b else { raise NotCovered("an edge of no length") }
  let middle = p.lerp(q, 0.5)
  if self.find(a, b, middle) is Some(found) {
    return found
  }
  let (start, end) = (at(self.vertices, a), at(self.vertices, b))
  self.edges.push({
    curve: Line(start~, end~),
    nurbs: None,
    interval: (0.0, 1.0),
    ends: (a, b),
    middle,
    tolerance: 1.0e-7,
  })
  (self.edges.length() - 1, true)
}

///|
/// How often the faces use each edge.
fn Net::uses(self : Net) -> Array[Int32] raise SheetError {
  let count = self.edges.map(_ => 0)
  for f in self.faces {
    for l in f.loops {
      for u in l {
        put(count, u.edge, at(count, u.edge) + 1)
      }
    }
  }
  count
}

///|
/// Which of `walls`, faces' loops each with the place of one shared edge, the outline runs into from
/// the first at the corner `v`: another face's loop has their edges there one after the other.
fn Net::visited_with(
  self : Net,
  walls : Array[(Array[NUse], Int32)],
  v : Int32,
) -> Int32? raise SheetError {
  // the edge beside the shared one at `v`
  let beside : Array[Int32] = []
  for x in walls {
    let (l, k) = x
    let u = at(l, k)
    let (a, b) = at(self.edges, u.edge).ends
    let leaves = (if u.forward { a } else { b }) == v
    let n = l.length()
    beside.push(at(l, if leaves { (k + n - 1) % n } else { (k + 1) % n }).edge)
  }
  let mut found = None
  for f in self.faces {
    for l in f.loops {
      for k, u in l {
        let next = at(l, (k + 1) % l.length())
        let (a, b) = at(self.edges, u.edge).ends
        guard (if u.forward { b } else { a }) == v else { continue }
        for j in 1..<beside.length() {
          if (u.edge == beside[0] && next.edge == beside[j]) ||
            (u.edge == beside[j] && next.edge == beside[0]) {
            guard found is None || found == Some(j) else { return None }
            found = Some(j)
          }
        }
      }
    }
  }
  found
}

///|
/// Parts of the sheet that touch along an edge, as two hems at a corner do, part there: each gets
/// an edge of its own, and corners of its own where nothing else holds them together, as the
/// original's kernel sews them. `owner` is the piece each face bounds: the two faces of one piece
/// at an edge have its metal between them. Two holes of one piece that touch part by `ring`, the
/// outline each wall stands on.
fn Net::parted(
  self : Net,
  owner : Array[Int32],
  ring : Array[Int32],
) -> Net raise SheetError {
  let count = self.uses()
  if !count.any(n => n > 2) {
    return self
  }
  let edges = self.edges.copy()
  let faces = self.faces.map(f => { ..f, loops: f.loops.map(l => l.copy()), })
  for e, n in count {
    if n <= 2 {
      continue
    }
    let touch = () => NotCovered("a sheet whose parts touch along an edge")
    guard n == 4 else { raise touch() }
    let uses = []
    for i, f in faces {
      for l in f.loops {
        for k, u in l {
          if u.edge == e {
            uses.push((at(owner, i), l, k, u.forward == f.forward, i))
          }
        }
      }
    }
    let of = if uses.all(x => x.0 == uses[0].0) { ring } else { owner }
    // a piece with two faces here, and what is left
    let mut pair : (Int32, Int32)? = None
    if uses.all(x => at(of, x.4) == at(of, uses[0].4)) {
      // one outline that comes to this point twice: the walls of one visit go together
      let walls = uses.map(x => (x.1, x.2))
      let (v, w) = at(self.edges, e).ends
      guard self.visited_with(walls, v) is Some(j) &&
        self.visited_with(walls, w) == Some(j) else {
        raise touch()
      }
      pair = Some((0, j))
    } else {
      for i in 0..<4 {
        for j in (i + 1)..<4 {
          if at(of, uses[i].4) == at(of, uses[j].4) {
            if pair is None {
              pair = Some((i, j))
            }
            if uses.filter(x => at(of, x.4) == at(of, uses[i].4)).length() != 2 {
              raise touch()
            }
          }
        }
      }
    }
    guard pair is Some((i, j)) && uses[i].3 != uses[j].3 else { raise touch() }
    let new = edges.length()
    edges.push(at(edges, e))
    for k in [i, j] {
      let (_, l, k, _, _) = uses[k]
      l[k] = { ..l[k], edge: new, }
    }
  }
  // the edges that meet at each corner, held together by the faces between them
  let ends : Array[Array[(Int32, Bool)]] = self.vertices.map(_ => [])
  for i, e in edges {
    at(ends, e.ends.0).push((i, true))
    at(ends, e.ends.1).push((i, false))
  }
  let links : Array[Array[((Int32, Bool), (Int32, Bool))]] = self.vertices.map(_ => {
    []
  })
  for f in faces {
    for l in f.loops {
      for k, u in l {
        let next = at(l, (k + 1) % l.length())
        let here = (u.edge, !u.forward)
        let v = at(edges, u.edge).ends
        at(links, if u.forward { v.1 } else { v.0 }).push(
          (here, (next.edge, next.forward)),
        )
      }
    }
  }
  let vertices = self.vertices.copy()
  let to : Array[(Int32, Int32)] = edges.map(e => e.ends)
  for v, all in ends {
    let left = all.filter(x => at(links, v).any(l => l.0 == x || l.1 == x))
    let mut first = true
    while left.pop() is Some(seed) {
      let group = [seed]
      let mut at_ = 0
      while at_ < group.length() {
        let x = group[at_]
        at_ += 1
        for l in at(links, v) {
          for y in [(l.0, l.1), (l.1, l.0)] {
            if y.0 == x && left.search(y.1) is Some(k) {
              group.push(left.remove(k))
            }
          }
        }
      }
      if first {
        first = false
        continue
      }
      let new = vertices.length()
      vertices.push(at(vertices, v))
      for x in group {
        let was = at(to, x.0)
        put(to, x.0, if x.1 { (new, was.1) } else { (was.0, new) })
      }
    }
  }
  {
    ..Net::new(),
    vertices,
    edges: edges.mapi((i, e) => { ..e, ends: at(to, i), }),
    faces,
  }
}

///|
/// The record in canonical order, and the faces' numbers here in its order. Every edge must lie
/// between two faces. Faces that hang together make a lump of their own.
fn Net::finish(self : Net) -> (@brep.Brep, Array[Int32]) raise SheetError {
  for n in self.uses() {
    guard n == 2 || n == 0 else {
      raise NotCovered("a sheet whose parts touch along an edge")
    }
  }
  // the faces that hang together
  let of = Array::makei(self.faces.length(), i => i)
  let head = (i : Int32) => {
    let mut i = i
    while of[i] != i {
      of[i] = of[of[i]]
      i = of[i]
    }
    i
  }
  let first : Array[Int32?] = self.edges.map(_ => None)
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        match at(first, u.edge) {
          None => put(first, u.edge, Some(i))
          Some(j) => of[head(j)] = head(i)
        }
      }
    }
  }
  for i in 0..<of.length() {
    of[i] = head(i)
  }
  let lumps : Array[Int32] = []
  let order : Array[Int32] = []
  for x in of {
    if !lumps.contains(x) {
      lumps.push(x)
      for i, y in of {
        if y == x {
          order.push(i)
        }
      }
    }
  }
  let new_edge : Array[Int32?] = self.edges.map(_ => None)
  let old_edges : Array[Int32] = []
  let uses : Array[Array[@brep.EdgeUseRef]] = []
  let faces : Array[@brep.Face] = []
  let shells : Array[Array[@brep.OrientedFace]] = lumps.map(_ => [])
  for i, old in order {
    let f = at(self.faces, old)
    guard lumps.search(at(of, old)) is Some(lump) else {
      raise Broken("a face of no lump")
    }
    at(shells, lump).push({ face: i, forward: f.forward, })
    let loops : Array[@brep.Loop] = []
    for li, l in f.loops {
      let n = l.length()
      for k in 0..<n {
        let k = if f.forward { k } else { n - 1 - k }
        let u = at(l, k)
        let e = match at(new_edge, u.edge) {
          Some(e) => e
          None => {
            let e = old_edges.length()
            put(new_edge, u.edge, Some(e))
            old_edges.push(u.edge)
            uses.push([])
            e
          }
        }
        at(uses, e).push({ face: i, loop_: li, position: k, upper: !u.forward, })
      }
      loops.push(
        Edges(
          edges=l.map(u => {
            guard at(new_edge, u.edge) is Some(edge) else {
              raise Broken("an edge without a number")
            }
            (
              { edge, forward: u.forward, pcurve: u.pcurve, } :
              @brep.OrientedEdge)
          }),
        ),
      )
    }
    faces.push({ surface: f.surface, nurbs: f.nurbs, domain: f.domain, loops, })
  }
  let new_vertex : Array[Int32?] = self.vertices.map(_ => None)
  let vertices : Array[@brep.Vertex] = []
  let number = (v : Int32) => {
    match at(new_vertex, v) {
      Some(n) => n
      None => {
        let n = vertices.length()
        vertices.push({ point: at(self.vertices, v), tolerance: 1.0e-7, })
        put(new_vertex, v, Some(n))
        n
      }
    }
  }
  let edges : Array[@brep.Edge] = []
  for k, old in old_edges {
    let e = at(self.edges, old)
    let a = number(e.ends.0)
    let b = number(e.ends.1)
    edges.push({
      curve: e.curve,
      nurbs: e.nurbs,
      interval: e.interval,
      vertices: (a, b),
      tolerance: e.tolerance,
      uses: at(uses, k),
    })
  }
  let body : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: 1.0e-7,
    regions: [
      { shells: Array::makei(shells.length(), i => i), void_: false, },
      ..Array::makei(shells.length(), i => {
        ({ shells: [i], void_: false, } : @brep.Region)
      }),
    ],
    shells: shells.map(faces => Faces(faces~, wires=[])),
    faces,
    edges,
    vertices,
  }
  body.validate_built() catch {
    e => raise Broken("the result: " + e.to_string())
  }
  (body, order)
}

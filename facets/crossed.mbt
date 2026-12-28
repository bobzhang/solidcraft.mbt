// Ported from solidcore-meshfit's mesh_reconstruction/crossed.rs: a body bored through along
// several axes. It is its outline along the first one, carried straight, less the round holes seen
// along the others; every triangle has to lie on that body for it to be the one meant.

///|
/// The centre and radius of an outline that is one circle.
fn circle_of(hole : Loop2) -> (Vec2, Double)? {
  if hole.segs is [Arc(center~, radius~, sweep~, ..)] &&
    sweep.abs() >= 2.0 * PI - 1.0e-12 {
    Some((center, radius))
  } else {
    None
  }
}

///|
/// Whether the outline turns one way only and once round; corners that turn by less than
/// `straight` don't count.
fn convex(outline : Loop2, straight : Double) -> Bool {
  let ends = []
  let turns = []
  for s in outline.segs {
    match s {
      Line(a~, b~) => {
        guard (b - a).normalized() is Some(way) else { return false }
        ends.push((way, way))
      }
      Arc(start~, sweep~, ..) => {
        let way = (angle : Double) => {
          let w = @values.vec2(-@det.sin(angle), @det.cos(angle))
          if sweep < 0.0 {
            w.scale(-1.0)
          } else {
            w
          }
        }
        ends.push((way(start), way(start + sweep)))
        turns.push(sweep)
      }
      _ => return false
    }
  }
  for i, end in ends {
    let next = ends[(i + 1) % ends.length()].0
    let turn = @det.atan2(end.1.cross(next), end.1.dot(next))
    if turn.abs() >= PI - straight {
      return false
    }
    if turn.abs() > straight {
      turns.push(turn)
    }
  }
  let total = turns.fold(init=0.0, (sum, t) => sum + t)
  (turns.all(t => t >= 0.0) || turns.all(t => t <= 0.0)) &&
  (total.abs() - 2.0 * PI).abs() <=
  straight * (turns.length() + ends.length()).to_double()
}

///|
/// Whether a point is in the carried outline or within `tolerance` of its walls.
fn Prism::holds(self : Prism, p : Vec3, tolerance : Double) -> Bool {
  let h = p.dot(self.axis)
  if !(h >= self.lo - tolerance && h <= self.hi + tolerance) {
    return false
  }
  let q = self.plane.to_local(p)
  let mut held = false
  for lp in self.loops {
    if lp.segs.any(s => s.distance_to(q) <= tolerance) {
      return true
    }
    if lp.contains(q) {
      held = !held
    }
  }
  held
}

///|
fn Prism::holes(self : Prism) -> Array[Loop2] {
  self.regions.iter().flat_map(r => r.holes.iter()).to_array()
}

///|
/// Whether a triangle is on one of the walls, or with `whole` on one of the ends, too; without
/// it only the walls of holes count.
fn Prism::bounds(
  self : Prism,
  corners : Array[Vec3],
  tolerance : Double,
  whole~ : Bool,
) -> Bool {
  let heights = corners.map(p => p.dot(self.axis))
  if whole &&
    [self.lo, self.hi].any(level => {
      heights.all(h => (h - level).abs() <= self.near)
    }) {
    return true
  }
  if !heights.all(h => h >= self.lo - tolerance && h <= self.hi + tolerance) {
    return false
  }
  let flat = corners.map(p => self.plane.to_local(p))
  (if whole { self.loops } else { self.holes() }).any(lp => {
    on_walls(flat, lp.segs, tolerance)
  })
}

///|
fn Mesh::crossed(self : Mesh, tolerance : Double) -> (@brep.Brep, Double)? {
  let size = extent(self.points)
  let prisms : Array[Prism] = []
  for a in self.axes() {
    if prisms.any(p => size * p.axis.cross(a.0).len() <= p.near * 3.0) {
      continue
    }
    if self.prism(a.0, tolerance, walls=false) is Some(found) {
      prisms.push(found)
    }
  }
  guard prisms is [first, _, ..] else { return None }
  let near = first.near
  let sides = prisms.fold(init=0, (n, p) => {
    n + p.loops.fold(init=0, (n, lp) => n + lp.segs.length())
  })
  let samples = self.points.length() + self.triangles.length()
  if samples.to_int64() * sides.to_int64() > MAX_WALL_WORK {
    return None
  }
  guard first.regions is [region] &&
    convex(region.outer, near / size.fmax(1.0)) &&
    prisms.all(p => p.holes().all(h => circle_of(h) is Some(_))) &&
    self.points.all(p => prisms.all(prism => prism.holds(p, tolerance))) else {
    return None
  }
  for t in self.triangles {
    let corners = [self.points[t.0], self.points[t.1], self.points[t.2]]
    if !first.bounds(corners, tolerance, whole=true) &&
      !prisms[1:].iter().any(p => p.bounds(corners, tolerance, whole=false)) {
      return None
    }
    // Its corners may be outside a hole that it goes across.
    for prism in prisms {
      let flat = corners.map(p => prism.plane.to_local(p))
      for hole in prism.holes() {
        guard circle_of(hole) is Some((center, radius)) &&
          off_all(flat, center) >= radius - tolerance else {
          return None
        }
      }
    }
  }
  let mut body = first.body
  for prism in prisms[1:] {
    let start = across(prism.axis.scale(prism.lo - size), prism.axis)
    guard start is Some(start) else { return None }
    for hole in prism.holes() {
      guard circle_of(hole) is Some((center, radius)) else { return None }
      // The seams of two tools are to lie a quarter turn apart.
      let tool : Region2 = {
        outer: Loop2::circle(center, radius, start=PI / 2.0),
        holes: [],
      }
      guard carried(start, [tool], prism.hi - prism.lo + 2.0 * size)
        is Some(tool) else {
        return None
      }
      let made = @boolean.boolean(body, tool, Difference) catch {
        _ => return None
      }
      guard made.body is Some(rest) else { return None }
      body = rest
    }
  }
  guard body.faces.length() <= MAX_FACES && volume_of(body) is Some(volume) else {
    return None
  }
  if (volume - self.volume()).abs() <=
    self.area() * tolerance + near * size * size {
    Some((body, volume))
  } else {
    None
  }
}

///|
/// Whether each face of the body lies on the mesh: the middle of its largest triangle does.
fn Mesh::covers(self : Mesh, body : @brep.Brep, tolerance : Double) -> Bool {
  let size = extent(self.points)
  let mesh = @tess.tessellate(
    body,
    Tolerance({ chord: tolerance.fmin(size * 1.0e-3), angle: None, }),
  ) catch {
    _ => return false
  }
  let largest = Array::make(
    body.faces.length(),
    (0.0, @values.vec3(0.0, 0.0, 0.0)),
  )
  for i, t in mesh.triangles {
    let f = mesh.face_of_triangle[i]
    let (a, b, c) = (
      mesh.positions[t.0],
      mesh.positions[t.1],
      mesh.positions[t.2],
    )
    let area = (b - a).cross(c - a).len()
    if area > largest[f].0 {
      largest[f] = (area, (a + b + c).scale(1.0 / 3.0))
    }
  }
  largest.all(l => {
    l.0 > 0.0 &&
    self.triangles.any(t => {
      off_triangle(self.points[t.0], self.points[t.1], self.points[t.2], l.1) <=
      tolerance * 3.0
    })
  })
}

///|
/// How far a point is from a triangle.
fn off_triangle(a : Vec3, b : Vec3, c : Vec3, p : Vec3) -> Double {
  let n = (b - a).cross(c - a)
  let nn = n.dot(n)
  let inside = nn > 0.0 &&
    [(a, b), (b, c), (c, a)].all(s => (s.1 - s.0).cross(p - s.0).dot(n) >= 0.0)
  if inside {
    return (p - a).dot(n).abs() / nn.sqrt()
  }
  let mut least = 1.0 / 0.0
  for s in [(a, b), (b, c), (c, a)] {
    let way = s.1 - s.0
    let square = way.dot(way)
    let t = if square > 0.0 { (p - s.0).dot(way) / square } else { 0.0 }
    least = least.fmin((s.0 + way.scale(t.fmax(0.0).fmin(1.0)) - p).len())
  }
  least
}

///|
/// The mesh as a body with cylinders for its arcs, if it is made of straight parts, with what it
/// encloses and whether its faces are in the original's order: those of one part are.
fn Mesh::shaped(self : Mesh, tolerance : Double) -> (@brep.Brep, Double, Bool)? {
  if self.triangles.length() > MAX_SHAPED {
    return None
  }
  for a in self.axes() {
    if self.extrusion(a.0, tolerance) is Some((body, volume)) {
      return Some((body, volume, body.shells.length() == 1))
    }
  }
  let found = match self.pieces(tolerance) {
    None => self.crossed(tolerance)
    found => found
  }
  guard found is Some((body, volume)) && self.covers(body, tolerance) else {
    return None
  }
  Some((body, volume, false))
}

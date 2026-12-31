// Ported from solidcore-meshfit's mesh_reconstruction/parts.rs: a mesh cut at its flat shoulders
// into pieces that are each one outline carried straight.

///|
const MAX_CUTS : Int32 = 24

///|
const MAX_DEPTH : Int32 = 8

///|
const MAX_PIECES : Int32 = 32

///|
/// The most faces of a body put together from pieces.
const MAX_FACES : Int32 = 256

///|
/// Above this no pieces are looked for.
const MAX_SHAPED : Int32 = 50_000

///|
/// The directions across the mesh's flat faces, those of the largest area first; the way they
/// point is the same from either side.
fn Mesh::axes(self : Mesh) -> Array[(Vec3, Double)] {
  let found : Map[(Int64, Int64, Int64), (Vec3, Double)] = Map([])
  for t in self.triangles {
    let cross = self.cross(t)
    guard unit(cross) is Some(n) else { continue }
    let back = n.x < -1.0e-8 ||
      (
        n.x.abs() <= 1.0e-8 &&
        (n.y < -1.0e-8 || (n.y.abs() <= 1.0e-8 && n.z < 0.0))
      )
    let n = if back { -n } else { n }
    let key = keyed(n, 1.0e7)
    let (first, area) = found.get_or_default(key, (n, 0.0))
    found[key] = (first, area + cross.len())
  }
  // The largest first, and of those as large the first by its key.
  let out = found.to_array()
  out.sort_by((a, b) => {
    match b.1.1.compare(a.1.1) {
      0 => a.0.compare(b.0)
      order => order
    }
  })
  out.truncate(16)
  out.map(a => a.1)
}

///|
fn keyed(v : Vec3, by : Double) -> (Int64, Int64, Int64) {
  (
    (v.x * by).round().to_int64(),
    (v.y * by).round().to_int64(),
    (v.z * by).round().to_int64(),
  )
}

///|
/// The axis made to run along, or straight across, the cuts that it all but does already, so that
/// a wall carried along it doesn't leave a cut. None where it would turn too far.
fn along_cuts(
  axis : Vec3,
  cuts : Array[Vec3],
  size : Double,
  near : Double,
) -> Vec3? {
  let bound = near * 3.0
  let mut way = axis
  for normal in cuts {
    let same = if axis.dot(normal) < 0.0 { -normal } else { normal }
    if size * (same - axis).len() <= bound {
      way = same
      break
    }
  }
  let basis = []
  for normal in cuts {
    if size * axis.dot(normal).abs() > bound {
      continue
    }
    let mut rest = normal
    for b in basis {
      rest = rest - (b : Vec3).scale(rest.dot(b))
    }
    if size * rest.len() <= bound {
      continue
    }
    guard unit(rest) is Some(n) else { continue }
    way = way - n.scale(way.dot(n))
    basis.push(n)
  }
  guard unit(way) is Some(way) && size * (way - axis).len() <= bound else {
    return None
  }
  Some(way)
}

///|
priv struct Search {
  whole : Mesh
  tolerance : Double
  mut cuts : Int32
  circles : Map[(Int64, Int64, Int64), Array[Circle]]
}

///|
/// The mesh as pieces put together again, with what they enclose.
fn Mesh::pieces(self : Mesh, tolerance : Double) -> (@brep.Brep, Double)? {
  let search = { whole: self, tolerance, cuts: 0, circles: Map([]), }
  search.recover(self, 0, [])
}

///|
fn Search::recover(
  self : Search,
  mesh : Mesh,
  depth : Int32,
  shoulders : Array[Vec3],
) -> (@brep.Brep, Double)? {
  if depth > MAX_DEPTH || self.cuts >= MAX_CUTS {
    return None
  }
  let size = extent(mesh.points)
  let near = near_for(size, self.tolerance)
  let axes = mesh
    .axes()
    .filter_map(a => {
      along_cuts(a.0, shoulders, size, near).map(way => (way, a.1))
    })
  for a in axes {
    let key = keyed(a.0, 1.0e6)
    let circles = match self.circles.get(key) {
      Some(known) => known
      None => {
        let found = self.whole.circles(
          a.0,
          self.tolerance,
          self.tolerance.fmin(1.0e-3) * 0.01,
        )
        self.circles[key] = found
        found
      }
    }
    let found = match mesh.round_extrusion(a.0, self.tolerance, circles) {
      None if depth > 0 => mesh.extrusion(a.0, self.tolerance)
      found => found
    }
    if found is Some((body, _)) {
      return if body.faces.length() <= MAX_FACES { found } else { None }
    }
  }
  let area = axes.fold(init=0.0, (sum, a) => sum + a.1)
  let cuts = []
  for a in axes.iter().take(6) {
    for level in mesh.levels(a.0, near) {
      if level.1 >= area * 1.0e-3 {
        cuts.push((level.1, a.0, level.0))
      }
    }
  }
  cuts.sort_by((a, b) => b.0.compare(a.0))
  let given = mesh.volume()
  for cut in cuts.iter().take(8) {
    if self.cuts >= MAX_CUTS {
      break
    }
    self.cuts += 1
    let (_, axis, height) = cut
    guard mesh.half(axis, height, false, near) is Some(low) &&
      mesh.half(axis, height, true, near) is Some(high) &&
      low.apart() is Some(below) &&
      high.apart() is Some(above) else {
      continue
    }
    let pieces = [..below, ..above]
    if pieces.length() < 2 || pieces.length() > MAX_PIECES {
      continue
    }
    let split = pieces.fold(init=0.0, (sum, p) => sum + p.volume())
    if (split - given).abs() > near * size * size * 10.0 {
      continue
    }
    let inner = [..shoulders, axis]
    let bodies = []
    let mut faces = 0
    for piece in pieces {
      guard self.recover(piece, depth + 1, inner) is Some(found) else { break }
      faces += found.0.faces.length()
      if faces > MAX_FACES {
        break
      }
      bodies.push(found)
    }
    if bodies.length() != pieces.length() || faces > MAX_FACES {
      continue
    }
    return self.joined(mesh, bodies, near)
  }
  None
}

///|
/// The pieces of the mesh as one body.
fn Search::joined(
  self : Search,
  mesh : Mesh,
  bodies : Array[(@brep.Brep, Double)],
  near : Double,
) -> (@brep.Brep, Double)? {
  let mut body = bodies[0].0
  let mut sum = bodies[0].1
  for next in bodies[1:] {
    let made = @boolean.boolean(body, next.0, Union) catch { _ => return None }
    guard made.body is Some(joined) else { return None }
    body = joined
    sum += next.1
  }
  let size = extent(mesh.points)
  let given = mesh.volume()
  guard volume_of(body) is Some(volume) &&
    // The pieces lie beside each other: none of them may be lost.
    (volume - sum).abs() <= sum * 1.0e-6 + near * size * size * 10.0 &&
    (volume - given).abs() <=
    (size * size * 4.0).fmin(mesh.area()) * self.tolerance + near * size * size else {
    return None
  }
  Some((body, volume))
}

///|
fn Mesh::area(self : Mesh) -> Double {
  self.triangles.fold(init=0.0, (sum, t) => sum + self.cross(t).len()) * 0.5
}

///|
/// The heights of the flat faces across an axis, but for the two ends, each with twice its area.
fn Mesh::levels(
  self : Mesh,
  axis : Vec3,
  near : Double,
) -> Array[(Double, Double)] {
  let (lo, hi) = reach(self.points, axis)
  let heights = self.points.map(p => p.dot(axis))
  let all = []
  for t in self.triangles {
    let (a, b, c) = (heights[t.0], heights[t.1], heights[t.2])
    if a.fmax(b).fmax(c) - a.fmin(b).fmin(c) <= near {
      let height = (a + b + c) / 3.0
      if height > lo + near * 8.0 && height < hi - near * 8.0 {
        all.push((height, self.cross(t).len()))
      }
    }
  }
  all.sort_by((a, b) => a.0.compare(b.0))
  let out : Array[(Double, Double)] = []
  for level in all {
    match out.last() {
      Some(last) if level.0 - last.0 <= near =>
        out[out.length() - 1] = (last.0, last.1 + level.1)
      _ => out.push(level)
    }
  }
  out
}

///|
/// A mesh whose corners are joined as they come.
priv struct Joined {
  mesh : Mesh
  cells : Map[(Int64, Int64, Int64), Array[Int32]]
  near : Double
}

///|
fn Joined::point(self : Joined, p : Vec3) -> Int32 {
  let e = self.near
  let key = (
    (p.x / e).floor().to_int64(),
    (p.y / e).floor().to_int64(),
    (p.z / e).floor().to_int64(),
  )
  for x in -1L..<=1L {
    for y in -1L..<=1L {
      for z in -1L..<=1L {
        if self.cells.get((key.0 + x, key.1 + y, key.2 + z)) is Some(list) {
          for i in list {
            if (self.mesh.points[i] - p).len() <= e {
              return i
            }
          }
        }
      }
    }
  }
  let i = self.mesh.points.length()
  self.mesh.points.push(p)
  match self.cells.get(key) {
    Some(list) => list.push(i)
    None => self.cells[key] = [i]
  }
  i
}

///|
fn Joined::triangle(self : Joined, a : Vec3, b : Vec3, c : Vec3) -> Unit {
  if (b - a).cross(c - a).len() <= self.near * self.near {
    return
  }
  let (a, b, c) = (self.point(a), self.point(b), self.point(c))
  if a != b && b != c && c != a {
    self.mesh.triangles.push((a, b, c))
  }
}

///|
/// The part of the mesh above or below a height along an axis, closed by a flat face there.
fn Mesh::half(
  self : Mesh,
  axis : Vec3,
  height : Double,
  above : Bool,
  near : Double,
) -> Mesh? {
  let out = { mesh: { points: [], triangles: [], }, cells: Map([]), near, }
  let sign = if above { 1.0 } else { -1.0 }
  for t in self.triangles {
    let points = [t.0, t.1, t.2].map(i => {
      let p = self.points[i]
      let d = p.dot(axis) - height
      // What is on the cut is so exactly.
      if d.abs() <= near {
        (p - axis.scale(d), 0.0)
      } else {
        (p, d * sign)
      }
    })
    if points.all(p => p.1 == 0.0) {
      let (a, b, c) = (points[0].0, points[1].0, points[2].0)
      if (b - a).cross(c - a).dot(axis) * sign < 0.0 {
        out.triangle(a, b, c)
      }
      continue
    }
    let kept : Array[Vec3] = []
    let keep = (p : Vec3) => {
      if !(kept.last() is Some(q) && (p - q).len() <= near) {
        kept.push(p)
      }
    }
    for i in 0..<3 {
      let (a, from) = points[i]
      let (b, to) = points[(i + 1) % 3]
      if from >= 0.0 {
        keep(a)
      }
      if from * to < 0.0 {
        let p = a + (b - a).scale(from / (from - to))
        keep(p - axis.scale(p.dot(axis) - height))
      }
    }
    if kept.length() > 2 && (kept[0] - kept[kept.length() - 1]).len() <= near {
      kept.pop() |> ignore
    }
    for i in 2..<kept.length() {
      out.triangle(kept[0], kept[i - 1], kept[i])
    }
  }
  let mesh = out.mesh
  if mesh.triangles.is_empty() || mesh.triangles.length() > MAX_SHAPED {
    return None
  }
  // The open edges, the other way round, are the outlines of the cut.
  let next : Map[Int32, Int32] = Map([])
  for users in mesh.edges().iter() {
    let (e, list) = users
    if list.length() == 2 {
      continue
    }
    guard list is [i] else { return None }
    let (a, b) = ((e >> 32).to_int(), (e & 0xFFFFFFFFL).to_int())
    for v in [a, b] {
      if (mesh.points[v].dot(axis) - height).abs() > near * 4.0 {
        return None
      }
    }
    let (from, to) = if goes(mesh.triangles[i], a, b) { (b, a) } else { (a, b) }
    if next.contains(from) {
      return None
    }
    next[from] = to
  }
  if next.length() > MAX_BOUNDARY {
    return None
  }
  if !next.is_empty() {
    guard across(axis.scale(height), axis) is Some(plane) else { return None }
    let corners = []
    let ids = []
    let outlines = []
    let starts = next.keys().to_array()
    for start in starts {
      if !next.contains(start) {
        continue
      }
      let outline = []
      let mut at = start
      for ;; {
        guard next.get(at) is Some(to) else { return None }
        next.remove(at)
        outline.push(ids.length())
        ids.push(at)
        corners.push(plane.to_local(mesh.points[at]))
        at = to
        if at == start {
          break
        }
      }
      if outline.length() < 3 {
        return None
      }
      outlines.push(outline)
    }
    guard filled(corners, outlines) is Some(triangles) else { return None }
    for t in triangles {
      let (a, b, c) = (ids[t.0], ids[t.1], ids[t.2])
      mesh.triangles.push(if above { (a, c, b) } else { (a, b, c) })
    }
  }
  if mesh.gaps(mesh.edges()) is None {
    Some(mesh)
  } else {
    None
  }
}

///|
/// The pieces of the mesh that hang together over edges.
fn Mesh::apart(self : Mesh) -> Array[Mesh]? {
  let edges = self.edges()
  let beside : Array[Array[Int32]] = Array::makei(self.triangles.length(), _ => {
    []
  })
  for _, list in edges {
    guard list is [a, b] else { return None }
    beside[a].push(b)
    beside[b].push(a)
  }
  let seen = Array::make(self.triangles.length(), false)
  let out = []
  for seed in 0..<self.triangles.length() {
    if seen[seed] {
      continue
    }
    if out.length() >= MAX_PIECES {
      return None
    }
    seen[seed] = true
    let part = { points: [], triangles: [], }
    let number : Map[Int32, Int32] = Map([])
    let corner = (v : Int32) => {
      match number.get(v) {
        Some(i) => i
        None => {
          let i = part.points.length()
          part.points.push(self.points[v])
          number[v] = i
          i
        }
      }
    }
    let list = [seed]
    for k = 0; k < list.length(); k = k + 1 {
      let t = self.triangles[list[k]]
      let a = corner(t.0)
      let b = corner(t.1)
      part.triangles.push((a, b, corner(t.2)))
      for other in beside[list[k]] {
        if !seen[other] {
          seen[other] = true
          list.push(other)
        }
      }
    }
    out.push(part)
  }
  Some(out)
}

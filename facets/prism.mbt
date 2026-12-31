// Ported from solidcore-meshfit's mesh_reconstruction/mod.rs (`prism`, `extrusion`) and native.rs:
// a mesh that is one outline carried straight from one flat end to the other.

///|
/// The most corners times sides looked at for the walls.
const MAX_WALL_WORK : Int64 = 32_000_000L

///|
/// The two flat ends of a mesh along an axis and what lies between them.
priv struct Prism {
  body : @brep.Brep
  axis : Vec3
  /// A point this near the plane of an end is on it.
  near : Double
  plane : Plane
  lo : Double
  hi : Double
  loops : Array[Loop2]
  regions : Array[Region2]
}

///|
/// The regions carried `height` along the normal of the plane, all as one body.
fn carried(
  plane : Plane,
  regions : Array[Region2],
  height : Double,
) -> @brep.Brep? {
  guard regions.length() > 0 else { return None }
  let parts = @extrude.extrude_regions(plane, regions, 0.0, height).map(
    in_order,
  ) catch {
    _ => return None
  }
  let mut body = parts[0]
  for part in parts[1:] {
    let made = @boolean.boolean(body, part, Union) catch { _ => return None }
    guard made.body is Some(next) else { return None }
    body = next
  }
  Some(body)
}

///|
/// The body with its faces in the original's order, which is what names them: the end it starts
/// from, the other end, then the walls along the outlines.
fn in_order(made : @extrude.Extruded) -> @brep.Brep raise @boolean.BooleanError {
  let place = (face : Int32) => {
    match made.origins[face] {
      StartCap => (-2, 0, face)
      EndCap => (-1, 0, face)
      Side(loop_~, segments~) => (loop_, segments.get(0).unwrap_or(0), face)
    }
  }
  let shells = made.brep.shells.map(s => {
    guard s is Faces(faces~, wires~) else { return s }
    let faces = faces.copy()
    faces.sort_by((a, b) => place(a.face).compare(place(b.face)))
    @brep.Shell::Faces(faces~, wires~)
  })
  let brep = { ..made.brep, shells, }
  @boolean.part(brep, @boolean.material_regions(brep)).brep
}

///|
/// What a body made here encloses, if it is a sound one.
fn volume_of(body : @brep.Brep) -> Double? {
  body.validate_built() catch {
    _ => return None
  }
  let (volume, _) = @boolean.measure(body) catch { _ => return None }
  if @values.is_finite(volume) && volume > 0.0 {
    Some(volume)
  } else {
    None
  }
}

///|
/// How far the points reach along an axis.
fn reach(points : Array[Vec3], axis : Vec3) -> (Double, Double) {
  let mut lo = 1.0 / 0.0
  let mut hi = -1.0 / 0.0
  for p in points {
    let h = p.dot(axis)
    lo = lo.fmin(h)
    hi = hi.fmax(h)
  }
  (lo, hi)
}

///|
/// Each corner of an outline with the two beside it.
type Rim = Map[Int32, (Int32, Int32)]

///|
/// Without the corners between two sides in one line. None where a corner isn't between two others.
fn simplified(
  rim : Map[Int32, Array[Int32]],
  flat : Array[Vec2],
  near : Double,
) -> Rim? {
  let out : Rim = Map([])
  if rim.length() > MAX_BOUNDARY {
    return None
  }
  let todo = @deque.Deque([])
  for v, beside in rim {
    guard beside is [a, b] && a != b else { return None }
    out[v] = (a.min(b), a.max(b))
    todo.push_back(v)
  }
  while todo.pop_front() is Some(v) {
    guard out.get(v) is Some((a, b)) else { continue }
    if off_line(flat[a], flat[b], flat[v]) > near * 3.0 {
      continue
    }
    guard out.get(a) is Some(next) else { return None }
    if next.0 == b || next.1 == b {
      continue
    }
    out.remove(v)
    for way in [(a, b), (b, a)] {
      let (from, to) = way
      guard out.get(from) is Some((x, y)) else { return None }
      let (x, y) = if x == v { (to, y) } else { (x, to) }
      out[from] = (x.min(y), x.max(y))
      todo.push_back(from)
    }
  }
  Some(out)
}

///|
/// The outlines through the corners in order.
fn chains(rim : Rim, flat : Array[Vec2]) -> Array[Array[Vec2]]? {
  let left = rim.copy()
  let out = []
  let starts = rim.keys().to_array()
  starts.sort()
  for start in starts {
    if !left.contains(start) {
      continue
    }
    let chain = []
    let mut at = start
    let mut before = -1
    for ;; {
      guard left.get(at) is Some((a, b)) else { return None }
      left.remove(at)
      chain.push(flat[at])
      let next = if a != before { a } else { b }
      if next == start {
        break
      }
      before = at
      at = next
    }
    if chain.length() < 3 {
      return None
    }
    out.push(chain)
  }
  Some(out)
}

///|
/// The two matching flat ends along an axis, carried from one to the other. With `walls`, all
/// that isn't an end must be a straight wall between them.
fn Mesh::prism(
  self : Mesh,
  axis : Vec3,
  tolerance : Double,
  walls~ : Bool,
) -> Prism? {
  let (lo, hi) = reach(self.points, axis)
  let near = near_for(extent(self.points), tolerance)
  guard hi - lo > near && across(axis.scale(lo), axis) is Some(plane) else {
    return None
  }
  let flat = self.points.map(p => plane.to_local(p))
  let heights = self.points.map(p => p.dot(axis))
  let ends : FixedArray[Map[Int64, Int32]] = [Map([]), Map([])]
  for t in self.triangles {
    let level = (h : Double) => {
      (heights[t.0] - h).abs() <= near &&
      (heights[t.1] - h).abs() <= near &&
      (heights[t.2] - h).abs() <= near
    }
    let end = if level(lo) {
      0
    } else if level(hi) {
      1
    } else if !walls {
      continue
    } else {
      let (a, b, c) = (flat[t.0], flat[t.1], flat[t.2])
      let length = a.dist(b).fmax(b.dist(c)).fmax(c.dist(a))
      if (b - a).cross(c - a).abs() > near * 3.0 * length {
        return None
      }
      continue
    }
    for s in sides(t) {
      let e = edge(s.0, s.1)
      ends[end][e] = ends[end].get_or_default(e, 0) + 1
    }
  }
  if ends[0].is_empty() || ends[1].is_empty() {
    return None
  }
  // Corners above each other are one.
  let cells : Map[(Int64, Int64), Int32] = Map([])
  let one = Array::make(flat.length(), 0)
  for i, p in flat {
    let cell = (
      (p.x / near).floor().to_int64(),
      (p.y / near).floor().to_int64(),
    )
    let mut found = None
    for dx in -1..<=1 {
      for dy in -1..<=1 {
        let beside = (cell.0 + dx.to_int64(), cell.1 + dy.to_int64())
        if cells.get(beside) is Some(j) && flat[j].dist(p) <= near {
          found = Some(j)
        }
      }
    }
    one[i] = match found {
      Some(j) => j
      None => {
        cells[cell] = i
        i
      }
    }
  }
  // They are numbered along the first axis of the plane, then along the second: an outline starts
  // at its first corner and goes to the first of the two beside it.
  let corners = cells.to_array()
  corners.sort_by((a, b) => a.0.compare(b.0))
  let flat_of = flat
  let rank = Array::make(flat.length(), 0)
  for k, corner in corners {
    rank[corner.1] = k
  }
  for i, first in one {
    one[i] = rank[first]
  }
  let flat = corners.map(c => flat_of[c.1])
  let rim_of = (end : Int32) => {
    let rim : Map[Int32, Array[Int32]] = Map([])
    for e, count in ends[end] {
      if count == 2 {
        continue
      }
      let (a, b) = (one[(e >> 32).to_int()], one[(e & 0xFFFFFFFFL).to_int()])
      if count != 1 || a == b {
        return None
      }
      for way in [(a, b), (b, a)] {
        match rim.get(way.0) {
          Some(list) => list.push(way.1)
          None => rim[way.0] = [way.1]
        }
      }
    }
    simplified(rim, flat, near)
  }
  guard rim_of(0) is Some(rim) &&
    rim_of(1) is Some(other) &&
    !rim.is_empty() &&
    rim == other else {
    return None
  }
  if walls {
    let lines = []
    for a, beside in rim {
      for b in [beside.0, beside.1] {
        if a < b {
          lines.push((flat[a], flat[b]))
        }
      }
    }
    if flat_of.length().to_int64() * lines.length().to_int64() > MAX_WALL_WORK {
      return None
    }
    for i, p in flat_of {
      let h = heights[i]
      if (h - lo).abs() > near &&
        (h - hi).abs() > near &&
        !lines.any(l => off_line(l.0, l.1, p) <= near * 3.0) {
        return None
      }
    }
  }
  guard chains(rim, flat) is Some(chains) && chains.length() <= MAX_LOOPS else {
    return None
  }
  let raw = chains.map(c => Loop2::polygon(c))
  let loops = chains.map(c => fit_loop(c, tolerance, near))
  guard apart(raw, near) &&
    apart(loops, near) &&
    nest(raw, loops) is Some(regions) &&
    carried(plane, regions, hi - lo) is Some(body) else {
    return None
  }
  Some({ body, axis, near, plane, lo, hi, loops, regions, })
}

///|
fn round(loops : Array[Loop2]) -> Double {
  let mut length = 0.0
  for lp in loops {
    for s in lp.segs {
      length += s.length()
    }
  }
  length
}

///|
/// The mesh as one outline carried straight along the axis, with its volume.
fn Mesh::extrusion(
  self : Mesh,
  axis : Vec3,
  tolerance : Double,
) -> (@brep.Brep, Double)? {
  guard self.prism(axis, tolerance, walls=true) is Some(prism) &&
    volume_of(prism.body) is Some(volume) else {
    return None
  }
  let size = extent(self.points)
  let band = round(prism.loops) * (prism.hi - prism.lo) * tolerance
  let given = self.volume()
  if given > 0.0 && (volume - given).abs() <= band + prism.near * size * size {
    Some((prism.body, volume))
  } else {
    None
  }
}

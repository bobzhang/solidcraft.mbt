// The quad cage of a tube along a sampled path.
// Ported from solidcore/crates/solidcore-forms/src/form_pipe/sweep.rs.

///|
/// A swept cage and its two end rings, in section order.
priv struct Sweep {
  points : Array[@values.Vec3]
  faces : Array[Array[Int32]]
  first : Array[Int32]
  last : Array[Int32]
  /// The path's directions at its two ends, both the way it runs.
  leaves : @values.Vec3
  arrives : @values.Vec3
}

///|
/// Two directions across a path and the path's own.
priv struct Frame {
  u : @values.Vec3
  v : @values.Vec3
  way : @values.Vec3
}

///|
/// Sweep a sampled path. A closed path has no ends to cap. An open one may leave either end ring open
/// for a junction to join it.
fn tube(
  input : Array[@values.Vec3],
  radius : Double,
  density : Int32,
  closed : Bool,
  cap_first : Bool,
  cap_last : Bool,
) -> Sweep raise @forms.FormError {
  if density < 1 ||
    density > 12 ||
    !(radius >= 0.05 && radius <= 5000.0) ||
    input.length() < 2 ||
    input.length() > 4096 ||
    out_of_reach(input) {
    bad(
      "pipe sweep needs a finite bounded path, radius and section density 1..12",
    )
  }
  let path = if closed {
    let last = input.length() - 1
    if input[0].dist(input[last]) > JOIN_TOLERANCE {
      bad("a closed pipe path must return to its first point")
    }
    if last < 3 {
      bad("a closed pipe needs at least three distinct path samples")
    }
    input[:last].to_owned()
  } else {
    input
  }
  let count = path.length()
  let sides = 8 * density
  let caps = if closed {
    0
  } else {
    (if cap_first { 1 } else { 0 }) + (if cap_last { 1 } else { 0 })
  }
  let layers = if closed { count } else { count - 1 }
  if sides * count + caps * (2 * density - 1) * (2 * density - 1) >
    @forms.MAX_POINTS ||
    sides * layers + caps * (2 * density) * (2 * density) > @forms.MAX_FACES {
    bad("pipe sweep exceeds its control-cage budget")
  }
  let frames = frames(path, closed)
  let points = []
  let faces = []
  for i, center in path {
    let { u, v, .. } = frames[i]
    for j in 0..<sides {
      let angle = @values.TAU * j.to_double() / sides.to_double()
      points.push(
        center +
        (u.scale(@det.cos(angle)) + v.scale(@det.sin(angle))).scale(radius),
      )
    }
  }
  for i in 0..<layers {
    let next = if i + 1 == count { 0 } else { i + 1 }
    for j in 0..<sides {
      let k = if j + 1 == sides { 0 } else { j + 1 }
      faces.push([
        i * sides + j,
        i * sides + k,
        next * sides + k,
        next * sides + j,
      ])
    }
  }
  let ring = (i : Int32) => Array::makei(sides, j => i * sides + j)
  let sweep = {
    points,
    faces,
    first: ring(0),
    last: ring(count - 1),
    leaves: frames[0].way,
    arrives: frames[count - 1].way,
  }
  if !closed && cap_first {
    sweep.cap(path[0], frames[0], radius, density, sweep.first, true)
  }
  if !closed && cap_last {
    sweep.cap(
      path[count - 1],
      frames[count - 1],
      radius,
      density,
      sweep.last,
      false,
    )
  }
  sweep
}

///|
/// Close an end ring with a grid of quads.
fn Sweep::cap(
  self : Sweep,
  center : @values.Vec3,
  frame : Frame,
  radius : Double,
  density : Int32,
  ring : Array[Int32],
  reverse : Bool,
) -> Unit {
  let pi = @values.TAU / 2.0
  let n = 2 * density
  let grid = []
  for j in 0..<=n {
    for i in 0..<=n {
      let x = i.to_double() / density.to_double() - 1.0
      let y = j.to_double() / density.to_double() - 1.0
      let distance = @cmp.maximum(x.abs(), y.abs())
      let (x, y) = if distance > 0.0 {
        (x / distance, y / distance)
      } else {
        (0.0, 0.0)
      }
      let angle = if x.abs() >= y.abs() {
        if x >= 0.0 {
          pi / 4.0 * y
        } else {
          pi - pi / 4.0 * y
        }
      } else if y >= 0.0 {
        pi / 2.0 - pi / 4.0 * x
      } else {
        -pi / 2.0 + pi / 4.0 * x
      }
      if i == 0 || i == n || j == 0 || j == n {
        let turned = if angle < 0.0 { angle + @values.TAU } else { angle }
        let index = (turned / @values.TAU * ring.length().to_double())
          .round()
          .to_int()
        grid.push(ring[index % ring.length()])
      } else {
        grid.push(self.points.length())
        let across = frame.u.scale(@det.cos(angle)) +
          frame.v.scale(@det.sin(angle))
        self.points.push(center + across.scale(radius * distance))
      }
    }
  }
  for j in 0..<n {
    for i in 0..<n {
      let a = j * (n + 1) + i
      let face = [grid[a], grid[a + 1], grid[a + n + 2], grid[a + n + 1]]
      self.faces.push(if reverse { face.rev() } else { face })
    }
  }
}

///|
/// `u` carried from the direction `a` to the direction `b`.
fn carried(
  u : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
) -> @values.Vec3 raise @forms.FormError {
  @geom.transport(u, a, b) catch {
    Reverses => bad("pipe path reverses direction")
    LostPerpendicular => bad("pipe frame lost a perpendicular direction")
  }
}

///|
/// Frames along a path that turn about it as little as they can. Round a closed path what is left at
/// the end is shared out by length.
fn frames(
  points : Array[@values.Vec3],
  closed : Bool,
) -> Array[Frame] raise @forms.FormError {
  let count = points.length()
  let ways = []
  for i in 0..<(if closed { count } else { count - 1 }) {
    guard (points[(i + 1) % count] - points[i]).normalized() is Some(way) else {
      bad("pipe path has repeated samples")
    }
    ways.push(way)
  }
  let bisect = (a : @values.Vec3, b : @values.Vec3) => {
    match (a + b).normalized() {
      Some(way) => way
      None => bad("pipe path reverses direction at a sample")
    }
  }
  let last = ways.length() - 1
  let tangents = [if closed { bisect(ways[last], ways[0]) } else { ways[0] }]
  for i in 1..<ways.length() {
    tangents.push(bisect(ways[i - 1], ways[i]))
  }
  if !closed {
    tangents.push(ways[last])
  }
  let start = tangents[0]
  let axis = if start.x.abs() < 0.9 {
    @values.vec3(1, 0, 0)
  } else {
    @values.vec3(0, 1, 0)
  }
  guard start
    .cross(axis)
    .normalized()
    .unwrap_or(@values.vec3(0, 0, 1))
    .normalized()
    is Some(first_up) else {
    bad("pipe frame has no first perpendicular")
  }
  let out = []
  let mut up = first_up
  let mut previous = start
  for i, way in tangents {
    if i > 0 {
      up = carried(up, previous, way)
    }
    out.push({ u: up, v: way.cross(up), way, })
    previous = way
  }
  if closed {
    let arrived = carried(up, previous, start)
    let correction = @det.atan2(
      start.dot(arrived.cross(first_up)),
      arrived.dot(first_up),
    )
    let total = path_length(points) + points[0].dist(points[count - 1])
    let mut walked = 0.0
    for i in 0..<count {
      if i > 0 {
        walked += points[i - 1].dist(points[i])
      }
      let angle = correction * walked / total
      let { u, v, way, } = out[i]
      let up = u.scale(@det.cos(angle)) + v.scale(@det.sin(angle))
      out[i] = { u: up, v: way.cross(up), way, }
    }
  }
  out
}

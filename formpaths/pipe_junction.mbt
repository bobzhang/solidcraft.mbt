// The grid of quads round a ball, open where the branches of a pipe join it.
// Ported from solidcore/crates/solidcore-forms/src/form_pipe/junction.rs.

///|
/// The end of a branch at a junction.
priv struct Port {
  /// Away from the junction.
  direction : @values.Vec3
  /// The controls of the branch's end ring, in order.
  ring : Array[Int32]
  radius : Double
  /// Whether the ring is taken the other way round.
  reverse : Bool
}

///|
/// The sides of a cube, in the order of the frames of `collar`.
let axes : Array[@values.Vec3] = [
  @values.vec3(1, 0, 0),
  @values.vec3(-1, 0, 0),
  @values.vec3(0, 1, 0),
  @values.vec3(0, -1, 0),
  @values.vec3(0, 0, 1),
  @values.vec3(0, 0, -1),
]

///|
/// A side of its own for each port, all together as near to the ports' directions as they can be; the
/// first such choice.
fn assignments(ports : Array[Port]) -> Array[Int32] {
  let mut best = @double.neg_infinity
  let mut chosen = []
  let trial = []
  fn search(score : Double) -> Unit {
    if trial.length() == ports.length() {
      if score > best {
        best = score
        chosen = trial.copy()
      }
      return
    }
    let direction = ports[trial.length()].direction
    for axis, way in axes {
      if !trial.contains(axis) {
        trial.push(axis)
        search(score + direction.dot(way))
        ignore(trial.pop())
      }
    }
  }

  search(0)
  chosen
}

///|
/// The place on a cube of `n` steps a side of the point (`i`, `j`) of one of its sides.
fn collar(
  axis : Int32,
  n : Int32,
  i : Int32,
  j : Int32,
) -> (Int32, Int32, Int32) {
  match axis {
    0 => (n, i, j)
    1 => (0, j, i)
    2 => (i, n, n - j)
    3 => (i, 0, j)
    4 => (i, j, n)
    _ => (j, i, 0)
  }
}

///|
/// Add to a cage the junction of `ports` about `center`: the controls and faces of a ball without the
/// squares where its branches join, sewn to the rings of those.
fn add_junction(
  points : Array[@values.Vec3],
  faces : Array[Array[Int32]],
  center : @values.Vec3,
  ports : Array[Port],
  density : Int32,
) -> Unit raise @forms.FormError {
  let full = "pipe control cage exceeds its editing budget"
  if ports.length() > 6 {
    bad("pipe junction supports at most six branches")
  }
  if ports.length() < 3 ||
    density < 1 ||
    density > 12 ||
    ports.iter().any(port => port.ring.length() != 8 * density) {
    bad("a pipe junction needs 3..6 compatible branch rings")
  }
  let rings : Set[Int32] = Set([])
  for port in ports {
    if !port.direction.is_finite() ||
      !(port.radius >= 0.05 && port.radius <= 5000.0) ||
      !center.is_finite() ||
      port.ring
      .iter()
      .any(id => id < 0 || id >= points.length() || !rings.insert_and_check(id)) {
      bad(
        "pipe junction needs finite directions and distinct existing controls",
      )
    }
  }
  let assigned = assignments(ports)
  if assigned.length() != ports.length() {
    bad("pipe junction has no distinct port assignment")
  }
  let low = density
  let high = 3 * low
  let n = 4 * low
  let added = (6 * 4 * 4 - ports.length() * 2 * 2) * density * density
  if faces.length() + added > @forms.MAX_FACES {
    bad(full)
  }
  let radius = ports.fold(init=0.0, (most, port) => {
      @cmp.maximum(most, port.radius)
    }) *
    1.35
  let vertices : Map[(Int32, Int32, Int32), Int32] = Map([])
  let ball = []
  let quads = []
  let inside = (k : Int32) => k >= low && k < high
  for axis in 0..<6 {
    let open = assigned.contains(axis)
    for j in 0..<n {
      for i in 0..<n {
        if open && inside(i) && inside(j) {
          continue
        }
        let quad = []
        for at in [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)] {
          let place = collar(axis, n, at.0, at.1)
          if vertices.get(place) is Some(id) {
            quad.push(id)
            continue
          }
          let out = @values.vec3(
              place.0.to_double(),
              place.1.to_double(),
              place.2.to_double(),
            ).scale(2.0 / n.to_double()) -
            @values.vec3(1, 1, 1)
          guard out.normalized() is Some(unit) else {
            bad("pipe junction has no radial direction")
          }
          vertices[place] = ball.length()
          quad.push(ball.length())
          ball.push(center + unit.scale(radius))
        }
        quads.push(quad)
      }
    }
  }
  // Which control of a branch each point at the rim of its square is.
  let joined : Map[Int32, Int32] = Map([])
  for number, port in ports {
    let axis = assigned[number]
    let rim = []
    for i in low..<high {
      rim.push((i, low))
    }
    for j in low..<high {
      rim.push((high, j))
    }
    for i = high; i > low; i = i - 1 {
      rim.push((i, high))
    }
    for j = high; j > low; j = j - 1 {
      rim.push((low, j))
    }
    let wire = []
    for at in rim {
      guard vertices.get(collar(axis, n, at.0, at.1)) is Some(id) else {
        bad("pipe junction lost a collar vertex")
      }
      wire.push(id)
    }
    let count = wire.length()
    let at = (offset : Int32, i : Int32) => {
      port.ring[(if port.reverse { offset + count - i } else { offset + i }) %
      count]
    }
    let mut best = 0
    let mut least = @double.infinity
    for offset in 0..<count {
      let mut distance = 0.0
      for i, v in wire {
        distance += (ball[v] - points[at(offset, i)]).len2()
      }
      if distance < least {
        least = distance
        best = offset
      }
    }
    if !least.is_finite() {
      bad("pipe junction cannot align its branch rim")
    }
    for i, v in wire {
      if joined.contains(v) {
        bad("pipe junction collars overlap")
      }
      joined[v] = at(best, i)
    }
  }
  if points.length() + ball.length() - joined.length() > @forms.MAX_POINTS {
    bad(full)
  }
  let ids = []
  for id, point in ball {
    if joined.get(id) is Some(control) {
      ids.push(control)
    } else {
      ids.push(points.length())
      points.push(point)
    }
  }
  for quad in quads {
    faces.push(quad.map(id => ids[id]))
  }
}

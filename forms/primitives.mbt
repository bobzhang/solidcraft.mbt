// The cages to start from. Ported from
// `solidcore/crates/solidcore-forms/src/form_cage.rs` and
// `crates/feature-forms/src/primitives.rs`.

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
const MAX_PATH_POINTS : Int32 = 128

///|
/// What a cage was started from.
#derive(Eq)
pub(all) struct Parameters {
  /// "box", "plane", "face", "quadball", "cylinder", "sphere", "torus", "tube" or "pipe".
  kind : String
  dimensions : (Double, Double, Double)
  segments : (Int32, Int32, Int32)
  /// Of a torus the ring's and the tube's, of a tube the outer and the inner one.
  radii : (Double, Double)
  /// Of a pipe.
  path : Array[@values.Vec3]
}

///|
pub fn Parameters::new(
  kind : String,
  dimensions~ : (Double, Double, Double) = (40, 40, 40),
  segments~ : (Int32, Int32, Int32) = (2, 2, 2),
  radii~ : (Double, Double) = (20, 7),
  path~ : Array[@values.Vec3] = [],
) -> Parameters {
  { kind, dimensions, segments, radii, path, }
}

///|
fn[T] misfit(why : String) -> T raise FormError {
  refuse("form cage: invalid input: \{why}")
}

///|
pub fn Parameters::validate(self : Parameters) -> Unit raise FormError {
  let (x, y, z) = self.dimensions
  let (a, b, c) = self.segments
  if ![x, y, z].all(d => d >= 0.1 && d <= 10000.0) ||
    ![a, b, c].all(n => n >= 1 && n <= 16) {
    misfit("primitive dimensions must be 0.1..10000 mm and segments 1..16")
  }
  if ![self.radii.0, self.radii.1].all(r => r >= 0.0 && r <= 10000.0) ||
    self.path.length() > MAX_PATH_POINTS ||
    !self.path.all(p => p.is_finite() && p.length() <= 100000.0) {
    misfit(
      "primitive metadata must contain finite bounded radii and path points",
    )
  }
  if !(self.kind
    is ("box"
    | "plane"
    | "face"
    | "quadball"
    | "cylinder"
    | "sphere"
    | "torus"
    | "tube"
    | "pipe")) {
    refuse("unknown Forms primitive")
  }
}

///|
/// The cage; the same parameters give the same points and faces in the same order.
pub fn Parameters::build(self : Parameters) -> Cage raise FormError {
  self.validate()
  let (width, _, height) = self.dimensions
  let (around, along, _) = self.segments
  let radius = width / 2.0
  let cage = match self.kind {
    "box" => box_grid(self.dimensions, self.segments, false)
    "plane" | "face" => box_grid(self.dimensions, self.segments, true)
    "quadball" => quadball(radius, around)
    "cylinder" => cylinder(radius, height, around, along)
    "sphere" => sphere(radius, around, along)
    "torus" => torus(self.radii.0, self.radii.1, around, along)
    "tube" => tube(self.radii.0, self.radii.1, height, around, along)
    _ => pipe(radius, self.path, around, along, height)
  }
  cage.validate()
  cage
}

///|
/// A cube grid blown up to a ball of diameter `size`; the points in the box's order.
pub fn radial_box(size : Double, spans : Int32) -> Cage raise FormError {
  if !(size >= 0.1 && size <= 10000.0) || spans < 1 || spans > 4 {
    misfit("size must be 0.1..10000 mm and spans 1..4")
  }
  let cage = box_grid((size, size, size), (spans, spans, spans), false)
  Cage::new(
    cage.points.map(p => {
      p.normalized().unwrap_or(@values.vec3(0, 0, 1)).scale(size * 0.5)
    }),
    cage.faces,
  )
}

///|
/// The six sides of a box as grids that share their rims, or its floor alone.
fn box_grid(
  d : (Double, Double, Double),
  n : (Int32, Int32, Int32),
  plane : Bool,
) -> Cage {
  let (nx, ny, nz) = n
  // Where a side begins, its two directions and its spans along them.
  let sides = if plane {
    [((0, 0, 0), (1, 0, 0), (0, 1, 0), nx, ny)]
  } else {
    [
      ((0, 0, nz), (1, 0, 0), (0, 1, 0), nx, ny),
      ((0, ny, nz), (1, 0, 0), (0, 0, -1), nx, nz),
      ((nx, 0, 0), (0, 1, 0), (0, 0, 1), ny, nz),
      ((0, 0, 0), (0, 1, 0), (1, 0, 0), ny, nx),
      ((0, 0, 0), (1, 0, 0), (0, 0, 1), nx, nz),
      ((0, 0, 0), (0, 0, 1), (0, 1, 0), nz, ny),
    ]
  }
  let points = []
  let faces = []
  let ids : Map[(Int32, Int32, Int32), Int32] = Map([])
  let place = (i : Int32, n : Int32, d : Double) => {
    (i.to_double() / n.to_double() - 0.5) * d
  }
  for side in sides {
    let (o, u, v, ns, nt) = side
    for t in 0..<nt {
      for s in 0..<ns {
        faces.push(
          [(s, t), (s + 1, t), (s + 1, t + 1), (s, t + 1)].map(at => {
            let (a, b) = at
            let k = (
              o.0 + a * u.0 + b * v.0,
              o.1 + a * u.1 + b * v.1,
              o.2 + a * u.2 + b * v.2,
            )
            match ids.get(k) {
              Some(id) => id
              None => {
                let id = points.length()
                points.push(
                  @values.vec3(
                    place(k.0, nx, d.0),
                    place(k.1, ny, d.1),
                    if plane {
                      0
                    } else {
                      place(k.2, nz, d.2)
                    },
                  ),
                )
                ids[k] = id
                id
              }
            }
          }),
        )
      }
    }
  }
  Cage::new(points, faces)
}

///|
fn quadball(radius : Double, spans : Int32) -> Cage {
  let cage = box_grid((2, 2, 2), (spans, spans, spans), false)
  let root = (x : Double) => (if x > 0.0 { x } else { 0.0 }).sqrt()
  Cage::new(
    cage.points.map(p => {
      let (x, y, z) = (p.x, p.y, p.z)
      let (xx, yy, zz) = (x * x, y * y, z * z)
      @values.vec3(
        x * root(1.0 - yy / 2.0 - zz / 2.0 + yy * zz / 3.0),
        y * root(1.0 - zz / 2.0 - xx / 2.0 + zz * xx / 3.0),
        z * root(1.0 - xx / 2.0 - yy / 2.0 + xx * yy / 3.0),
      ).scale(radius)
    }),
    cage.faces,
  )
}

///|
/// A box grid whose squares are bent to circles, its caps of quads.
fn cylinder(
  radius : Double,
  height : Double,
  sides : Int32,
  layers : Int32,
) -> Cage {
  let cage = box_grid(
    (2.0 * radius, 2.0 * radius, height),
    (2 * sides, 2 * sides, layers),
    false,
  )
  Cage::new(
    cage.points.map(p => {
      let distance = if p.x.abs() > p.y.abs() { p.x.abs() } else { p.y.abs() }
      if !(distance > radius * 1.0e-12) {
        return p
      }
      let (u, v) = (p.x / distance, p.y / distance)
      let angle = if u.abs() >= v.abs() {
        if u >= 0.0 {
          PI / 4.0 * v
        } else {
          PI - PI / 4.0 * v
        }
      } else if v >= 0.0 {
        PI / 2.0 - PI / 4.0 * u
      } else {
        -PI / 2.0 + PI / 4.0 * u
      }
      @values.vec3(distance * @det.cos(angle), distance * @det.sin(angle), p.z)
    }),
    cage.faces,
  )
}

///|
/// Rings of latitude, with quads at the poles too.
fn sphere(radius : Double, longitude : Int32, latitude : Int32) -> Cage {
  let n = 8 * longitude
  let rings = 4 * latitude - 1
  let points = [@values.vec3(0, 0, 1).scale(radius)]
  for j in 1..<=rings {
    let a = PI * j.to_double() / (rings + 1).to_double()
    for i in 0..<n {
      let b = TAU * i.to_double() / n.to_double()
      points.push(
        @values.vec3(
          @det.sin(a) * @det.cos(b),
          @det.sin(a) * @det.sin(b),
          @det.cos(a),
        ).scale(radius),
      )
    }
  }
  let south = points.length()
  points.push(@values.vec3(-0.0, -0.0, -1).scale(radius))
  let at = (r : Int32, i : Int32) => 1 + r * n + i % n
  let faces = []
  for i in 0..<(n / 2) {
    faces.push([0, at(0, 2 * i), at(0, 2 * i + 1), at(0, 2 * i + 2)])
  }
  for j in 0..<(rings - 1) {
    for i in 0..<n {
      faces.push([at(j, i), at(j + 1, i), at(j + 1, i + 1), at(j, i + 1)])
    }
  }
  for i in 0..<(n / 2) {
    faces.push([
      south,
      at(rings - 1, 2 * i + 2),
      at(rings - 1, 2 * i + 1),
      at(rings - 1, 2 * i),
    ])
  }
  Cage::new(points, faces)
}

///|
fn torus(
  major : Double,
  minor : Double,
  u : Int32,
  v : Int32,
) -> Cage raise FormError {
  if !(minor > 0.0 && major > minor && major + minor <= 10000.0) {
    misfit("torus requires 0 < minor radius < major radius")
  }
  let (n, m) = (4 * u, 4 * v)
  let points = []
  for i in 0..<n {
    let a = TAU * i.to_double() / n.to_double()
    for j in 0..<m {
      let b = TAU * j.to_double() / m.to_double()
      let r = major + minor * @det.cos(b)
      points.push(
        @values.vec3(r * @det.cos(a), r * @det.sin(a), minor * @det.sin(b)),
      )
    }
  }
  let at = (i : Int32, j : Int32) => i % n * m + j % m
  let faces = []
  for i in 0..<n {
    for j in 0..<m {
      faces.push([at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1)])
    }
  }
  Cage::new(points, faces)
}

///|
fn tube(
  outer : Double,
  inner : Double,
  height : Double,
  sides : Int32,
  layers : Int32,
) -> Cage raise FormError {
  if !(inner > 0.0 && outer > inner && outer <= 10000.0) {
    misfit("tube requires 0 < inner radius < outer radius")
  }
  let n = 4 * sides
  let wall = (layers + 1) * n
  let points = []
  for radius in [outer, inner] {
    for j in 0..<=layers {
      for i in 0..<n {
        let a = TAU * i.to_double() / n.to_double()
        points.push(
          @values.vec3(
            radius * @det.cos(a),
            radius * @det.sin(a),
            height * (j.to_double() / layers.to_double() - 0.5),
          ),
        )
      }
    }
  }
  let out = (j : Int32, i : Int32) => j * n + i % n
  let into = (j : Int32, i : Int32) => wall + j * n + i % n
  let faces = []
  for j in 0..<layers {
    for i in 0..<n {
      faces.push([out(j, i), out(j, i + 1), out(j + 1, i + 1), out(j + 1, i)])
      faces.push([
        into(j, i),
        into(j + 1, i),
        into(j + 1, i + 1),
        into(j, i + 1),
      ])
    }
  }
  for i in 0..<n {
    faces.push([
      out(layers, i),
      out(layers, i + 1),
      into(layers, i + 1),
      into(layers, i),
    ])
    faces.push([out(0, i + 1), out(0, i), into(0, i), into(0, i + 1)])
  }
  Cage::new(points, faces)
}

///|
/// A cylinder bent along a path.
fn pipe(
  radius : Double,
  path : Array[@values.Vec3],
  sides : Int32,
  samples : Int32,
  height : Double,
) -> Cage raise FormError {
  let path = if path.is_empty() {
    [
      @values.vec3(0, 0, -height / 2.0),
      @values.vec3(0, 0, 0),
      @values.vec3(height / 3.0, 0, height / 2.0),
    ]
  } else {
    path
  }
  let count = path.length()
  if count < 2 || count > MAX_PATH_POINTS {
    misfit("pipe requires 2..128 finite path points")
  }
  let ways = []
  let lengths = []
  let mut total = 0.0
  for i in 1..<count {
    let delta = path[i] - path[i - 1]
    let len = delta.length()
    guard len > 1.0e-9 && len.is_finite() else {
      misfit("pipe path has coincident points")
    }
    ways.push(delta.over(len))
    lengths.push(len)
    total += len
  }
  let layers = samples * (count - 1)
  if layers > 256 {
    misfit("pipe path sample budget exceeded")
  }
  let side = 2 * sides
  if 2 * side * side + 4 * side * layers > MAX_FACES {
    misfit("pipe cage exceeds the editable face budget")
  }
  let frames = []
  let mut previous = ways[0]
  let across = if previous.x.abs() < 0.9 {
    @values.vec3(1, 0, 0)
  } else {
    @values.vec3(0, 1, 0)
  }
  guard previous.cross(across).normalized() is Some(first) else {
    misfit("pipe frame")
  }
  let mut u = first
  for i in 0..<count {
    let tangent = if i == 0 {
      ways[0]
    } else if i == count - 1 {
      ways[i - 1]
    } else {
      match (ways[i - 1] + ways[i]).normalized() {
        Some(t) => t
        None => misfit("pipe path reverses direction")
      }
    }
    u = @geom.transport(u, previous, tangent) catch {
      why => misfit(why.to_string())
    }
    previous = tangent
    frames.push((u, tangent.cross(u)))
  }
  let cage = cylinder(radius, total, sides, layers)
  let points = []
  for p in cage.points {
    let mut distance = p.z + total / 2.0
    let mut segment = 0
    while segment + 1 < lengths.length() && distance > lengths[segment] {
      distance -= lengths[segment]
      segment += 1
    }
    let t = (distance / lengths[segment]).clamp(min=0.0, max=1.0)
    let (u0, v0) = frames[segment]
    let (u1, v1) = frames[segment + 1]
    let u = u0.scale(1.0 - t) + u1.scale(t)
    let v = v0.scale(1.0 - t) + v1.scale(t)
    guard @geom.proper_frame(u, v) is Some((up, vp, _)) else {
      misfit("pipe frame flips")
    }
    points.push(
      path[segment].scale(1.0 - t) +
      path[segment + 1].scale(t) +
      up.scale(p.x) +
      vp.scale(p.y),
    )
  }
  Cage::new(points, cage.faces)
}

///|
/// A box, a plane or a ball of one size with the same spans every way.
pub fn primitive(
  kind : String,
  size : Double,
  spans : Int32,
) -> Cage raise FormError {
  if !(size >= 0.1 && size <= 10000.0) || spans < 1 || spans > 4 {
    refuse("size must be 0.1..10000 mm and spans 1..4")
  }
  match kind {
    "sphere" => radial_box(size, spans)
    "box" | "plane" =>
      Parameters::new(
        kind,
        dimensions=(size, size, size),
        segments=(spans, spans, spans),
        radii=(0, 0),
      ).build()
    _ => refuse("unknown primitive")
  }
}

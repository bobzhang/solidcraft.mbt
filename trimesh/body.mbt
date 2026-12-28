// A body made of triangles. Ported from `crates/kernel-solidcore/src/meshbody.rs` and
// `solidcore-faceted/src/faceted_exchange/winding.rs`.

///|
/// Why a mesh isn't taken.
#derive(@debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
/// The most triangles of a mesh.
pub const MAX_TRIANGLES : Int32 = 1_000_000

///|
/// Coordinates are below this, in millimetres.
const MAX_COORD : Double = 1.0e9

///|
/// The corners of a triangle, as indices into the points.
pub type Tri = (Int32, Int32, Int32)

///|
/// A direction for each corner of a triangle, to shade it as a curved face.
pub type Shade = (@values.Vec3, @values.Vec3, @values.Vec3)

///|
/// A mesh as a design keeps it.
pub struct Source {
  name : String
  points : Array[@values.Vec3]
  triangles : Array[Tri]
  /// One for each triangle, or none for a mesh of flat faces.
  shades : Array[Shade]
  /// The sides between two triangles of one polygon, which aren't drawn.
  diagonals : Array[(Int32, Int32)]
  color : (Float, Float, Float)?
}

///|
pub fn Source::new(
  name : String,
  points : Array[@values.Vec3],
  triangles : Array[Tri],
  shades~ : Array[Shade] = [],
  diagonals~ : Array[(Int32, Int32)] = [],
  color? : (Float, Float, Float),
) -> Source {
  { name, points, triangles, shades, diagonals, color, }
}

///|
/// A body of triangles: points in one place are one, its triangles all have three different corners
/// and go round the same way, outward when it is closed.
pub struct Body {
  points : Array[@values.Vec3]
  triangles : Array[Tri]
  shades : Array[Shade]
  diagonals : Array[(Int32, Int32)]
  /// Whether every side belongs to two triangles, so that it has an inside.
  closed : Bool
}

///|
/// The body of a mesh. Refuses damaged numbers, and a mesh without a triangle.
pub fn Source::body(self : Source) -> Body raise Refused {
  finished(self.shared())
}

///|
/// The same mesh with the points in one place as one, and without the triangles that have no three
/// corners then.
fn Source::welded(self : Source) -> Source raise Refused {
  let count = self.triangles.length()
  if count > MAX_TRIANGLES {
    refuse("mesh with \{count} triangles (limit \{MAX_TRIANGLES})")
  }
  if self.diagonals.length() > MAX_TRIANGLES {
    refuse(
      "mesh with \{self.diagonals.length()} fan diagonals (limit \{MAX_TRIANGLES})",
    )
  }
  let some = (v : @values.Vec3) => {
    v.is_finite() && (v.x != 0 || v.y != 0 || v.z != 0)
  }
  if !self.shades.is_empty() &&
    (
      self.shades.length() != count ||
      self.shades.any(s => !(some(s.0) && some(s.1) && some(s.2)))
    ) {
    refuse(
      "mesh shading normals must contain three finite nonzero vectors per triangle",
    )
  }
  let fits = (x : Double) => x.abs() < MAX_COORD
  if self.points.any(p => !(fits(p.x) && fits(p.y) && fits(p.z))) {
    refuse("mesh with non-finite or huge coordinates")
  }
  let points = []
  let places : Places = Places::new(self.points.length())
  let moved = self.points.map(p => places.at(p, points))
  let here = (i : Int32) => i >= 0 && i < moved.length()
  let triangles = []
  let shades = []
  for i, t in self.triangles {
    if !(here(t.0) && here(t.1) && here(t.2)) {
      refuse("mesh triangle refers to a missing vertex")
    }
    let (a, b, c) = (moved[t.0], moved[t.1], moved[t.2])
    if a == b || b == c || c == a {
      continue
    }
    triangles.push((a, b, c))
    if i < self.shades.length() {
      shades.push(self.shades[i])
    }
  }
  let diagonals = []
  for d in self.diagonals {
    if !(here(d.0) && here(d.1)) {
      refuse("mesh fan diagonal refers to a missing vertex")
    }
    let (a, b) = (moved[d.0], moved[d.1])
    if a != b {
      diagonals.push((a, b))
    }
  }
  if triangles.is_empty() {
    refuse("mesh has no triangles")
  }
  { ..self, points, triangles, shades, diagonals, }
}

///|
/// Finds a point among those seen, by its exact coordinates.
priv struct Places {
  slots : FixedArray[Int32]
  mask : Int32
}

///|
fn Places::new(count : Int32) -> Places {
  let mut size = 16
  while size < count * 2 {
    size *= 2
  }
  { slots: FixedArray::make(size, -1), mask: size - 1, }
}

///|
fn mixed(bits : Int64) -> Int64 {
  let x = bits * -7046029254386353131L
  x ^ (x >> 29)
}

///|
/// The index of the point in `points`, where it is added when it is new.
fn Places::at(
  self : Places,
  p : @values.Vec3,
  points : Array[@values.Vec3],
) -> Int32 {
  // -0 and 0 are one place.
  let bits = (x : Double) => (x + 0.0).reinterpret_as_int64()
  let mut h = mixed(mixed(mixed(bits(p.x)) + bits(p.y)) + bits(p.z))
  h = h ^ (h >> 32)
  let mut at = h.to_int() & self.mask
  while self.slots[at] >= 0 {
    let q = points[self.slots[at]]
    if q.x == p.x && q.y == p.y && q.z == p.z {
      return self.slots[at]
    }
    at = (at + 1) & self.mask
  }
  let next = points.length()
  self.slots[at] = next
  points.push(p)
  next
}

///|
/// A side that no other triangle shares, or that more than two do.
const ALONE : Int32 = -1

///|
const CROWDED : Int32 = -2

///|
fn side(t : Tri, k : Int32) -> (Int32, Int32) {
  match k {
    0 => (t.0, t.1)
    1 => (t.1, t.2)
    _ => (t.2, t.0)
  }
}

///|
/// For each side of each triangle the one side it shares, `3 * triangle + side`.
fn paired(triangles : Array[Tri], points : Int32) -> FixedArray[Int32] {
  let count = triangles.length() * 3
  let links = FixedArray::make(count, ALONE)
  let mut size = 16
  while size < count * 2 {
    size *= 2
  }
  let mask = size - 1
  // The first side between two points; `CROWDED` when three or more have been met.
  let slots = FixedArray::make(size, ALONE)
  let keys = FixedArray::make(size, 0L)
  for i in 0..<count {
    let (a, b) = side(triangles[i / 3], i % 3)
    let (low, high) = if a < b { (a, b) } else { (b, a) }
    let key = low.to_int64() * points.to_int64() + high.to_int64()
    let h = mixed(key)
    let mut at = (h ^ (h >> 32)).to_int() & mask
    while slots[at] != ALONE && keys[at] != key {
      at = (at + 1) & mask
    }
    match slots[at] {
      ALONE => {
        slots[at] = i
        keys[at] = key
      }
      CROWDED => ()
      first =>
        if links[first] == ALONE {
          links[first] = i
          links[i] = first
        } else {
          links[links[first]] = ALONE
          links[first] = ALONE
          slots[at] = CROWDED
        }
    }
  }
  links
}

///|
fn turned(t : Tri) -> Tri {
  (t.0, t.2, t.1)
}

///|
/// Turns the triangles of each connected sheet the same way, as most of them are, and outward when
/// the mesh is closed.
fn finished(mesh : Source) -> Body {
  let { points, triangles, shades, diagonals, .. } = mesh
  let count = triangles.length()
  let links = paired(triangles, points.length())
  let turn = i => {
    triangles[i] = turned(triangles[i])
    if i < shades.length() {
      let s = shades[i]
      shades[i] = (s.0, s.2, s.1)
    }
  }
  let seen = FixedArray::make(count, false)
  let mut closed = true
  let ahead = []
  let sheet = []
  for start in 0..<count {
    if seen[start] {
      continue
    }
    seen[start] = true
    let mut reversed = 0
    sheet.clear()
    ahead.push(start)
    while ahead.pop() is Some(i) {
      sheet.push(i)
      for k in 0..<3 {
        let link = links[3 * i + k]
        if link == ALONE {
          closed = false
          continue
        }
        let j = link / 3
        let own = side(triangles[i], k)
        let t = triangles[j]
        let same = own == side(t, 0) || own == side(t, 1) || own == side(t, 2)
        if seen[j] {
          // Directions that contradict each other round a loop have no inside.
          if same {
            closed = false
          }
          continue
        }
        seen[j] = true
        if same {
          turn(j)
          let ab = links[3 * j]
          links[3 * j] = links[3 * j + 2]
          links[3 * j + 2] = ab
          reversed += 1
        }
        ahead.push(j)
      }
    }
    if reversed > sheet.length() / 2 {
      for i in sheet {
        turn(i)
      }
    }
  }
  let body : Body = { points, triangles, shades, diagonals, closed, }
  if closed && body.volume6() < 0 {
    for i in 0..<count {
      turn(i)
    }
  }
  body
}

///|
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @values.vec3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
/// Six times the volume inside.
fn Body::volume6(self : Body) -> Double {
  let o = self.points[0]
  let mut sum = 0.0
  for t in self.triangles {
    let a = self.points[t.0] - o
    let n = cross(self.points[t.1] - o, self.points[t.2] - o)
    sum += a.x * n.x + a.y * n.y + a.z * n.z
  }
  sum
}

///|
/// The volume, or none for a mesh with an open side.
pub fn Body::volume(self : Body) -> Double? {
  if self.closed {
    Some(self.volume6() / 6)
  } else {
    None
  }
}

///|
pub fn Body::area(self : Body) -> Double {
  let mut sum = 0.0
  for t in self.triangles {
    let a = self.points[t.0]
    let n = cross(self.points[t.1] - a, self.points[t.2] - a)
    sum += (n.x * n.x + n.y * n.y + n.z * n.z).sqrt()
  }
  sum / 2
}

///|
/// How many triangles, sides and corners it has.
pub fn Body::counts(self : Body) -> (Int32, Int32, Int32) {
  let sides : Set[(Int32, Int32)] = Set([])
  let corners : Set[Int32] = Set([])
  for t in self.triangles {
    for side in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
      sides.insert(if side.0 < side.1 { side } else { (side.1, side.0) })
      corners.insert(side.0)
    }
  }
  (self.triangles.length(), sides.length(), corners.length())
}

///|
/// The lower and the upper corner of the box round it.
pub fn Body::bounds(self : Body) -> (@values.Vec3, @values.Vec3) {
  let mut low = self.points[self.triangles[0].0]
  let mut high = low
  let one = (p : @values.Vec3) => {
    low = @values.vec3(
      Double::min(low.x, p.x),
      Double::min(low.y, p.y),
      Double::min(low.z, p.z),
    )
    high = @values.vec3(
      Double::max(high.x, p.x),
      Double::max(high.y, p.y),
      Double::max(high.z, p.z),
    )
  }
  for t in self.triangles {
    one(self.points[t.0])
    one(self.points[t.1])
    one(self.points[t.2])
  }
  (low, high)
}

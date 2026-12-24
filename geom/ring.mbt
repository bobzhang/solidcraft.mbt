// `ring.rs`: chains of items in order. A `Ring` closes back on its first item (a
// polygon's corners, a loop of segments, a fan of rays), a `Path` has two ends (a
// polyline, a sweep path). Which one a chain is lives in its type, so code that
// walks its edges never wraps an index by hand, and what only a closed chain has
// (an area, an inside) is only asked of a ring. (The original has one type,
// `Chain<T, Ends>`, under both names.)

///|
/// A closed chain: the last item joins the first.
#derive(Eq, Debug)
pub(all) struct Ring[T] {
  items : Array[T]
}

///|
/// An open chain from its first item to its last.
#derive(Eq, Debug)
pub(all) struct Path[T] {
  items : Array[T]
}

///|
pub impl[T] Default for Ring[T] with fn default() {
  { items: [], }
}

///|
pub impl[T] Default for Path[T] with fn default() {
  { items: [], }
}

///|
/// The ring of `items`, in order.
pub fn[T] Ring::new(items : Array[T]) -> Ring[T] {
  { items, }
}

///|
/// The path of `items`, in order.
pub fn[T] Path::new(items : Array[T]) -> Path[T] {
  { items, }
}

///|
/// How many items it has.
pub fn[T] Ring::length(self : Ring[T]) -> Int32 {
  self.items.length()
}

///|
/// How many items it has.
pub fn[T] Path::length(self : Path[T]) -> Int32 {
  self.items.length()
}

///|
/// The items once each.
pub fn[T] Ring::iter(self : Ring[T]) -> Iter[T] {
  self.items.iter()
}

///|
/// The items once each.
pub fn[T] Path::iter(self : Path[T]) -> Iter[T] {
  self.items.iter()
}

///|
/// Each item with the next: as many edges as items (the last with the first; a
/// lone item pairs with itself).
pub fn[T] Ring::edges(self : Ring[T]) -> Iter[(T, T)] {
  around(self.items)
}

///|
/// Each item with the next: one edge fewer than items.
pub fn[T] Path::edges(self : Path[T]) -> Iter[(T, T)] {
  let items = self.items
  let mut i = 0
  Iter(() => {
    if i + 1 < items.length() {
      let edge = (items[i], items[i + 1])
      i += 1
      Some(edge)
    } else {
      None
    }
  })
}

///|
/// `Ring::edges` of items held elsewhere, for a type that keeps a closed ring in
/// a field of its own (a profile loop's joints).
pub fn[T] around(items : ArrayView[T]) -> Iter[(T, T)] {
  let n = items.length()
  let mut i = 0
  Iter(() => {
    if i < n {
      let edge = (items[i], items[if i + 1 < n { i + 1 } else { 0 }])
      i += 1
      Some(edge)
    } else {
      None
    }
  })
}

///|
/// Each item with the one before and the one after it: `(previous, item, next)`,
/// once per item.
pub fn[T] Ring::corners(self : Ring[T]) -> Iter[(T, T, T)] {
  let items = self.items
  let n = items.length()
  let mut i = 0
  Iter(() => {
    if i < n {
      let before = items[if i == 0 { n - 1 } else { i - 1 }]
      let after = items[if i + 1 < n { i + 1 } else { 0 }]
      let corner = (before, items[i], after)
      i += 1
      Some(corner)
    } else {
      None
    }
  })
}

///|
/// The ring through the same items: the last joined back to the first.
pub fn[T] Path::close(self : Path[T]) -> Ring[T] {
  { items: self.items, }
}

///|
/// The smallest box holding every item (empty for an empty ring).
pub fn Ring::bounds(self : Ring[@values.Vec2]) -> Aabb2 {
  Aabb2::from_iter(self.items.iter())
}

///|
/// The smallest box holding every item (empty for an empty path).
pub fn Path::bounds(self : Path[@values.Vec2]) -> Aabb2 {
  Aabb2::from_iter(self.items.iter())
}

///|
/// A point in a plane, whichever type holds it.
pub(open) trait Planar {
  /// Its two coordinates.
  fn xy(Self) -> (Double, Double)
}

///|
pub impl Planar for @values.Vec2 with fn xy(self) {
  (self.x, self.y)
}

///|
/// A plain pair (`[f64; 2]` in the original).
pub impl Planar for (Double, Double) with fn xy(self) {
  self
}

///|
/// The area the ring encloses, positive when it runs counter-clockwise. Summed
/// about the first point, so that a small ring far from the origin keeps its
/// digits.
pub fn[P : Planar] Ring::signed_area(self : Ring[P]) -> Double {
  guard self.items is [first, ..] else { return 0.0 }
  let (ox, oy) = Planar::xy(first)
  // Rust's `sum` of floats starts from -0.0.
  let mut sum = -0.0
  for edge in self.edges() {
    let (a, b) = edge
    let (ax, ay) = Planar::xy(a)
    let (bx, by) = Planar::xy(b)
    let (ax, ay, bx, by) = (ax - ox, ay - oy, bx - ox, by - oy)
    sum += ax * by - ay * bx
  }
  0.5 * sum
}

///|
/// Even-odd containment: whether a ray from `p` along +x crosses the ring an odd
/// number of times.
pub fn[P : Planar] Ring::contains(self : Ring[P], p : P) -> Bool {
  let (px, py) = Planar::xy(p)
  let mut inside = false
  for edge in self.edges() {
    let (a, b) = edge
    let (ax, ay) = Planar::xy(a)
    let (bx, by) = Planar::xy(b)
    if (ay > py) != (by > py) && px < ax + (py - ay) / (by - ay) * (bx - ax) {
      inside = !inside
    }
  }
  inside
}

///|
/// The ring's vector area (Newell's method): its direction the normal the ring
/// turns about, its length the area it encloses when flat; its dot with a unit
/// vector `n` is the area seen along `n`, positive when the ring runs
/// counter-clockwise about it.
pub fn Ring::area_vector(self : Ring[@values.Vec3]) -> @values.Vec3 {
  // About the first point, as `signed_area`.
  guard self.items is [o, ..] else { return @values.vec3_zero }
  let mut s = @values.vec3_zero
  for edge in self.edges() {
    let (a, b) = edge
    s = s + (a - o).cross(b - o)
  }
  s.scale(0.5)
}

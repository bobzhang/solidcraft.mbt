// Ported from solidcore-faceted's mesh_reduce/collision.rs (`Bvh`): the boxes about the triangles
// of a mesh as a tree, in which a triangle can move or go.

///|
priv struct Box {
  lo : Vec3
  hi : Vec3
}

///|
fn box_of(at : ArrayView[Vec3]) -> Box {
  let mut lo = at[0]
  let mut hi = at[0]
  for p in at {
    lo = @values.vec3(lo.x.fmin(p.x), lo.y.fmin(p.y), lo.z.fmin(p.z))
    hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
  }
  { lo, hi, }
}

///|
fn Box::with_box(self : Box, other : Box) -> Box {
  let (a, b, c, d) = (self.lo, other.lo, self.hi, other.hi)
  {
    lo: @values.vec3(a.x.fmin(b.x), a.y.fmin(b.y), a.z.fmin(b.z)),
    hi: @values.vec3(c.x.fmax(d.x), c.y.fmax(d.y), c.z.fmax(d.z)),
  }
}

///|
fn Box::meets(self : Box, other : Box, by : Double) -> Bool {
  let (a, b, c, d) = (self.lo, self.hi, other.lo, other.hi)
  a.x - by <= d.x &&
  c.x - by <= b.x &&
  a.y - by <= d.y &&
  c.y - by <= b.y &&
  a.z - by <= d.z &&
  c.z - by <= b.z
}

///|
/// A tree in which the children of node n are 2n and 2n + 1; the triangles are at its leaves.
priv struct Boxes {
  leaves : Int32
  /// The leaf of each triangle, and the triangle of each leaf.
  leaf : FixedArray[Int32]
  triangle : FixedArray[Int32]
  /// None where nothing is.
  nodes : FixedArray[Box?]
}

///|
fn Boxes::new(count : Int32, at : (Int32) -> FixedArray[Vec3]) -> Boxes {
  let mut leaves = 1
  while leaves < count {
    leaves = leaves * 2
  }
  let boxes = FixedArray::makei(count, i => box_of(at(i)))
  let order = FixedArray::makei(leaves, i => if i < count { i } else { -1 })
  arrange(order, 0, count, leaves, boxes)
  let leaf = FixedArray::make(count, 0)
  let nodes : FixedArray[Box?] = FixedArray::make(2 * leaves, None)
  for slot, i in order {
    if i >= 0 {
      leaf[i] = leaves + slot
      nodes[leaves + slot] = Some(boxes[i])
    }
  }
  for n = leaves - 1; n >= 1; n = n - 1 {
    nodes[n] = both(nodes[2 * n], nodes[2 * n + 1])
  }
  { leaves, leaf, triangle: order, nodes, }
}

///|
fn both(a : Box?, b : Box?) -> Box? {
  match (a, b) {
    (Some(a), Some(b)) => Some(a.with_box(b))
    (None, b) => b
    (a, None) => a
  }
}

///|
/// Puts triangles near each other into neighbouring slots: `count` of them, from `from` on, where
/// there are `room` slots.
fn arrange(
  order : FixedArray[Int32],
  from : Int32,
  count : Int32,
  room : Int32,
  boxes : FixedArray[Box],
) -> Unit {
  let half = room / 2
  if count <= half || count < 3 {
    if half > 1 && count > 2 {
      arrange(order, from, count, half, boxes)
    }
    return
  }
  let mut about = boxes[order[from]]
  for i in (from + 1)..<(from + count) {
    about = about.with_box(boxes[order[i]])
  }
  let size = about.hi - about.lo
  let axis = if size.x > size.y && size.x > size.z {
    0
  } else if size.y > size.z {
    1
  } else {
    2
  }
  let middle = (i : Int32) => {
    along(boxes[i].lo, axis) * 0.5 + along(boxes[i].hi, axis) * 0.5
  }
  // The least `half` to the front.
  let before = (a : Int32, b : Int32) => {
    let (x, y) = (middle(a), middle(b))
    x < y || (x == y && a < b)
  }
  let mut lo = from
  let mut hi = from + count - 1
  let want = from + half
  while lo < hi {
    let pivot = order[lo + (hi - lo) / 2]
    let mut i = lo
    let mut j = hi
    while i <= j {
      while before(order[i], pivot) {
        i += 1
      }
      while before(pivot, order[j]) {
        j -= 1
      }
      if i <= j {
        let t = order[i]
        order[i] = order[j]
        order[j] = t
        i += 1
        j -= 1
      }
    }
    if want <= j {
      hi = j
    } else if want >= i {
      lo = i
    } else {
      break
    }
  }
  arrange(order, from, half, half, boxes)
  arrange(order, want, count - half, half, boxes)
}

///|
fn Boxes::update(self : Boxes, i : Int32, box : Box?) -> Unit {
  let mut n = self.leaf[i]
  self.nodes[n] = box
  while n > 1 {
    n = n / 2
    self.nodes[n] = both(self.nodes[2 * n], self.nodes[2 * n + 1])
  }
}

///|
/// Whether `test` holds for a triangle whose box comes within `by` of this one.
fn Boxes::any(
  self : Boxes,
  box : Box,
  by : Double,
  test_ : (Int32, Box) -> Bool,
) -> Bool {
  let mut n = 1
  for ;; {
    if self.nodes[n] is Some(b) && box.meets(b, by) {
      if n < self.leaves {
        n = 2 * n
        continue
      }
      if test_(self.triangle[n - self.leaves], b) {
        return true
      }
    }
    while n > 1 && n % 2 == 1 {
      n = n / 2
    }
    if n == 1 {
      return false
    }
    n += 1
  }
}

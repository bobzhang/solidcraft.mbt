// The part of `crates/geom/src/bvh.rs` that `without_repeated_loops` uses, over flat boxes
// (the original gives its 3D hierarchy boxes at z = 0). A private copy.

///|
/// Items a leaf holds at most.
const LEAF : Int32 = 4

///|
/// A box of the hierarchy: a leaf with `count` items from `first` in the order, or (`count` 0)
/// the two nodes from `first`.
priv struct BvhNode {
  bounds : @geom.Aabb2
  first : Int32
  count : Int32
}

///|
/// A hierarchy over boxes; items are the boxes' indices.
priv struct Bvh {
  nodes : Array[BvhNode]
  order : Array[Int32]
}

///|
/// The hierarchy over `boxes` (empty boxes are left out).
fn Bvh::new(boxes : Array[@geom.Aabb2]) -> Bvh {
  let order = []
  for i, b in boxes {
    if !b.is_empty() && finite_box(b) {
      order.push(i)
    }
  }
  let nodes = []
  if order.is_empty() {
    return { nodes, order, }
  }
  let unfilled : BvhNode = { bounds: @geom.aabb2_empty, first: 0, count: 0, }
  nodes.push(unfilled)
  // (node, start, end) in `order` still to be filled in.
  let todo = [(0, 0, order.length())]
  while todo.pop() is Some((n, start, end)) {
    let mut bounds = @geom.aabb2_empty
    let mut centres = @geom.aabb2_empty
    for k in start..<end {
      let b = boxes[order[k]]
      bounds = bounds.union(b)
      centres = centres.add(b.center())
    }
    let size = centres.size()
    let along_x = size.x >= size.y
    let extent = if along_x { size.x } else { size.y }
    if end - start <= LEAF || !(extent > 0.0) {
      nodes[n] = { bounds, first: start, count: end - start, }
      continue
    }
    let key = (i : Int32) => {
      let c = boxes[i].center()
      if along_x {
        c.x
      } else {
        c.y
      }
    }
    // The original only parts the items about the middle one; in order they are parted too.
    let span = Array::makei(end - start, k => order[start + k])
    stable_sort(span, (a, b) => total_cmp(key(a), key(b)))
    for k, i in span {
      order[start + k] = i
    }
    let mid = (end - start) / 2
    let left = nodes.length()
    nodes.push(unfilled)
    nodes.push(unfilled)
    nodes[n] = { bounds, first: left, count: 0, }
    todo.push((left, start, start + mid))
    todo.push((left + 1, start + mid, end))
  }
  { nodes, order, }
}

///|
/// Calls `item` with every item in a leaf whose box, and every box above it, meets `b`.
fn Bvh::visit(self : Bvh, b : @geom.Aabb2, item : (Int32) -> Unit) -> Unit {
  if self.nodes.is_empty() {
    return
  }
  let stack = [0]
  while stack.pop() is Some(n) {
    let node = self.nodes[n]
    if !node.bounds.meets(b) {
      continue
    }
    if node.count > 0 {
      for k in node.first..<(node.first + node.count) {
        item(self.order[k])
      }
    } else {
      stack.push(node.first + 1)
      stack.push(node.first)
    }
  }
}

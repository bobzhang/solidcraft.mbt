///|
/// The root of `i`'s set, halving the path on the way (`parent[i]` is `i` for a
/// root). An index outside `parent` is its own root.
pub fn find(parent : Array[Int32], i : Int32) -> Int32 {
  let mut i = i
  while parent.get(i) is Some(p) {
    if p == i {
      break
    }
    parent[i] = parent.get(p).unwrap_or(p)
    i = p
  }
  i
}

///|
/// Join the sets of `a` and `b`.
pub fn union(parent : Array[Int32], a : Int32, b : Int32) -> Unit {
  let ra = find(parent, a)
  let rb = find(parent, b)
  if ra >= 0 && ra < parent.length() {
    parent[ra] = rb
  }
}

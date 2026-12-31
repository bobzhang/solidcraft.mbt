// The order the faces of the result are written in: which vertices on a rim the next operation
// removes goes by it. A port in part (solidcore-kernel/src/boolean/merge/p4.rs `make_other_faces`
// and topology/topology_traverser.rs `collect_faces`); where the loops of a face that was cut
// start is not followed, and that of its parts is read off SolidCraft's answers.

///|
/// Whether `in_order` tells the original's order: read off its answers for flat and round tools,
/// not for rings and free-form ones, and not where the result falls apart. There the original
/// keeps the order in the first part and collects the others anew; as which piece of a body has
/// which name goes by it after the next cut, those stay in the order of the faces as they were.
fn Work::order_is_known(self : Work, hulls : Array[Hull]) -> Bool {
  hulls.iter().filter(h => h.volume > 0.0).count() == 1 &&
  self.faces
  .iter()
  .all(f => {
    f.op == 0 ||
    f.srf is (Plane(..) | Cylinder(_, ..) | Cone(_, ..) | Sphere(_, ..))
  })
}

///|
/// The faces of the first body where they were, but those that lost a part of their rim behind
/// the others; then the second body's from the ones that met the first, each followed by its
/// neighbours, the last found first.
fn Work::in_order(
  self : Work,
  sheets : Array[Sheet],
  parts : Array[Part],
  op : Op,
) -> Array[Sheet] {
  // flat faces with a part of the outer rim gone and another one kept
  let gone : Map[Int32, Bool] = Map([])
  let left : Map[Int32, Bool] = Map([])
  for p in parts {
    let f = self.faces[p.face]
    guard f.op == 0 && f.srf is Plane(_) && !f.loops.is_empty() else {
      continue
    }
    let rim = p.loops
      .iter()
      .any(l => {
        l
        .iter()
        .any(h => h.bound && f.loops[0].iter().any(u => u.edge == h.edge))
      })
    guard rim else { continue }
    if op.keeps(true, p.side) is Some(_) {
      left[p.face] = true
    } else {
      gone[p.face] = true
    }
  }
  // (only what a rim can be beside moves: a body's pieces are named by the order of its faces
  // in older designs, so that one stays where it doesn't matter)
  let round = (s : Sheet) => {
    s.loops.iter().any(l => l.iter().any(h => self.arcs[h.arc].crv is Conic(_)))
  }
  let late = (s : Sheet) => {
    gone.contains(s.face) && left.contains(s.face) && round(s)
  }
  let first = sheets.filter(s => self.faces[s.face].op == 0)
  let out = first.filter(s => !late(s))
  out.append(first.filter(late))
  let other = sheets.filter(s => self.faces[s.face].op != 0)
  if !other.iter().any(s => round(s)) {
    out.append(other)
    return self.from_drawn(out, round)
  }
  // the second body's, over the edges that aren't the first's too
  let uses = uses_of(other)
  let seen = Array::make(other.length(), false)
  let shared = (h : Half) => self.arcs[h.arc].on_a && self.arcs[h.arc].on_b
  let flush : Map[Int32, Bool] = Map([])
  for p in parts {
    if p.side is (Same | Opposite) {
      flush[p.face] = true
    }
  }
  let met = (s : Sheet) => {
    s.loops
    .iter()
    .any(l => {
      l
      .iter()
      .any(h => {
        let a = self.arcs[h.arc]
        a.on_a && a.on_b
      })
    })
  }
  // (one that lies in a face of the first body comes before those that cross it)
  let rank = (s : Sheet) => {
    if !met(s) {
      2
    } else if flush.contains(s.face) {
      0
    } else {
      1
    }
  }
  for start in 0..<3 {
    for i, s in other {
      guard !seen[i] && rank(s) == start else { continue }
      let stack = [i]
      while stack.pop() is Some(j) {
        guard !seen[j] else { continue }
        seen[j] = true
        out.push(other[j])
        let out_ = self.faces[other[j].face].out
        for l in other[j].loops {
          let n = l.length()
          let turned = Array::makei(n, k => {
            if out_ {
              l[k]
            } else {
              l[n - 1 - k]
            }
          })
          // (it starts behind the edge that was drawn last)
          let mut from = 0
          for k, h in turned {
            if shared(h) && !h.bound && !shared(turned[(k + 1) % n]) {
              from = (k + 1) % n
            }
          }
          for k in 0..<n {
            let h = turned[(from + k) % n]
            guard !shared(h) else { continue }
            for u in uses.get_or_default(h.arc, []) {
              if !seen[u.0] && !stack.contains(u.0) {
                stack.push(u.0)
              }
            }
          }
        }
      }
    }
  }
  self.from_drawn(out, round)
}

///|
/// The faces, with the loops of the flat ones among them that a rim is beside begun behind the
/// edges the operation drew.
fn Work::from_drawn(
  self : Work,
  sheets : Array[Sheet],
  round : (Sheet) -> Bool,
) -> Array[Sheet] {
  for s in sheets {
    if self.faces[s.face].srf is Plane(_) && round(s) {
      s.loops = s.loops.map(l => behind_drawn(l, s.forward))
    }
  }
  sheets
}

///|
/// The loop from behind the last run of edges the operation drew in the face, going round with
/// the outside of the body on top (`forward`: which is the loop's own way).
fn behind_drawn(l : Array[Half], forward : Bool) -> Array[Half] {
  let n = l.length()
  let mut from = 0
  for k in 0..<n {
    let (h, next) = if forward {
      (l[k], l[(k + 1) % n])
    } else {
      (l[n - 1 - k], l[(2 * n - 2 - k) % n])
    }
    if !h.bound && next.bound {
      from = if forward { (k + 1) % n } else { (n - 1 - k) % n }
    }
  }
  Array::makei(n, k => l[(from + k) % n])
}

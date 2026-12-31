// New in this port, not ported: when the two sizes of a chamfer can't be told to lie as SolidCraft
// lays them. Its choice of the first face goes by the first edge of a tangent chain whose faces
// lean apart; which of a rim's pieces that is depends on the order of the body's edges there.

///|
/// Refuses a chamfer of two sizes where which face has the first can't be told: where a pick lies
/// where two pieces of a rim meet, and where nothing decides it but the last digits of the normals
/// beside a round edge, which SolidCraft reads off trim curves it fits. `picked`: the picks and their edges, before
/// the chains.
fn Draft::sides_are_clear(
  self : Draft,
  picks : EdgePicks,
  picked : Array[(Int32, Int32)],
  flip : Bool,
  chained : Bool,
) -> Unit raise DressError {
  let hidden = self.hidden_edges()
  let firsts = (picked : Array[(Int32, Int32)]) => {
    let edges = if chained { chain_of(self, picked) } else { picked }
    let edges = edges.map(e => e.1)
    let faces = first_faces(self, edges, flip)
    let map : Map[Int32, Int32] = Map([])
    for i, e in edges {
      map[e] = at(faces, i)
    }
    map
  }
  let own = firsts(picked)
  // the same with another edge first
  let differs = (picked : Array[(Int32, Int32)]) => {
    let other = firsts(picked)
    let mut found = false
    for e, f in other {
      found = found || (own.get(e) is Some(g) && g != f)
    }
    found
  }
  for i, c in picked {
    guard picks.points.get(c.0) is Some(p) else {
      raise NotCovered(PICKED_AT_A_JOINT)
    }
    if self.falls_to_rounding(c.1) {
      let mut set = false
      if chained {
        for f in chain_of(self, [c]) {
          let (a, b) = self.leans(f.1)
          set = set || (f.1 != c.1 && (a.1 - b.1).abs() > 1.0e-6)
        }
      }
      guard set else { raise NotCovered(SIDE_UNTOLD) }
    }
    let ends = at(self.edges, c.1).ends
    for f in 0..<self.edges.length() {
      if f == c.1 || at(hidden, f) {
        continue
      }
      let other = at(self.edges, f).ends
      let mut meets = false
      for v in [ends.0, ends.1] {
        guard v == other.0 || v == other.1 else { continue }
        meets = meets || (at(self.vertices, v).point - p).len() < 1.0e-5
      }
      if meets {
        let swapped = picked.copy()
        swapped[i] = (c.0, f)
        guard !differs(swapped) else { raise NotCovered(PICKED_AT_A_JOINT) }
      }
    }
  }
}

///|
const SIDE_UNTOLD : String = "an edge with two sizes or an angle, where SolidCraft's choice of side can't be told (one distance works, and so does a hole or boss made with the Hole or Cylinder step instead of a drawn circle),"

///|
const PICKED_AT_A_JOINT : String = "a rim with two sizes or an angle picked where two of its pieces meet, where SolidCraft's choice of side can't be told (one distance works, and so does a pick away from that point),"

///|
/// Whether the two faces of `edge` lean alike but for the last digits, and those are not known to be
/// SolidCraft's own: they are along a straight edge between flat faces.
fn Draft::falls_to_rounding(
  self : Draft,
  edge : Int32,
) -> Bool raise DressError {
  let (a, b) = self.leans(edge)
  let flat = (f : Int32) => at(self.faces, f).surface is Plane(..)
  let straight = at(self.edges, edge).curve is Line(..)
  if (a.1 - b.1).abs() > 1.0e-6 {
    false
  } else if straight && flat(a.0) && flat(b.0) {
    false
  } else {
    // (beside an upright spline wall it is 0 to the digit; a round wall is a rational surface in
    // SolidCraft, whose normal is rounded: a mirrored one goes the other way)
    let even = (f : Int32) => {
      at(self.faces, f).surface is (Plane(..) | PlaneThrough(..) | Spline(..))
    }
    !(a.1 == 0.0 &&
    b.1 == 0.0 &&
    even(a.0) &&
    even(b.0) &&
    at(self.edges, edge).is_straight())
  }
}

///|
/// Whether edge `e` runs round a ball or a torus, where a chamfer's angle is measured on the curve.
fn Draft::beside_a_ball(self : Draft, e : Int32) -> Bool raise DressError {
  let (a, b) = self.edge_faces(e)
  at(self.faces, a).surface is (Sphere(..) | Torus(..)) ||
  at(self.faces, b).surface is (Sphere(..) | Torus(..))
}

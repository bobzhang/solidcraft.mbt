// Whether the strip a leg covers can be shown to lie on its flat face, in the original's way: each
// piece of the face's outline is compared with each piece of the joint, halved until they are
// clear of each other. Where a side of the face runs along behind the joint, nearer than the leg,
// the halving may not end; the original then builds no bead of that size, and neither do we.

///|
/// An interval, rounded outward.
priv struct Ivl {
  lo : Double
  hi : Double
}

///|
fn ivl(lo : Double, hi : Double) -> Ivl {
  { lo, hi, }
}

///|
fn below(x : Double) -> Double {
  x - x.abs() * 2.220446049250313e-16 - 5.0e-324
}

///|
fn above(x : Double) -> Double {
  x + x.abs() * 2.220446049250313e-16 + 5.0e-324
}

///|
impl Add for Ivl with fn add(a, b) {
  ivl(below(a.lo + b.lo), above(a.hi + b.hi))
}

///|
impl Sub for Ivl with fn sub(a, b) {
  ivl(below(a.lo - b.hi), above(a.hi - b.lo))
}

///|
fn Ivl::around(a : Double, b : Double, c : Double, d : Double) -> Ivl {
  ivl(below(a.min(b).min(c.min(d))), above(a.max(b).max(c.max(d))))
}

///|
impl Mul for Ivl with fn mul(a, b) {
  Ivl::around(a.lo * b.lo, a.lo * b.hi, a.hi * b.lo, a.hi * b.hi)
}

///|
impl Div for Ivl with fn div(a, b) {
  Ivl::around(a.lo / b.lo, a.lo / b.hi, a.hi / b.lo, a.hi / b.hi)
}

///|
priv struct Box3 {
  x : Ivl
  y : Ivl
  z : Ivl
}

///|
fn Box3::of(v : Vec3) -> Box3 {
  { x: ivl(v.x, v.x), y: ivl(v.y, v.y), z: ivl(v.z, v.z), }
}

///|
impl Add for Box3 with fn add(a, b) {
  { x: a.x + b.x, y: a.y + b.y, z: a.z + b.z, }
}

///|
impl Sub for Box3 with fn sub(a, b) {
  { x: a.x - b.x, y: a.y - b.y, z: a.z - b.z, }
}

///|
fn Box3::times(self : Box3, k : Ivl) -> Box3 {
  { x: self.x * k, y: self.y * k, z: self.z * k, }
}

///|
fn Box3::dot(self : Box3, b : Box3) -> Ivl {
  self.x * b.x + self.y * b.y + self.z * b.z
}

///|
fn Box3::least(self : Box3) -> Double {
  let off = (i : Ivl) => {
    if i.lo > 0.0 {
      i.lo
    } else if i.hi < 0.0 {
      -i.hi
    } else {
      0.0
    }
  }
  length(vec3(off(self.x), off(self.y), off(self.z)))
}

///|
fn Box3::most(self : Box3) -> Double {
  let far = (i : Ivl) => i.lo.abs().max(i.hi.abs())
  length(vec3(far(self.x), far(self.y), far(self.z)))
}

///|
/// A straight piece of an edge or a joint, by its length.
priv struct Run {
  start : Vec3
  way : Vec3
  length : Double
}

///|
fn Run::at(self : Run, t : Ivl, about : Vec3) -> Box3 {
  Box3::of(self.start) + Box3::of(self.way).times(t) - Box3::of(about)
}

///|
priv enum Pair {
  Clear
  Over
  Split
}

///|
/// The most pairs looked at for one face.
const STRIP_PAIRS = 262144

///|
/// Whether the strip `leg` wide beside `joint`, on the side of `toward`, is shown to be clear of the
/// edges.
fn strip_clear(
  joint : Run,
  toward : Vec3,
  leg : Double,
  edges : Array[Run],
) -> Bool {
  // room left at the strip's ends, its root and its toe
  let eta = (0.125 * leg).min(0.01)
  let along = Box3::of(joint.way)
  let side = Box3::of(toward)
  let square = along.dot(along)
  let at_end = (t : Ivl) => t.hi <= eta || t.lo >= joint.length - eta
  let compare = (edge : Run, e : Ivl, j : Ivl) => {
    let middle = 0.5 * (e.lo + e.hi)
    let about = edge.start + edge.way.scale(middle)
    let c = edge.at(e, about)
    let w = c - joint.at(j, about)
    if w.least() > leg || w.most() < eta || at_end(j) {
      return Pair::Clear
    }
    let g = w.dot(along)
    if g.lo > 0.0 || g.hi < 0.0 {
      return Clear
    }
    // where along the joint `p` lies, read from its point at `t`
    let beside = (p : Box3, t : Ivl) => {
      t + (p - joint.at(t, about)).dot(along) / square
    }
    let half = 0.5 * (j.hi - j.lo)
    let wide = ivl((j.lo - half).max(0.0), (j.hi + half).min(joint.length))
    let mut found : (Ivl, Ivl)? = None
    for reach in [j, wide] {
      let m = 0.5 * (reach.lo + reach.hi)
      let mid = ivl(m, m)
      let n = beside(c, mid)
      let ts = ivl(n.lo.max(reach.lo), n.hi.min(reach.hi))
      if ts.lo > ts.hi || at_end(ts) {
        return Clear
      }
      if n.lo > reach.lo && n.hi < reach.hi {
        found = Some((mid, ts))
        break
      }
    }
    guard found is Some((mid, ts)) else { return Split }
    let um = ivl(middle, middle)
    let cm = edge.at(um, about)
    let nm = beside(cm, mid)
    let root = ivl(nm.lo.max(ts.lo), nm.hi.min(ts.hi))
    let way = Box3::of(edge.way)
    let off = cm -
      joint.at(root, about) +
      (way - along.times(way.dot(along) / square)).times(e - um)
    let (least, most) = (off.least(), off.most())
    if most < eta || least > leg - eta {
      return Clear
    }
    let s = off.dot(side)
    if s.hi < 0.0 {
      return Clear
    }
    if least > eta &&
      most < leg - eta &&
      ts.lo > eta &&
      ts.hi < joint.length - eta &&
      s.lo > 0.0 {
      return Over
    }
    Split
  }
  let mut pairs = 0
  for edge in edges {
    let work = [(ivl(0.0, edge.length), ivl(0.0, joint.length))]
    while work.pop() is Some((e, j)) {
      pairs += 1
      if pairs > STRIP_PAIRS {
        return false
      }
      match compare(edge, e, j) {
        Clear => ()
        Over => return false
        Split => {
          let first = e.hi - e.lo >= j.hi - j.lo
          let cut = if first { e } else { j }
          if cut.hi - cut.lo <= 1.0e-12 * (1.0 + cut.hi) {
            return false
          }
          let m = 0.5 * (cut.lo + cut.hi)
          for piece in [ivl(cut.lo, m), ivl(m, cut.hi)] {
            work.push(if first { (piece, j) } else { (e, piece) })
          }
        }
      }
    }
  }
  true
}

///|
/// The edges of a face's outline, its holes left out.
fn Part::outline_edges(self : Part, face : Int32) -> Array[Int32] raise Refusal {
  match self.brep.faces[face].loops.get(self.outline(face)) {
    Some(Edges(edges~)) => edges.map(e => e.edge)
    _ => []
  }
}

///|
/// Whether a leg's strip on a flat face is shown to lie on it. A round side of the face within
/// the leg's reach isn't covered.
fn strip_held(
  part : Part,
  face : Int32,
  joint : Run,
  toward : Vec3,
  leg : Double,
) -> Bool raise Refusal {
  let runs = []
  let to = joint.start + joint.way.scale(joint.length)
  for i in part.outline_edges(face) {
    let points = part.edges()[i].1
    if points is [a, .., b] &&
      unit(b - a) is Some(way) &&
      points.all(p => length(cross(p - a, way)) <= ON_FACE) {
      runs.push({ start: a, way, length: length(b - a), })
    } else if points
      .iter()
      .any(p => length(on_segment(p, joint.start, to) - p) <= leg + 1.0) {
      uncovered("a fillet beside a round side of its face")
    }
  }
  strip_clear(joint, toward, leg, runs)
}

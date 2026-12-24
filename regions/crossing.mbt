// `crates/sketch/src/profiles.rs`: closed outlines that cross themselves (`crossing_loops`).

///|
/// A closed run of drawn lines and arcs that crosses itself.
#derive(Eq, Debug)
pub(all) struct CrossingLoop {
  /// The ids of the loop's curves, in sketch order.
  curves : Array[String]
  /// The pairs of its curves that cross, by id, each pair and the list in sketch order.
  crossings : Array[(String, String)]
}

///|
/// Loops of more curves than this aren't checked (every pair of their curves is tried).
const MAX_CROSSING_LOOP_CURVES : Int32 = 1000

///|
/// A line or an arc of a possible loop.
priv struct LoopPiece {
  curve : Int32
  id : String
  shape : Shape
  /// Its box, widened so that an axis-parallel line's box has an inside.
  bounds : @geom.Aabb2
  a : Int32
  b : Int32
}

///|
/// The closed loops of drawn lines and arcs that cross themselves (#29849): loops in which each
/// end of a curve is the end of exactly one other curve (the same point, or one held on it by a
/// coincident constraint), and two of whose curves cross away from their ends. Such a loop bounds
/// several regions where one was drawn, and "every profile" takes each of them. A loop that only
/// touches itself is not one: a corner on another of its curves, two corners at one point (that
/// end then meets more than one other end), or a curve tangent to another. Construction,
/// infinite and linked curves, circles and free-form curves are left out. Computes no geometry of its own:
/// two curves whose boxes (`Seg2Geom::bounds`, widened by `ENDPOINT_JOIN_TOL`) are apart can't
/// cross, the crossings are `intersections` inside both curves (`Shape::param_on`), and tangent
/// curves are told by `curves_tangent_within`.
pub fn crossing_loops(sk : @sketch.Sketch) -> Array[CrossingLoop] {
  let pieces : Array[LoopPiece] = []
  for ci, c in sk.curves {
    if c.construction || c.centerline || c.infinite || c.link is Some(_) {
      continue
    }
    if c.kind is (Line(a~, b~) | Arc(a~, b~, ..)) &&
      line_or_arc_seg(sk, ci) is Some(seg) &&
      shape_of(sk, ci) is Some(shape) {
      let bounds = seg.bounds().inflated(ENDPOINT_JOIN_TOL)
      pieces.push({ curve: ci, id: c.id, shape, bounds, a, b, })
    }
  }
  // The corners: the sketch's points, those a coincident constraint holds together as one.
  let size = sk.points.length()
  let corner = Array::makei(size, i => i)
  let known = (p : Int32) => p >= 0 && p < size
  for c in sk.constraints {
    if c.kind is Coincident(p~, q~) && known(p) && known(q) {
      @union_find.union(corner, p, q)
    }
  }
  let ends = pieces.map(p => {
    (@union_find.find(corner, p.a), @union_find.find(corner, p.b))
  })
  let degree = Array::make(size, 0)
  let loop_of = Array::makei(pieces.length(), i => i)
  let first_at = Array::make(size, -1)
  for k, e in ends {
    for c in [e.0, e.1] {
      degree[c] += 1
      if first_at[c] >= 0 {
        @union_find.union(loop_of, first_at[c], k)
      } else {
        first_at[c] = k
      }
    }
  }
  let members_of : Array[Array[Int32]] = Array::makei(pieces.length(), _ => [])
  for k in 0..<pieces.length() {
    members_of[@union_find.find(loop_of, k)].push(k)
  }
  let cross = (x : LoopPiece, y : LoopPiece) => {
    x.bounds.overlaps(y.bounds) &&
    !curves_tangent_at(sk, x.curve, y.curve, ENDPOINT_JOIN_TOL) &&
    intersections(x.shape, y.shape).any(p => {
      x.shape.param_on(p, ENDPOINT_JOIN_TOL) is Some(_) &&
      y.shape.param_on(p, ENDPOINT_JOIN_TOL) is Some(_)
    })
  }
  let out = []
  for members in members_of {
    let count = members.length()
    if count < 2 || count > MAX_CROSSING_LOOP_CURVES {
      continue
    }
    let closed = members.all(k => {
      let (a, b) = ends[k]
      a != b && degree[a] == 2 && degree[b] == 2
    })
    if !closed {
      continue
    }
    let crossings = []
    for i, k in members {
      for j in (i + 1)..<count {
        let x = pieces[k]
        let y = pieces[members[j]]
        if cross(x, y) {
          crossings.push((x.id, y.id))
        }
      }
    }
    if !crossings.is_empty() {
      out.push(CrossingLoop::{
        curves: members.map(k => pieces[k].id),
        crossings,
      })
    }
  }
  out
}

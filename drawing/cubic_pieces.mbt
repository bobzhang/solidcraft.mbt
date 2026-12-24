// Ported from crates/geom/src/paper/cubic_pieces.rs: conics and Béziers above degree 3 as cubics
// within a given distance of them. The bound is proved from the control points, not sampled.

///|
/// The most cubics one curve may become.
const MAX_CUBICS : Int32 = 4096

///|
/// `seg`, a conic or a Bézier above degree 3, as cubics within `error` of it, in its order.
fn cubic_pieces(seg : Seg2, error : Double) -> Array[Seg2] raise DrawingError {
  let pieces : Array[Seg2] = []
  let todo = [seg]
  while todo.pop() is Some(piece) {
    let (cubic, off) = cubic_of(piece)
    if off <= error {
      pieces.push(cubic)
      continue
    }
    paper_require(
      pieces.length() + todo.length() + 2 <= MAX_CUBICS,
      "a curve needs more than 4096 cubics on paper",
    )
    let (left, right) = piece.split_half()
    todo.push(right)
    todo.push(left)
  }
  pieces
}

///|
/// n choose k, for the small degrees here.
fn choose(n : Int32, k : Int32) -> Double {
  let mut c = 1.0
  for i in 0..<k {
    c = c * (n - i).to_double() / (i + 1).to_double()
  }
  c
}

///|
/// The cubic with `seg`'s ends and end tangents, and how far it may be from `seg`.
fn cubic_of(seg : Seg2) -> (Seg2, Double) raise DrawingError {
  match seg {
    Cubic(..) => (seg, 0.0)
    Conic(a~, apex~, b~, w~) => {
      let k = 4.0 * w / (3.0 * (1.0 + w))
      let q = [a, a + (apex - a).scale(k), b + (apex - b).scale(k), b]
      let terms = [(1.0, a), (w, apex.scale(w)), (1.0, b)]
      let mut off = 0.0
      for m in 0..<=5 {
        let mut top = vec2(0.0, 0.0)
        for i, qi in q {
          if m >= i && terms.get(m - i) is Some((dj, nj)) {
            top = top +
              (qi.scale(dj) - nj).scale(choose(3, i) * choose(2, m - i))
          }
        }
        off = fmax(off, top.over(choose(5, m)).len())
      }
      let least = if w < 1.0 { (1.0 + w) / 2.0 } else { 1.0 }
      (Cubic(p0=q[0], p1=q[1], p2=q[2], p3=q[3]), off / least)
    }
    Bezier(points) => {
      let degree = points.length() - 1
      paper_require(degree > 3, "Bezier degree")
      let r = degree.to_double() / 3.0
      let first = points[0]
      let last = points[degree]
      let c = [
        first,
        first + (points[1] - first).scale(r),
        last - (last - points[degree - 1]).scale(r),
        last,
      ]
      let mut off = 0.0
      for i, point in points {
        let mut raised = vec2(0.0, 0.0)
        for j, cj in c {
          if j <= i && i - j <= degree - 3 {
            raised = raised + cj.scale(choose(3, j) * choose(degree - 3, i - j))
          }
        }
        off = fmax(off, (point - raised.over(choose(degree, i))).len())
      }
      (Cubic(p0=c[0], p1=c[1], p2=c[2], p3=c[3]), off)
    }
    Line(..) | Arc(..) =>
      raise Invalid(
        "paper scene: only conics and Béziers become cubic pieces here",
      )
  }
}

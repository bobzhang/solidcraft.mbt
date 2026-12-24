// Ported from crates/kernel-solidcore/src/build.rs (`region_ok`, `whole_side_pieces`),
// crates/kernel-solidcore/src/smlib_sweeps.rs (`curve`, `curves`, `unfolded`,
// `broken_at_seams`) and solidcore/crates/cad-geom/src/numbered.rs: a region's segments as
// the curves that are swept.

///|
/// A finite, orthonormal sketch frame.
fn frame_ok(plane : Plane) -> Bool {
  let { origin, x, y, } = plane
  origin.is_finite() &&
  x.is_finite() &&
  y.is_finite() &&
  (x.dot(x) - 1.0).abs() <= 1.0e-8 &&
  (y.dot(y) - 1.0).abs() <= 1.0e-8 &&
  x.dot(y).abs() <= 1.0e-8
}

///|
fn region_ok(r : Region2) -> Unit raise ExtrudeError {
  if r.area().abs() < 1.0e-9 {
    raise Invalid("profile has no area")
  }
  for l in r.loops() {
    if !l.segs.all(seg_ok) {
      raise Invalid("non-finite profile")
    }
  }
}

///|
/// The largest coordinate taken: past it squares and cubes of lengths leave the numbers.
/// The original has no such limit and fails somewhere in its kernel.
const LARGEST : Double = 1.0e75

///|
/// Refuses a well-formed region whose lengths can't be reckoned with.
fn region_fits(r : Region2) -> Unit raise ExtrudeError {
  let small = (q : Vec2) => q.x.abs() <= LARGEST && q.y.abs() <= LARGEST
  for l in r.loops() {
    for s in l.segs {
      let fits = match s {
        Line(a~, b~) => small(a) && small(b)
        Arc(center~, radius~, start~, sweep~) =>
          small(center) &&
          radius <= LARGEST &&
          start.abs() <= LARGEST &&
          sweep.abs() <= LARGEST
        Cubic(p0~, p1~, p2~, p3~) =>
          small(p0) && small(p1) && small(p2) && small(p3)
        Conic(a~, apex~, b~, w~) =>
          small(a) && small(apex) && small(b) && w <= LARGEST
        Bezier(p) => p.all(small)
      }
      if !fits {
        raise Failed("SMLib extrude: the profile is too large")
      }
    }
  }
}

///|
/// A segment with finite, well-formed numbers.
fn seg_ok(s : Seg2) -> Bool {
  let real = (x : Double) => !(x.is_nan() || x.is_inf())
  match s {
    Line(a~, b~) => a.is_finite() && b.is_finite()
    Arc(center~, radius~, start~, sweep~) =>
      center.is_finite() &&
      real(radius) &&
      radius > 1.0e-9 &&
      real(start) &&
      real(sweep)
    Cubic(p0~, p1~, p2~, p3~) =>
      p0.is_finite() && p1.is_finite() && p2.is_finite() && p3.is_finite()
    Conic(a~, apex~, b~, w~) =>
      a.is_finite() &&
      apex.is_finite() &&
      b.is_finite() &&
      real(w) &&
      w > 1.0e-9
    Bezier(p) =>
      p.length() >= 5 &&
      p.length() <= @values.MAX_BEZIER_DEGREE + 1 &&
      p.all(q => q.is_finite())
  }
}

///|
/// A segment as it is swept: what it is, and the numbers of the drawn segments under it.
priv struct Piece {
  seg : Seg2
  numbers : Array[Int32]
  /// It carries on the piece before it as one curve.
  mut joins : Bool
}

///|
/// The degree of a free-form segment, none for a line or an arc.
fn free_form_degree(s : Seg2) -> Int32? {
  match s {
    Conic(..) => Some(2)
    Cubic(..) => Some(3)
    Bezier(p) => Some(p.length() - 1)
    Line(..) | Arc(..) => None
  }
}

///|
/// `t` carries on from `s` in the same straight line: the turn at their meeting point is
/// within rounding of none, measured against both lengths.
fn continues_straight(s : Seg2, t : Seg2) -> Bool {
  guard (s, t) is (Line(a~, b~), Line(a=c, b=d)) else { return false }
  let (u, v) = (b - a, d - c)
  let (lu, lv) = (u.len(), v.len())
  lu > 0.0 &&
  lv > 0.0 &&
  b.dist(c) <= 1.0e-9 * (lu + lv) &&
  u.dot(v) > 0.0 &&
  u.cross(v).abs() <= 1.0e-9 * lu * lv
}

///|
/// The first place in the ring `segs` that doesn't carry on from the one before it.
fn run_start(segs : Array[Piece], joins : (Seg2, Seg2) -> Bool) -> Int32? {
  let n = segs.length()
  for i in 0..<n {
    if !joins(segs[(i + n - 1) % n].seg, segs[i].seg) {
      return Some(i)
    }
  }
  None
}

///|
/// The region's loops, the outer one counter-clockwise and the holes clockwise, collinear
/// lines merged and each run of one curve marked; a loop starts where a run does.
fn whole_sides(
  r : Region2,
  one_curve : (Seg2, Seg2) -> Bool,
) -> Array[Array[Piece]] {
  let joins = (s, t) => {
    match free_form_degree(s) {
      Some(d) => free_form_degree(t) == Some(d) && one_curve(s, t)
      None => false
    }
  }
  let turned = (row : Array[Piece], k : Int32) => {
    let n = row.length()
    Array::makei(n, i => row[(k + i) % n])
  }
  let out = []
  for l, drawn in r.loops() {
    let hole = l > 0
    let flip = drawn.is_ccw() == hole
    let lp = if flip { drawn.reversed() } else { drawn }
    let n = lp.segs.length()
    let row : Array[Piece] = lp.segs.mapi((i, seg) => {
      seg,
      numbers: [if flip { n - 1 - i } else { i }],
      joins: false,
    })
    let merged = match run_start(row, continues_straight) {
      None => row
      Some(k) => {
        let out : Array[Piece] = []
        for p in turned(row, k) {
          if out.last() is Some(last) &&
            continues_straight(last.seg, p.seg) &&
            (last.seg, p.seg) is (Line(a~, ..), Line(b~, ..)) {
            let numbers = last.numbers + p.numbers
            numbers.sort()
            out[out.length() - 1] = {
              seg: Line(a~, b~),
              numbers,
              joins: false,
            }
          } else {
            out.push(p)
          }
        }
        out
      }
    }
    let row = match run_start(merged, joins) {
      Some(k) => turned(merged, k)
      None => merged
    }
    for i in 1..<row.length() {
      row[i].joins = joins(row[i - 1].seg, row[i].seg)
    }
    out.push(row)
  }
  out
}

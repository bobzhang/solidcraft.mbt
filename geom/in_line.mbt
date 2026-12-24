// `in_line.rs`: straight lines in line with a ray on a drawing's paper: what an
// extension line or a leader from a point would be drawn over (ASME Y14.5: an
// extension line is never drawn over an object line). A drawing's ordinate leaders
// go on past them, and its linear dimensions' extension lines start past the outer
// end of the visible edge they would run along.

///|
/// How near the line of a ray a straight segment's ends lie when it runs along that
/// line, in paper millimetres: drawn over it.
pub const ALONG_MM : Double = 0.01

///|
/// The most passes `in_line_reach` makes over its lines: each pass takes in the
/// segments that meet the span found so far, so a chain of more links than this,
/// which no drawing draws, keeps the span its passes found.
const MOST_PASSES : Int32 = 64

///|
/// Where `seg` lies along the line through `p` in the unit direction `u`: its two
/// ends' distances from `p` along `u`, in its own order, when it is straight, runs
/// parallel to `u` and both its ends lie within `ALONG_MM` of that line. `None`
/// otherwise (a curve, a segment off the line or across it, or one with no length).
pub fn along_line(
  p : @values.Vec2,
  u : @values.Vec2,
  seg : @values.Seg2,
) -> (Double, Double)? {
  guard seg is Line(a~, b~) else { return None }
  let side = Vec2Geom::perp(u)
  // The ends first: most segments of a view lie off the line, and this costs no
  // square root.
  if side.dot(a - p).abs() <= ALONG_MM &&
    side.dot(b - p).abs() <= ALONG_MM &&
    (b - a).normalized() is Some(v) &&
    Vec2Geom::perp(v).dot(u).abs() <= 1.0e-9 {
    Some((u.dot(a - p), u.dot(b - p)))
  } else {
    None
  }
}

///|
/// The span of the line through `p` along the unit `u` that the straight segments of
/// `lines` lying along it (`along_line`) cover from `p`: those that hold `p` (within
/// `ALONG_MM`), and those that meet them end to end, within `ALONG_MM`, chained on
/// both ways, so an edge drawn in pieces counts as one. Its two ends, on that line,
/// the one behind `p` (against `u`) first. `None` when no segment holds `p`.
///
/// `lines` gives the segments afresh for each pass (`() => segs.iter()`): one pass for
/// each link of the chain (two for a lone segment). It keeps nothing.
pub fn in_line_reach(
  p : @values.Vec2,
  u : @values.Vec2,
  lines : () -> Iter[@values.Seg2],
) -> (@values.Vec2, @values.Vec2)? {
  let mut behind = 0.0
  let mut ahead = 0.0
  let mut held = false
  for _ in 0..<MOST_PASSES {
    let mut grew = false
    for seg in lines() {
      guard along_line(p, u, seg) is Some((t0, t1)) else { continue }
      let from = t0.fmin(t1)
      let to = t0.fmax(t1)
      if from <= ahead + ALONG_MM && to >= behind - ALONG_MM {
        held = true
        if from < behind || to > ahead {
          grew = true
        }
        behind = behind.fmin(from)
        ahead = ahead.fmax(to)
      }
    }
    if !grew {
      break
    }
  }
  if held {
    Some((p + u.scale(behind), p + u.scale(ahead)))
  } else {
    None
  }
}

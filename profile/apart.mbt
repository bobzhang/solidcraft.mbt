// `profile.rs`: clearances: the largest circle inside an outline, and whether
// regions keep apart.

///|
/// The largest distance from a point inside `loops` (even-odd) to their sides, by
/// a grid search over their box refined around the best point. Zero for an empty
/// or degenerate outline.
fn max_clearance(loops : ArrayView[@geom.Ring[@values.Vec2]]) -> Double {
  let n = 32
  let sides = []
  for pl in loops {
    for side in pl.edges() {
      if side.0.dist(side.1) > 0.0 {
        sides.push(side)
      }
    }
  }
  let corners = @geom.Aabb2::from_iter(sides.iter().map(s => s.0))
  if corners.is_empty() {
    return 0.0
  }
  let { min: lo, max: hi, } = corners
  let inside = (p : @values.Vec2) => {
    let mut odd = false
    for side in sides {
      let (a, b) = side
      if (a.y > p.y) != (b.y > p.y) &&
        p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) {
        odd = !odd
      }
    }
    odd
  }
  let clearance = (p : @values.Vec2) => {
    if !inside(p) {
      return 0.0
    }
    let mut least = @double.infinity
    for side in sides {
      let (a, b) = side
      let ab = b - a
      let t = ((p - a).dot(ab) / ab.len2()).fclamp(0.0, 1.0)
      least = least.fmin(p.dist(a + ab.scale(t)))
    }
    least
  }
  let size = hi - lo
  let mut best = 0.0
  let mut best_at = (lo + hi).scale(0.5)
  for i in 0..<(n + 1) {
    for j in 0..<(n + 1) {
      let p = @values.vec2(
        lo.x + size.x * i.to_double() / n.to_double(),
        lo.y + size.y * j.to_double() / n.to_double(),
      )
      let c = clearance(p)
      if c > best {
        best = c
        best_at = p
      }
    }
  }
  // Refine: try the eight neighbours, halving the step whenever none is better.
  let widest = size.x.fmax(size.y)
  let mut step = widest / n.to_double()
  let around = [
    (1.0, 0.0),
    (-1.0, 0.0),
    (0.0, 1.0),
    (0.0, -1.0),
    (1.0, 1.0),
    (1.0, -1.0),
    (-1.0, 1.0),
    (-1.0, -1.0),
  ]
  for _ in 0..<60 {
    if step < widest * 1.0e-9 {
      break
    }
    // The last of the greatest, as Rust's `max_by` picks.
    let mut next = @double.neg_infinity
    let mut next_at = best_at
    for way in around {
      let p = best_at + @values.vec2(way.0 * step, way.1 * step)
      let c = clearance(p)
      if total_cmp(c, next) >= 0 {
        next = c
        next_at = p
      }
    }
    if next > best {
      best = next
      best_at = next_at
    } else {
      step *= 0.5
    }
  }
  best
}

///|
/// Most boundary segment pairs `regions_apart` compares before it gives up (and
/// says no).
const APART_BUDGET : Int64 = 50000000L

///|
/// One region's outline for `regions_apart`: its loops as polylines, their box and
/// a point inside.
priv struct Outline {
  region : @values.Region2
  loops : Array[@geom.Ring[@values.Vec2]]
  bounds : @geom.Aabb2
  inside : @values.Vec2
}

///|
/// Whether no two of the regions meet or come within `gap` of each other (their
/// boundaries are farther apart than `gap` and none lies inside another; one
/// inside another's hole is apart). Tools made from them alike (extruded over one
/// interval) are then apart too, and can be cut as one. False when unsure (a
/// degenerate region, too much to compare).
pub fn regions_apart(
  regions : ArrayView[@values.Region2],
  gap : Double,
) -> Bool {
  if !(gap.is_finite() && gap > 0.0) || regions.length() > 10000 {
    return false
  }
  // The polylines lie within `tol` of the curves: boundaries this much farther
  // than the gap apart are apart.
  let tol = gap / 4.0
  let reach = gap + 2.0 * tol
  let outlines = []
  for region in regions {
    let loops = region.loops().map(l => l.polyline(tol))
    guard loops is [outer, ..] && outer.items is [inside, _, ..] else {
      return false
    }
    if outer.items.any(p => !p.is_finite()) {
      return false
    }
    outlines.push({ region, loops, bounds: outer.bounds(), inside, })
  }
  stable_sort(outlines, (a, b) => total_cmp(a.bounds.min.x, b.bounds.min.x))
  let mut work = 0L
  for k, a in outlines {
    for m in (k + 1)..<outlines.length() {
      let b = outlines[m]
      if b.bounds.min.x > a.bounds.max.x + reach {
        break
      }
      if b.bounds.min.y > a.bounds.max.y + reach ||
        a.bounds.min.y > b.bounds.max.y + reach {
        continue
      }
      // A boundary point of one inside the other: one holds the other (boundaries
      // that do not come near each other do not cross).
      if a.region.contains(b.inside) || b.region.contains(a.inside) {
        return false
      }
      for la in a.loops {
        for lb in b.loops {
          work += la.length().to_int64() * lb.length().to_int64()
          if work > APART_BUDGET {
            return false
          }
          // (Each loop closed: its last point back to its first.)
          for ab in la.edges() {
            for cd in lb.edges() {
              if segment_distance(ab.0, ab.1, cd.0, cd.1) <= reach {
                return false
              }
            }
          }
        }
      }
    }
  }
  true
}

///|
/// The distance between segments `ab` and `cd` (0 where they cross).
fn segment_distance(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  fn side(p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) {
    (q - p).cross(r - p)
  }

  fn to(p : @values.Vec2, s : @values.Vec2, e : @values.Vec2) {
    let v = e - s
    let len2 = v.dot(v)
    let t = if len2 > 0.0 {
      ((p - s).dot(v) / len2).fclamp(0.0, 1.0)
    } else {
      0.0
    }
    p.dist(s + v.scale(t))
  }

  let (d1, d2) = (side(c, d, a), side(c, d, b))
  let (d3, d4) = (side(a, b, c), side(a, b, d))
  if ((d1 > 0.0 && d2 < 0.0) || (d1 < 0.0 && d2 > 0.0)) &&
    ((d3 > 0.0 && d4 < 0.0) || (d3 < 0.0 && d4 > 0.0)) {
    return 0.0
  }
  to(a, c, d).fmin(to(b, c, d)).fmin(to(c, a, b)).fmin(to(d, a, b))
}

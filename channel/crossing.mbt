// Whether a closed loop of lines and arcs crosses or touches itself (`prism/profile/crossing.rs`).
//
// Two sides that join at a point meet there by construction. Their other meeting is found from
// that join, not from the full quadratic, whose near-double root is far off at a large radius.

///|
using @values {type Vec2, type Seg2}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
fn dot2(a : Vec2, b : Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn len2(a : Vec2) -> Double {
  dot2(a, a).sqrt()
}

///|
fn dist2(a : Vec2, b : Vec2) -> Double {
  len2(a - b)
}

///|
/// `v` turned a quarter turn counter-clockwise: the left of a run along `v`.
fn left_normal(v : Vec2) -> Vec2 {
  { x: -v.y, y: v.x, }
}

///|
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b
  } else {
    r
  }
}

///|
/// Two sides closer than this meet, for a section of conservative allowance `eps`.
pub fn near_miss(eps : Double) -> Double {
  eps.max(1.0e-12) * 100.0
}

///|
/// Whether the closed loop `segs` crosses or touches itself anywhere but where neighbours join
/// (`tol` round each join is not looked at). Neighbouring segments of one nonzero `group` (a
/// face's pieces) are one side: they are not checked against each other.
pub fn loop_crosses(
  segs : Array[Seg2],
  group : Array[Int32],
  tol : Double,
) -> Bool {
  let side = []
  let ends : Array[(Vec2, Vec2)] = []
  for i, s in segs {
    let g = group.get(i).unwrap_or(0)
    let (start, end) = (@geom.seg_start(s), @geom.seg_end(s))
    if i > 0 && g != 0 && group.get(i - 1) == Some(g) {
      let last = ends.length() - 1
      ends[last] = (ends[last].0, end)
    } else {
      ends.push((start, end))
    }
    side.push(ends.length() - 1)
  }
  let n = ends.length()
  for i, a in segs {
    for j in (i + 1)..<segs.length() {
      let (u, v) = (side[i], side[j])
      if u == v {
        continue
      }
      let (start, end) = ends[u]
      let joins = []
      if v == u + 1 {
        joins.push(end)
      }
      if u == 0 && v + 1 == n {
        joins.push(start)
      }
      if meets(a, segs[j], joins, tol)
        .iter()
        .any(p => joins.iter().all(v => dist2(p, v) > tol)) {
        return true
      }
    }
  }
  false
}

///|
/// Where two lines or arcs meet (where they overlap, the ends of the overlap), and their ends
/// within `tol` of the other. Where both end at one of `joins`, that join is one meeting and the
/// other comes from it.
fn meets(a : Seg2, b : Seg2, joins : Array[Vec2], tol : Double) -> Array[Vec2] {
  let ends = [
    @geom.seg_start(a),
    @geom.seg_end(a),
    @geom.seg_start(b),
    @geom.seg_end(b),
  ]
  let join = joins
    .iter()
    .find_first(j => {
      (dist2(ends[0], j) <= tol || dist2(ends[1], j) <= tol) &&
      (dist2(ends[2], j) <= tol || dist2(ends[3], j) <= tol)
    })
  let candidates = match (a, b) {
    (Line(a=p, b=q), Line(a=r, b=s)) => line_line(p, q, r, s, tol)
    (Line(a=p, b=q), Arc(center~, radius~, ..))
    | (Arc(center~, radius~, ..), Line(a=p, b=q)) =>
      match join {
        Some(j) => line_circle_from(p, q, center, j, tol)
        None => line_circle(p, q, center, radius)
      }
    (Arc(center=c1, radius=r1, ..), Arc(center=c2, radius=r2, ..)) =>
      if dist2(c1, c2) <= tol && (r1 - r2).abs() <= tol {
        // one circle: the arcs meet where an end of one lies on the other
        ends
      } else if join is Some(j) {
        circle_circle_from(c1, c2, j)
      } else {
        circle_circle(c1, r1, c2, r2)
      }
    _ => []
  }
  // and a corner that comes near a side without crossing it
  [..candidates, ..ends].filter(p => on_seg(a, p, tol) && on_seg(b, p, tol))
}

///|
/// Whether `p` lies on the line or arc `s`, within `tol`.
fn on_seg(s : Seg2, p : Vec2, tol : Double) -> Bool {
  match s {
    Line(a~, b~) => {
      let d = b - a
      let along = dot2(d, d)
      if along == 0.0 {
        return dist2(p, a) <= tol
      }
      let t = (dot2(p - a, d) / along).max(0.0).min(1.0)
      dist2(p, a + d.scale(t)) <= tol
    }
    Arc(center~, radius~, ..) =>
      (dist2(p, center) - radius).abs() <= tol && on_arc(s, p, tol)
    _ => false
  }
}

///|
/// Whether the direction of `p` from an arc's centre lies within its sweep (`tol` along it).
fn on_arc(s : Seg2, p : Vec2, tol : Double) -> Bool {
  guard s is Arc(center~, radius~, start~, sweep~) else { return false }
  let d = p - center
  let ang = @det.atan2(d.y, d.x)
  let t = if sweep >= 0.0 {
    rem_euclid(ang - start, TAU)
  } else {
    rem_euclid(start - ang, TAU)
  }
  let slack = tol / radius
  t <= sweep.abs() + slack || t >= TAU - slack
}

///|
fn line_line(
  p : Vec2,
  q : Vec2,
  r : Vec2,
  s : Vec2,
  tol : Double,
) -> Array[Vec2] {
  let (d1, d2) = (q - p, s - r)
  let den = d1.x * d2.y - d1.y * d2.x
  let w = r - p
  if den.abs() <= 1.0e-14 * (len2(d1) * len2(d2)) {
    // parallel: they meet only if they lie on one line, at the ends of the overlap
    let off = w.x * d1.y - w.y * d1.x
    return if off.abs() <= tol * len2(d1) { [p, q, r, s] } else { [] }
  }
  let t = (w.x * d2.y - w.y * d2.x) / den
  [p + d1.scale(t)]
}

///|
fn line_circle(p : Vec2, q : Vec2, c : Vec2, r : Double) -> Array[Vec2] {
  let d = q - p
  let f = p - c
  let a = dot2(d, d)
  if a == 0.0 {
    return []
  }
  let b = 2.0 * dot2(f, d)
  let disc = b * b - 4.0 * a * (dot2(f, f) - r * r)
  if disc < 0.0 {
    // a near miss within rounding counts as touching at the foot of the centre
    return [p + d.scale(-b / (2.0 * a))]
  }
  let root = disc.sqrt()
  [p + d.scale((-b - root) / (2.0 * a)), p + d.scale((-b + root) / (2.0 * a))]
}

///|
/// Where the line from `p` to `q` meets the circle about `c` through `join`, an end of the line.
fn line_circle_from(
  p : Vec2,
  q : Vec2,
  c : Vec2,
  join : Vec2,
  tol : Double,
) -> Array[Vec2] {
  let d = q - p
  let a = dot2(d, d)
  if a == 0.0 {
    return []
  }
  let t1 = if dist2(p, join) <= tol { 0.0 } else { 1.0 }
  let t2 = -2.0 * dot2(p - c, d) / a - t1
  [p + d.scale(t1), p + d.scale(t2)]
}

///|
fn circle_circle(c1 : Vec2, r1 : Double, c2 : Vec2, r2 : Double) -> Array[Vec2] {
  let d = c2 - c1
  let dist = len2(d)
  if dist == 0.0 {
    return []
  }
  let a = (dist * dist + r1 * r1 - r2 * r2) / (2.0 * dist)
  let h2 = r1 * r1 - a * a
  let u = d.scale(1.0 / dist)
  let mid = c1 + u.scale(a)
  if h2 < 0.0 {
    // a near miss within rounding counts as touching on the line of centres
    return [mid]
  }
  let n = left_normal(u).scale(h2.sqrt())
  [mid + n, mid - n]
}

///|
/// Where two circles that both pass through `join` meet: there, and at its mirror image across
/// the line of their centres.
fn circle_circle_from(c1 : Vec2, c2 : Vec2, join : Vec2) -> Array[Vec2] {
  let d = c2 - c1
  let along = dot2(d, d)
  if along == 0.0 {
    return []
  }
  let foot = c1 + d.scale(dot2(join - c1, d) / along)
  [join, foot.scale(2.0) - join]
}

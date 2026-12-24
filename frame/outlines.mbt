// Ported from crates/doc/src/frame_multi_trim.rs (the outlines: `filled_outline`,
// `squared_outline`, `sharpened`, `is_open`, `box_corners`) and
// solidcore/crates/solidcore-kernel/src/query/section_corners.rs (how an outline turns at its
// corners, how far an end runs on through the room another member's section takes).

///|
/// The section's outer outlines as they are, radii kept; holes dropped: the tube filled.
pub fn filled_outline(
  regions : Array[@values.Region2],
) -> Array[@values.Region2] {
  regions.map(r => { outer: r.outer, holes: [], })
}

///|
/// The section's outer outlines with every outside corner arc that sits between two straight sides
/// replaced by the corner they meet at (an inside corner's fillet kept); holes dropped. A round
/// section keeps its arcs.
pub fn squared_outline(
  regions : Array[@values.Region2],
) -> Array[@values.Region2] {
  regions.map(r => {
    outer: cornered(r.outer, (inside, _) => !inside),
    holes: [],
  })
}

///|
/// `outline` with each inside corner's fillet of radius at most `gap` between two lines replaced by
/// the point where the lines meet: grown by `gap`, such a fillet would turn inside out; grown by
/// `gap`, the sharp corner gives exactly the same outline. A radius within the kernel's offset
/// tolerance (1e-6) above the gap counts too.
pub fn sharpened(outline : @values.Loop2, gap : Double) -> @values.Loop2 {
  cornered(outline, (inside, radius) => inside && radius <= gap + 1.0e-6)
}

///|
/// `outline` with each arc between two lines that `which` picks (from whether it is an inside
/// corner's and its radius) replaced by the point where the lines meet. An outside corner's is
/// replaced only when that point lies within twice the arc's radius of both its ends.
fn cornered(
  outline : @values.Loop2,
  which : (Bool, Double) -> Bool,
) -> @values.Loop2 {
  let segs = outline.segs
  let n = segs.length()
  let inside = inside_corner_arcs(outline)
  // The corner replacing segment k, when it is a picked arc between two lines that meet near it.
  let corner = (k : Int32) => {
    let at = k % n
    let arc = segs[at]
    guard arc is Arc(radius~, ..) && which(inside[at], radius.abs()) else {
      return None
    }
    guard segs[(k + n - 1) % n] is Line(a~, b~) &&
      segs[(k + 1) % n] is Line(a=c, b=d) else {
      return None
    }
    guard meet(a, b, c, d) is Some(p) else { return None }
    let off = fmax(p.dist2(arc.start()), p.dist2(arc.end()))
    if inside[at] || off <= 2.0 * radius.abs() {
      Some(p)
    } else {
      None
    }
  }
  let out = []
  for k, seg in segs {
    match seg {
      Line(a~, b~) =>
        out.push(
          @values.Seg2::Line(
            a=corner(k + n - 1).unwrap_or(a),
            b=corner(k + 1).unwrap_or(b),
          ),
        )
      Arc(..) if corner(k) is Some(_) => ()
      _ => out.push(seg)
    }
  }
  { segs: out, }
}

///|
/// Where the lines through (a, b) and (c, d) meet; none for parallel lines.
fn meet(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> @values.Vec2? {
  let u = b - a
  let v = d - c
  let across = u.cross2(v)
  if across.abs() <= 1.0e-12 * u.len2() * v.len2() {
    return None
  }
  Some(a + u.scale((c - a).cross2(v) / across))
}

///|
/// Twice the outline's signed area through its segments' ends.
fn winding(outline : @values.Loop2) -> Double {
  outline.segs.fold(init=0.0, (w, g) => w + g.start().cross2(g.end()))
}

///|
/// Rust's `f64::signum`: 1 for 0.
fn signum(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x.reinterpret_as_int64() < 0L {
    -1.0
  } else {
    1.0
  }
}

///|
/// For each segment of `outline`, whether it is an inside corner's fillet: an arc turning against
/// the outline's winding.
pub fn inside_corner_arcs(outline : @values.Loop2) -> Array[Bool] {
  let w = winding(outline)
  outline.segs.map(g => {
    g is Arc(radius~, sweep~, ..) && sweep * signum(radius) * w < 0.0
  })
}

///|
/// How far a side's turn into the next counts as inward.
const INWARD : Double = -1.0e-9

///|
/// Whether the section is open, like an angle, a channel or a beam: some corner of an outer outline
/// turns inward (a line meeting the next at an inside corner, or an inside corner's fillet).
pub fn is_open(regions : Array[@values.Region2]) -> Bool {
  regions.iter().any(r => outline_is_open(r.outer))
}

///|
fn outline_is_open(outline : @values.Loop2) -> Bool {
  if inside_corner_arcs(outline).contains(true) {
    return true
  }
  let w = winding(outline)
  let segs = outline.segs
  let mut sharpest = @double.infinity
  for k, g in segs {
    if g is Line(a~, b~) && segs[(k + 1) % segs.length()] is Line(a=c, b=d) {
      sharpest = fmin(sharpest, (b - a).cross2(d - c) * w)
    }
  }
  sharpest < INWARD
}

///|
/// The corners of the rectangle round each of the section's outer outlines (an arc's whole circle's
/// box, a curve's control points'), four to an outline: what bounds the section, however open.
pub fn box_corners(
  regions : Array[@values.Region2],
) -> Array[Array[@values.Vec2]] {
  let out = []
  for r in regions {
    let mut lo = v2(@double.infinity, @double.infinity)
    let mut hi = v2(@double.neg_infinity, @double.neg_infinity)
    let add = (p : @values.Vec2) => {
      if p.is_finite() {
        lo = v2(fmin(lo.x, p.x), fmin(lo.y, p.y))
        hi = v2(fmax(hi.x, p.x), fmax(hi.y, p.y))
      }
    }
    for g in r.outer.segs {
      match g {
        Arc(center~, radius~, ..) => {
          let r = radius.abs()
          add(v2(center.x - r, center.y - r))
          add(v2(center.x + r, center.y + r))
        }
        Line(a~, b~) => {
          add(a)
          add(b)
        }
        // A Bézier piece lies inside its control points' hull, so their box bounds it.
        Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3].each(add)
        Conic(a~, apex~, b~, ..) => [a, apex, b].each(add)
        Bezier(p) => p.each(add)
      }
    }
    if lo.x <= hi.x {
      out.push([lo, v2(hi.x, lo.y), hi, v2(lo.x, hi.y)])
    }
  }
  out
}

///|
/// The exit of the slab between each pair of opposite sides of the box round `rect`, for unit `t`:
/// none for a degenerate `rect`, and a slab's none where the line runs along it.
fn slab_exits(
  end : @values.Vec3,
  t : @values.Vec3,
  rect : Array[@values.Vec3],
) -> (Double?, Double?)? {
  let slab = (near : @values.Vec3, far : @values.Vec3) => {
    guard (far - near).normalized() is Some(n) else { return None }
    let tn = t.dot(n)
    if tn.abs() > 1.0e-9 {
      Some(Some(fmax((near - end).dot(n) / tn, (far - end).dot(n) / tn)))
    } else {
      Some(None)
    }
  }
  match (slab(rect[0], rect[1]), slab(rect[0], rect[3])) {
    (Some(x), Some(y)) => Some((x, y))
    _ => None
  }
}

///|
/// The nearer of two slab exits, none where the line runs along both.
fn nearest(slabs : (Double?, Double?)?) -> Double? {
  match slabs {
    Some((Some(x), Some(y))) => Some(fmin(x, y))
    Some((Some(x), None)) | Some((None, Some(x))) => Some(x)
    _ => None
  }
}

///|
/// The farthest any point of a member's end leaves the box round `rect` along `toward`: over `end`
/// and the rectangles `sections` (each one's corners in order, placed square to the line at `end`).
/// A point's exit is the nearer of two slab exits, each affine in the point, so over a rectangle it
/// is greatest at a corner or where an edge crosses the line on which the two slab exits are equal.
/// None where every point's line runs along the box, or `rect` is degenerate.
pub fn reach_through_box(
  end : @values.Vec3,
  toward : @values.Vec3,
  sections : Array[Array[@values.Vec3]],
  rect : Array[@values.Vec3],
) -> Double? {
  guard end.is_finite() &&
    sections.iter().all(s => s.iter().all(p => p.is_finite())) &&
    rect.iter().all(p => p.is_finite()) &&
    toward.normalized() is Some(t) else {
    return None
  }
  let exit = (p : @values.Vec3) => nearest(slab_exits(p, t, rect))
  let mut reach = exit(end)
  let take = (s : Double?) => {
    if s is Some(s) && @values.is_finite(s) {
      reach = match reach {
        Some(r) => Some(fmax(r, s))
        None => Some(s)
      }
    }
  }
  for section in sections {
    for k, p in section {
      let q = section[(k + 1) % section.length()]
      take(exit(p))
      // Where the two slab exits are equal along the edge `p + u (q − p)`.
      if slab_exits(p, t, rect) is Some((Some(p1), Some(p2))) &&
        slab_exits(q, t, rect) is Some((Some(q1), Some(q2))) {
        let slope = q1 - p1 - (q2 - p2)
        let u = (p2 - p1) / slope
        if u > 0.0 && u < 1.0 {
          take(exit(p + (q - p).scale(u)))
        }
      }
    }
  }
  reach
}

///|
/// How far past `end` along `toward` a member's end is built to leave the round bars `rounds` (each
/// its axis's ends and radius) that `end` lies in: the farthest any point of its section runs on
/// before it leaves such a bar's far side. The section is bounded by `sections`, each a rectangle's
/// corners in order placed square to the line at `end`. At least 0, at most `most`.
///
/// Over a rectangle the exit is greatest on an edge; along an edge it is greatest at an end, where
/// its derivative is zero, or where the line just touches the bar; each is a root of a quadratic, so
/// the farthest exit is exact. A double root is taken at the quadratic's vertex.
pub fn reach_through_rounds(
  end : @values.Vec3,
  toward : @values.Vec3,
  sections : Array[Array[@values.Vec3]],
  rounds : Array[(@values.Vec3, @values.Vec3, Double)],
  most : Double,
) -> Double raise FrameError {
  guard end.is_finite() &&
    @values.is_finite(most) &&
    most >= 0.0 &&
    sections.iter().all(s => s.iter().all(p => p.is_finite())) else {
    raise Invalid(
      "the end and the section's corners must be finite points and the length finite and not negative",
    )
  }
  guard toward.normalized() is Some(t) else {
    raise Invalid("a zero direction")
  }
  let mut reach = 0.0
  for bar in rounds {
    let (a, b, radius) = bar
    // The nearest point of the axis's segment to `end`: a bar the end isn't in is not met.
    let axis = b - a
    let aa = axis.dot(axis)
    let along = if aa > 0.0 {
      clamp((end - a).dot(axis) / aa, 0.0, 1.0)
    } else {
      0.0
    }
    let off = end - (a + axis.scale(along))
    if !(off.dot(off).sqrt() <= radius) {
      if radius.is_nan() && !off.dot(off).is_nan() {
        raise Invalid("a bar's radius must be finite and positive")
      }
      continue
    }
    if !(@values.is_finite(radius) && radius > 0.0) {
      raise Invalid("a bar's radius must be finite and positive")
    }
    guard axis.normalized() is Some(w) else { continue }
    let square = (v : @values.Vec3) => v - w.scale(v.dot(w))
    let c = square(t)
    let cc = c.dot(c)
    if cc <= 1.0e-9 {
      continue
    }
    let rr = cc * radius * radius
    // The exit of a point whose part square to the axis, from the axis, is `q`.
    let take = (q : @values.Vec3) => {
      let m = c.cross(q)
      let d = rr - m.dot(m)
      if d >= 0.0 {
        let s = (-c.dot(q) + d.sqrt()) / cc
        if @values.is_finite(s) {
          reach = fmax(reach, s)
        }
      }
    }
    take(square(end - a))
    for rect in sections {
      for i, p in rect {
        let e = square(rect[(i + 1) % rect.length()] - p)
        let q0 = square(p - a)
        let m0 = c.cross(q0)
        let k = c.cross(e)
        let beta = c.dot(e)
        let kk = k.dot(k)
        let mk = m0.dot(k)
        let m0m0 = m0.dot(m0)
        let us = [0.0, 1.0]
        let roots = (qa : Double, qb : Double, qc : Double) => {
          if qa.abs() > 1.0e-300 {
            us.push(-qb / (2.0 * qa))
            let disc = qb * qb - 4.0 * qa * qc
            if disc >= 0.0 {
              let r = disc.sqrt()
              us.push((-qb - r) / (2.0 * qa))
              us.push((-qb + r) / (2.0 * qa))
            }
          }
        }
        // Where the exit's derivative along the edge is zero: (m·k)² = β²(|c|²r² − |m|²).
        roots(
          kk * (kk + beta * beta),
          2.0 * mk * (kk + beta * beta),
          mk * mk - beta * beta * (rr - m0m0),
        )
        // Where the line just touches the bar: |m|² = |c|²r².
        roots(kk, 2.0 * mk, m0m0 - rr)
        for u in us {
          if u >= 0.0 && u <= 1.0 {
            take(q0 + e.scale(u))
          }
        }
      }
    }
  }
  fmin(fmax(reach, 0.0), most)
}

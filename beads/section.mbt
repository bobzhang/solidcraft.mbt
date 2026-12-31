// A bead's section: two legs and a face, flat or an arc.

///|
/// How a fillet's size is given: its two legs, or its throat.
#derive(Eq, Debug)
pub(all) enum Size {
  Legs(Double, Double)
  Throat(Double)
}

///|
/// A fillet's face: flat, an arc so high over the chord from toe to toe, or so deep under it.
#derive(Eq, Debug)
pub(all) enum Face {
  Flat
  Convex(Double)
  Concave(Double)
}

///|
/// Sections are drawn to this.
const ZONE = 1.0e-5

///|
const PI = 3.141592653589793

///|
const SQRT_2 = 1.4142135623730951

///|
fn Size::scaled(self : Size, k : Double) -> Size {
  match self {
    Legs(a, b) => Legs(a * k, b * k)
    Throat(a) => Throat(a * k)
  }
}

///|
/// The larger leg, a throat's as in a square corner.
fn Size::largest(self : Size) -> Double {
  match self {
    Legs(a, b) => a.max(b)
    Throat(a) => a * SQRT_2
  }
}

///|
fn Face::dip(self : Face) -> Double {
  match self {
    Concave(depth) => depth
    _ => 0.0
  }
}

///|
/// How far the face is from the chord from toe to toe, out or in.
fn Face::rise(self : Face) -> Double {
  match self {
    Convex(height) => height
    Concave(depth) => depth
    Flat => 0.0
  }
}

///|
fn dot2(a : Vec2, b : Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn len2(a : Vec2) -> Double {
  (a.x * a.x + a.y * a.y).sqrt()
}

///|
fn left_of(a : Vec2) -> Vec2 {
  { x: -a.y, y: a.x, }
}

///|
fn line(a : Vec2, b : Vec2) -> Seg2 {
  Line(a~, b~)
}

///|
/// The arc from `from` to `to` whose quarter sweep has the tangent `bulge`.
fn bulge_arc(from : Vec2, bulge : Double, to : Vec2) -> Seg2? {
  let chord = to - from
  let length = @det.hypot(chord.x, chord.y)
  if length == 0.0 || bulge == 0.0 || bulge.abs() > 1.0 {
    return None
  }
  let scaled = length * 0.25 / bulge
  let radius = scaled.abs() * (1.0 + bulge * bulge)
  let center = from.scale(0.5) +
    to.scale(0.5) +
    left_of({ x: chord.x / length, y: chord.y / length, }).scale(
      scaled * (1.0 - bulge * bulge),
    )
  let radial = from - center
  if !center.is_finite() || !(radius < 1.0e300) {
    return None
  }
  Some(
    Arc(
      center~,
      radius~,
      start=@det.atan2(radial.y, radial.x),
      sweep=4.0 * @det.atan(bulge),
    ),
  )
}

///|
fn arc_about(center : Vec2, p : Vec2, q : Vec2, ccw : Bool) -> Seg2? {
  let turn = turn_between(center, p, q)
  let sweep = if ccw { turn } else { turn - 2.0 * PI }
  bulge_arc(p, @det.tan(sweep / 4.0), q)
}

///|
fn turn_between(center : Vec2, p : Vec2, q : Vec2) -> Double {
  let (dp, dq) = (p - center, q - center)
  let turn = @det.atan2(dq.y, dq.x) - @det.atan2(dp.y, dp.x)
  if turn < 0.0 {
    turn + 2.0 * PI
  } else {
    turn
  }
}

///|
fn reversed(seg : Seg2) -> Seg2 {
  match seg {
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center~, radius~, start=start + sweep, sweep=-sweep)
    Line(a~, b~) => Line(a=b, b=a)
    other => other
  }
}

///|
/// The section with straight legs from the root at 0 to its toes; `run_out` lets each toe run out
/// so far over its part. `None` where the face can't be made.
fn straight_section(
  toes : (Vec2, Vec2),
  face : Face,
  run_out : Double?,
) -> Region2? {
  let root : Vec2 = { x: 0.0, y: 0.0, }
  let (a, b) = toes
  if face is Flat && run_out is None {
    let corners = if a.x * b.y - b.x * a.y < 0.0 {
      [root, b, a]
    } else {
      [root, a, b]
    }
    return Some({ outer: @values.Loop2::polygon(corners), holes: [], })
  }
  // the toe that has the root on the right of the way to the other one goes first
  let turn = (b.x - a.x) * (root.y - a.y) - (b.y - a.y) * (root.x - a.x)
  let (l, r) = if turn < 0.0 { (a, b) } else { (b, a) }
  let half = 0.5 * len2(r - l)
  let shallow = match face {
    Convex(h) | Concave(h) => h <= ZONE
    Flat => true
  }
  let face = if shallow { Flat } else { face }
  let single = match face {
    Flat => Some(line(l, r))
    Convex(h) => {
      if h > half * (1.0 + 1.0e-9) {
        return None
      }
      bulge_arc(l, -2.0 * h / len2(r - l), r)
    }
    Concave(h) => {
      if h > deepest(l, r) - ZONE {
        return None
      }
      bulge_arc(l, 2.0 * h / len2(r - l), r)
    }
  }
  guard single is Some(single) else { return None }
  let sides = match run_out {
    None => [single]
    Some(o) =>
      match run_out_face(single, l, r, face, o) {
        Some(all) => all
        None => return None
      }
  }
  // against the clock: up the left wall's way back to the root, along the right wall, the face
  let segs = [line(l, root), line(root, r)]
  for i = sides.length() - 1; i >= 0; i = i - 1 {
    segs.push(reversed(sides[i]))
  }
  Some({ outer: { segs, }, holes: [], })
}

///|
/// How deep an arc between the toes may dip before it meets a leg.
fn deepest(l : Vec2, r : Vec2) -> Double {
  let chord = r - l
  let c = len2(chord)
  let e = chord.scale(1.0 / c)
  let at = (toe : Vec2, along : Vec2) => {
    let d = (-toe).scale(1.0 / len2(toe))
    @det.acos(dot2(d, along).clamp(min=-1.0, max=1.0))
  }
  let least = at(l, e).min(at(r, -e))
  0.5 * c * @det.tan(least / 2.0)
}

///|
/// The face with each toe run out `o` over its leg's plane, round into the face.
fn run_out_face(
  single : Seg2,
  l : Vec2,
  r : Vec2,
  face : Face,
  o : Double,
) -> Array[Seg2]? {
  let chord = r - l
  let width = len2(chord)
  let e = chord.scale(1.0 / width)
  let n = left_of(e)
  let m = (l + r).scale(0.5)
  let a = 0.5 * width
  let (top, big) = match face {
    Flat => (m, None)
    Convex(h) => (m + n.scale(h), Some((a * a + h * h) / (2.0 * h)))
    Concave(d) => (m - n.scale(d), Some(-(a * a + d * d) / (2.0 * d)))
  }
  let side = (toe : Vec2, other : Vec2) => {
    let d = toe.scale(1.0 / len2(toe))
    let t = toe + d.scale(o)
    let normal = left_of(d)
    let out = if dot2(normal, other - toe) >= 0.0 { normal } else { -normal }
    (line(toe, t), t, out)
  }
  let blend = (t : Vec2, out : Vec2) => {
    let w = t - top
    let met = match big {
      Some(b) => two_level_blend(w, n, out, b)
      None => {
        let tilt = out - n
        let r = 2.0 * dot2(n, w) / dot2(tilt, tilt)
        if r > 0.0 && r < 1.0e300 {
          Some((r, w + tilt.scale(r)))
        } else {
          None
        }
      }
    }
    met.map(x => (t + out.scale(x.0), top + x.1))
  }
  let on_half = (q : Vec2, first : Bool) => {
    let along = dot2(q - l, e)
    let off = dot2(q - l, n)
    let half = if first {
      along > 0.0 && along <= a * (1.0 + 1.0e-9)
    } else {
      along >= a * (1.0 - 1.0e-9) && along < width
    }
    half &&
    (match big {
      Some(b) if b > 0.0 => off >= -1.0e-9 * width
      Some(_) => off <= 1.0e-9 * width
      None => true
    })
  }
  let (left_piece, t_left, out_left) = side(l, r)
  let (right_piece, t_right, out_right) = side(r, l)
  guard blend(t_left, out_left) is Some((c_left, q_left)) &&
    blend(t_right, out_right) is Some((c_right, q_right)) &&
    on_half(q_left, true) &&
    on_half(q_right, false) else {
    return None
  }
  let minor = (c : Vec2, p : Vec2, q : Vec2) => {
    arc_about(c, p, q, turn_between(c, p, q) <= PI)
  }
  let middle = match single {
    Arc(center~, sweep~, ..) => arc_about(center, q_left, q_right, sweep > 0.0)
    _ => Some(line(q_left, q_right))
  }
  guard minor(c_left, t_left, q_left) is Some(first) &&
    middle is Some(middle) &&
    minor(c_right, q_right, t_right) is Some(last) else {
    return None
  }
  Some([left_piece, first, middle, last, reversed(right_piece)])
}

///|
/// How far the throat falls short of its flat face's, by the concave face of a corner of `angle`:
/// both throats, the one it has first.
fn throats(size : Size, angle : Double, depth : Double) -> (Double, Double)? {
  let of_legs = (z1 : Double, z2 : Double, depth : Double) => {
    let c = (z1 * z1 + z2 * z2 - 2.0 * z1 * z2 * @det.cos(angle))
      .max(0.0)
      .sqrt()
    if c <= 0.0 {
      return None
    }
    let height = z1 * z2 * @det.sin(angle) / c
    if depth <= 0.0 {
      return Some(height)
    }
    let b1 = @det.atan2(z2 * @det.sin(angle), z1 - z2 * @det.cos(angle))
    let p = -c / 2.0 + z1 * @det.cos(b1)
    let radius = (c * c / 4.0 + depth * depth) / (2.0 * depth)
    let below = radius - depth
    let up = height + below
    let reach = (p * p + up * up).sqrt()
    if reach > 0.0 && -below + radius * up / reach < 0.0 {
      let foot = (x : Double) => ((p - x) * (p - x) + height * height).sqrt()
      return Some(foot(-c / 2.0).min(foot(c / 2.0)))
    }
    Some(
      (p * p + (height - depth) * (height - depth + 2.0 * radius)) /
      (reach + radius),
    )
  }
  match size {
    Throat(a) => Some((a, a))
    Legs(z1, z2) =>
      match (of_legs(z1, z2, depth), of_legs(z1, z2, 0.0)) {
        (Some(has), Some(whole)) if has > 0.0 && whole > 0.0 =>
          Some((has, whole))
        _ => None
      }
  }
}

///|
/// The circle tangent to a side at `t` and to an arc of radius `big` whose top `t` is `w` from:
/// its radius, and where it meets the arc, from that top.
fn two_level_blend(
  w : Vec2,
  n : Vec2,
  out : Vec2,
  big : Double,
) -> (Double, Vec2)? {
  let tilt = out - n
  let power = dot2(w, w) + 2.0 * big * dot2(n, w)
  let reach = 0.5 * big * dot2(tilt, tilt) - dot2(out, w)
  let r = power / (2.0 * reach)
  if r > 0.0 && r < 1.0e300 {
    Some((r, (w + tilt.scale(r)).scale(big / (big + r))))
  } else {
    None
  }
}

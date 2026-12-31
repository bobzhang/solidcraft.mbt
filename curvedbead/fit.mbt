// The bead's curves as the sewing takes them: cubic Bézier chains through points with the rates
// they are passed at, and the piece of a section a leg runs along on one face. Ported from
// `crates/weld-curved/src/fit.rs`.

///|
/// The most pieces of one chain.
const MOST_PIECES = 512

///|
/// Above this cosine between a cylinder's axis and a section's normal the section is square to the
/// axis: its cut is a circle about it.
const SQUARE = 0.999999999999

///|
/// A leg's piece on a cylinder starts with pieces this long (radians about the axis).
const LEG_TURN = 0.05

///|
/// Two points of a chain nearer than this (mm) are one: the piece between them has no length.
const NO_LENGTH = 1.0e-9

///|
/// An edge of the bead.
#derive(Eq)
priv enum EdgeSpec {
  Line(Vec3, Vec3)
  /// A circular arc from the first point to the second through the third.
  Arc(Vec3, Vec3, Vec3)
  /// Cubic Bézier pieces: 3 n + 1 control points.
  Chain(Array[Vec3])
}

///|
/// The same edge, run the other way.
fn EdgeSpec::reversed(self : EdgeSpec) -> EdgeSpec {
  match self {
    Line(a, b) => Line(b, a)
    Arc(a, b, mid) => Arc(b, a, mid)
    Chain(ctrl) => Chain(ctrl.rev())
  }
}

///|
fn EdgeSpec::ends(self : EdgeSpec) -> (Vec3, Vec3) {
  match self {
    Line(a, b) | Arc(a, b, _) => (a, b)
    Chain(ctrl) => (ctrl[0], ctrl[ctrl.length() - 1])
  }
}

///|
/// Points along the edge, in order, its ends included: enough to tell which way a loop of such
/// edges turns and how far round a cylinder it reaches.
fn EdgeSpec::points(self : EdgeSpec) -> Array[Vec3] {
  match self {
    Line(a, b) => [a, b]
    Arc(a, b, mid) => [a, mid, b]
    Chain(ctrl) => ctrl
  }
}

///|
/// The chain through `points`, a parameter step `h` apart, passed at `rates` (the points' rates with
/// the parameter): each piece is the cubic with those ends and end rates. `None` for fewer than two
/// points or more pieces than a chain holds.
fn chain(points : Array[Vec3], rates : Array[Vec3], h : Double) -> EdgeSpec? {
  let n = points.length()
  if n < 2 || n != rates.length() || n - 1 > MOST_PIECES {
    return None
  }
  let arm = h / 3.0
  let ctrl = [points[0]]
  for i in 0..<(n - 1) {
    ctrl.push(points[i] + rates[i].scale(arm))
    ctrl.push(points[i + 1] - rates[i + 1].scale(arm))
    ctrl.push(points[i + 1])
  }
  Some(Chain(ctrl))
}

///|
/// The chain through `points` that passes each of them along its rate (only the rates' directions
/// are read), with arms that carry a circular arc: a piece whose end directions turn by `a` wants
/// arms of its chord over `3 cos^2(a / 4)`. Along an arc of a circle that is within the arc's radius
/// times `(a / 90 degrees)^6 / 3700`.
///
/// Each point has one direction and one arm for the pieces both sides of it (the mean of what the
/// two want), so the chain's rate does not jump there: where two chains with different jumps bound
/// one strip of the bead's face, the strip's surface would break its tangent across the join. Where
/// a rate has no direction, or points back along a piece next to it, the two pieces' chords give the
/// direction.
///
/// `smooth` is for a curve that bounds a strip (a toe, or a curve across the bead's face). A curve
/// that only bounds faces on its part's own surfaces (the root, a leg's point between two of its
/// part's faces) keeps each piece's own arm, which holds a cylinder closest.
fn fair(points : Array[Vec3], rates : Array[Vec3], smooth : Bool) -> EdgeSpec? {
  let n = points.length()
  if n < 2 || n != rates.length() || n - 1 > MOST_PIECES {
    return None
  }
  let chords = Array::makei(n - 1, i => points[i + 1] - points[i])
  // the way each piece runs: none for two sections at one point, a piece of no length
  let ways = chords.map(c => {
    if c.len() > NO_LENGTH {
      c.normalized()
    } else {
      None
    }
  })
  let of = (all : Array[Vec3?], i : Int32) => {
    if i >= 0 && i < all.length() {
      all[i]
    } else {
      None
    }
  }
  // the way the chain passes each point
  let passes : Array[Vec3?] = Array::makei(n, j => {
    let before = of(ways, j - 1)
    let after = of(ways, j)
    let on = (d : Vec3?, t : Vec3) => {
      match d {
        Some(d) => t.dot(d) > 0.0
        None => true
      }
    }
    match rates[j].normalized() {
      Some(t) if on(before, t) && on(after, t) => Some(t)
      _ =>
        match (before, after) {
          (Some(a), Some(b)) =>
            match (a + b).normalized() {
              Some(t) => Some(t)
              None => Some(b)
            }
          (Some(a), None) => Some(a)
          (None, b) => b
        }
    }
  })
  let pass = (j : Int32, along : Vec3) => passes[j].unwrap_or(along)
  // the arm each piece wants at both its ends
  let wants : Array[Double?] = Array::makei(n - 1, i => {
    match ways[i] {
      None => None
      Some(along) => {
        // cos^2(a / 4) from cos(a): two half-angle steps
        let cos = clamp1(pass(i, along).dot(pass(i + 1, along)))
        let half = (0.5 * (1.0 + cos)).sqrt()
        Some(chords[i].len() / (3.0 * (0.5 * (1.0 + half)).max(0.25)))
      }
    }
  })
  let want = (i : Int32) => if i >= 0 && i < n - 1 { wants[i] } else { None }
  // each point's arm: no more than twice what the shorter piece wants (two thirds of its chord),
  // past which a piece's two arms would cross
  let arm = (j : Int32) => {
    match (want(j - 1), want(j)) {
      (Some(a), Some(b)) => (0.5 * (a + b)).min(2.0 * a.min(b))
      (Some(a), None) => a
      (None, b) => b.unwrap_or(0.0)
    }
  }
  let ctrl = [points[0]]
  for i in 0..<(n - 1) {
    let (p0, p1) = (points[i], points[i + 1])
    guard ways[i] is Some(along) else {
      // two sections at one point: a piece of no length
      ctrl.append([p0, p1, p1])
      continue
    }
    let own = want(i).unwrap_or(0.0)
    let (leaves, reaches) = if smooth {
      (arm(i), arm(i + 1))
    } else {
      (own, own)
    }
    ctrl.push(p0 + pass(i, along).scale(leaves))
    ctrl.push(p1 - pass(i + 1, along).scale(reaches))
    ctrl.push(p1)
  }
  Some(Chain(ctrl))
}

///|
/// How far (mm) a chain leaves `surf` between its pieces' ends: at a quarter, a half and three
/// quarters of each piece. 0 for any other edge.
fn off_surface(edge : EdgeSpec, surf : Surf) -> Double {
  guard edge is Chain(ctrl) else { return 0.0 }
  let mut worst = 0.0
  let mut i = 0
  while i + 3 < ctrl.length() {
    for u in [0.25, 0.5, 0.75] {
      let v = 1.0 - u
      let p = ctrl[i].scale(v * v * v) +
        ctrl[i + 1].scale(3.0 * v * v * u) +
        ctrl[i + 2].scale(3.0 * v * u * u) +
        ctrl[i + 3].scale(u * u * u)
      worst = worst.max(surf.off(p).abs())
    }
    i += 3
  }
  worst
}

///|
/// The piece of the section through `on` square to `tan` that runs on `surf` from `from` to `to` (two
/// points of both): a line on a plane or along a cylinder's ruling, an arc of a circle where the
/// section is square to the cylinder's axis, else a chain along the ellipse, within `tol` of the
/// cylinder.
fn leg_edge(
  surf : Surf,
  on : Vec3,
  tan : Vec3,
  from : Vec3,
  to : Vec3,
  tol : Double,
) -> EdgeSpec? {
  guard surf.cut(from, on, tan, to - from) is Some(cut) else { return None }
  guard cut is Turn(turn) else { return Some(Line(from, to)) }
  guard cut.travel_to(to) is Some(s) && s > 0.0 else { return None }
  if turn.c.abs() > SQUARE {
    return Some(Arc(from, to, cut.at(0.5 * s)))
  }
  let mut pieces = (s / LEG_TURN).ceil().to_int().max(1).min(MOST_PIECES)
  while true {
    let h = s / pieces.to_double()
    let points = Array::makei(pieces + 1, i => cut.at(h * i.to_double()))
    let rates = Array::makei(pieces + 1, i => cut.rate(h * i.to_double()))
    points[0] = from
    points[pieces] = to
    guard chain(points, rates, h) is Some(edge) else { return None }
    if off_surface(edge, surf) <= tol || 2 * pieces > MOST_PIECES {
      return Some(edge)
    }
    pieces *= 2
  }
  None
}

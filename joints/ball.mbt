// A ball joint's turn, solved as a small turn from where it starts: its three angles lock at
// pitch 0. Ported from `crates/doc/src/joints_reach.rs`.

///|
/// A unit quaternion.
priv struct Quat {
  w : Double
  x : Double
  y : Double
  z : Double
}

///|
fn Quat::times(self : Quat, o : Quat) -> Quat {
  let { w: a1, x: b1, y: c1, z: d1, } = self
  let { w: a2, x: b2, y: c2, z: d2, } = o
  {
    w: a1 * a2 - b1 * b2 - c1 * c2 - d1 * d2,
    x: a1 * b2 + b1 * a2 + c1 * d2 - d1 * c2,
    y: a1 * c2 - b1 * d2 + c1 * a2 + d1 * b2,
    z: a1 * d2 + b1 * c2 - c1 * b2 + d1 * a2,
  }
}

///|
/// The turn by a rotation vector.
fn Quat::exp(x : Double, y : Double, z : Double) -> Quat {
  let t = (x * x + y * y + z * z).sqrt()
  let (s, c) = @det.sin_cos(t / 2.0)
  let k = if t < 1.0e-12 { 0.5 } else { s / t }
  { w: c, x: x * k, y: y * k, z: z * k, }
}

///|
type Angles = (Double, Double, Double)

///|
/// The turn of a yaw, a pitch and a roll: about z, then y, then z.
fn Quat::zyz(q : Angles) -> Quat {
  let (sa, ca) = @det.sin_cos(q.0 / 2.0)
  let (sb, cb) = @det.sin_cos(q.1 / 2.0)
  let (sc, cc) = @det.sin_cos(q.2 / 2.0)
  let a : Quat = { w: ca, x: 0, y: 0, z: sa, }
  a.times({ w: cb, x: 0, y: sb, z: 0, }).times({ w: cc, x: 0, y: 0, z: sc, })
}

///|
/// `t` moved by whole turns to lie nearest `near`.
fn wrap(t : Double, near : Double) -> Double {
  t + TAU * round_away((near - t) / TAU)
}

///|
/// Rust's `f64::round`: halves away from zero.
fn round_away(x : Double) -> Double {
  let whole = x.trunc()
  if (x - whole).abs() >= 0.5 {
    whole + (if x < 0.0 { -1.0 } else { 1.0 })
  } else {
    whole
  }
}

///|
/// Its yaw, pitch and roll, of the sets that give it the one nearest `near`.
fn Quat::to_zyz(self : Quat, near : Angles) -> Angles {
  let (a0, b0, c0) = near
  let { w, x, y, z, } = self
  let n = fmax((-0.0 + w * w + x * x + y * y + z * z).sqrt(), 1.0e-300)
  let (w, x, y, z) = (w / n, x / n, y / n, z / n)
  let r22 = 1.0 - 2.0 * (x * x + y * y)
  let r02 = 2.0 * (x * z + w * y)
  let r12 = 2.0 * (y * z - w * x)
  let r20 = 2.0 * (x * z - w * y)
  let r21 = 2.0 * (y * z + w * x)
  let r00 = 1.0 - 2.0 * (y * y + z * z)
  let r10 = 2.0 * (x * y + w * z)
  let sin_b = @det.hypot(r02, r12)
  let b = @det.atan2(sin_b, r22)
  if sin_b > 1.0e-12 {
    let a = @det.atan2(r12, r02)
    let c = @det.atan2(r21, -r20)
    let one = (wrap(a, a0), wrap(b, b0), wrap(c, c0))
    let two = (wrap(a + PI, a0), wrap(-b, b0), wrap(c + PI, c0))
    let off = (v : Angles) => {
      (v.0 - a0).abs() + (v.1 - b0).abs() + (v.2 - c0).abs()
    }
    if off(two) < off(one) {
      two
    } else {
      one
    }
  } else if r22 > 0.0 {
    // Pitch 0: only yaw + roll is known; yaw stays.
    (a0, wrap(0.0, b0), wrap(@det.atan2(r10, r00) - a0, c0))
  } else {
    // Pitch 180°: only roll − yaw is known; yaw stays.
    (a0, wrap(PI, b0), wrap(a0 + @det.atan2(r10, -r00), c0))
  }
}

///|
/// How far a ball joint turns from the values `a` to `b`, radians.
fn ball_turn_between(a : Angles, b : Angles) -> Double {
  let { w, x, y, z, } = Quat::zyz(a)
  let back : Quat = { w, x: -x, y: -y, z: -z, }
  let { w, x, y, z, } = back.times(Quat::zyz(b))
  2.0 * @det.atan2((x * x + y * y + z * z).sqrt(), w.abs())
}

///|
/// A ball joint all of whose values a solve moves; they start at `at` among the solve's.
priv struct BallTurn {
  at : Int32
  from : Quat
  start : Angles
  bounds : FixedArray[(Double, Double)]
}

///|
/// Its values for the turn in `x`, each within its limits.
fn BallTurn::values(self : BallTurn, x : Array[Double]) -> Angles {
  let k = self.at
  let (a, b, c) = self.from
    .times(Quat::exp(x[k], x[k + 1], x[k + 2]))
    .to_zyz(self.start)
  let within = (v : Double, i : Int32) => {
    let (lo, hi) = self.bounds[i]
    fmin(fmax(v, lo), hi)
  }
  (within(a, 0), within(b, 1), within(c, 2))
}

///|
/// The ball joints among `vars` that have all three values there.
fn Tree::ball_turns(
  self : Tree,
  vars : Array[Var],
  start : Array[Double],
  bounds : Array[(Double, Double)],
) -> Array[BallTurn] {
  let out = []
  for at in 0..<(vars.length() - 2) {
    let id = vars[at].0
    if vars[at].1 == 0 &&
      vars[at + 1] == (id, 1) &&
      vars[at + 2] == (id, 2) &&
      self.joints.get(id) is Some({ kind: Ball, .. }) {
      let s = (start[at], start[at + 1], start[at + 2])
      out.push({
        at,
        from: Quat::zyz(s),
        start: s,
        bounds: [bounds[at], bounds[at + 1], bounds[at + 2]],
      })
    }
  }
  out
}

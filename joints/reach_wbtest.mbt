// Tests of the original's `crates/engine/src/cmd/joints_reach_tests.rs` and of
// `crates/doc/src/joints_reach.rs`, on parts without geometry.

///|
/// A design under way: its parts and its joints.
priv struct Bench {
  mut setting : Setting
  mut assembly : Assembly
}

///|
/// Parts 1, 2 and so on where they are drawn, the first one grounded. `inside` puts a part into
/// the component of another.
fn Bench::new(
  names : Array[String],
  inside~ : Map[UInt64, UInt64] = Map([]),
) -> Bench {
  let parts = names.mapi((i, name) => {
    let id = (i + 1).to_uint64()
    Part::{
      id,
      name,
      component: id,
      parent: inside.get(id).unwrap_or(0),
      grounded: i == 0,
      transform: Mat::identity(),
    }
  })
  { setting: parts_only(parts), assembly: Assembly::empty(), }
}

///|
fn Bench::take(self : Bench, placed : Placed) -> Unit {
  self.setting = self.setting.moved(placed.written)
  self.assembly = placed.written.assembly
}

///|
/// Joint `id` between two parts as they are.
fn Bench::pin(
  self : Bench,
  id : UInt64,
  kind : Kind,
  a : UInt64,
  b : UInt64,
  at : @values.Vec3,
  z~ : @values.Vec3 = @values.vec3_z,
) -> Unit raise JointError {
  let side = (o : UInt64) => {
    self.setting.pick(o, AtFrame(origin=at, z~, x=None))
  }
  let made = self.setting.create(self.assembly, id, {
    ..NewJoint::new(kind, side(a), side(b)),
    flip: true,
    name: Some("J\{id}"),
  })
  self.take(made.placed)
}

///|
fn Bench::limit(
  self : Bench,
  id : UInt64,
  i : Int32,
  lo : String,
  hi : String,
) -> Unit raise JointError {
  self.take(
    self.setting.set_limits(self.assembly, id, i, Some((lo, hi))).placed,
  )
}

///|
fn Bench::link(
  self : Bench,
  a : UInt64,
  b : UInt64,
  ratio : Double,
) -> Unit raise JointError {
  self.take(self.setting.link(self.assembly, (a, 0), (b, 0), ratio).placed)
}

///|
/// Where a point of a part drawn at `p` is now.
fn Bench::now(self : Bench, part : UInt64, p : @values.Vec3) -> @values.Vec3 {
  self.setting.world(part).point(p)
}

///|
/// Moves the point of `part` that was drawn at `p` to `to`.
fn Bench::reach(
  self : Bench,
  part : UInt64,
  p : @values.Vec3,
  to : @values.Vec3,
  joints? : Array[UInt64],
  scope~ : Scope = Chain,
  axis? : (@values.Vec3, @values.Vec3),
  carry? : Carry,
) -> Reached raise JointError {
  let r = self.setting.reach(
    self.assembly,
    { ..Target::new(part, self.now(part, p), to), joints, scope, axis, },
    carry?,
  )
  self.take(r.placed)
  r
}

///|
fn Bench::value(self : Bench, id : UInt64, i~ : Int32 = 0) -> Double {
  value_shown(self.assembly, id, i)
}

///|
/// An arm of 60 and 40 mm along X, its shoulder (11) at the origin and its elbow (12) bent;
/// with a hand, a wrist (13) at 100.
fn arm(hand : Bool, elbow : String) -> Bench raise JointError {
  let names = ["Base", "Upper", "Fore"]
  if hand {
    names.push("Hand")
  }
  let s = Bench::new(names)
  s.pin(11, Revolute, 1, 2, @values.vec3_zero)
  s.pin(12, Revolute, 2, 3, @values.vec3(60, 0, 0))
  if hand {
    s.pin(13, Revolute, 3, 4, @values.vec3(100, 0, 0))
  }
  s.take(s.setting.drive_to(s.assembly, 12, Index(0, elbow)).placed)
  s
}

///|
fn within(a : Double, b : Double, by : Double) -> Bool {
  (a - b).abs() < by
}

///|
/// The shoulder's and the elbow's angles for a tip at (x, y).
fn two_link(x : Double, y : Double) -> (Double, Double) {
  let c = (x * x + y * y - 5200.0) / 4800.0
  let t2 = @det.atan2((1.0 - c * c).sqrt(), c)
  let t1 = @det.atan2(y, x) -
    @det.atan2(40.0 * @det.sin(t2), 60.0 + 40.0 * @det.cos(t2))
  (degrees(t1), degrees(t2))
}

///|
let tip : @values.Vec3 = @values.vec3(100, 0, 0)

///|
test "a two-link arm reaches its closed-form pose" {
  let s = arm(false, "30")
  let to = @values.vec3(50, 50, 0)
  let r = s.reach(3, tip, to)
  assert_true(r.reached && r.moved && r.error < 1.0e-6)
  assert_eq((r.limits, r.stopped_by_loop, r.joints), ([], None, [11, 12]))
  assert_true((s.now(3, tip) - to).len() < 1.0e-6)
  let (t1, t2) = two_link(50, 50)
  assert_true(within(s.value(11), t1, 1.0e-6))
  assert_true(within(s.value(12), t2, 1.0e-6))
  let r = s.reach(3, tip, to)
  assert_true(r.reached && !r.moved)
}

///|
test "a three-link arm reaches a point and an axis" {
  let s = arm(true, "30")
  let end = @values.vec3(120, 0, 0)
  let along = s.now(4, end) - s.now(4, tip)
  let r = s.reach(4, end, @values.vec3(50, 50, 0), axis=(along, @values.vec3_y))
  assert_true(r.reached && r.error_angle.unwrap() < 1.0e-6)
  let (t1, t2) = two_link(50, 30)
  for want in [(11UL, t1), (12, t2), (13, 90.0 - t1 - t2)][:] {
    assert_true(within(s.value(want.0), want.1, 1.0e-6))
  }
}

///|
test "out of reach the arm points at the target" {
  let s = arm(false, "30")
  let r = s.reach(3, tip, @values.vec3(-90, 120, 0))
  assert_true(!r.reached && r.moved && r.limits.is_empty())
  assert_true(within(r.error, 50, 1.0e-3))
  assert_true((r.point - @values.vec3(-60, 80, 0)).len() < 1.0e-2)
  // Out of its plane: the nearest is the point under the target.
  let s = arm(false, "30")
  let r = s.reach(3, tip, @values.vec3(50, 50, 30))
  assert_true(within(r.error, 30, 1.0e-6))
  assert_true((r.point - @values.vec3(50, 50, 0)).len() < 1.0e-6)
}

///|
test "a limited elbow stops the reach" {
  let s = arm(false, "10")
  s.limit(12, 0, "-30", "30")
  let r = s.reach(3, tip, @values.vec3(50, 50, 0))
  assert_eq((r.reached, r.limits), (false, [(12, 0, true)]))
  assert_true(within(s.value(12), 30, 1.0e-9))
  let span = (5200.0 + 4800.0 * @det.cos(PI / 6.0)).sqrt()
  assert_true(within(r.error, span - 50.0 * 2.0.sqrt(), 1.0e-4))
  // Only the shoulder moves when only it is given.
  let s = arm(false, "30")
  let r = s.reach(3, tip, @values.vec3(0, 100, 0), joints=[11])
  assert_true(within(r.error, 100.0 - span, 1.0e-4))
  assert_true(within(s.value(12), 30, 1.0e-12))
}

///|
test "a linked joint follows the reach" {
  let start = () => {
    let s = arm(false, "0")
    s.link(11, 12, -1)
    s
  }
  let turn = 40.0 * (PI / 180.0)
  let to = @values.vec3(40.0 + 60.0 * @det.cos(turn), 60.0 * @det.sin(turn), 0)
  let s = start()
  assert_true(s.reach(3, tip, to).reached)
  assert_true(within(s.value(11), 40, 1.0e-6))
  assert_true(within(s.value(12), -40, 1.0e-6))
  // Given only the linked elbow, it turns through what sets it.
  let s = start()
  assert_true(s.reach(3, tip, to, joints=[12]).reached)
  assert_true(within(s.value(11), 40, 1.0e-6))
  // The elbow held at its own limit by the link stops it.
  let s = start()
  s.limit(12, 0, "-30", "30")
  let r = s.reach(3, tip, to)
  assert_true(!r.reached && r.limits.contains((12, 0, false)))
}

///|
test "a target across the pivot is reached" {
  for want in [0.0, -180, 180] {
    let s = arm(false, "0")
    if want < 0.0 {
      s.limit(11, 0, "-180", "0")
    } else if want > 0.0 {
      s.limit(11, 0, "0", "180")
    }
    let r = s.reach(3, tip, @values.vec3(-100, 0, 0), joints=[11])
    assert_true(r.reached && within(s.value(11).abs(), 180, 1.0e-6))
    assert_true(want == 0.0 || within(s.value(11), want, 1.0e-6))
  }
}

///|
test "a loop geared up from the chain holds it" {
  for
    ratio, to in {
      36.0: @values.vec3(0, 1.0e6, 0),
      36000.0: @values.vec3(-100, 0, 0),
    } {
    let s = Bench::new(["Base", "Upper", "Fore", "Lock"])
    s.setting = {
      ..s.setting,
      parts: s.setting.parts.map(p => { ..p, grounded: p.id == 1 || p.id == 4, }),
    }
    s.pin(11, Revolute, 1, 2, @values.vec3_zero)
    s.pin(12, Revolute, 2, 3, @values.vec3(60, 0, 0))
    s.pin(14, Revolute, 1, 4, @values.vec3_zero)
    s.link(11, 14, ratio)
    let r = s.reach(3, tip, to, joints=[11])
    assert_true(!r.reached && s.value(11).abs() < 1.0e-6)
    if ratio == 36.0 {
      assert_eq(r.stopped_by_loop, Some(14))
    }
  }
}

///|
test "a planar joint far from the point turns and slides" {
  let s = Bench::new(["Base", "Puck"])
  s.pin(11, Planar, 1, 2, @values.vec3_zero)
  let r = s.reach(2, tip, tip, axis=(@values.vec3_x, @values.vec3_y))
  assert_true(r.reached && within(s.value(11, i=2), 90, 1.0e-6))
}

///|
test "a lone slider travels all the way" {
  let start = () => {
    let s = Bench::new(["Base", "Ram"])
    s.pin(11, Slider, 1, 2, @values.vec3_zero)
    s
  }
  let to = (z : Double) => @values.vec3(0, 0, z)
  let s = start()
  assert_true(s.reach(2, to(0), to(100)).reached)
  assert_true(within(s.value(11), 100, 1.0e-6))
  assert_true(s.reach(2, to(0), to(3.0e7)).reached)
  let s = start()
  s.limit(11, 0, "-50", "100")
  assert_eq(s.reach(2, to(0), to(1.0e6)).limits, [(11, 0, true)])
  let r = s.reach(2, to(0), to(99.999))
  assert_true(r.reached && r.moved)
}

///|
fn stick() -> Bench raise JointError {
  let s = Bench::new(["Socket", "Stick"])
  s.pin(11, Ball, 1, 2, @values.vec3_zero)
  s
}

///|
test "a ball joint at rest tilts every way" {
  let top = @values.vec3(0, 0, 21)
  for way in [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0), (0.7, -0.7)][:] {
    let s = stick()
    let off = @values.vec3(way.0, way.1, 21)
    let to = off.scale(21.0 / off.len())
    let r = s.reach(2, top, to)
    assert_true(r.reached && r.moved && (s.now(2, top) - to).len() < 1.0e-6)
    // It tilts the least way, without spinning about its axis.
    let side = @values.vec3(10, 0, 21)
    assert_true((s.now(2, side) - side).len() < 1.5)
  }
  // Its pitch held to 10 degrees, it stops there on the way to 30.
  let s = stick()
  s.limit(11, 1, "-10", "10")
  let r = s.reach(2, top, @values.vec3(10.5, 0, 21.0 * 3.0.sqrt() / 2.0))
  assert_true(!r.reached && r.limits[0].0 == 11)
  let at = s.now(2, top)
  let tilt = degrees(@det.atan2(@det.hypot(at.x, at.y), at.z))
  assert_true(tilt < 10.0 + 1.0e-6 && at.x > 0.0 && at.y.abs() < 1.0e-6)
}

///|
test "a ball held on its cone follows a drag and stops with it" {
  let s = stick()
  s.limit(11, 1, "-28", "28")
  let grab = @values.vec3(-4, -10, 3)
  let at = (t : Double) => grab + @values.vec3(15.0 * t, 0, 15.0 * t)
  let carry = Carry::new()
  let mut on_edge = 0
  for k in 1..<=40 {
    let to = at(k.to_double() / 40.0)
    for _ in 0..<4 {
      ignore(s.reach(2, grab, to, carry~))
    }
    let before = s.now(2, grab)
    ignore(s.reach(2, grab, to, carry~))
    assert_true((s.now(2, grab) - before).len() <= 1.0e-6)
    if within(s.value(11, i=1).abs(), 28, 1.0e-9) {
      on_edge += 1
    }
  }
  assert_true(on_edge > 10)
  // The whole reach agrees with where the frames ended.
  let shown = Array::makei(3, i => s.value(11, i~))
  ignore(s.reach(2, grab, at(1)))
  for i, v in shown {
    assert_true(within(s.value(11, i~), v, 1.0e-3))
  }
  for _ in 0..<10 {
    ignore(s.reach(2, grab, at(0), carry~))
  }
  assert_true(s.value(11, i=1).abs() < 20.0)
}

///|
test "a hinge follows a pointer far from its axis frame by frame" {
  let s = Bench::new(["Base", "Upper"])
  s.pin(11, Revolute, 1, 2, @values.vec3_zero)
  let grab = @values.vec3(20, 0, 0)
  let carry = Carry::new()
  for k in 1..<=45 {
    let angle = 2.0 * k.to_double()
    let turn = angle * (PI / 180.0)
    let to = @values.vec3(60.0 * @det.cos(turn), 60.0 * @det.sin(turn), 0)
    ignore(s.reach(2, grab, to, carry~))
    if k > 8 {
      assert_true(within(s.value(11), angle, 0.5))
    }
  }
}

///|
test "a four-bar reaches with its rocker" {
  // Pivots at (0, 0) and (45, 0), crank 20 straight up, coupler 50, rocker 40.
  let q0 = @values.vec3(45.82951021559755, 39.99139798509449, 0)
  let o4 = @values.vec3(45, 0, 0)
  let start = @det.atan2(q0.y, q0.x - 45.0)
  let swing = (by : Double) => {
    let t = start + by * (PI / 180.0)
    o4 + @values.vec3(40.0 * @det.cos(t), 40.0 * @det.sin(t), 0)
  }
  let four_bar = () => {
    let s = Bench::new(["Ground", "Crank", "Coupler", "Rocker"])
    s.pin(11, Revolute, 1, 2, @values.vec3_zero)
    s.pin(12, Revolute, 2, 3, @values.vec3(0, 20, 0))
    s.pin(13, Revolute, 3, 4, q0)
    s.pin(14, Revolute, 1, 4, o4)
    s
  }
  let s = four_bar()
  let r = s.reach(4, q0, swing(-10))
  assert_eq((r.reached, r.stopped_by_loop), (true, None))
  assert_true(r.placed.solution.conflicts.is_empty())
  assert_true((s.now(4, q0) - swing(-10)).len() < 1.0e-6)
  assert_true((s.now(3, q0) - swing(-10)).len() < 1.0e-6)
  // Past its toggle the loop stops it.
  let s = four_bar()
  let r = s.reach(4, q0, swing(100))
  assert_eq((r.reached, r.stopped_by_loop, r.limits), (false, Some(13), []))
  let toggle = 139.19556230938073 - degrees(start)
  assert_true(s.value(14) > toggle - 0.5 && s.value(14) <= toggle + 1.0e-6)
}

///|
test "what can't move says why" {
  let to = @values.vec3(70, 60, 0)
  let s = arm(true, "30")
  let r = s.reach(1, tip, to)
  assert_true(!r.moved && r.reason.unwrap().has_prefix("it is fixed in place"))
  let hand = @values.vec3(120, 0, 0)
  assert_eq(
    s.reach(4, hand, to, joints=[11], scope=OwnJoint).reason,
    Some("none of the joints given is in the scope asked for"),
  )
  let loose = Bench::new(["Base", "Other"])
  assert_true(
    loose.reach(2, tip, to).reason.unwrap().has_prefix("no joint places it"),
  )
}

///|
test "a scope keeps the joints outside it still" {
  let hand = @values.vec3(120, 0, 0)
  let to = @values.vec3(70, 60, 0)
  let s = arm(true, "30")
  let r = s.reach(4, hand, to, scope=OwnJoint)
  assert_true(r.moved && r.joints == [13] && s.value(13).abs() > 1.0)
  assert_true(within(s.value(12), 30, 1.0e-12) && s.value(11) == 0.0)
  // Fore (3) and Hand (4) in a component Forearm (5).
  let nested = () => {
    let s = Bench::new(["Base", "Upper", "Fore", "Hand", "Forearm"], inside={
      3: 5,
      4: 5,
    })
    s.pin(11, Revolute, 1, 2, @values.vec3_zero)
    s.pin(12, Revolute, 2, 3, @values.vec3(60, 0, 0))
    s.pin(13, Revolute, 3, 4, @values.vec3(100, 0, 0))
    s
  }
  let s = nested()
  let r = s.reach(4, hand, to, scope=Subassembly)
  assert_true(r.moved && r.joints == [13])
  let r = s.reach(3, tip, to, scope=Subassembly)
  assert_eq(
    (r.moved, r.reason),
    (false, Some("no joint inside its subassembly moves it")),
  )
  let up = s.reach(
    2,
    @values.vec3(60, 0, 0),
    @values.vec3(0, 60, 0),
    scope=Subassembly,
  )
  assert_true(up.reached && up.moved)
  // Not through a link from a joint outside it either.
  let s = nested()
  s.link(11, 13, 1)
  assert_true(!s.reach(4, hand, to, scope=Subassembly).moved)
  assert_true(s.reach(4, hand, to).moved)
}

///|
test "a ball turn matches the joint and comes back" {
  let near = (a : Angles, b : Angles) => {
    within(a.0, b.0, 1.0e-9) &&
    within(a.1, b.1, 1.0e-9) &&
    within(a.2, b.2, 1.0e-9)
  }
  for
    q in [
      (0.3, 0.4, -1.2),
      (-2.0, -0.5, 0.7),
      (1.0, 3.0, 0.2),
      (0.5, 0.0, 0.25),
      (0.2, -0.4, 0.1),
    ][:] {
    assert_true(near(Quat::zyz(q).to_zyz(q), q))
  }
  let none = (0.0, 0.0, 0.0)
  let tilted = Quat::zyz(none).times(Quat::exp(0.05, 0, 0)).to_zyz(none)
  assert_true(within(tilted.1.abs(), 0.05, 1.0e-9))
  assert_true(within(ball_turn_between(none, tilted), 0.05, 1.0e-9))
}

///|
/// The largest turn between two placements, in degrees.
fn turn_between(a : Mat, b : Mat) -> Double {
  degrees(mismatch(a, b).1)
}

///|
test "a part on a ball joint is dragged like a trackball" {
  let s = stick()
  s.limit(11, 1, "-28", "28")
  let grab = @values.vec3(-4, -10, 3)
  let corners = [@values.vec3(-15, -15, 0), @values.vec3(15, 15, 30)]
  let drag = s.setting.take_hold(s.assembly, 2, grab, corners~)
  let mut before = s.setting.world(2)
  for k in 1..<=40 {
    let to = grab +
      @values.vec3(8.0 * k.to_double() / 40.0, 0, 8.0 * k.to_double() / 40.0)
    ignore(s.setting.drag_frame(s.assembly, drag, to))
    assert_true(turn_between(before, drag.world) < 4.0)
    before = drag.world
  }
  let whole = turn_between(s.setting.world(2), drag.world)
  assert_true(whole > 10.0)
  // Letting go keeps what the last frame showed.
  let r = s.setting.let_go(s.assembly, drag)
  let left = s.setting.moved(r.placed.written).world(2)
  assert_true(turn_between(left, before) < 1.0e-3)
}

///|
test "a drag past a limit ends where its last frame showed it" {
  let s = arm(false, "30")
  s.limit(12, 0, "-30", "60")
  let from = s.now(3, tip)
  let drag = s.setting.take_hold(s.assembly, 3, from)
  for k in 1..<=30 {
    let part = k.to_double() / 30.0
    let to = from + (@values.vec3(5, 20, 0) - from).scale(part)
    let was = drag.point()
    let r = s.setting.drag_frame(s.assembly, drag, to)
    // No frame jumps.
    assert_true((drag.point() - was).len() < 12.0)
    if r.reached {
      assert_true((drag.point() - to).len() < 1.0e-6)
    }
  }
  let r = s.setting.let_go(s.assembly, drag)
  assert_true(r.moved && (r.point - drag.point()).len() < 1.0e-6)
}

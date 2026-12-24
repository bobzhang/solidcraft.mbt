// Shared by the tests that look into the constructive seed or turn it off,
// ported from `crates/sketch/src/tests.rs` and the test-only parts of
// `construct.rs` and `solver.rs`.

///|
const TAU : Double = 6.283185307179586

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn deg(d : Double) -> Double {
  d * (PI / 180.0)
}

///|
/// The sign, 1 for +0 as in Rust.
fn sign_of(x : Double) -> Double {
  if x > 0.0 || (x == 0.0 && 1.0 / x > 0.0) {
    1.0
  } else if x.is_nan() {
    x
  } else {
    -1.0
  }
}

///|
/// The original's pseudo-random numbers.
priv struct Lcg {
  mut state : UInt64
}

///|
fn Lcg::next(self : Lcg) -> Double {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  (self.state >> 11).to_double() / 9007199254740992.0
}

///|
fn Lcg::range(self : Lcg, lo : Double, hi : Double) -> Double {
  lo + self.next() * (hi - lo)
}

///|
/// ±1, evenly.
fn Lcg::sign(self : Lcg) -> Double {
  if self.next() < 0.5 {
    1.0
  } else {
    -1.0
  }
}

///|
/// Run `f` with `switch` off.
fn[T] switched_off(switch : Ref[Bool], f : () -> T) -> T {
  let was = switch.val
  switch.val = false
  let out = f()
  switch.val = was
  out
}

///|
/// Run `f` with the seed on or off.
fn[T] seeded(on : Bool, f : () -> T) -> T {
  if on {
    f()
  } else {
    switched_off(seed_on, f)
  }
}

///|
/// A solve repeated without the seed: the seed only chooses where the iteration
/// starts, so the outcome must be the same, but that the seeded one may solve
/// where the other fails. The original does this at every solve of its tests.
fn solve_both(
  sk : Sketch,
  hold~ : Hold = Hold::none(),
  reference? : Array[@values.Vec2],
  analysis~ : Analysis = Full,
) -> SolveReport raise {
  let plain = sk.copy()
  let without = seeded(false, () => {
    solve_sensed(plain, hold, reference, analysis)
  })
  let with_seed = solve_sensed(sk, hold, reference, analysis)
  assert_same_outcome(with_seed, without)
  with_seed
}

///|
fn assert_same_outcome(
  with_seed : SolveReport,
  without : SolveReport,
) -> Unit raise {
  if with_seed.ok() && !without.ok() {
    return
  }
  let what = "seeded \{show(with_seed)}, unseeded \{show(without)}"
  assert_eq(with_seed.status, without.status, msg=what)
  assert_eq(with_seed.dof, without.dof, msg=what)
  assert_eq(with_seed.point_determined, without.point_determined, msg=what)
  assert_eq(with_seed.curve_determined, without.curve_determined, msg=what)
  // Turned-over orientations depend on where the iteration went; only conflicts
  // count.
  fn conflicts(r : SolveReport) {
    r.failing.filter(c => !r.folded.contains(c))
  }

  if with_seed.ok() {
    assert_eq(conflicts(with_seed), conflicts(without))
  } else {
    assert_true(
      conflicts(with_seed).all(c => without.failing.contains(c)),
      msg=what,
    )
  }
}

///|
fn[T : @debug.Debug] show(x : T) -> String {
  @debug.to_string(x)
}

///|
/// The points that are constants for a plain solve.
fn given_points(sk : Sketch) -> Array[Bool] {
  layout(sk, Hold::none()).pvar.map(v => v < 0)
}

///|
/// The seed with the points `given`.
fn seed_with(
  sk : Sketch,
  given : Array[Bool],
  reference : Array[@values.Vec2]?,
  edits : Bool,
  on_curve : Array[(Int32, Int32)],
) -> Seed {
  seed_leaving_out(sk, given, reference, edits, on_curve, [], Budget::full())
}

///|
/// The constructive seed of a plain solve.
fn seed_of(sk : Sketch) -> Seed {
  seed_with(sk, given_points(sk), None, true, points_on_curves(sk))
}

///|
fn current_points(sk : Sketch) -> Array[@values.Vec2] {
  sk.points.map(p => p.pos)
}

///|
/// Add a constraint; its index.
fn hold(sk : Sketch, kind : ConstraintKind) -> Int32 raise {
  sk.add_constraint(kind) |> ignore
  sk.constraints.length() - 1
}

///|
/// Add several.
fn hold_all(sk : Sketch, kinds : Array[ConstraintKind]) -> Unit raise {
  for k in kinds {
    sk.add_constraint(k) |> ignore
  }
}

///|
/// A constraint pushed without validation.
fn hold_raw(sk : Sketch, kind : ConstraintKind) -> Unit {
  sk.constraints.push(Constraint::of("h\{sk.constraints.length()}", kind))
}

///|
fn add_points(sk : Sketch, at : Array[@values.Vec2]) -> Array[Int32] raise {
  let out = []
  for p in at {
    out.push(sk.add_point(p))
  }
  out
}

///|
fn ends_of(sk : Sketch, c : Int32) -> (Int32, Int32) raise {
  match sk.curves[c].kind.ends() {
    Some(e) => e
    None => fail("curve \{c} has no ends")
  }
}

///|
fn centre_of(sk : Sketch, c : Int32) -> Int32 raise {
  match sk.curves[c].kind {
    Circle(c~, ..) | Arc(c~, ..) => c
    _ => fail("curve \{c} has no centre")
  }
}

///|
/// Placed at two loci that cross.
fn crossed(p : Placement?) -> Bool {
  p is Some(TwoLoci(transversal=true, ..))
}

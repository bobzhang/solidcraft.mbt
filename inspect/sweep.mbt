// What becomes of a design at other values of its parameters: which steps fail there, which joints
// lose what they hold, what turns over. Each value is tried on a copy. Ported from
// `crates/engine/src/cmd/parameter_sweep.rs`.

///|
/// Values tried at once, sets of values, and parameters in a set, at most.
const MOST_VALUES : Int32 = 200

///|
const MOST_VARIANTS : Int32 = 12

///|
const MOST_IN_VARIANT : Int32 = 16

///|
/// Something that is wrong at a value and not in the design as it is: with which step or joint,
/// by its id and its name.
#derive(Debug)
pub struct Fault {
  id : UInt64
  name : String
  kind : FaultKind
}

///|
#derive(Eq, Debug)
pub(all) enum FaultKind {
  /// A step that fails.
  Failed(String)
  /// A step that is done, with a warning.
  Warned(String)
  /// What a joint holds isn't found on its first or its second part, or, for neither, the joint
  /// can't be solved.
  JointLost(first~ : Bool?, String)
  /// What a joint holds has turned over on its first or second part, by so many degrees.
  JointFlipped(first~ : Bool, Double)
  /// The plane of a sketch has turned over, by so many degrees.
  SketchFlipped(Double)
  /// The constraints of a sketch can't be met.
  SketchFailed(String)
}

///|
/// A design at other values.
pub struct Tried {
  /// Why the values can't be set; then nothing else is known.
  refused : String?
  faults : Array[Fault]
  /// The steps and bodies that aren't as SolidCraft makes them there, by name, and why: what
  /// hangs on them can't be told.
  unsure : Array[(String, String)]
  /// What the bodies measure, where it was asked for and nothing is wrong.
  sizes : Sizes?
}

///|
/// Whether the design holds together there. A step that only warns does.
pub fn Tried::is_ok(self : Tried) -> Bool {
  self.refused is None &&
  self.unsure.is_empty() &&
  self.faults.iter().all(f => f.kind is Warned(_)) &&
  !(self.sizes is Some({ unmeasured: [_, ..], .. }))
}

///|
/// What the bodies of a design come to together. Surfaces have no volume.
#derive(Debug)
pub struct Sizes {
  bodies : Int32
  sheets : Int32
  volume : Double
  mass : Double
  /// The bodies left out because they can't be measured, and why.
  unmeasured : Array[(String, String)]
}

///|
/// What is looked at of a design, by the ids of its steps and joints.
priv struct Look {
  failed : Map[UInt64, (String, String)]
  warned : Map[UInt64, (String, Array[String])]
  /// Where each joint holds its two parts, on the part: the way its axis goes.
  joints : Map[
    UInt64,
    (String, Result[@values.Vec3, String], Result[@values.Vec3, String]),
  ]
  unsolved : Map[UInt64, String]
  sketches : Map[UInt64, (String, @values.Vec3, String?)]
  unsure : Array[(String, String)]
}

///|
fn Look::of(model : @build.Model) -> Look {
  let out = {
    failed: Map([]),
    warned: Map([]),
    joints: Map([]),
    unsolved: Map([]),
    sketches: Map([]),
    unsure: [],
  }
  for f in model.features()[:model.marker()] {
    match f.outcome {
      Failed(why) => out.failed[f.id] = (f.name, why)
      NotCovered(_) => out.unsure.push((f.name, f.reason().unwrap_or("")))
      Sketch(plane~, ..) if f.kind == "sketch" =>
        out.sketches[f.id] = (
          f.name,
          plane.x.cross(plane.y),
          model.sketch_trouble(f.id),
        )
      _ => ()
    }
    // Which pieces a cut leaves is told and no warning.
    let notes = f.notes.filter(n => !n.has_prefix("the cut split `"))
    if !notes.is_empty() && !(f.outcome is NotCovered(_)) {
      out.warned[f.id] = (f.name, notes)
    }
  }
  for b in model.bodies() {
    if b.not_final is Some(why) {
      out.unsure.push((b.title, why))
    }
  }
  out.look_at_joints(model) catch {
    e => out.unsure.push(("The joints", e.message()))
  }
  out
}

///|
fn Look::look_at_joints(
  self : Look,
  model : @build.Model,
) -> Unit raise @joints.JointError {
  let assembly = model.joints()
  if assembly.joints.is_empty() {
    return
  }
  let setting = model.joint_setting()
  let axis = (o : @joints.Origin) => {
    Ok(setting.on_part(o).axis(2)) catch {
      NotCovered(_) as e => raise e
      e => Err(e.message())
    }
  }
  for j in assembly.joints {
    if !j.suppressed {
      self.joints[j.id] = (j.name, axis(j.a), axis(j.b))
    }
  }
  for e in setting.solve(assembly).errors {
    self.unsolved[e.joint] = e.why
  }
}

///|
/// The angle between two directions, in degrees to a tenth, where it is more than a right angle.
fn turned_over(a : @values.Vec3, b : @values.Vec3) -> Double? {
  guard a.normalized() is Some(a) && b.normalized() is Some(b) else {
    return None
  }
  let turn = @det.acos(a.dot(b).clamp(min=-1.0, max=1.0)) *
    180.0 /
    (@values.TAU / 2.0)
  if turn > 90.0 {
    Some((turn * 10.0).round() / 10.0)
  } else {
    None
  }
}

///|
/// What is wrong here and wasn't in `base`.
fn Look::faults(self : Look, base : Look) -> Array[Fault] {
  let out = []
  let found = (id, name, kind) => out.push({ id, name, kind, })
  for id, step in self.failed {
    if !base.failed.contains(id) {
      found(id, step.0, Failed(step.1))
    }
  }
  for id, step in self.warned {
    if !self.failed.contains(id) {
      let before = match base.warned.get(id) {
        Some((_, notes)) => notes
        None => []
      }
      for note in step.1 {
        if !before.contains(note) {
          found(id, step.0, Warned(note))
        }
      }
    }
  }
  for id, joint in self.joints {
    guard base.joints.get(id) is Some((_, a, b)) else { continue }
    for side in [(true, joint.1, a), (false, joint.2, b)] {
      let (first, now, was) = side
      match (now, was) {
        (Err(why), Ok(_)) =>
          found(id, joint.0, JointLost(first=Some(first), why))
        (Ok(now), Ok(was)) if turned_over(now, was) is Some(turn) =>
          found(id, joint.0, JointFlipped(first~, turn))
        _ => ()
      }
    }
    if joint.1 is Ok(_) &&
      joint.2 is Ok(_) &&
      self.unsolved.get(id) is Some(why) &&
      !base.unsolved.contains(id) {
      found(id, joint.0, JointLost(first=None, why))
    }
  }
  for id, sketch in self.sketches {
    guard base.sketches.get(id) is Some((_, normal, trouble)) else { continue }
    if turned_over(sketch.1, normal) is Some(turn) {
      found(id, sketch.0, SketchFlipped(turn))
    }
    if sketch.2 is Some(why) && trouble is None {
      found(id, sketch.0, SketchFailed(why))
    }
  }
  out
}

///|
/// What the bodies of a design come to.
pub fn sizes(model : @build.Model) -> Sizes raise Refused {
  let shown = model.bodies()
  let sheets = shown.iter().filter(b => b.sheet).count()
  let solids = []
  for i, b in shown {
    if !b.sheet {
      solids.push(i)
    }
  }
  let found = weigh(model, shown, solids, all=true)
  {
    bodies: shown.length(),
    sheets,
    volume: found.volume,
    mass: found.mass,
    unmeasured: found.skipped,
  }
}

///|
/// A copy of the design with these parameters given other expressions.
fn tried(
  model : @build.Model,
  base : Look,
  changes : Array[(String, String)],
  measured~ : Bool,
) -> Tried {
  let refused = (why : String) => {
    refused: Some(why),
    faults: [],
    unsure: [],
    sizes: None,
  }
  let trial = try {
    let trial = model.trial()
    trial.design.change_parameters(changes) |> ignore
    trial.update()
    trial.set_marker(model.marker())
    trial
  } catch {
    Invalid(why) => return refused(why)
  }
  let look = Look::of(trial)
  let faults = look.faults(base)
  let holds = faults.iter().all(f => f.kind is Warned(_))
  let sizes = if measured && holds {
    Some(sizes(trial)) catch {
      Refused(why) => return refused(why)
    }
  } else {
    None
  }
  { refused: None, faults, unsure: look.unsure, sizes, }
}

///|
fn check_parameters(
  model : @build.Model,
  names : Iter[String],
) -> Unit raise Refused {
  let there = model.design.parameters().map(p => p.name) catch {
      Invalid(why) => raise Refused(why)
    }
  for name in names {
    if !there.contains(name) {
      raise Refused("There is no parameter \"\{name}\".")
    }
  }
}

///|
fn check_expression(e : String) -> Unit raise Refused {
  if e.trim().is_empty() || e.length() > 1000 {
    raise Refused(
      "Each value must be a number or an expression of at most 1000 characters.",
    )
  }
}

///|
/// The design with the parameter `name` at each of `values`, which are expressions. The design
/// itself stays as it is.
pub fn parameter_sweep(
  model : @build.Model,
  name : String,
  values : Array[String],
) -> Array[Tried] raise Refused {
  check_parameters(model, [name].iter())
  if values.is_empty() || values.length() > MOST_VALUES {
    raise Refused("Give 1 to \{MOST_VALUES} values.")
  }
  for value in values {
    check_expression(value)
  }
  let base = Look::of(model)
  values.map(value => tried(model, base, [(name, value)], measured=false))
}

///|
/// `steps + 1` values from one to another, evenly apart.
pub fn even_values(
  from : Double,
  to : Double,
  steps~ : Int32 = 10,
) -> Array[Double] raise Refused {
  if !(from.abs() <= 1.0e9 && to.abs() <= 1.0e9) {
    raise Refused("The first and the last value must be numbers.")
  }
  if steps < 1 || steps >= MOST_VALUES {
    raise Refused(
      "The steps must be a whole number from 1 to \{MOST_VALUES - 1}.",
    )
  }
  Array::makei(steps + 1, i => {
    from + (to - from) * i.to_double() / steps.to_double()
  })
}

///|
/// The design with each of several sets of values, each set by its name and all of its parameters
/// changed together, with what the bodies measure; and what they measure in the design as it is.
pub fn parameter_variants(
  model : @build.Model,
  variants : Array[(String, Array[(String, String)])],
) -> (Sizes, Array[Tried]) raise Refused {
  if variants.is_empty() || variants.length() > MOST_VARIANTS {
    raise Refused("Give 1 to \{MOST_VARIANTS} variants.")
  }
  let names = Set([])
  for variant in variants {
    let name = variant.0.trim().to_owned()
    if name.is_empty() || name.length() > 80 || !names.insert_and_check(name) {
      raise Refused(
        "Each variant needs a name of its own, of at most 80 characters.",
      )
    }
    if variant.1.is_empty() || variant.1.length() > MOST_IN_VARIANT {
      raise Refused("\{name}: give 1 to \{MOST_IN_VARIANT} parameters.")
    }
    check_parameters(model, variant.1.iter().map(c => c.0))
    for change in variant.1 {
      check_expression(change.1)
    }
  }
  let base = Look::of(model)
  let now = sizes(model)
  (now, variants.map(v => tried(model, base, v.1, measured=true)))
}

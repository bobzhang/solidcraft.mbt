// Playing a study: the design at one of its steps (`motion.play`).

///|
/// The design a study that changes the model was first played on: every step is played on that,
/// not on what the step before left.
pub struct Playing {
  study : UInt64
  base : @design.Design
  after : Bytes
}

///|
/// What a step did.
pub(all) struct Played {
  study : Study
  step : Double
  /// The values the study's joints have now, in degrees and mm.
  values : Array[(UInt64, Array[Double])]
  /// Whether any part moved.
  moved : Bool
  /// The joint whose loop can't close further, and how far of the way that is.
  stopped_by_loop : (String, Double)?
  /// The two parts of a contact set that met, and how far of the way that is.
  stopped_by_contact : (String, String, Double)?
  /// Joints of the study that can move nothing, by id, with why.
  unmoved : Array[(UInt64, String)]
  /// Joints that don't close where they are now.
  conflicts : Int32
  /// To give to the next step played.
  playing : Playing?
}

///|
/// The steps that fail, with why.
fn failing(model : @build.Model) -> Map[UInt64, String] {
  let out = Map([])
  for f in model.features() {
    if f.reason() is Some(why) {
      out[f.id] = "\{f.name}: \{why}"
    }
  }
  out
}

///|
fn in_joint_words(e : @design.DesignError) -> @joints.JointError {
  Invalid(e.to_string())
}

///|
/// Gives the design what the study has at `step` other than joints; `again` is done after the
/// configuration and after the parameters.
fn Study::apply_model_keys(
  self : Study,
  design : @design.Design,
  step : Double,
  again~ : () -> Unit raise @joints.JointError = () => (),
) -> Unit raise @joints.JointError {
  if self.config_at(step) is Some(name) {
    let root = design.root() catch { e => raise in_joint_words(e) }
    if !(root.get("configs") is Some(Object({ "rows": Array(rows), .. })) &&
      rows.any(row => row is Object({ "name": String(n), .. }) && n == name)) {
      raise Invalid("no configuration `\{name}`")
    }
    ignore(design.apply_row(Name(name))) catch {
      e => raise in_joint_words(e)
    }
    again()
  }
  let params = self.params_at(step)
  if !params.is_empty() {
    ignore(design.change_parameters(params)) catch {
      e => raise in_joint_words(e)
    }
    again()
  }
}

///|
/// Refuses rows that aren't there and expressions that can't be, at every step that changes any.
fn Study::check_model_keys(
  self : Study,
  model : @build.Model,
) -> Unit raise @joints.JointError {
  for step in self.model_steps() {
    let trial = model.design.copy() catch { e => raise in_joint_words(e) }
    self.apply_model_keys(trial, step)
  }
}

///|
/// The steps at which the study changes the model.
fn Study::model_steps(self : Study) -> Array[Double] {
  let steps = [..self.configs.map(c => c.0), ..self.params.map(p => p.0)]
  steps.sort()
  steps.dedup()
  steps.map(step => step.to_double())
}

///|
/// The values the study gives each of its joints at `step`, all of the joint's own
/// (`values_at`).
fn Study::values_at(
  self : Study,
  setting : @joints.Setting,
  assembly : @joints.Assembly,
  step : Double,
) -> Array[(UInt64, Array[Double])] raise @joints.JointError {
  let out = []
  for key in self.keys {
    let joint = assembly.joint(key.joint)
    let key = {
      ..key,
      points: key.expressed(setting, self.name, joint, e => raise e),
    }
    guard key.value_with(step, setting, self.name, joint) is Some(value) else {
      continue
    }
    let values = match
      out.iter().find_first((o : (UInt64, Array[Double])) => o.0 == key.joint) {
      Some(o) => o.1
      None => {
        let values = joint.map_or([], j => j.values.copy())
        out.push((key.joint, values))
        values
      }
    }
    while values.length() <= key.index {
      values.push(0.0)
    }
    values[key.index] = value
  }
  out
}

///|
fn moved_apart(
  before : Map[UInt64, @joints.Mat],
  after : Map[UInt64, @joints.Mat],
) -> Bool {
  after
  .iter()
  .any(o => {
    match before.get(o.0) {
      Some(was) => @joints.placement_moved(was, o.1)
      None => true
    }
  })
}

///|
/// Changes the model to what the study has at `step` (`apply_study_model_step`).
fn Study::put_model_at(
  self : Study,
  model : @build.Model,
  step : Double,
) -> Unit raise @joints.JointError {
  let had = failing(model)
  self.apply_model_keys(model.design, step, again=() => {
    model.update() catch {
      e => raise in_joint_words(e)
    }
    ignore(model.solve_joints())
  })
  let new = failing(model)
    .iter()
    .filter(f => had.get(f.0) != Some(f.1))
    .map(f => f.1)
    .to_array()
  if !new.is_empty() {
    raise @joints.JointError::Invalid(
      "motion study `\{self.name}` failed to rebuild: \{new.join("; ")}",
    )
  }
}

///|
/// Puts the joints of a study, by its id or its name, where they are at `step`, as far as
/// loops allow. A study that switches configurations or changes parameters does that too, on the
/// design it was first played on: give each step the `playing` of the one before.
pub fn play(
  model : @build.Model,
  which : Json,
  step : Double,
  playing? : Playing,
) -> Played raise @joints.JointError {
  let studies = studies_of(model.joints())
  let study = studies[find(studies, Some(which))]
  if step.is_nan() || step.is_inf() {
    raise Invalid("`step` must be a number")
  }
  let step = step.clamp(min=0.0, max=study.steps.to_double())
  if !study.changes_model() {
    return study.drive(model, step)
  }
  let worlds = model.joint_setting().worlds()
  let kept = model.design.copy() catch { e => raise in_joint_words(e) }
  let base = match playing {
    Some(playing) if playing.study == study.id &&
      playing.after ==
      (model.design.save() catch { e => raise in_joint_words(e) }) =>
      playing.base
    _ => kept
  }
  let again = () => model.update() catch { e => raise in_joint_words(e) }
  let mut done = false
  defer (if !done {
    model.design.restore(kept) catch {
      _ => ()
    }
    model.update() catch {
      _ => ()
    }
  })
  model.design.restore(base) catch {
    e => raise in_joint_words(e)
  }
  again()
  study.put_model_at(model, step)
  let out = study.drive(model, step)
  let after = model.design.save() catch { e => raise in_joint_words(e) }
  let moved = moved_apart(worlds, model.joint_setting().worlds())
  done = true
  { ..out, moved, playing: Some({ study: study.id, base, after, }), }
}

///|
/// What moving joints did.
priv struct Moved {
  run : @joints.Driven
  after : @joints.Assembly
  unmoved : Array[(UInt64, String)]
  moved : Bool
}

///|
/// Moves joints to the values `want` gives, of which those `driven` are set by hand; `through` contact
/// sets, which stop them otherwise. A `sample` has the values wanted also where the joint moves
/// nothing as its parts aren't connected to anything grounded; playing leaves those as they are.
fn drive_to(
  model : @build.Model,
  want : (@joints.Setting, @joints.Assembly) -> Array[(UInt64, Array[Double])] raise @joints.JointError,
  driven : Array[(UInt64, Int32)],
  through~ : Bool = false,
  sample~ : Bool = false,
) -> Moved raise @joints.JointError {
  model.change_joints(shifts=false, (setting, assembly, _) => {
    let setting = if through {
      { ..setting, contact: (_, _) => None, }
    } else {
      setting
    }
    let run = setting.drive_all(
      assembly,
      want(setting, assembly),
      driven,
      loose=sample,
    )
    let after = run.placed.written.assembly
    let moved = {
      run,
      after,
      unmoved: setting.unmoved(after, run.placed.solution, driven),
      moved: setting.moves(run.placed.written),
    }
    (moved, run.placed, true, [])
  })
}

///|
fn Study::drive(
  self : Study,
  model : @build.Model,
  step : Double,
  through~ : Bool = false,
  sample~ : Bool = false,
) -> Played raise @joints.JointError {
  let { run, after, unmoved, moved, } = drive_to(
    model,
    (setting, assembly) => {
      // Refused as it is when it can't be worked out everywhere, not only at this step.
      if !self.changes_model() &&
        self.curve_errors(model, setting, assembly) is [why, ..] {
        raise @joints.JointError::Invalid(why)
      }
      self.values_at(setting, assembly, step)
    },
    self.keys.map(key => (key.joint, key.index)),
    through~,
    sample~,
  )
  let values = after.joint_values()
  {
    study: self,
    step,
    values: self
    .joints()
    .map(id => {
      let q = values.get(id).unwrap_or([])
      let shown = match after.joint(id) {
        Some(j) => q.mapi((i, v) => j.shown_value(i, v))
        None => q
      }
      (id, shown)
    }),
    moved,
    stopped_by_loop: run.stopped_by_loop,
    stopped_by_contact: run.stopped_by_contact,
    unmoved,
    conflicts: run.placed.solution.conflicts.length(),
    playing: None,
  }
}

///|
/// The joints it has keys for, in their order.
fn Study::joints(self : Study) -> Array[UInt64] {
  let out = []
  for key in self.keys {
    if !out.contains(key.joint) {
      out.push(key.joint)
    }
  }
  out
}

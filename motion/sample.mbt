// A study played sample by sample on a copy of the design (`play_rebuilding` of
// `crates/engine/src/cmd/motion_analysis.rs`, `StudyModelApplier` and `sample_trace` of
// `crates/engine/src/cmd/motion.rs`).

///|
/// A copy of the design a study is played on, each sample from the one before.
priv struct Sampler {
  study : Study
  base : @design.Design
  model : @build.Model
  /// Which configuration and parameters the copy has.
  mut state : String
  mut seen : Bool
}

///|
fn Sampler::new(
  model : @build.Model,
  study : Study,
) -> Sampler raise @joints.JointError {
  let base = model.design.copy() catch { e => raise in_joint_words(e) }
  let copy = @build.Model::of(base.copy()) catch {
    e => raise in_joint_words(e)
  }
  { study, base, model: copy, state: "[null,[]]", seen: false, }
}

///|
/// Gives the copy the configuration and the parameters the study has at `step`, with the joints
/// where the sample before left them.
fn Sampler::settle(
  self : Sampler,
  step : Double,
) -> Unit raise @joints.JointError {
  let again = self.seen
  self.seen = true
  let state = self.study.state_at(step)
  if !self.study.changes_model() || state == self.state {
    return
  }
  let before = if again {
    self.model.joints().joints
    .filter(j => !(j.kind is Rigid) && !j.values.is_empty())
    .map(j => (j.id, j.values.copy()))
  } else {
    []
  }
  self.model.design.restore(self.base) catch {
    e => raise in_joint_words(e)
  }
  self.model.update() catch {
    e => raise in_joint_words(e)
  }
  self.study.put_model_at(self.model, step)
  if !before.is_empty() {
    let driven = before
      .iter()
      .flat_map(b => (0 : Int32).until(b.1.length()).map(i => (b.0, i)))
      .to_array()
    ignore(drive_to(self.model, (_, _) => before, driven, sample=true))
  }
  self.state = state
}

///|
/// Plays `n` samples from the start to the end; `each` sees the copy at every one, with its
/// number and its step. Gives where a loop stopped it short, or a contact unless it goes `through`
/// them, and the joints that can move nothing. The samples end there unless they go `on`.
fn Study::sampled(
  self : Study,
  model : @build.Model,
  n : Int32,
  each : (@build.Model, Int32, Double) -> Unit raise @joints.JointError,
  through~ : Bool = false,
  on~ : Bool = false,
) -> Stopped raise @joints.JointError {
  let sampler = Sampler::new(model, self)
  let mut unmoved = []
  let mut stopped : Stopped = {
    at: None,
    by_loop: None,
    by_contact: None,
    unmoved,
  }
  for k in 0..<n {
    let step = self.sample_step(k, n)
    sampler.settle(step)
    let (by_loop, by_contact) = if self.keys.is_empty() {
      (None, None)
    } else {
      let played = self.drive(sampler.model, step, through~, sample=true)
      if k == 0 {
        unmoved = played.unmoved
        stopped = { ..stopped, unmoved, }
      }
      (played.stopped_by_loop, played.stopped_by_contact)
    }
    each(sampler.model, k, step)
    if stopped.at is None && (by_loop is Some(_) || by_contact is Some(_)) {
      stopped = { at: Some(k), by_loop, by_contact, unmoved, }
      if !on {
        break
      }
    }
  }
  stopped
}

///|
/// The study step sample `k` of `n` is at.
fn Study::sample_step(self : Study, k : Int32, n : Int32) -> Double {
  self.steps.to_double() * k.to_double() / (n - 1).max(1).to_double()
}

///|
/// Where the samples ended before the study did.
pub(all) struct Stopped {
  /// The sample.
  at : Int32?
  /// The joint whose loop can't close further, and how far of the way that is.
  by_loop : (String, Double)?
  /// The two parts of a contact set that met, and how far of the way that is.
  by_contact : (String, String, Double)?
  /// Joints of the study that can move nothing, by id, with why.
  unmoved : Array[(UInt64, String)]
}

///|
/// How many samples are asked for.
fn sample_count(
  asked : Map[String, Json],
  steps : Int32,
  least : Int32,
  most : Int32,
) -> Int32 raise @joints.JointError {
  match asked.get("samples") {
    None => (steps + 1).clamp(min=least, max=most)
    Some(Number(n, ..)) if n >= least.to_double() && n <= most.to_double() =>
      n.round().to_int()
    _ => raise Invalid("`samples` must be \{least}…\{most}")
  }
}

///|
/// One joint value along a study, in degrees and mm.
pub(all) struct Series {
  joint : UInt64
  name : String
  index : Int32
  /// What moves, as `joint.list` names it.
  dof : String
  angle : Bool
  value : Array[Double]
  velocity : Array[Double]
  acceleration : Array[Double]
}

///|
/// A point of a part along a study, in the world, in mm.
pub(all) struct Followed {
  occurrence : String
  position : Array[@values.Vec3]
  velocity : Array[@values.Vec3]
  acceleration : Array[@values.Vec3]
}

///|
/// A study's joint values and a point's way, with velocities and accelerations: per second where
/// the study is given a duration, else per step.
pub(all) struct Plot {
  study : Study
  step : Array[Double]
  time : Array[Double]?
  joints : Array[Series]
  point : Followed?
  stopped : Stopped
}

///|
/// Slopes of samples `h` apart: between their neighbours inside, one-sided at the ends.
fn slopes(v : Array[Double], h : Double) -> Array[Double] {
  let n = v.length()
  Array::makei(n, k => {
    if n < 2 {
      0.0
    } else if n == 2 {
      (v[1] - v[0]) / h
    } else if k == 0 {
      (-3.0 * v[0] + 4.0 * v[1] - v[2]) / (2.0 * h)
    } else if k + 1 == n {
      (3.0 * v[k] - 4.0 * v[k - 1] + v[k - 2]) / (2.0 * h)
    } else {
      (v[k + 1] - v[k - 1]) / (2.0 * h)
    }
  })
}

///|
/// Slopes of the slopes, from the samples themselves.
fn second_slopes(v : Array[Double], h : Double) -> Array[Double] {
  let n = v.length()
  let h2 = h * h
  Array::makei(n, k => {
    if n < 3 {
      0.0
    } else if n == 3 {
      (v[0] - 2.0 * v[1] + v[2]) / h2
    } else if k == 0 {
      (2.0 * v[0] - 5.0 * v[1] + 4.0 * v[2] - v[3]) / h2
    } else if k + 1 == n {
      (2.0 * v[k] - 5.0 * v[k - 1] + 4.0 * v[k - 2] - v[k - 3]) / h2
    } else {
      (v[k + 1] - 2.0 * v[k] + v[k - 1]) / h2
    }
  })
}

///|
/// Degrees made to run on: more than half a turn between samples is the angle going round.
fn run_on(v : Array[Double]) -> Unit {
  let mut turns = 0.0
  let mut last : Double? = None
  for i, raw in v {
    if last is Some(before) && (raw - before).abs() > 180.0 {
      turns = turns - 360.0 * half_away((raw - before) / 360.0)
    }
    last = Some(raw)
    v[i] = raw + turns
  }
}

///|
/// The nearest whole number, halves away from 0.
fn half_away(x : Double) -> Double {
  if x < 0.0 {
    -(-x + 0.5).floor()
  } else {
    (x + 0.5).floor()
  }
}

///|
pub fn long(v : @values.Vec3) -> Double {
  (v.x * v.x + v.y * v.y + v.z * v.z).sqrt()
}

///|
/// The point asked for: where its part is, and the point in it.
priv struct Traced {
  name : String
  place : (@joints.Setting) -> @joints.Mat?
  own : @values.Vec3
}

///|
/// An occurrence by its id or name, or the first of a component of that name; 0 for the root.
fn occurrence_of(
  setting : @joints.Setting,
  which : Json,
) -> UInt64 raise @joints.JointError {
  let key = match which {
    Number(n, ..) =>
      if n == n.floor() {
        n.to_int64().to_string()
      } else {
        "\{n}"
      }
    String(key) => key
    _ => raise Invalid("an occurrence must be an id or a name")
  }
  if key == "0" || key.to_lower() == "root" {
    return 0
  }
  let placed = setting.parts.filter(p => !setting.inactive.contains(p.id))
  if placed.iter().find_first(p => p.id.to_string() == key || p.name == key)
    is Some(p) {
    return p.id
  }
  let named = placed.filter(p => setting.names.get(p.component) == Some(key))
  match named {
    [first, ..] if named.all(p => p.component == first.component) => first.id
    [_, ..] => raise Invalid("several components are called `\{key}`")
    [] => raise Invalid("no occurrence `\{key}`")
  }
}

///|
/// The point of a part, by `occurrence` (an id, a name, or the ids from the root; 0 for the root) and `point`, in the world (`traced_point`).
fn traced(
  model : @build.Model,
  asked : Map[String, Json],
) -> Traced raise @joints.JointError {
  let setting = model.joint_setting()
  let name_of = (id : UInt64) => {
    setting.parts.iter().find_first(p => p.id == id).map_or("root", p => p.name)
  }
  let (name, place) : (String, (@joints.Setting) -> @joints.Mat?) = match
    asked.get("occurrence") {
    None => raise Invalid("an occurrence must be an id or a name")
    Some(Array(ids)) => {
      if ids.length() > 64 {
        raise Invalid("an occurrence path has at most 64 ids")
      }
      let path = ids.map(id => {
        guard id is Number(n, ..) && n >= 0.0 && n == n.floor() else {
          raise @joints.JointError::Invalid(
            "an occurrence path lists occurrence ids",
          )
        }
        n.to_uint64()
      })
      if path is [] {
        ("root", _ => Some(@joints.Mat::identity()))
      } else {
        (name_of(path[path.length() - 1]), setting => setting.path_world(path))
      }
    }
    Some(one) => {
      let id = occurrence_of(setting, one)
      (name_of(id), setting => setting.worlds().get(id))
    }
  }
  guard asked.get("point")
    is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) &&
    @values.vec3(x, y, z) is at &&
    long(at) < 1.0e7 else {
    raise Invalid("`point` must be [x, y, z], a world point")
  }
  guard place(setting) is Some(world) else {
    raise Invalid("no such placement")
  }
  guard world.inverse() is Some(back) else {
    raise Invalid("the occurrence's placement is not invertible")
  }
  { name, place, own: back.point(at), }
}

///|
fn Traced::at(
  self : Traced,
  model : @build.Model,
) -> @values.Vec3 raise @joints.JointError {
  guard (self.place)(model.joint_setting()) is Some(world) else {
    raise Invalid("no such placement")
  }
  world.point(self.own)
}

///|
/// The joint values and a point's way along a study (`motion.plot`): `asked` has `study`, and may
/// have `joints` (ids or names; every one that isn't suppressed without), `occurrence` and
/// `point`, `samples` (3 to 1000) and `duration` in seconds.
pub fn plot(
  model : @build.Model,
  asked : Map[String, Json],
) -> Plot raise @joints.JointError {
  let assembly = model.joints()
  let studies = studies_of(assembly)
  let study = studies[find(studies, asked.get("study"))]
  let setting = model.joint_setting()
  study.check(model, setting, assembly)
  if study.steps == 0 {
    raise Invalid("the study has no steps")
  }
  let n = sample_count(asked, study.steps, 3, 1000)
  let duration = match asked.get("duration") {
    None | Some(Null) => None
    Some(Number(d, ..)) if d >= 1.0e-3 && d <= 1.0e9 => Some(d)
    _ => raise Invalid("`duration` must be seconds, 0.001 or more")
  }
  let placed = setting.placed_joints(assembly)
  let ids = match asked.get("joints") {
    None | Some(Null) => placed.joints.filter(j => !j.suppressed).map(j => j.id)
    Some(Array(list)) if list.length() <= 256 =>
      list.map(one => joint_of(assembly, Some(one)).id)
    _ => raise Invalid("`joints` must list at most 256 joints")
  }
  let series : Array[(@joints.Joint, Int32, Array[Double])] = []
  for id in ids {
    guard placed.joint(id) is Some(j) else { continue }
    for i in 0..<j.kind.count() {
      if !series.any(s => s.0.id == id && s.1 == i) {
        series.push((j, i, []))
      }
    }
  }
  if series.length() > 256 {
    raise Invalid("more than 256 joint values: list the `joints` to plot")
  }
  let point = if asked.contains("point") || asked.contains("occurrence") {
    Some(traced(model, asked))
  } else {
    None
  }
  let way = []
  let step = []
  let stopped = study.sampled(model, n, (copy, _, at) => {
    step.push(at)
    let now = copy.joint_setting().placed_joints(copy.joints()).joint_values()
    for s in series {
      s.2.push(
        match now.get(s.0.id) {
          Some(q) => q.get(s.1).unwrap_or(0.0)
          None => 0.0
        },
      )
    }
    if point is Some(point) {
      way.push(point.at(copy))
    }
  })
  let per_step = duration.map(d => d / study.steps.to_double())
  let h = study.steps.to_double() /
    (n - 1).to_double() *
    per_step.unwrap_or(1.0)
  {
    step,
    time: per_step.map(s => step.map(at => at * s)),
    joints: series.map(s => {
      let (j, index, value) = s
      let angle = j.kind.is_angle(index)
      if angle {
        for i, v in value {
          value[i] = v * (180.0 / @math.PI)
        }
        // Keyed values are as the study has them, and values beyond half a turn run on already.
        if !study.keys.any(k => k.joint == j.id && k.index == index) &&
          value.all(v => v.abs() <= 180.0 + 1.0e-9) {
          run_on(value)
        }
      }
      {
        joint: j.id,
        name: j.name,
        index,
        dof: j.kind.dofs()[index],
        angle,
        value,
        velocity: slopes(value, h),
        acceleration: second_slopes(value, h),
      }
    }),
    point: point.map(point => {
      let slope = (by : (Array[Double], Double) -> Array[Double]) => {
        let x = by(way.map(p => p.x), h)
        let y = by(way.map(p => p.y), h)
        let z = by(way.map(p => p.z), h)
        x.mapi((i, x) => @values.vec3(x, y[i], z[i]))
      }
      {
        occurrence: point.name,
        position: way,
        velocity: slope(slopes),
        acceleration: slope(second_slopes),
      }
    }),
    study,
    stopped,
  }
}

///|
/// Refuses a study whose expressions can't be worked out, unless it changes the model: that one
/// says so where it can't (`resolve_study`).
fn Study::check(
  self : Study,
  model : @build.Model,
  setting : @joints.Setting,
  assembly : @joints.Assembly,
) -> Unit raise @joints.JointError {
  if self.changes_model() {
    return
  }
  for key in self.keys {
    ignore(
      key.expressed(setting, self.name, assembly.joint(key.joint), e => raise e),
    )
  }
  if self.curve_errors(model, setting, assembly) is [why, ..] {
    raise @joints.JointError::Invalid(why)
  }
}

///|
/// How the bodies move along a study, for an animation of them as they are drawn now.
pub(all) struct Frames {
  study : Study
  step : Array[Double]
  /// The bodies that move, by their places in the model's list.
  bodies : Array[Int32]
  /// At each step, for each of `bodies`, what takes it there from where it is now.
  moves : Array[Array[@joints.Mat]]
  stopped : Stopped
}

///|
/// The moves of all bodies at once: `asked` has `study`, and may have `samples` (2 to 1000). A
/// study that changes the model has none, since its bodies change.
pub fn frames(
  model : @build.Model,
  asked : Map[String, Json],
) -> Frames raise @joints.JointError {
  let assembly = model.joints()
  let studies = studies_of(assembly)
  let study = studies[find(studies, asked.get("study"))]
  let setting = model.joint_setting()
  if study.changes_model() {
    raise Invalid(
      "`\{study.name}` switches configurations or changes parameters: play it step by step",
    )
  }
  study.check(model, setting, assembly)
  let n = sample_count(asked, study.steps, 2, 1000)
  let { step, bodies, moves, stopped, } = moving(model, each => {
    study.sampled(model, n, each)
  })
  { study, step, bodies, moves, stopped, }
}

///|
/// What `Frames` has besides the study.
priv struct Moving {
  step : Array[Double]
  bodies : Array[Int32]
  moves : Array[Array[@joints.Mat]]
  stopped : Stopped
}

///|
/// The moves of all bodies: `play` shows the copy at every sample, with its number and its step.
fn moving(
  model : @build.Model,
  play : ((@build.Model, Int32, Double) -> Unit raise @joints.JointError) -> Stopped raise @joints.JointError,
) -> Moving raise @joints.JointError {
  let setting = model.joint_setting()
  let at = (setting : @joints.Setting, path : Array[UInt64]) => {
    match path {
      [] => @joints.Mat::identity()
      _ => setting.path_world(path).unwrap_or(@joints.Mat::identity())
    }
  }
  let paths = model.bodies().map(b => b.path)
  let back = paths.map(path => at(setting, path).inverse())
  let step = []
  let all = []
  let stopped = play((copy, _, now) => {
    let setting = copy.joint_setting()
    step.push(now)
    all.push(
      paths.mapi((i, path) => {
        match back[i] {
          Some(back) => at(setting, path).times(back)
          None => @joints.Mat::identity()
        }
      }),
    )
  })
  let still = @joints.Mat::identity()
  let bodies = []
  for i in 0..<paths.length() {
    if all.any(moves => @joints.placement_moved(still, moves[i])) {
      bodies.push(i)
    }
  }
  { step, moves: all.map(moves => bodies.map(i => moves[i])), bodies, stopped, }
}

///|
/// Where every placement is at a sample, by its name.
pub(all) struct Sample {
  step : Double
  stopped_by_loop : (String, Double)?
  stopped_by_contact : (String, String, Double)?
  places : Array[(String, @joints.Mat)]
}

///|
/// A study's placements sample by sample (`motion.export`): `asked` has `study` and may have
/// `samples` (2 to 10000). With the joints that can move nothing.
pub fn placements(
  model : @build.Model,
  asked : Map[String, Json],
) -> (Study, Array[Sample], Array[(UInt64, String)]) raise @joints.JointError {
  let assembly = model.joints()
  let studies = studies_of(assembly)
  let study = studies[find(studies, asked.get("study"))]
  study.check(model, model.joint_setting(), assembly)
  let n = match asked.get("samples") {
    None => (study.steps + 1).min(10000)
    Some(Number(n, ..)) if n >= 2.0 && n <= 10000.0 => n.to_int()
    _ => raise Invalid("`samples` must be 2…10000")
  }
  let sampler = Sampler::new(model, study)
  let mut unmoved = []
  let out = []
  for k in 0..<n {
    let step = study.sample_step(k, n)
    sampler.settle(step)
    let played = study.drive(sampler.model, step, sample=true)
    if k == 0 {
      unmoved = played.unmoved
    }
    guard sampler.model.joint_setting().positions() is Some(places) else {
      raise NotCovered(
        "This port can't export a study of a design that places a subassembly several times yet",
      )
    }
    out.push({
      step,
      stopped_by_loop: played.stopped_by_loop,
      stopped_by_contact: played.stopped_by_contact,
      places,
    })
  }
  (study, out, unmoved)
}

///|
/// The placements as the rows of a table (`motion.export` to a .csv file).
pub fn csv(samples : Array[Sample]) -> String {
  let out = StringBuilder()
  out.write_view("step,occurrence,x,y,z,xx,xy,xz,yx,yy,yz,zx,zy,zz\n")
  for s in samples {
    for p in s.places {
      let m = p.1.columns()
      let number = (v : Double) => {
        if v == 0.0 && 1.0 / v < 0.0 {
          "-0"
        } else {
          v.to_string()
        }
      }
      let step = s.step.to_string()
      out.write_view(if step.contains(".") { step } else { "\{step}.0" })
      out.write_view(",\{field(p.0)}")
      for row in [3, 0, 1, 2] {
        for i in 0..<3 {
          out.write_view(",\{number(m[row][i])}")
        }
      }
      out.write_view("\n")
    }
  }
  out.to_string()
}

///|
/// A text as one field, never read as a formula (`csv::field`).
fn field(text : String) -> String {
  let quoted = @bom.csv_quoted(text)
  if text.iter().any(c => c is (',' | ';' | '"' | '\t' | '\r' | '\n')) {
    quoted
  } else {
    quoted[1:quoted.length() - 1].to_owned()
  }
}

///|
/// A point's way as a study plays, or as one value of a joint goes from one number to another
/// (`motion.trace`): `asked` has `occurrence` and `point`, and `study`, or `joint`, `from`, `to`
/// and maybe `index`; and may have `samples` (2 to 1000).
pub struct Trace {
  occurrence : String
  points : Array[@values.Vec3]
  stopped : Stopped
}

///|
/// The joint value a trace drives.
priv struct Line {
  joint : UInt64
  index : Int32
  count : Int32
  from : Double
  to : Double
}

///|
/// Drives the joint along on a copy, as `Study::sampled` plays a study; the step is the number.
fn Line::sampled(
  self : Line,
  model : @build.Model,
  n : Int32,
  each : (@build.Model, Int32, Double) -> Unit raise @joints.JointError,
  on~ : Bool = false,
) -> Stopped raise @joints.JointError {
  let design = model.design.copy() catch { e => raise in_joint_words(e) }
  let copy = @build.Model::of(design) catch { e => raise in_joint_words(e) }
  let mut stopped : Stopped = {
    at: None,
    by_loop: None,
    by_contact: None,
    unmoved: [],
  }
  for k in 0..<n {
    let moved = drive_to(
      copy,
      (_, assembly) => {
        let values = assembly.joint(self.joint).map_or([], j => j.values.copy())
        while values.length() < self.count {
          values.push(0.0)
        }
        values[self.index] = self.from +
          (self.to - self.from) * k.to_double() / (n - 1).to_double()
        [(self.joint, values)]
      },
      [(self.joint, self.index)],
      sample=true,
    )
    if k == 0 {
      stopped = { ..stopped, unmoved: moved.unmoved, }
    }
    each(copy, k, k.to_double())
    let { stopped_by_loop: by_loop, stopped_by_contact: by_contact, .. } = moved.run
    if stopped.at is None && (by_loop is Some(_) || by_contact is Some(_)) {
      stopped = { ..stopped, at: Some(k), by_loop, by_contact, }
      if !on {
        break
      }
    }
  }
  stopped
}

///|
/// Go along a motion without changing the design: `asked` has `study`, or a `joint` with `from` and
/// `to` (and `index`), and may have `samples` (2 to 500). `each` is given the design as it is at each
/// sample, each driven from the one before; it ends where the motion can't go on.
pub fn along(
  model : @build.Model,
  asked : Map[String, Json],
  each : (@build.Model) -> Unit raise @joints.JointError,
) -> Stopped raise @joints.JointError {
  let assembly = model.joints()
  match (asked.get("study"), asked.get("joint")) {
    (Some(_), Some(_)) => raise Invalid("give `study` or `joint`, not both")
    (None, None) =>
      raise Invalid("give a `study`, or a `joint` with `from` and `to`")
    (Some(which), None) => {
      let studies = studies_of(assembly)
      let study = studies[find(studies, Some(which))]
      study.check(model, model.joint_setting(), assembly)
      let n = sample_count(asked, study.steps, 2, 500)
      study.sampled(model, n, (copy, _, _) => each(copy))
    }
    (None, Some(which)) => {
      let line = line_of(model, assembly, which, asked)
      let n = sample_count(asked, 99, 2, 500)
      line.sampled(model, n, (copy, _, _) => each(copy))
    }
  }
}

///|
pub fn trace(
  model : @build.Model,
  asked : Map[String, Json],
) -> Trace raise @joints.JointError {
  let point = traced(model, asked)
  let points = []
  let stopped = along(model, asked, copy => points.push(point.at(copy)))
  // A point that moves was moved by some joint: nothing is said of the others.
  let moves = points is [first, ..] &&
    points.any(p => long(p - first) >= 1.0e-6)
  {
    occurrence: point.name,
    points,
    stopped: if moves {
      { ..stopped, unmoved: [], }
    } else {
      stopped
    },
  }
}

///|
/// Which joint value goes from where to where.
fn line_of(
  model : @build.Model,
  assembly : @joints.Assembly,
  which : Json,
  asked : Map[String, Json],
) -> Line raise @joints.JointError {
  let j = joint_of(assembly, Some(which))
  let count = j.kind.count()
  if count == 0 {
    raise Invalid("a rigid joint does not move")
  }
  let index : Int32 = match asked.get("index") {
    None => 0
    Some(Number(i, ..)) if i >= 0.0 && i < count.to_double() && i == i.floor() =>
      i.to_int()
    _ =>
      raise Invalid("`index` must be below \{count}, the joint's value count")
  }
  let setting = model.joint_setting()
  let end = name => {
    guard asked.get(name) is Some(value) else {
      raise @joints.JointError::Invalid(
        "give `from` and `to`: the joint's values the motion runs between (no `\{name}`)",
      )
    }
    typed_value(setting, value, j.kind.is_angle(index)).0
  }
  { joint: j.id, index, count, from: end("from"), to: end("to"), }
}

// Ported from crates/doc/src/drawing/hole_callout.rs: what a drawing says of a hole. The hole is
// read from its faces, just after its feature and in the design as it is now; its sizes are the
// feature's, and are given only where the faces have them too.

///|
/// What the callout of a hole comes to.
#derive(Eq, Debug)
pub(all) enum HoleCalled {
  Called(HoleCallout)
  Suppressed
  /// The hole isn't there, or isn't as its feature says any more.
  Failed(String)
  /// The feature or its sketch point is gone.
  Lost(String)
}

///|
/// A hole for its callout: lengths in millimetres, angles in radians.
#derive(Eq, Debug)
pub(all) struct HoleCallout {
  /// The feature's holes, and the copies patterns and mirrors made that read as this one.
  count : Int32
  /// The copies that read otherwise.
  unlike : Int32
  /// What was drilled: for a tapped hole its tap drill.
  diameter : Double
  thread : String?
  thread_class : String?
  left_hand : Bool
  /// From the face the hole starts on; None where the thread runs the hole's length.
  thread_depth : Double?
  /// None through.
  depth : Double?
  form : HoleForm
  /// What to look at before going by it.
  to_check : Array[String]
}

///|
/// How a hole begins.
#derive(Eq, Debug)
pub(all) enum HoleForm {
  Straight
  Counterbored(diameter~ : Double, depth~ : Double)
  Countersunk(diameter~ : Double, angle~ : Double)
}

///|
const MAX_CALLED_HOLES : Int32 = 10000

///|
/// The words for a hole whose faces have other sizes than its feature.
const HOLE_CHANGED : String = "a later feature changed the hole: its diameter or depth no longer is the feature's"

///|
const COPIES_UNREAD : String = "the copies a pattern or mirror makes of the hole could not be read"

///|
/// The values of a feature's inputs.
priv struct HoleInputs {
  fields : Map[String, Json]
  values : Map[String, @expr.Value]
  /// The design's unit of length, in millimetres.
  unit : Double
}

///|
fn HoleInputs::of(
  design : @design.Design,
  fields : Map[String, Json],
) -> HoleInputs raise DrawingError {
  let failed = (e : @design.DesignError) => Invalid("\{e}")
  let values = Map([])
  for p in (design.parameters() catch { e => raise failed(e) }) {
    guard p.value is Some(value) else { continue }
    match (p.unit, @expr.unit_info(p.unit)) {
      ("", _) => values[p.name] = @expr.Value::num(value)
      (_, Some((Length, _))) => values[p.name] = @expr.Value::length(value)
      (_, Some((Angle, _))) =>
        values[p.name] = @expr.Value::angle(value * PI / 180.0)
      _ => ()
    }
  }
  let unit = @expr.length_unit_or_mm(
    design.units() catch {
      e => raise failed(e)
    },
  )
  let unit = match @expr.unit_info(unit) {
    Some((_, mm)) => mm
    None => 1.0
  }
  { fields, values, unit, }
}

///|
/// The input `name` of `from` as a positive size below `most`; None when it has none.
fn HoleInputs::size(
  self : HoleInputs,
  from : Map[String, Json],
  name : String,
  kind : @expr.Kind,
  most : Double,
) -> Double? raise DrawingError {
  let value = match from.get(name) {
    None | Some(Null) => return None
    Some(Number(x, ..)) => x
    Some(String(e)) => {
      let defaults = if kind is Length &&
        self.unit != 1.0 &&
        !@expr.is_literal(e) {
        { ..@expr.Defaults::default(), len: self.unit, }
      } else {
        @expr.Defaults::default()
      }
      @expr.eval_with(
        e,
        name => {
          match self.values.get(name) {
            Some(v) => v
            None => raise @expr.ExprError("unknown parameter `\{name}`")
          }
        },
        defaults~,
      ).to_kind(kind, defaults~) catch {
        why => raise Invalid(why.message())
      }
    }
    _ => raise Invalid("damaged design: `\{name}` is not an expression")
  }
  require(
    finite(value) && value > 0.0 && value < most,
    "the hole's \{name} is out of range",
  )
  Some(value)
}

///|
/// Which of a feature's holes is asked for: what its faces' names have for it, and how many the
/// feature drills.
fn asked_hole(
  model : @build.Model,
  feature : UInt64,
  points : Json?,
  point : String?,
) -> Result[(String, Int32), String] raise DrawingError {
  let points = match points {
    Some(Object(points)) => points
    _ => {
      require(
        point is None,
        "feature \{feature} is placed by position: it takes no `point`",
      )
      return Ok(("", 1))
    }
  }
  let ids = []
  if points.get("ids") is Some(Array(items)) {
    for item in items {
      if item is String(id) {
        ids.push(id)
      }
    }
  }
  require(
    ids.length() <= MAX_CALLED_HOLES,
    "a hole needs 1…\{MAX_CALLED_HOLES} points",
  )
  let single = points.get("single") is Some(True)
  let id = match point {
    Some(id) => id
    None => {
      require(
        single,
        "feature \{feature} drills at \{ids.length()} sketch points: name one with `point`",
      )
      require(!ids.is_empty(), "a Single hole needs its sketch point")
      ids[0]
    }
  }
  guard ids.search(id) is Some(place) else {
    return Err("feature \{feature} drills no hole at point `\{id}`")
  }
  let sketch = match points.get("sketch") {
    Some(Number(x, ..)) => x.to_uint64()
    _ => 0
  }
  let now = model.sketch_now(sketch)
  let at = (id : String) => {
    match now {
      Some(now) => now.resolve_point(id)
      None => None
    }
  }
  guard at(id) is Some(target) else {
    return Err("point `\{id}` is gone from sketch \{sketch}")
  }
  if single {
    if place != 0 {
      return Err("feature \{feature} drills only at point `\{ids[0]}`")
    }
    return Ok(("", 1))
  }
  let drilled = Set([])
  for id in ids {
    if at(id) is Some(i) {
      drilled.insert(i)
    }
  }
  if points.get("legacy_face_roles") is Some(True) {
    if drilled.length() > 1 {
      raise NotYet(
        "the callout of a hole of an older design, where the holes of one feature aren't told apart",
      )
    }
    return Ok(("", 1))
  }
  // Its faces are named after the point's own id where that is listed.
  guard now is Some(now) else { return Err("sketch \{sketch} is gone") }
  let own = now.points[target].id
  let name = if ids.contains(own) {
    own
  } else {
    ids[ids.search_by(id => at(id) == Some(target)).unwrap_or(place)]
  }
  Ok(("point:\{name}:", drilled.length()))
}

///|
const HOLE_SHUT : String = "a later feature closed the hole or put material inside it or in its line"

///|
/// The callout of a hole of the Hole feature `feature`: the one at the sketch point `point` where
/// it drills at several. What can't be told for certain is refused.
pub fn hole_callout(
  model : @build.Model,
  feature : UInt64,
  point? : String,
) -> HoleCalled raise DrawingError {
  if point is Some(p) {
    require(
      !p.is_empty() &&
      p.length() <= 256 &&
      p.iter().all(c => c >= ' ' && c != '\u{7f}'),
      "a sketch point id is 1 to 256 bytes, without control characters",
    )
  }
  let steps = model.features()
  guard steps.iter().find_first(s => s.id == feature) is Some(step) else {
    return Lost("feature \{feature} is gone")
  }
  if step.kind != "hole" {
    raise Invalid(
      "not supported yet: hole callouts of \{step.kind} features (only Hole features have them)",
    )
  }
  let fields = model.design.feature_fields(feature) catch {
    e => raise Invalid("\{e}")
  }
  let (role, count) = match
    asked_hole(model, feature, fields.get("points"), point) {
    Ok(asked) => asked
    Err(why) => return Lost(why)
  }
  match step.outcome {
    Suppressed => return Suppressed
    Failed(why) => return Failed(why)
    NotCovered(why) => raise NotYet(why)
    _ => ()
  }
  if step.index >= model.marker() {
    return Failed("not evaluated: it is after the end of the timeline")
  }
  let bodies = model.own_bodies().to_owned()
  for body in [..step.after, ..bodies] {
    if body.not_final is [why, ..] {
      raise NotYet(
        "a callout while the body \"\{body.name}\" isn't whole (\{why})",
      )
    }
  }
  let inputs = HoleInputs::of(model.design, fields)
  let of_it = (seen : SeenHoles) => {
    if seen.unread.any(h => h.0 == role && h.1 == "") {
      raise NotYet(HOLE_UNREAD)
    }
    seen.holes.filter(h => h.point == role && h.copy == "")
  }
  let made = seen_holes(step.after, feature)
  let mine = of_it(made)
  if mine.is_empty() {
    if made.holes.is_empty() &&
      step.notes.any(n => n.contains("removes no material")) {
      return Failed("the hole cuts no material")
    }
    raise NotYet(
      "the callout of a hole that left no face named after it, as in sheet metal",
    )
  }
  let ends : Map[String, DrillEnd] = Map([])
  if inputs.drilled_depth() is Some(depth) &&
    model.hole_starts(feature) is Some((starts, dir)) &&
    dir.normalized() is Some(dir) {
    for s in starts {
      if made.holes.iter().find_first(h => h.point == s.1 && h.copy == "")
        is Some(h) {
        ends[s.1] = { end: s.0 + dir.scale(depth), down: dir, frame: h.frame, }
      }
    }
  }
  let seen = seen_holes(bodies, feature, ends~)
  // One that ran out of its body when it was made and stops now.
  if mine.iter().all(h => h.reach is Through) &&
    seen.unread.any(h => h.0 == role && h.1 == "" && h.2 == HOLE_STOPS) {
    return Failed(HOLE_SHUT)
  }
  let now = of_it(seen)
  if now.is_empty() {
    return Failed("a later feature removed the hole")
  }
  let hole : CalledHole = {
    model,
    step,
    inputs,
    bodies,
    mine,
    now,
    later: Set(
      now
      .iter()
      .flat_map(h => bodies[h.body].changed.iter())
      .filter(k => k > step.index)
      .collect(),
    ),
  }
  if hole.body_copied(steps) {
    return Failed(
      "not supported yet: the copies a pattern or mirror makes of a hole's body are not counted",
    )
  }
  let called = match hole.sizes(role) {
    Ok(called) => called
    Err(why) => return Failed(why)
  }
  if called.thread is Some(_) &&
    (
      made.holes.length() < count ||
      !made.unread.is_empty() ||
      !made.holes.all(h => {
        h.walls.any(w => same_length(w.radius, called.diameter / 2.0))
      })
    ) {
    // The original measures the thread's fit on the wall it finds, a wider one there.
    raise NotYet(
      "the callout of threads where a hole of the feature has no wall of its own",
    )
  }
  let rim = match called.form {
    Straight => called.diameter / 2.0
    Counterbored(diameter=wide, ..) | Countersunk(diameter=wide, ..) =>
      fmax(wide, called.diameter) / 2.0
  }
  let face = hole.start_face(role, rim)
  if face is Gone(why) {
    return Failed(why)
  }
  let filled = hole.filled(steps, role)
  if filled is Shut {
    return Failed(HOLE_SHUT)
  }
  let copying = seen.holes.any(h => h.copy != "") ||
    seen.unread.any(h => h.1 != "")
  let (alike, unlike) = if copying {
    if seen.unread is [(_, _, why), ..] {
      if why == HOLE_STOPS || why == BESIDE_ROUND {
        raise NotYet(why)
      }
      return Failed("\{COPIES_UNREAD}: \{why}")
    }
    copies_of(now[0], seen.holes) catch {
      Invalid(why) => return Failed("\{COPIES_UNREAD}: \{why}")
      e => raise e
    }
  } else {
    (0, 0)
  }
  if face is KeptInPart {
    // The original looks at one place of it, which can be on either part.
    raise NotYet(
      "the callout of a hole where a later feature cut or covered part of the face it starts on",
    )
  }
  let to_check = []
  let whole = (seen : SeenHoles) => {
    let points = Set([])
    for h in seen.holes {
      if h.copy == "" {
        points.insert(h.point)
      }
    }
    for h in seen.unread {
      if h.1 == "" {
        points.insert(h.0)
      }
    }
    points.length()
  }
  let (then, still) = (whole(made), whole(seen))
  if then < count {
    to_check.push(
      "\{count - then} of the \{count} holes counted cut no material",
    )
  }
  if still < then {
    to_check.push(
      "\{then - still} of the \{count} holes counted are gone from the design",
    )
  }
  let others = Set([])
  for h in seen.unread {
    if h.1 == "" {
      others.insert(h.0)
    }
  }
  for h in seen.holes {
    if h.copy == "" && h.point != role && !h.reads_as(now[0]) {
      others.insert(h.point)
    }
  }
  if !others.is_empty() {
    to_check.push(
      "\{others.length()} of the \{count} holes counted read otherwise than this one",
    )
  }
  if unlike > 0 {
    to_check.push(
      "\{unlike} copies of the hole read otherwise and are not counted",
    )
  }
  if filled is ShutPastDepth {
    to_check.push(
      "a later feature closes the hole just past its drilled depth: it is written as through, as SolidCraft writes it",
    )
  }
  if copying && now[0].reach is Blind(_, _) && now[0].through_wall {
    // There its own reading hangs on rounding: the wall and the hole's axis are parallel.
    to_check.push(
      "SolidCraft may refuse this callout: the hole breaks through a round wall beside it",
    )
  }
  Called({ ..called, count: count + alike, unlike, to_check, })
}

///|
/// A hole as it was made and as it is.
priv struct CalledHole {
  model : @build.Model
  step : @build.FeatureResult
  inputs : HoleInputs
  bodies : Array[@build.Body]
  mine : Array[SeenHole]
  now : Array[SeenHole]
  /// The later steps that changed its bodies.
  later : Set[Int32]
}

///|
/// Whether a later pattern or mirror copies a body the hole is in.
fn CalledHole::body_copied(
  self : CalledHole,
  steps : ArrayView[@build.FeatureResult],
) -> Bool raise DrawingError {
  let root = Set([])
  for h in self.mine {
    root.insert(self.step.after[h.body].name)
  }
  for h in self.now {
    root.insert(self.bodies[h.body].name)
  }
  for s in steps {
    if s.index <= self.step.index ||
      !(s.kind is ("pattern" | "mirror")) ||
      !(s.outcome is Made) {
      continue
    }
    let fields = self.fields_of(s.id)
    if fields.get("bodies") is Some(Array(names)) &&
      names.any(n => n is String(n) && root.contains(n)) {
      return true
    }
  }
  false
}

///|
fn CalledHole::fields_of(
  self : CalledHole,
  id : UInt64,
) -> Map[String, Json] raise DrawingError {
  self.model.design.feature_fields(id) catch {
    e => raise Invalid("\{e}")
  }
}

// Driving a joint from what a person gives, and what is said of it. Ported from `solve_drive`
// of `crates/engine/src/cmd/joints.rs`.

///|
/// Which values a drive sets, in degrees or mm or as expressions.
pub(all) enum Drive {
  /// The first ones; the others stay.
  Values(Array[String])
  /// One of them, from where motion links and limits have the others.
  Index(Int32, String)
}

///|
/// A driven value that ended up other than asked for.
#derive(Eq, Debug)
pub(all) struct HeldValue {
  name : String
  requested : Double
  value : Double
  why : String
}

///|
/// What a drive did.
pub(all) struct Moved {
  placed : Placed
  joint : UInt64
  moved : Bool
  stopped_by_loop : (String, Double)?
  /// The two parts of a contact set that met, and how far of the way that is.
  stopped_by_contact : (String, String, Double)?
  held : Array[HeldValue]
  /// Why nothing moved, or not all the way.
  reason : String?
  warnings : Array[String]
}

///|
/// A value as it is shown: degrees or mm.
pub fn Joint::shown_value(self : Joint, i : Int32, v : Double) -> Double {
  @expr.round_reported(if self.kind.is_angle(i) { degrees(v) } else { v })
}

///|
/// How `asked` is beyond value `i`'s limits, in words (`limit_warnings::beyond`).
fn Joint::beyond(self : Joint, i : Int32, asked : Double) -> String? {
  self.past_limit(i, asked).map(past => past.0)
}

///|
/// The same, and by how much, in mm or radians.
pub fn Joint::past_limit(
  self : Joint,
  i : Int32,
  asked : Double,
) -> (String, Double)? {
  if !@values.is_finite(asked) {
    return None
  }
  guard self.limit(i) is Some((lo, hi)) else { return None }
  let tolerance = 1.0e-9 * fmax(asked.abs(), 1.0)
  let (end, limit, way) = if asked > hi + tolerance {
    ("max", hi, "above")
  } else if asked < lo - tolerance {
    ("min", lo, "below")
  } else {
    return None
  }
  let turns = self.kind.is_angle(i)
  let unit = if turns { "deg" } else { "mm" }
  let say = (v : Double) => {
    let v = if turns { degrees(v) } else { v }
    shown(round_away(v * 1.0e6) / 1.0e6)
  }
  Some(
    (
      "\{say(asked)} \{unit}, \{way} its \{end} limit of \{say(limit)} \{unit}",
      (asked - limit).abs(),
    ),
  )
}

///|
/// Motion links that ask more of a joint than its limits let it (`links_at_limits`).
fn Assembly::links_at_limits(self : Assembly) -> Array[String] {
  let vals = self.joint_values()
  let out = []
  for l in self.links {
    guard self.joint(l.a) is Some(a) &&
      self.joint(l.b) is Some(b) &&
      value_at(vals, (l.a, l.ia)) is Some(x) &&
      b.beyond(l.ib, l.follow(x)) is Some(past) else {
      continue
    }
    out.push(
      "joint `\{b.name}`: its motion link from `\{a.name}` asks for \{past}; the value is held at the limit while `\{a.name}` goes on (joint.limits changes it)",
    )
  }
  out
}

///|
/// What sets value `i` of `j` through a motion link, in words (`link_sets`).
fn Assembly::link_sets(self : Assembly, j : Joint, i : Int32) -> String? {
  guard self.links.iter().find_first(l => l.b == j.id && l.ib == i) is Some(l) else {
    return None
  }
  let name = j.kind.dofs().get(i).unwrap_or("value")
  let from = self.joint(l.a)
  let coordinate = match from {
    Some(o) => o.kind.dofs().get(l.ia).unwrap_or("value")
    None => "value"
  }
  let whose = if l.a == j.id {
    "its"
  } else {
    match from {
      Some(o) => "\{o.name}'s"
      None => "another joint's"
    }
  }
  Some(
    "\{name} follows \{whose} \{coordinate} through a motion link\{l.words()}",
  )
}

///|
/// Drives a joint as far as limits and loops allow (`joint.drive`).
pub fn Setting::drive_to(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  to : Drive,
) -> Moved raise JointError {
  let j = assembly.find_joint(id)
  if self.inactive
    .iter()
    .any(o => {
      j.a.occurrence == o ||
      j.b.occurrence == o ||
      j.a.inside.contains(o) ||
      j.b.inside.contains(o)
    }) {
    raise Invalid(
      "the joint refers to an occurrence that is not placed now (a suppressed or rolled-back pattern's copy, or one the active configuration suppresses)",
    )
  }
  let n = j.kind.count()
  if n == 0 {
    raise Invalid(
      "a rigid joint does not move: joint.edit can make it revolute (turns), slider (slides) or cylindrical (both)",
    )
  }
  let (asked, driven) = match to {
    Index(i, e) => {
      if i < 0 || i >= n {
        raise Invalid("index is outside this joint's coordinates")
      }
      let q = assembly.joint_values().get(id).unwrap_or(j.stored()).copy()
      q[i] = self.entry(e, j.kind.is_angle(i))
      (q, [i])
    }
    Values(given) => {
      if given.is_empty() {
        raise Invalid("give `value` or `values`")
      }
      let q = self.given_values(j.kind, given)
      for i in given.length()..<n {
        q[i] = j.values.get(i).unwrap_or(0.0)
      }
      (q, Array::makei(given.length(), i => i))
    }
  }
  // A suppressed joint in no motion link places nothing: its value stays too.
  let hold = j.suppressed &&
    !assembly.links.iter().any(l => l.a == id || l.b == id)
  let run = if hold {
    {
      placed: {
        written: { transforms: [], poses: None, assembly, },
        solution: self.solve(assembly, count=false),
      },
      stopped_by_loop: None,
      stopped_by_contact: None,
      early: 0.0,
    }
  } else {
    self.drive(assembly, id, j.clamped(asked), driven)
  }
  let after = run.placed.written.assembly
  let moved = !hold && self.moves(run.placed.written)
  let out = {
    placed: run.placed,
    joint: id,
    moved,
    stopped_by_loop: run.stopped_by_loop,
    stopped_by_contact: run.stopped_by_contact,
    held: [],
    reason: None,
    warnings: [],
  }
  // Said of the design as the drive left it, not of its last solve on the way.
  let solution = if run.stopped_by_loop is Some(_) {
    self.moved(run.placed.written).solve(after, count=false)
  } else {
    run.placed.solution
  }
  let mut reason = None
  if self.cannot_move(after, solution, id) is Some((why, loose)) {
    if loose {
      return { ..out, reason: Some(why), }
    }
    reason = Some(why)
  }
  let now = after.find_joint(id)
  let warnings = []
  for i in driven {
    if now.beyond(i, asked[i]) is Some(past) {
      warnings.push(
        "joint `\{j.name}`: the requested \{j.kind.dofs()[i]} is \{past}; the value is held at the limit (joint.limits changes it)",
      )
    }
  }
  warnings.append(after.links_at_limits())
  if run.early > 0.0 {
    warnings.push(earlier(run.early))
  }
  let held = []
  if !hold {
    let got = after.joint_values().get(id).unwrap_or(now.values)
    for i in driven {
      let (want, got) = (asked[i], got[i])
      if (want - got).abs() <= 1.0e-9 * fmax(fmax(want.abs(), got.abs()), 1.0) {
        continue
      }
      let name = j.kind.dofs()[i]
      let why = match (after.link_sets(now, i), now.limit(i)) {
        (Some(why), _) => why
        (None, Some((lo, hi))) if want < lo || want > hi => {
          let unit = if j.kind.is_angle(i) { "deg" } else { "mm" }
          "\{name} is held to its limits, \{shown(j.shown_value(i, lo))} to \{shown(j.shown_value(i, hi))} \{unit}"
        }
        _ =>
          if run.stopped_by_contact is Some(_) {
            "\{name} stopped at contact"
          } else if run.stopped_by_loop is Some(_) {
            "\{name} stopped where a closed loop can no longer close"
          } else {
            continue
          }
      }
      held.push({
        name,
        requested: j.shown_value(i, want),
        value: j.shown_value(i, got),
        why,
      })
    }
  }
  if held.get(0) is Some(first) && !moved && reason is None {
    reason = Some(first.why)
  }
  { ..out, held, reason, warnings, }
}

///|
/// What to say where SolidCraft may stop `off` mm earlier.
fn earlier(off : Double) -> String {
  let hundredths = (off * 100.0).ceil().to_int()
  let tail = hundredths % 100
  "the parts stop where they touch; SolidCraft stops round parts up to \{hundredths / 100}.\{tail / 10}\{tail % 10} mm earlier"
}

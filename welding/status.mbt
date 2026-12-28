// Where the design's welds stand with their parts (`weld.status`). Ported from
// `crates/engine/src/cmd/weld.rs` and `crates/doc/src/weld_follow.rs`.

///|
/// A weld as it stands: its beads where it is built, and what the builder tells of them.
pub(all) struct Stand {
  id : UInt64
  number : UInt32
  status : Status
  notices : Array[@beads.Notice]
  beads : Array[@brep.Brep]
}

///|
/// A step of the design as a weld's status needs it.
priv struct Step {
  id : UInt64
  name : String
  kind : String
  bodies : Array[String]
  fields : Map[String, Json]
  /// Why it is left out of the model.
  out : String?
}

///|
fn steps_in(root : Map[String, Json]) -> Array[Step] {
  let marker = root.get("marker").bind(whole)
  let out = []
  guard root.get("features") is Some(Array(features)) else { return out }
  let text = (of : Json?) => if of is Some(String(t)) { t } else { "" }
  for i, f in features {
    guard f is Object(fields) && fields.get("id").bind(whole) is Some(id) else {
      continue
    }
    let bodies = match fields.get("body_names") {
      Some(Array(names)) => names.map(n => text(Some(n)))
      _ => []
    }
    out.push({
      id,
      name: text(fields.get("name")),
      kind: text(fields.get("type")),
      bodies,
      fields,
      out: if fields.get("suppressed") is Some(True) {
        Some("suppressed")
      } else if marker is Some(m) && i.to_uint64() >= m {
        Some("rolled back")
      } else {
        None
      },
    })
  }
  out
}

///|
/// Why a weld is hidden: a part it is on is unfolded flat.
fn hidden_in_flat(settings : @weld.Settings, steps : Array[Step]) -> String? {
  let flat : Map[String, String] = Map([])
  for step in steps {
    if step.kind == "sheet_unfold" &&
      step.out is None &&
      step.fields.get("body") is Some(String(body)) {
      if step.fields.get("refold") is Some(True) {
        flat.remove(body)
      } else {
        flat[body] = step.name
      }
    }
  }
  let groups = settings.picks.keys().to_array()
  groups.sort()
  for group in groups {
    for pick in settings.picks[group] {
      if pick.body is Some(part) && flat.get(part) is Some(by) {
        return Some(
          "part `\{part}` is unfolded flat by `\{by}`: the weld is hidden until it is refolded",
        )
      }
    }
  }
  None
}

///|
/// The features a face's or an edge's name says it comes from.
fn features_in(name : String) -> Array[UInt64] {
  let out = []
  let chars = name.to_array()
  for i, c in chars {
    if c != 'F' || (i > 0 && chars[i - 1] is ('a'..<='z' | 'A'..<='Z')) {
      continue
    }
    let mut id = 0UL
    let mut k = i + 1
    while k < chars.length() && chars[k] is ('0'..<='9') && k - i < 18 {
      id = id * 10 + (chars[k].to_int() - 48).to_uint64()
      k += 1
    }
    if k > i + 1 && chars.get(k) == Some(':') {
      out.push(id)
    }
  }
  out
}

///|
/// Why a pick that is lost is left out with a feature that is.
fn World::left_out_by(
  self : World,
  pick : @weld.Pick,
  steps : Array[Step],
) -> String? {
  if pick.body is Some(part) && self.find(part) is None {
    for step in steps {
      if step.out is Some(why) && step.bodies.contains(part) {
        return Some("part `\{part}` is made by `\{step.name}`, which is \{why}")
      }
    }
  }
  guard pick.name is Some(name) else { return None }
  let what = if pick.edge is Some(_) { "edge" } else { "face" }
  for id in features_in(name) {
    if steps.iter().find_first(s => s.id == id) is Some(step) &&
      step.out is Some(why) {
      return Some(
        "\{what} `\{name}` is made by `\{step.name}`, which is \{why}",
      )
    }
  }
  None
}

///|
/// The welds whose beads are bodies of the design now.
fn World::converted(
  self : World,
  root : Map[String, Json],
  steps : Array[Step],
) -> Array[UInt64] {
  let out = []
  guard root.get("weld_bodies") is Some(Array(items)) else { return out }
  for item in items {
    guard item is Object({ "weld": weld, "feature": feature, .. }) &&
      whole(weld) is Some(weld) &&
      whole(feature) is Some(feature) &&
      steps.search_by(s => s.id == feature) is Some(at) &&
      steps[at].out is None else {
      continue
    }
    if self.shown.any(b => b.features.get(0) == Some(at)) {
      out.push(weld)
    }
  }
  out
}

///|
fn World::stand(
  self : World,
  settings : @weld.Settings,
  steps : Array[Step],
) -> (Status, @beads.Built?, @weld.Settings) {
  if settings.path is Some(_) {
    return (
      Unknown("This port can't do that yet: a weld along a sketch"),
      None,
      settings,
    )
  }
  if hidden_in_flat(settings, steps) is Some(why) {
    return (Suppressed(why), None, settings)
  }
  try {
    let (now, lost) = self.follow(settings)
    let built = @beads.build(now, self.parts)
    if lost is [why, ..] {
      built.notices.push(JointsLost(count=lost.length(), why~))
      return (Built, Some(built), settings)
    }
    (Built, Some(built), self.name_new_picks(now))
  } catch {
    Stands(Lost(why), pick) =>
      match self.left_out_by(pick, steps) {
        Some(by) => (Suppressed(by), None, settings)
        None => (Lost(why), None, settings)
      }
    Stands(status, _) => (status, None, settings)
    @beads.Refusal::Refused(why) => (Failed(why), None, settings)
    @beads.Refusal::TooLarge(key~, fits~, ..) as e =>
      (NoLongerFits(why=e.message(), size=key, fits~), None, settings)
    @beads.Refusal::NotCovered(why) =>
      (Unknown("This port can't do that yet: \{why}"), None, settings)
    e => (Unknown(@timeline.said(e)), None, settings)
  }
}

///|
/// Where the welds stand, all or one: each found again by its picks' names on the parts as they
/// are now, and built there.
pub fn weld_status(
  model : @build.Model,
  id? : UInt64,
) -> Array[Stand] raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  let welds = match id {
    None => welds
    Some(id) => {
      let one = welds.filter(w => w.id == id)
      if one.is_empty() {
        refuse("weld graphic does not exist")
      }
      one
    }
  }
  if welds.is_empty() {
    return []
  }
  let world = World::of(model)
  let steps = steps_in(root)
  let converted = world.converted(root, steps)
  let out = []
  for w in welds {
    let stand = (status, notices, beads) => {
      out.push({ id: w.id, number: w.number, status, notices, beads, })
    }
    if converted.contains(w.id) {
      stand(
        Converted(
          "\{w.name()} is a body now (weld.to_bodies): delete that body to lay the weld again",
        ),
        [],
        [],
      )
      continue
    }
    if w.suppressed {
      stand(Suppressed("\{w.name()} is suppressed"), [], [])
      continue
    }
    match world.stand(w.settings, steps) {
      (status, Some(built), _) => stand(status, built.notices, built.beads)
      (status, None, _) => stand(status, [], [])
    }
  }
  out
}

///|
/// A weld's settings with its picks where they are now, as a panel that changes it shows them;
/// `None` where it isn't built. Nothing is saved: a design keeps the picks as they were made.
pub fn followed_settings(
  model : @build.Model,
  id : UInt64,
) -> @weld.Settings? raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  guard welds.iter().find_first(w => w.id == id) is Some(weld) else {
    refuse("weld graphic does not exist")
  }
  match World::of(model).stand(weld.settings, steps_in(root)) {
    (Built, _, now) => Some(now)
    _ => None
  }
}

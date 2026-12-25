// Another name for a body (`body.rename`). Ported from `rename_body`, `rename_one`,
// `numbered_names`, `move_removed_body_aside`, `validate_body_rename`, `split_pieces`, `counted`
// and the first half of `apply_feature_body_renames` of `crates/engine/src/cmd/browser.rs`.
//
// A feature says the bodies it works on by name, so a new name goes everywhere the old one is. The
// design is built again after it, and the name is refused when anything but names came out
// otherwise.

///|
/// A body that has another name now.
#derive(Eq, Debug)
pub struct Renamed {
  body : String
  name : String
}

///|
/// Call the body `body` by `name`. `body` may be the name a placed copy is listed by, which means
/// the body it shows. A body that a Remove feature took away under that name gets a number.
pub fn rename_body(
  model : @build.Model,
  body : String,
  name : String,
) -> Renamed raise Refused {
  match rename_bodies(model, [body], name, number=false) {
    [one, ..] => one
    [] => raise Refused("no body `\{body}`")
  }
}

///|
/// Call several bodies by one name: each in turn gets the first of `name`, `name (2)`, `name (3)`…
/// that no other body has. Without `number`, a name another body has is refused.
pub fn rename_bodies(
  model : @build.Model,
  bodies : Array[String],
  name : String,
  number~ : Bool = true,
) -> Array[Renamed] raise Refused {
  changing(model, () => {
    let shown = model.bodies()
    let own = Set::from_iter(model.own_bodies().iter().map(b => b.name))
    let olds = []
    for given in bodies {
      let old = if own.contains(given) {
        given
      } else {
        match shown.iter().find_first(b => b.title == given) {
          Some(b) => b.name
          None => raise Refused("no body `\{given}`")
        }
      }
      if !olds.contains(old) {
        olds.push(old)
      }
    }
    let name = @design.checked_body_name(name)
    if !olds.contains(name) {
      if own.contains(name) {
        if !number {
          raise Refused("another body is called `\{name}`")
        }
      } else {
        match move_aside(model, name) {
          Some(remove) if !number =>
            raise Refused(
              "`\{name}` is still used by Remove feature `\{remove}`; choose a different body name",
            )
          _ => ()
        }
      }
    }
    let names = numbered_names(model, olds, name)
    let out = []
    for i, old in olds {
      let name = @design.checked_body_name(names[i])
      if name != old {
        rename_at(model, old, name, model.marker())
      }
      out.push({ body: old, name, })
    }
    follow_copies(model, shown)
    out
  })
}

///|
/// The names for `olds`: `name` with numbers, but for those that are taken.
fn numbered_names(
  model : @build.Model,
  olds : Array[String],
  name : String,
) -> Array[String] {
  let taken = Set::from_iter(model.own_bodies().iter().map(b => b.name))
  for _, bodies in removed(model) {
    for body in bodies.1 {
      taken.insert(body)
    }
  }
  let given = Set([])
  olds.map(old => {
    let mut k = 1
    let mut now = name
    while given.contains(now) || (now != old && taken.contains(now)) {
      k += 1
      now = "\{name} (\{k})"
    }
    given.insert(now)
    now
  })
}

///|
/// The Remove features by their places, with their names and the bodies they take away.
fn removed(model : @build.Model) -> Map[Int32, (String, Array[String])] {
  let out = Map([])
  for i, f in model.features() {
    if f.kind == "remove" {
      let fields = model.design.feature_fields(f.id) catch { _ => continue }
      out[i] = (f.name, texts(fields, "bodies"))
    }
  }
  out
}

///|
fn texts(fields : Map[String, Json], name : String) -> Array[String] {
  match fields.get(name) {
    Some(Array(items)) =>
      items.map(item => {
        match item {
          String(text) => text
          _ => ""
        }
      })
    _ => []
  }
}

///|
/// Free `name` when a Remove feature keeps it for the body it took away: that body gets a number.
/// The name of the feature when it can't be freed.
fn move_aside(model : @build.Model, name : String) -> String? raise {
  let holders = removed(model)
    .iter()
    .filter(held => held.1.1.contains(name))
    .to_array()
  guard holders.get(0) is Some((at, (remove, _))) else { return None }
  let features = model.features()
  if holders.length() > 1 ||
    at == 0 ||
    features.any(f => !works(f)) ||
    !features[at - 1].after.any(b => b.name == name) {
    return Some(remove)
  }
  let taken = Set([])
  for f in features {
    for b in f.after {
      taken.insert(b.name)
    }
    for n in texts(model.design.feature_fields(f.id), "body_names") {
      taken.insert(n)
    }
  }
  for _, held in removed(model) {
    for n in held.1 {
      taken.insert(n)
    }
  }
  let mut k = 2
  while taken.contains("\{name} (\{k})") {
    k += 1
  }
  let before = model.design.copy()
  try rename_at(model, name, "\{name} (\{k})", at) catch {
    _ => {
      model.design.restore(before)
      model.update()
      Some(remove)
    }
  } noraise {
    _ => None
  }
}

///|
fn index_of(states : ArrayView[@build.FeatureResult], id : UInt64) -> Int32? {
  states.search_by(f => f.id == id)
}

///|
fn has(f : @build.FeatureResult, name : String) -> Bool {
  f.after.any(b => b.name == name)
}

///|
/// Whether the body `k` of a feature is numbered by the count of all bodies (`Body4`): it has no
/// name of its own and isn't numbered after the feature's first one (`counted`).
fn counted(fields : Map[String, Json], k : Int32) -> Bool {
  let stored = texts(fields, "body_names")
  let named = (k : Int32) => {
    stored.get(k) is Some(name) && !name.trim().is_empty()
  }
  !named(k) &&
  (
    fields.get("shell_piece_order") is Some(True) ||
    k < stored.length() ||
    !named(0)
  )
}

///|
/// The pieces the join at `i` split off its targets, in order (`split_pieces`): they are bodies of
/// the features that made the targets.
fn split_pieces(
  features : ArrayView[@build.FeatureResult],
  i : Int32,
) -> Array[String] {
  let f = features[i]
  if i == 0 || f.kind == "pattern" || !(f.outcome is Made) {
    return []
  }
  let before = features[i - 1].after
  f.after
  .filter(b => {
    b.feature != f.id &&
    !before.any(had => had.name == b.name && had.feature == b.feature)
  })
  .map(b => b.name)
}

///|
/// The names of the bodies `f` made, as the design keeps them.
fn held_names(
  model : @build.Model,
  f : @build.FeatureResult,
) -> @design.HeldNames {
  if f.kind == "frame_member" {
    let lines = model.frame_names(f.id)
    if !lines.is_empty() {
      return ByLine(lines)
    }
  }
  InOrder(f.after.filter(b => b.feature == f.id).map(b => b.name))
}

///|
/// Call the body that is `old` once the first `at` features are built by `new`.
fn rename_at(
  model : @build.Model,
  old : String,
  new : String,
  at : Int32,
) -> Unit raise {
  let features = model.features().to_owned()
  guard at > 0 &&
    features[at - 1].after.iter().find_first(b => b.name == old) is Some(body) else {
    raise Refused("no body `\{old}`")
  }
  if features.iter().find_first(f => has(f, new)) is Some(f) {
    raise Refused(
      "a body that \{f.name} makes or changes is called `\{new}` in the timeline; choose a different body name",
    )
  }
  // Where the name came to be this body's: a join that parts a body again may give a piece the name
  // of an earlier one.
  let mut born = at - 1
  while born > 0 &&
        features[born - 1].after.any(b => {
          b.name == old && b.feature == body.feature
        }) {
    born -= 1
  }
  guard index_of(features, body.feature) is Some(made_at) else {
    raise Refused("the feature that made `\{old}` is gone")
  }
  let split = if features[born].id == body.feature {
    None
  } else {
    split_pieces(features[:], born).search(old)
  }
  let home = if split is Some(_) { born } else { made_at }
  let maker = features[home]
  if maker.outcome is NotCovered(what) {
    raise Refused(
      "\{maker.name} can't be rebuilt here yet (\{what}), so its bodies can't get other names",
    )
  }
  for f in features {
    guard f.kind == "pattern" &&
      f.after.any(b => b.feature == f.id && b.name == old) else {
      continue
    }
    if model.design.feature_fields(f.id).get("body_name_template")
      is Some(String(template)) {
      raise Refused(
        "`\{old}` is named by the body names template \"\{template}\" of \{f.name}; change the template or clear it to rename this copy",
      )
    }
  }
  let fields = model.design.feature_fields(maker.id)
  let own = held_names(model, maker)
  let slot : @design.BodySlot = match (split, own) {
    (Some(k), _) => Split(k)
    (None, ByLine(lines)) =>
      match lines.iter().find_first(line => line.1 == old) {
        Some((line, _)) => Member(line)
        None =>
          raise Refused(
            "the member of \{maker.name} that is `\{old}` was not found",
          )
      }
    (None, InOrder(names)) =>
      match names.search(old) {
        Some(k) => Made(k)
        None =>
          raise Refused(
            "`\{old}` was not found among the bodies of \{maker.name}",
          )
      }
  }
  // Before it another body may have the name, as the one that is converted to a sheet.
  let from = home
  let any_counted = slot is Made(k) && counted(fields, k)
  let after_it = "\{old} ("
  // An end cap is called after its member.
  let of_it = "\{old} "
  // Copies are numbered by the names that are taken: the next would get the number of this one.
  let beside_it = match old.rev_find(" (") {
    Some(k) if old.has_suffix(")") => old[:k + 2].to_owned()
    _ => after_it
  }
  let held = []
  let along = Map([])
  for i in (home + 1)..<features.length() {
    let f = features[i]
    let its = model.design.feature_fields(f.id)
    if f.outcome is NotCovered(what) {
      if any_counted &&
        (
          f.operation == Some("new_body") ||
          makers.contains(f.kind) ||
          f.kind.has_prefix("surface_")
        ) &&
        !names_bodies(its) {
        raise Refused(
          "\{f.name} can't be rebuilt here yet (\{what}), and its bodies may be numbered after `\{old}`: give the name in SolidCraft",
        )
      }
      continue
    }
    let made = f.after.filter(b => b.feature == f.id).map(b => b.name)
    if (any_counted && made.mapi((k, _) => k).any(k => counted(its, k))) ||
      made.any(name => name.has_prefix(of_it) || name.has_prefix(beside_it)) {
      held.push((f.id, held_names(model, f)))
    }
    // The pieces of a join are called after what they were part of.
    let stored = texts(its, "split_names")
    for k, piece in split_pieces(features[:], i) {
      if piece.has_prefix(after_it) &&
        !(stored.get(k) is Some(name) && !name.trim().is_empty()) {
        along[piece] = new + piece[old.length():].to_owned()
      }
    }
  }
  model.design.rename_body({
    old,
    name: new,
    maker: maker.id,
    slot,
    own,
    held,
    from,
    along,
  })
  model.update()
  let called = (i : Int32, name : String) => {
    if name == old && i >= from {
      new
    } else {
      along.get(name).unwrap_or(name)
    }
  }
  same_but_names(
    features,
    model,
    called,
    "`\{new}` can't be the name of `\{old}`",
  )
}

///|
/// Raises unless the features come out as they did, with their bodies called as `called` says.
fn same_but_names(
  before : Array[@build.FeatureResult],
  model : @build.Model,
  called : (Int32, String) -> String,
  what : String,
) -> Unit raise {
  for i, f in model.features() {
    let was = before[i]
    let alike = match (was.outcome, f.outcome) {
      (Sketch(..), Sketch(..))
      | (Made, Made)
      | (Suppressed, Suppressed)
      | (NotCovered(_), NotCovered(_))
      | (Failed(_), Failed(_)) => true
      _ => false
    }
    if !alike {
      let why = match f.outcome {
        Failed(why) | NotCovered(why) => ": \{why}"
        _ => ""
      }
      raise Refused("\{what}: \{f.name} would come out otherwise\{why}")
    }
    if was.after.length() != f.after.length() ||
      was.notes.filter(leaves_out).length() !=
      f.notes.filter(leaves_out).length() {
      raise Refused("\{what}: \{f.name} would come out otherwise")
    }
    for k, b in f.after {
      let had = was.after[k]
      if called(i, had.name) != b.name {
        raise Refused(
          "\{what}: `\{had.name}` would be called `\{b.name}` after \{f.name}",
        )
      }
      if had.feature != b.feature ||
        had.component != b.component ||
        !same_shape(had.shape.brep, b.shape.brep) {
        raise Refused(
          "\{what}: `\{b.name}` would come out otherwise after \{f.name}",
        )
      }
    }
  }
}

///|
fn near(a : @values.Vec3, b : @values.Vec3) -> Bool {
  let d = a - b
  d.x.abs() <= 1.0e-9 && d.y.abs() <= 1.0e-9 && d.z.abs() <= 1.0e-9
}

///|
fn same_shape(a : @brep.Brep?, b : @brep.Brep?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(a), Some(b)) =>
      physical_equal(a, b) ||
      (
        a.faces.length() == b.faces.length() &&
        a.edges.length() == b.edges.length() &&
        a.vertices.length() == b.vertices.length() &&
        a.vertices
        .mapi((i, v) => near(v.point, b.vertices[i].point))
        .all(same => same)
      )
    _ => false
  }
}

///|
/// Placed copies are called after their bodies (`Lid (Housing:2)`): what says one of `shown`, as
/// they were before a change of names, goes with it.
fn follow_copies(
  model : @build.Model,
  shown : Array[@build.Shown],
) -> Unit raise {
  let now = model.bodies()
  guard now.length() == shown.length() else {
    raise Refused("the placed bodies would come out otherwise")
  }
  let names = Map([])
  for i, b in shown {
    if b.title != b.name && now[i].title != b.title {
      names[b.title] = now[i].title
    }
  }
  if model.design.rename_placed_bodies(names) {
    let before = model.features().to_owned()
    model.update()
    same_but_names(
      before,
      model,
      (_, name) => name,
      "the names can't be changed so",
    )
  }
}

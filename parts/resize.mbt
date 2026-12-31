// Another size, length or kind of thread for a part that is in the design. Ported from `resize`
// of crates/engine/src/cmd/parts.rs.

///|
/// What became of a part.
pub struct Resized {
  component : UInt64
  name : String
  size : String
  length : Double?
  /// Whether its thread was cut; `None` for a part without a metric thread.
  cut_thread : Bool?
  /// Steps that somebody had added to the part, which went with its old size.
  dropped : Array[String]
  /// What was asked and not done, or came out otherwise.
  warnings : Array[String]
}

///|
/// The component with an id or a name, `0` and `root` being the design.
fn component_called(
  model : @build.Model,
  field : String,
  key : Json,
) -> UInt64 raise @timeline.Refused {
  let key = match key {
    Number(id, ..) if id >= 0.0 && id < 9.0e15 && id == id.floor() =>
      id.to_uint64().to_string()
    String(key) => key
    _ => refuse("`\{field}` must be an id or a name")
  }
  if key == "0" || key.to_lower() == "root" {
    return 0
  }
  let root = model.design.root() catch { e => raise failed(e) }
  let named = []
  if root.get("components") is Some(Array(items)) {
    for item in items {
      guard item is Object(item) else { continue }
      let id = whole_id(item.get("id"))
      if id.to_string() == key {
        return id
      }
      if name_of(item) == key {
        named.push(id)
      }
    }
  }
  match named {
    [id] => id
    [] =>
      if root.get("name") == Some(Json::string(key)) {
        0
      } else {
        refuse("no component `\{key}`")
      }
    _ => {
      named.sort()
      refuse(
        "ambiguous component `\{key}`; matching IDs: \{named.map(id => id.to_string()).join(", ")}; use a numeric component ID",
      )
    }
  }
}

///|
/// Whether `rest`, what a name has behind the one a part gets, is what copies are numbered with,
/// ` (2)` or ` (2)(3)`, or nothing.
fn copy_number(name : String, rest : StringView) -> Bool {
  if rest.is_empty() {
    return true
  }
  let open = if name.has_suffix(")") { "(" } else { " (" }
  guard rest.strip_prefix(open) is Some(numbers) else { return false }
  numbers
  .split("(")
  .all(n => {
    n.strip_suffix(")") is Some(n) &&
    !n.is_empty() &&
    n.length() < 18 &&
    n.iter().all(c => c is ('0'..<='9')) &&
    !(n is ['0', ..]) &&
    n != "1"
  })
}

///|
/// The name of a copy, with the next number no component but `component` has.
fn next_copy(
  root : Map[String, Json],
  component : UInt64,
  name : String,
  number : String,
) -> String {
  let taken = Set([])
  if root.get("components") is Some(Array(items)) {
    for item in items {
      if item is Object(item) && whole_id(item.get("id")) != component {
        taken.insert(name_of(item))
      }
    }
  }
  let same = name + number
  if number.is_empty() || !taken.contains(same) {
    return same
  }
  let gap = if name.has_suffix(")") { "" } else { " " }
  for i in 2..<100002 {
    let next = "\{name}\{gap}(\{i})"
    if !taken.contains(next) {
      return next
    }
  }
  same
}

///|
/// Give a standard part another size, length or kind of thread. Its steps are made again where the
/// old ones were, and its joints, name, number, folders and configurations go on with them.
///
/// `asked` is what SolidCraft's `parts.resize` takes: `component` (an id or a name), `size`,
/// `length` (mm; left out: it stays with the size, and is the usual one for another size) and
/// `thread` ("cosmetic" or "modeled"). A `size` that isn't text changes nothing, which the
/// warnings say.
pub fn resize(
  model : @build.Model,
  asked : Map[String, Json],
) -> Resized raise @timeline.Refused {
  let component = component_called(
    model,
    "component",
    asked.get("component").unwrap_or(Json::null()),
  )
  let root = model.design.root() catch { e => raise failed(e) }
  guard table_of(root, "parts").get("\{component}")
    is Some(
      Object({ "family": String(family), "size": String(old_size), .. } as part),
    ) else {
    refuse("that component is not a standard part")
  }
  let old_length = match part.get("length") {
    Some(Number(l, ..)) => Some(l)
    _ => None
  }
  let was_modeled = part.get("thread") is Some(String("modeled"))
  let warnings = []
  let size = match given(asked, "size") {
    Some(String(size)) => canonical_size(family, size)
    None => old_size
    Some(_) => {
      warnings.push("`size` must be text: the size stays \{old_size}")
      old_size
    }
  }
  let length = match given(asked, "length") {
    // A size saved with another spelling, `m6`, is still that size.
    None =>
      if canonical_size(family, size) == canonical_size(family, old_size) {
        old_length
      } else {
        None
      }
    Some(Number(l, ..)) if l > 0.0 && l <= 2000.0 => Some(l)
    Some(_) => refuse("`length` must be 0…2000 mm")
  }
  let shape = shape(family, size, length)
  let modeled = thread_asked(asked, family, was_modeled)
  check_turns(family, shape, modeled)
  let old_shape = Some(sized(family, old_size, old_length)) catch { _ => None }
  guard entry_of(root, "components", component) is Some(entry) else {
    refuse("no component `\{component}`")
  }
  let grade = match
    table_of(table_of(entry, "metadata"), PART_PROPERTIES).get("grade") {
    Some(String(grade)) => " \{grade}"
    _ => ""
  }
  let old_name = name_of(entry)
  // The name follows the size as long as it is the one a part gets.
  let number = old_shape.bind(old => {
    let usual = part_name(family, old_size, old) + grade
    old_name
    .strip_prefix(usual)
    .bind(rest => {
      if copy_number(usual, rest) {
        Some(rest.to_owned())
      } else {
        None
      }
    })
  })
  let old_seats = seats_of(model, component, old_shape)
  let result = @timeline.changing(model, () => {
    let (worked, _) = @timeline.standing(model)
    let before = model.design.copy()
    let gone = []
    let mut first = None
    let mut past = 0
    let mut body = None
    let features = model.features()
    let marker = present(model)
    for i, f in features {
      let fields = model.design.feature_fields(f.id)
      guard whole_id(fields.get("component")) == component else { continue }
      if first is None {
        first = Some(i)
      }
      if i < marker {
        past += 1
      }
      gone.push(f.id)
      if body is None && fields.get("body_names") is Some(Array(names)) {
        for name in names {
          if body is None && name is String(name) && !name.trim().is_empty() {
            body = Some(name)
          }
        }
      }
    }
    let dropped = match old_shape {
      Some(old) =>
        added_steps(before, gone, component, family, old, was_modeled)
      None => []
    }
    for i = gone.length() - 1; i >= 0; i = i - 1 {
      // One that was made from a sketch went with it.
      let there = Some(model.design.feature_fields(gone[i])) catch { _ => None }
      if there is Some(_) {
        model.design.delete_feature(gone[i]) |> ignore
      }
    }
    model.update()
    let had = model.features().length()
    let rolled = before.rolled_to()
    let marker = rolled.map_or(had, marker => marker - past)
    let place = first.unwrap_or(marker)
    model.design.roll_to(place)
    if build_part(model, component, family, shape, modeled, body?) is Some(why) {
      warnings.push(why)
    }
    let added = model.features().length() - had
    // The same steps are done as before: of the part's, as many as were.
    let marker = marker +
      (if marker > place || past == gone.length() || past > added {
        added
      } else {
        past
      })
    model.design.roll_to(if rolled is None { had + added } else { marker })
    let made = []
    for f in model.features()[place:place + added] {
      made.push(f.id)
    }
    model.design.stand_in(before, gone, made)
    let root = model.design.root()
    reseat(root, old_seats, shape)
    let materials = table_of(root, "materials")
    for b in model.own_bodies() {
      if b.component == component && !materials.contains(b.name) {
        materials[b.name] = "Steel"
      }
    }
    keep_materials(root, materials)
    let _ = write_part(
      model,
      root,
      component,
      {
        family,
        size,
        shape,
        modeled,
        material: "",
        hardness: None,
        class: None,
        grade: None,
      },
      Some(
        old_shape.map_or(("", ""), old => {
          identity(family, old_size, old, was_modeled)
        }),
      ),
    )
    model.design.take_root(root)
    model.update()
    model.set_marker(present(model))
    let mut name = old_name
    if number is Some(number) {
      name = next_copy(
        root,
        component,
        part_name(family, size, shape) + grade,
        number,
      )
      @components.rename(model, component, name, free_numbers=true)
    }
    // Joints that can't be solved now are told of where the joints are shown.
    ignore(model.solve_joints()) catch {
      _ => ()
    }
    for f in model.features() {
      if worked.get(f.id) != Some(false) {
        match f.outcome {
          Failed(why) => refuse(why)
          NotCovered(what) =>
            refuse(
              "this port can't tell what becomes of \{f.name}: \{what} can't be rebuilt yet",
            )
          _ => ()
        }
      }
    }
    {
      component,
      name,
      size,
      length: shape.length(),
      cut_thread: if threaded(family) {
        Some(modeled)
      } else {
        None
      },
      dropped,
      warnings,
    }
  })
  result
}

///|
/// The kind of thread that is asked for, `usual` when none is.
fn thread_asked(
  asked : Map[String, Json],
  family : String,
  usual : Bool,
) -> Bool raise @timeline.Refused {
  let modeled = match given(asked, "thread") {
    None => return usual
    Some(String("cosmetic")) => false
    Some(String("modeled" | "modelled")) => true
    Some(_) => refuse("`thread` must be cosmetic or modeled")
  }
  if !threaded(family) {
    refuse(
      "`thread` is for a part with a metric thread: this one has none (parts.library: threads)",
    )
  }
  modeled
}

///|
/// The names of the steps among `ids` that a part of this shape doesn't come with.
fn added_steps(
  design : @design.Design,
  ids : Array[UInt64],
  component : UInt64,
  family : String,
  shape : Shape,
  modeled : Bool,
) -> Array[String] raise {
  let plain = @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
    ),
  )
  let maker : Maker = { design: plain, component, walls: [], body: None, }
  let threading = maker.shape(family, shape, modeled)
  if threading is Some(threading) {
    maker.thread(threading, modeled) catch {
      _ => ()
    }
  }
  let kinds = []
  if plain.root().get("features") is Some(Array(items)) {
    for item in items {
      if item is Object({ "type": String(kind), .. }) {
        kinds.push(kind)
      }
    }
  }
  let out = []
  let mut next = 0
  for id in ids {
    let fields = design.feature_fields(id)
    if next < kinds.length() &&
      fields.get("type") == Some(Json::string(kinds[next])) {
      next += 1
    } else {
      out.push(name_of(fields))
    }
  }
  out
}

///|
/// The sides of joints that hold a countersunk part at the seat its size has, and the radius of
/// the hole each is in: the joint, whether it is its first side, and the radius.
fn seats_of(
  model : @build.Model,
  component : UInt64,
  shape : Shape?,
) -> Array[(UInt64, Bool, Double)] {
  let out = []
  guard shape is Some(Screw(head=Countersunk(..), ..) as shape) else {
    return out
  }
  try {
    let setting = model.joint_setting()
    let of_part = Set([])
    if model.design.root().get("occurrences") is Some(Array(items)) {
      for item in items {
        if item is Object(item) && whole_id(item.get("component")) == component {
          of_part.insert(whole_id(item.get("id")))
        }
      }
    }
    for joint in model.joints().joints {
      for on_a in [true, false] {
        let (part, host) = if on_a {
          (joint.a, joint.b)
        } else {
          (joint.b, joint.a)
        }
        guard part.snap is Point(point~, z=Some(z), x=None) &&
          of_part.contains(part.part()) &&
          point.x == 0.0 &&
          point.y == 0.0 &&
          z.x == 0.0 &&
          z.y == 0.0 &&
          z.z.abs() == 1.0 else {
          continue
        }
        let radius = if host.snap is CircleCenter(..) {
          (setting.radius)(host) catch {
            _ => continue
          }
        } else {
          0.0
        }
        let seat = countersunk_seat(shape, radius)
        if (point.z - seat).abs() <= 1.0e-9 * most(seat.abs(), 1.0) {
          out.push((joint.id, on_a, radius))
        }
      }
    }
  } catch {
    _ => ()
  }
  out
}

///|
/// Move those sides to the seat of the new size.
fn reseat(
  root : Map[String, Json],
  seats : Array[(UInt64, Bool, Double)],
  shape : Shape,
) -> Unit {
  if seats.is_empty() {
    return
  }
  guard root.get("assembly") is Some(Object(assembly)) else { return }
  for seat in seats {
    let (id, on_a, radius) = seat
    if entry_of(assembly, "joints", id) is Some(joint) &&
      joint.get(if on_a { "a" } else { "b" }) is Some(Object(side)) &&
      side.get("snap") is Some(Object({ "point": Array(point), .. })) &&
      point.length() == 3 {
      point[2] = Json::number(countersunk_seat(shape, radius))
    }
  }
}

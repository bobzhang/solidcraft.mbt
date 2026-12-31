// The commands on welds a design has. Ported from `crates/engine/src/cmd/weld.rs`. Each changes
// every weld it names or none, and changes nothing where nothing would differ.

///|
/// `ids` once each, all of welds the design has, and at least one.
fn named(
  welds : Array[@weld.Record],
  ids : Array[UInt64],
) -> Array[UInt64] raise @timeline.Refused {
  let once : Set[UInt64] = Set([])
  for id in ids {
    once.insert(id)
  }
  if once.is_empty() {
    refuse("no weld named")
  }
  if once.length() > @weld.MOST_WELDS {
    refuse("too many welds named")
  }
  for id in once {
    if !welds.any(w => w.id == id) {
      refuse("weld graphic does not exist")
    }
  }
  once.to_array()
}

///|
/// Takes welds out of the design, of the sequence and of the hidden symbols (`weld.delete`).
pub fn delete_welds(
  model : @build.Model,
  ids : Array[UInt64],
) -> Array[UInt64] raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  let ids = named(welds, ids)
  let kept = (id : UInt64) => !ids.contains(id)
  put_welds(root, welds.filter(w => kept(w.id)))
  put_ids(root, "weld_sequence", ids_in(root, "weld_sequence").filter(kept))
  let hidden = hidden_in(root)
  if hidden.any(id => !kept(id)) {
    put_hidden(root, hidden.filter(kept))
  }
  take(model, root)
  ids
}

///|
/// Changes the welds named where `change` gives another record.
fn change_welds(
  model : @build.Model,
  ids : Array[UInt64],
  change : (@weld.Record) -> @weld.Record,
) -> Array[UInt64] raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  let ids = named(welds, ids)
  let mut changed = false
  let welds = welds.map(w => {
    if !ids.contains(w.id) {
      return w
    }
    let now = change(w)
    changed = changed || now != w
    now
  })
  if changed {
    put_welds(root, welds)
    take(model, root)
  }
  ids
}

///|
/// Keeps welds with their settings but builds and draws none, or brings them back.
pub fn suppress_welds(
  model : @build.Model,
  ids : Array[UInt64],
  suppressed : Bool,
) -> Array[UInt64] raise @timeline.Refused {
  change_welds(model, ids, w => { ..w, suppressed, })
}

///|
/// Takes the symbols of welds out of the model, or with `restore` puts them back. The beads stay.
pub fn delete_symbols(
  model : @build.Model,
  ids : Array[UInt64],
  restore~ : Bool = false,
) -> Array[UInt64] raise @timeline.Refused {
  change_welds(model, ids, w => { ..w, symbol_deleted: !restore, })
}

///|
fn weld_at(
  welds : Array[@weld.Record],
  id : UInt64,
) -> Int32 raise @timeline.Refused {
  match welds.search_by(w => w.id == id) {
    Some(k) => k
    None => refuse("weld graphic does not exist")
  }
}

///|
/// Moves a weld's symbol: its elbow from its arrow, and where along the joint the arrow lands.
/// What isn't given stays, or with `reset` goes back to the default place.
pub fn place_symbol(
  model : @build.Model,
  id : UInt64,
  offset? : @values.Vec3,
  along? : Double,
  reset~ : Bool = false,
) -> @weld.Placement raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  let k = weld_at(welds, id)
  let had : @weld.Placement = if reset {
    { offset: None, along: None, }
  } else {
    welds[k].symbol_place.unwrap_or({ offset: None, along: None, })
  }
  let place : @weld.Placement = {
    offset: if offset is None {
      had.offset
    } else {
      offset
    },
    along: if along is None {
      had.along
    } else {
      along
    },
  }
  told(() => place.check())
  let symbol_place = if place.is_default() { None } else { Some(place) }
  if welds[k].symbol_place != symbol_place {
    welds[k] = { ..welds[k], symbol_place, }
    put_welds(root, welds)
    take(model, root)
  }
  place
}

///|
/// The look every symbol takes where its own leaves a part out.
pub fn symbols_look(
  model : @build.Model,
) -> @weld.Look? raise @timeline.Refused {
  look_in(root_of(model))
}

///|
fn look_in(root : Map[String, Json]) -> @weld.Look? raise @timeline.Refused {
  match root.get("weld_symbol_look") {
    None | Some(Null) => None
    Some(saved) =>
      told(() => {
        let look = @weld.Look::read(saved)
        look.check()
        Some(look)
      })
  }
}

///|
/// Sets the look of one weld's symbol, or without `id` the design's. `None` or a look with
/// nothing set: the default.
pub fn set_symbol_look(
  model : @build.Model,
  id : UInt64?,
  look : @weld.Look?,
) -> @weld.Look? raise @timeline.Refused {
  let look = if look is Some(l) && l.is_default() { None } else { look }
  if look is Some(look) {
    told(() => look.check())
  }
  let root = root_of(model)
  match id {
    Some(id) => {
      let welds = records_in(root)
      let k = weld_at(welds, id)
      let settings = welds[k].settings
      if settings.symbol_look != look {
        welds[k] = { ..welds[k], settings: { ..settings, symbol_look: look, }, }
        put_welds(root, welds)
        take(model, root)
      }
    }
    None =>
      if look_in(root) != look {
        match look {
          Some(look) => root["weld_symbol_look"] = look.to_json()
          None => root.remove("weld_symbol_look")
        }
        take(model, root)
      }
  }
  look
}

///|
/// Shows or hides the symbols of welds in the 3D view; gives those that changed.
pub fn show_symbols(
  model : @build.Model,
  ids : Array[UInt64],
  visible : Bool,
) -> Array[UInt64] raise @timeline.Refused {
  if ids.is_empty() || ids.length() > 10000 {
    refuse("`ids` must list 1..10000 welds")
  }
  let root = root_of(model)
  let welds = records_in(root)
  let asked : Set[UInt64] = Set([])
  for id in ids {
    if !welds.any(w => w.id == id) {
      refuse("weld graphic \{id} does not exist")
    }
    if asked.contains(id) {
      refuse("weld graphic \{id} is listed twice")
    }
    asked.insert(id)
  }
  let hidden = hidden_in(root)
  let (now, changed) = if visible {
    (
      hidden.filter(id => !asked.contains(id)),
      hidden.filter(id => asked.contains(id)),
    )
  } else {
    let changed = ids.filter(id => !hidden.contains(id))
    ([..hidden, ..changed], changed)
  }
  if !changed.is_empty() {
    put_hidden(root, now)
    take(model, root)
  }
  changed
}

///|
/// The order the welds are made in: each one's id and name, the first made first.
pub fn weld_sequence(
  model : @build.Model,
) -> Array[(UInt64, String)] raise @timeline.Refused {
  let root = root_of(model)
  steps_of(records_in(root), ids_in(root, "weld_sequence"))
}

///|
fn steps_of(
  welds : Array[@weld.Record],
  order : Array[UInt64],
) -> Array[(UInt64, String)] {
  order.filter_map(id => {
    welds.iter().find_first(w => w.id == id).map(w => (w.id, w.name()))
  })
}

///|
/// Sets the order the welds are made in; an empty one takes it away. Welds left out have no
/// place in it.
pub fn set_weld_sequence(
  model : @build.Model,
  order : Array[UInt64],
) -> Array[(UInt64, String)] raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  for i, id in order {
    if !welds.any(w => w.id == id) {
      refuse("weld \{id} does not exist")
    }
    if order[:i].contains(id) {
      refuse("weld \{id} is in the order twice")
    }
  }
  if ids_in(root, "weld_sequence") != order {
    put_ids(root, "weld_sequence", order)
    take(model, root)
  }
  steps_of(welds, order)
}

///|
/// The execution classes of EN 1090-2.
pub let execution_classes : ReadOnlyArray[String] = [
  "EXC1", "EXC2", "EXC3", "EXC4",
]

///|
/// The design's execution class. One this port doesn't know is none, as in the original.
pub fn execution_class(model : @build.Model) -> String? raise @timeline.Refused {
  class_in(root_of(model))
}

///|
fn class_in(root : Map[String, Json]) -> String? {
  match root.get("weld_execution_class") {
    Some(String(name)) if execution_classes.contains(name) => Some(name)
    _ => None
  }
}

///|
pub fn set_execution_class(
  model : @build.Model,
  class : String?,
) -> Unit raise @timeline.Refused {
  if class is Some(class) && !execution_classes.contains(class) {
    refuse("class must be EXC1, EXC2, EXC3 or EXC4")
  }
  let root = root_of(model)
  if class_in(root) != class {
    match class {
      Some(class) => root["weld_execution_class"] = Json::string(class)
      None => root.remove("weld_execution_class")
    }
    take(model, root)
  }
}

///|
/// What `edit_welds` sets.
pub let editable : ReadOnlyArray[String] = [
  "process", "position", "quality", "wps", "filler", "tail_text", "ndt",
]

///|
/// Sets or takes away manufacturing data of several welds at once. A symbol that came from a
/// weld's settings follows them; one the weld was given stays.
pub fn edit_welds(
  model : @build.Model,
  ids : Array[UInt64],
  set : Map[String, Json],
  clear : Array[String],
) -> Unit raise @timeline.Refused {
  if ids.is_empty() || ids.length() > @weld.MOST_WELDS {
    refuse("ids must name 1 to 1000 welds")
  }
  for key in [..set.keys(), ..clear] {
    if !editable.contains(key) {
      refuse(
        "`\{key}` cannot be edited here; editable: \{editable.iter().join(", ")}",
      )
    }
  }
  for key in clear {
    if set.contains(key) {
      refuse("`\{key}` is both set and cleared")
    }
  }
  for n, key in clear {
    if clear[:n].contains(key) {
      refuse("`\{key}` is cleared twice (entry \{n + 1})")
    }
  }
  if set.is_empty() && clear.is_empty() {
    refuse("give set or clear")
  }
  let root = root_of(model)
  let welds = records_in(root)
  let mut changed = false
  for n, id in ids {
    if ids[:n].contains(id) {
      refuse("weld \{id} is given twice")
    }
    guard welds.search_by(w => w.id == id) is Some(k) else {
      refuse("weld \{id} does not exist")
    }
    let record = welds[k]
    guard record.settings.to_json() is Object(fields) else { continue }
    for key in clear {
      fields.remove(key)
    }
    for key, value in set {
      if value is Null {
        fields.remove(key)
      } else {
        fields[key] = value
      }
    }
    let settings = try {
      let settings = @weld.Settings::read(Json::object(fields))
      settings.check()
      settings
    } catch {
      e => refuse("\{record.name()}: \{e.message()}")
    }
    if settings == record.settings {
      continue
    }
    let own = symbol_of(record.settings)
    let symbol = if record.symbol is Some(_) && record.symbol == own {
      symbol_of(settings)
    } else {
      record.symbol
    }
    welds[k] = { ..record, settings, symbol, }
    changed = true
  }
  if changed {
    put_welds(root, welds)
    take(model, root)
  }
}

///|
/// The symbol settings give, where one can say them.
fn symbol_of(settings : @weld.Settings) -> @weld.Symbol? {
  Some(settings.symbol()) catch {
    _ => None
  }
}

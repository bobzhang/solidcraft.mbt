// The longer steps of `steps.mbt`: construction geometry by id
// (`format/v85/construction-refs-by-id.rs`), the sides a pick of curves says
// (`format/v84/curve-pick-sides-match-loops.rs`) and the series of threads
// (`format/v77/thread-series.rs`).

///|
/// The construction features by name, the first that isn't suppressed; a name nothing has gets an
/// id no feature has.
priv struct Constructions {
  by_name : Map[String, UInt64]
  /// The same among those of one component.
  by_component : Map[(UInt64, String), UInt64]
  /// The component of each occurrence.
  placed : Map[UInt64, UInt64]
  names : FeatureNames
  dangling : Map[String, UInt64]
  mut next : UInt64
}

///|
fn Constructions::of(root : Map[String, Json]) -> Constructions {
  let names = FeatureNames::of(root)
  let mut next = match id_at(root, "next_id") {
    Some(n) if n > 0 => n
    _ => 1
  }
  for id in names.ids {
    if id >= next {
      next = id + 1
    }
  }
  let by_name = Map([])
  let by_component = Map([])
  for suppressed in [false, true] {
    for
      f in features_of(root, kinds=[
        "construction_axis", "construction_point", "construction_plane",
      ]) {
      if id_at(f, "id") is Some(id) &&
        f.get("name") is Some(String(name)) &&
        is_true(f, "suppressed") == suppressed {
        if !by_name.contains(name) {
          by_name[name] = id
        }
        let own = (id_at(f, "component").unwrap_or(0), name)
        if !by_component.contains(own) {
          by_component[own] = id
        }
      }
    }
  }
  let placed = Map([])
  for o in items_at(root, "occurrences") {
    if o is Object(o) && id_at(o, "id") is Some(id) {
      placed[id] = id_at(o, "component").unwrap_or(0)
    }
  }
  { by_name, by_component, placed, names, dangling: Map([]), next, }
}

///|
/// The component a side of a joint is in: its part's; `None` for a part that isn't there.
fn Constructions::side_component(
  self : Constructions,
  side : Map[String, Json],
) -> UInt64? {
  guard id_at(side, "occurrence") is Some(occurrence) else { return None }
  let part = match items_at(side, "inside") {
    [.., Number(_) as last] =>
      id_at({ "last": last }, "last").unwrap_or(occurrence)
    _ => occurrence
  }
  if part == 0 {
    Some(0)
  } else {
    self.placed.get(part)
  }
}

///|
fn Constructions::lost(self : Constructions, name : String) -> UInt64 {
  match self.dangling.get(name) {
    Some(id) => id
    None => {
      let id = self.next
      self.next = id + 1
      self.dangling[name] = id
      id
    }
  }
}

///|
fn Constructions::construction(
  self : Constructions,
  name : String,
  component? : UInt64,
) -> Json {
  let found = match component {
    Some(c) => self.by_component.get((c, name))
    None => self.by_name.get(name)
  }
  let id = match found {
    Some(id) => id
    None => self.lost(name)
  }
  id_json(id)
}

///|
fn Constructions::find_feature(self : Constructions, name : String) -> Json {
  let id = match self.names.find(name) {
    Some(id) => id
    None => self.lost(name)
  }
  id_json(id)
}

///|
/// A component's own origin plane or axis: `o:2/3/origin/XY`.
fn is_datum(name : String) -> Bool {
  guard name.length() <= 2048 && name.strip_prefix("o:") is Some(rest) else {
    return false
  }
  let parts = rest.split("/").map(part => part.to_owned()).to_array()
  guard parts is [.. ids, "origin", item] &&
    !ids.is_empty() &&
    ids.length() <= 64 else {
    return false
  }
  ids.all(id => {
    !id.is_empty() &&
    !id.has_prefix("0") &&
    id.iter().all(c => c.is_ascii_digit())
  }) &&
  ascii_upper(item) is ("O" | "X" | "Y" | "Z" | "XY" | "XZ" | "YZ")
}

///|
fn is_origin_axis(name : String) -> Bool {
  ascii_upper(name) is ("X" | "Y" | "Z")
}

///|
/// What a link of a sketch follows.
fn Constructions::link_source(
  self : Constructions,
  json : Json,
  depth : Int32,
) -> Unit raise DesignError {
  too_deep(depth)
  guard json is Object(o) else { return }
  match (text_at(o, "type"), o.get("name")) {
    ("construction_point", Some(String(name))) => {
      o.remove("name")
      o["feature"] = self.construction(name)
    }
    ("axis", Some(String(name))) if !is_origin_axis(name) && !is_datum(name) => {
      o.remove("name")
      o["feature"] = self.construction(name)
      o["type"] = "construction_axis"
    }
    ("plane", Some(String(name))) if !(ascii_upper(name)
      is ("XY" | "TOP" | "XZ" | "FRONT" | "YZ" | "RIGHT")) &&
      !is_datum(name) => {
      o.remove("name")
      o["feature"] = self.find_feature(name)
      o["type"] = "construction_plane"
    }
    _ =>
      for key in ["a", "b", "from"] {
        if o.get(key) is Some(value) {
          self.link_source(value, depth + 1)
        }
      }
  }
}

///|
fn Constructions::rewrite(
  self : Constructions,
  json : Json,
  trim : Bool,
  depth : Int32,
  component? : UInt64,
) -> Unit raise DesignError {
  too_deep(depth)
  match json {
    Object(o) => {
      let kind = text_at(o, "type")
      let component = if o.contains("snap") && o.contains("occurrence") {
        self.side_component(o)
      } else {
        component
      }
      if kind is ("axis" | "construct_point" | "construction") &&
        o.get("name") is Some(String(name)) {
        o.remove("name")
        o["feature"] = self.construction(name, component?)
        return
      }
      if kind == "axis" &&
        o.get("axis") is Some(String(name)) &&
        !is_origin_axis(name) {
        o["axis"] = {
          "type": "construction",
          "feature": self.construction(name, component?),
        }
      }
      if o.get("axis_feature") is Some(String(name)) {
        o["axis_feature"] = self.construction(name, component?)
      }
      if trim &&
        o.length() == 2 &&
        o.get("line") is Some(String(_)) &&
        o.get("feature") is Some(String(name)) {
        o["feature"] = self.find_feature(name)
        return
      }
      for key, value in o {
        if key == "source" && value is Object(source) && source.contains("type") {
          self.link_source(value, depth + 1)
        } else if key != "metadata" {
          self.rewrite(value, trim, depth + 1, component?)
        }
      }
    }
    Array(items) =>
      for item in items {
        self.rewrite(item, trim, depth + 1, component?)
      }
    _ => ()
  }
}

///|
/// Construction axes, points and planes by id, not by name.
fn constructions_by_id(
  root : Map[String, Json],
  _ : UInt32,
) -> Unit raise DesignError {
  let constructions = Constructions::of(root)
  for f in features_of(root) {
    let trim = is_text(f, "type", "frame_trim")
    for key, value in f {
      if !(key is ("type" | "name" | "id" | "metadata")) {
        constructions.rewrite(value, trim, 0)
      }
    }
  }
  for key in ["assembly", "canvases"] {
    if root.get(key) is Some(value) {
      constructions.rewrite(value, false, 0)
    }
  }
  // What a name that found nothing was, for whoever says so.
  if !constructions.dangling.is_empty() {
    let names = match root.get("deleted_feature_names") {
      Some(Object(names)) => names
      _ => Map([])
    }
    for name, id in constructions.dangling {
      names[id.to_string()] = Json::string(name)
    }
    root["deleted_feature_names"] = Json::object(names)
    root["next_id"] = id_json(constructions.next)
  }
}

///|
/// A pick of curves keeps the sides it says only for loops they match.
fn sides_match_loops(root : Map[String, Json], _ : UInt32) -> Unit {
  fn visit(json : Json) {
    match json {
      Object(o) =>
        for key, value in o {
          if key == "importer" {
            continue
          }
          if key == "profiles" &&
            value is Object(pick) &&
            is_text(pick, "type", "curves") {
            mend_sides(pick)
          }
          visit(value)
        }
      Array(items) => items.each(visit)
      _ => ()
    }
  }

  if root.get("features") is Some(features) {
    visit(features)
  }
}

///|
fn mend_sides(pick : Map[String, Json]) -> Unit {
  guard pick.get("loops") is Some(Array(loops)) &&
    pick.get("sides") is Some(Array(sides)) else {
    return
  }
  // What isn't written as a pick is, is left for the reader to refuse.
  let curves = []
  for item in loops {
    guard item is Array(ids) else { return }
    let of = Set([])
    for id in ids {
      guard id is String(id) else { return }
      of.insert(id)
    }
    curves.push(of)
  }
  let named = []
  for entry in sides {
    guard entry is Array(entry) else { return }
    let of = Set([])
    for side in entry {
      guard side
        is Object({ "curve": String(curve), "side": String(way), .. } as side) &&
        side.length() == 2 &&
        way is ("inside" | "outside" | "left" | "right" | "both") else {
        return
      }
      of.insert(curve)
    }
    named.push(of)
  }
  if named.length() != curves.length() {
    pick.remove("sides")
    return
  }
  let mut left = false
  for i, of in named {
    if of.is_empty() {
      continue
    }
    if of == curves[i] {
      left = true
    } else {
      sides[i] = []
    }
  }
  if !left {
    pick.remove("sides")
  }
}

///|
/// Threads said the form of their profile, not the series of their size.
fn thread_forms(root : Map[String, Json], _ : UInt32) -> Unit raise DesignError {
  for f in features_of(root, kinds=["thread", "hole"]) {
    if is_text(f, "type", "thread") {
      thread_series(f)
    }
    if is_true(f, "modeled") &&
      (is_text(f, "type", "thread") || f.get("thread") is Some(String(_))) {
      f["face_as_drawn"] = true
    }
    // The original keeps the size a tapped hole's drill was saved for in `saved_drill_for`; it
    // tells what is said of the hole, and what an edit of it does.
  }
}

///|
/// The series of a designation's thread, by its key; none for one that isn't read here.
fn series_of(designation : String) -> String? {
  let read = @threads.read(designation) catch { _ => return None }
  let key = match read.series {
    Coarse => "iso_metric_coarse"
    Fine => "iso_metric_fine"
    Unc => "unc"
    Unf => "unf"
    Unef => "unef"
    Un => "un_constant_pitch"
    Uns => "uns"
  }
  Some(key)
}

///|
fn thread_series(f : Map[String, Json]) -> Unit raise DesignError {
  let form = match f.get("form") {
    None | Some(Null) => None
    Some(String(form)) => Some(form)
    Some(_) =>
      raise Invalid("a thread's `form` must be the name of a thread form")
  }
  f.remove("form")
  let designation = match f.get("designation") {
    Some(String(d)) if !d.trim().is_empty() => Some(d)
    _ => None
  }
  let read = designation.bind(series_of)
  let series = match form {
    Some(form) => {
      let own = match ascii_lower(form.trim().to_owned()) {
        "metric" =>
          match read {
            Some("iso_metric_fine") => "iso_metric_fine"
            _ => "iso_metric_coarse"
          }
        "unified" =>
          match read {
            Some("unf" | "unef" | "un_constant_pitch" | "uns" as key) => key
            _ => "unc"
          }
        "trapezoidal" => "trapezoidal"
        "acme" => "acme"
        "buttress" => "buttress_metric"
        "buttress_asme" => "buttress_inch"
        "square" => "square"
        "bspp" => "bspp_g"
        "rp" | "bspt" => "bspt_r"
        "npt" => "npt"
        "custom" => "custom"
        _ => {
          let shown = StringBuilder()
          for i, c in form {
            if i >= 64 {
              break
            }
            shown.write_char(c)
          }
          raise Invalid("unknown thread form `\{shown.to_string()}`")
        }
      }
      own
    }
    // Never a Unified one, which those versions refused as metric.
    None =>
      match read {
        Some("iso_metric_fine") => "iso_metric_fine"
        Some(_) => "iso_metric_coarse"
        None => {
          // A size of another family, or a text of parameters: its series is known when the
          // design is built.
          if designation is Some(_) {
            f["series_from_designation"] = true
          }
          "iso_metric_coarse"
        }
      }
  }
  if series != "iso_metric_coarse" {
    f["series"] = Json::string(series)
  }
}

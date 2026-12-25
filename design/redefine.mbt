// What a feature was made on and with, changed in its place in the timeline: the faces, edges,
// sketch and bodies it takes, not its sizes only. Ported from `redefine`, `matching_input_names`
// and the `keep_…` functions of `crates/engine/src/cmd/edit.rs`. There the feature's command makes
// a new feature, whose definition takes the place of the old one; here the caller has made it.

///|
/// The fields of a feature that are its own and not of its kind, but for those a new pick
/// replaces: they stay as they were (`Feature` of `crates/doc/src/document.rs`).
let kept_of_feature : Array[String] = [
  "id", "name", "suppressed", "body_names", "requested_body_names", "component",
  "started_component", "participants", "shell_piece_order", "kernel_piece_order",
  "least_face_piece_order", "name_kept_by", "section_face_order", "plate_face_history",
  "closed_surface_models", "pattern_names_in_order", "made_component", "link_faces",
  "link_threads", "touching", "keep_removed", "kept_names", "requested_kept_names",
  "split_names", "profile_frame",
]

///|
/// What says how a feature of the kind is worked out and no tool here lets one choose: it stays
/// as the feature has it, there or not.
fn kept_of_kind(kind : String) -> Array[String] {
  match kind {
    "revolve" => ["convention", "join_profile_arcs", "join_profile_curves"]
    "surface_revolve" => ["faced", "stays_surface", "whole_curves"]
    "sweep" | "rib" | "split" => ["whole_curves"]
    "surface_extrude" => ["whole_curves"]
    "surface_sweep" => ["whole_curves", "stays_surface"]
    "loft" => ["measured_spacing", "continuity"]
    "surface_loft" =>
      [
        "measured_spacing", "faced", "stays_surface", "continuity", "sampled_ends",
      ]
    "surface_offset" => ["stays_surface", "corners", "tolerance"]
    "surface_ruled" | "surface_extend" => ["stays_surface"]
    "stitch" => ["allow_open"]
    "delete_face" => ["grow"]
    "thread" => ["continuous_flanks", "cone_tip", "start_on_face"]
    "hole" =>
      [
        "old_surface_start", "from_position", "measure_from", "half_turn_flanks",
        "drilled_then_sized",
      ]
    "box" | "wedge" => ["turn"]
    "scale" => ["keeps_thread_records"]
    _ => []
  }
}

///|
/// Puts the value `from` has at `name` into `to`, or takes it out when it has none.
fn keep_field(
  from : Map[String, Json],
  to : Map[String, Json],
  name : String,
) -> Unit {
  match from.get(name) {
    Some(value) => to[name] = value
    None => to.remove(name)
  }
}

///|
fn object_at(fields : Map[String, Json], name : String) -> Map[String, Json] {
  match fields.get(name) {
    Some(Object(o)) => o
    _ => Map([])
  }
}

///|
/// Whether two features have the same at `name`, or both nothing.
fn same_at(a : Map[String, Json], b : Map[String, Json], name : String) -> Bool {
  a.get(name) == b.get(name)
}

///|
/// How an extrusion's lengths are read, kept while what they are measured from stays.
fn keep_extent(
  old : Map[String, Json],
  made : Map[String, Json],
  kind : String,
) -> Unit {
  let was = object_at(old, "extent")
  let now = object_at(made, "extent").copy()
  if was.get("direction") == Some("symmetric") {
    keep_field(was, now, "convention")
  }
  if now.contains("taper") && !now.contains("corner") {
    keep_field(was, now, "corner")
  }
  if kind == "surface_extrude" {
    if !now.contains("start_offset") {
      keep_field(was, now, "start_offset")
    }
    if same_at(was, now, "direction") &&
      !["to", "to_next", "through_all", "distance2"]
      .iter()
      .any(k => now.contains(k)) {
      keep_field(was, now, "distance2")
      if !now.contains("taper2") {
        keep_field(was, now, "taper2")
      }
    }
  }
  let same_from = same_at(was, now, "from") && same_at(was, now, "from_ref")
  let to_gone = was.contains("to") && !now.contains("to")
  if same_from && !to_gone {
    keep_field(was, now, "from_level")
  }
  if same_from {
    keep_field(was, now, "from_curved_level")
  }
  if same_at(was, now, "to") {
    keep_field(was, now, "to_snapped_face")
    if same_from && same_at(was, now, "to2") {
      keep_field(was, now, "pick_clamped")
    }
  }
  if now.get("through_all") == Some(true) && !now.contains("to") {
    keep_field(was, now, "through_all_by_direction")
  }
  if old.get("operation") == Some("join") &&
    made.get("operation") == Some("join") &&
    (was.contains("to") || was.contains("to2")) &&
    (now.contains("to") || now.contains("to2")) {
    keep_field(was, now, "to_body_apart")
  }
  made["extent"] = Json::object(now)
  if made.get("thin") is Some(Object(thin)) &&
    old.get("thin") is Some(Object(had)) {
    let thin = thin.copy()
    keep_field(had, thin, "whole_curves")
    made["thin"] = Json::object(thin)
  }
}

///|
/// What an edit keeps of the way the feature is worked out, or why it can't be done.
fn keep_ways(
  old : Map[String, Json],
  made : Map[String, Json],
  kind : String,
  name : String,
) -> Unit raise DesignError {
  for field in kept_of_kind(kind) {
    keep_field(old, made, field)
  }
  match kind {
    "extrude" | "surface_extrude" => keep_extent(old, made, kind)
    "split" =>
      if same_at(old, made, "body") && !made.contains("keep_name_at") {
        keep_field(old, made, "keep_name_at")
      }
    "loft" | "surface_loft" => {
      let same = same_at(old, made, "sections")
      for
        mark in [
          ("connectors", "connectors"),
          ("leave", "an end angle or strength"),
        ] {
        if old.get(mark.0) is Some(Array([_, ..]) as had) &&
          !made.contains(mark.0) {
          guard same else {
            raise Invalid(
              "\{name} has \{mark.1} on its old sections, and the sections changed",
            )
          }
          made[mark.0] = had
        }
      }
      if same &&
        ["rails", "rail_fit", "centerline", "connectors", "leave", "crown"]
        .iter()
        .all(field => same_at(old, made, field)) {
        keep_field(old, made, "rails_leaning")
      }
    }
    "thread" =>
      if !(made.get("designation") is Some(String([_, ..]))) {
        keep_field(old, made, "old_auto_size")
      }
    "tab_slot" => {
      let floor = whole(old.get("next_plate_key")).unwrap_or(0)
      if whole(made.get("next_plate_key")).unwrap_or(0) < floor {
        made["next_plate_key"] = id_json(floor)
      }
    }
    "hole" => {
      if old.get("hardware") is Some(Object(_)) {
        raise Invalid("this hole is the mounting hole of its hardware")
      }
      if same_at(old, made, "direction") {
        keep_field(old, made, "mirror_outward")
      }
    }
    "fillet" =>
      if ["radius", "style", "fit", "turn", "tangent_chain"]
        .iter()
        .all(field => same_at(old, made, field)) &&
        list_at(old, "edges").length() == list_at(made, "edges").length() &&
        list_at(old, "faces").length() == list_at(made, "faces").length() {
        keep_field(old, made, "saved_radii")
      }
    _ => ()
  }
}

///|
/// Which input of a feature each is, so that its name goes to the same one of the new
/// definition: its label, but for those of a round, whose label changes with its shape.
fn input_key(
  kind : String,
  fields : Map[String, Json],
  i : Int32,
  label : String,
) -> String {
  guard kind == "fillet" else { return label }
  if i == 0 {
    return "fillet.radius"
  }
  match text_at(object_at(fields, "style"), "type") {
    "spline" => "fillet.control.\{i}"
    "two_distance" if i == 1 => "fillet.distance2"
    "variable" if i >= 2 =>
      match object_at(fields, "style").get("mid") {
        Some(Array(mid)) if mid.get(i - 2) is Some(Array([at, ..])) =>
          "fillet.mid.\{at.stringify()}"
        _ => label
      }
    _ => label
  }
}

///|
/// The key of a gap that a frame's corner has of its own: its lines, in whatever order they are named.
const CORNER_KEY = "frame.member.corner."

///|
/// The keys of the gaps that corners of a frame have of their own, in the order of the inputs: they
/// come before the gap of the whole frame.
fn corner_keys(
  kind : String,
  fields : Map[String, Json],
) -> Array[String] raise DesignError {
  guard kind == "frame_member" else { return [] }
  let out = []
  for corner in list_at(fields, "corners") {
    guard corner is Object(corner) && corner.get("gap") is Some(String(_)) else {
      continue
    }
    let lines = list_at(corner, "members").map(m => {
      match m {
        String(line) => line
        Object(m) => text_at(m, "line")
        _ => ""
      }
    })
    lines.sort()
    out.push(
      CORNER_KEY + Json::array(lines.map(l => Json::string(l))).stringify(),
    )
  }
  out
}

///|
fn value_inputs(
  fields : Map[String, Json],
) -> Array[@inputs.Input] raise DesignError {
  let all = @inputs.inputs(Json::object(fields)) catch {
    e => raise Invalid(e.message())
  }
  all.filter(input => input.role is Value)
}

///|
/// The names `d1`, `d2`, … that nothing in the design has yet, the lowest first.
fn free_input_names(table : Table, count : Int32) -> Array[String] {
  let taken : Set[Int32] = Set([])
  let see = name => {
    let n = number_after("d", name)
    if n > 0 && name == "d\{n}" {
      taken.insert(n)
    }
  }
  for row in table.rows() {
    see(row.name)
  }
  for feature in table.features {
    for name in feature.names {
      see(name)
    }
  }
  let out = []
  let mut n = 1
  while out.length() < count {
    if !taken.contains(n) {
      out.push("d\{n}")
    }
    n += 1
  }
  out
}

///|
/// The names of the inputs of `made`: an input the old definition had too keeps its name, the
/// others get free ones, `in_turn` with none left out between them.
fn matching_names(
  table : Table,
  old : Map[String, Json],
  made : Map[String, Json],
  kind : String,
  in_turn~ : Bool,
) -> Array[String] raise DesignError {
  let keyed = (fields : Map[String, Json]) => {
    let corners = corner_keys(kind, fields)
    let mut gaps = 0
    value_inputs(fields).mapi((i, input) => {
      let mut key = input_key(kind, fields, i, input.label)
      if input.label == "Gap" && corners.get(gaps) is Some(corner) {
        key = corner
        gaps += 1
      }
      (key, input.label, input.kind)
    })
  }
  let before = keyed(old)
  let after = keyed(made)
  let had = names_in(list_at(old, "param_names"))
  let left = []
  for i, input in before {
    if had.get(i) is Some(name) {
      left.push((input, name))
    }
  }
  // The new feature is named while the old one is still there.
  let out = Array::make(after.length(), "")
  for exact in [true, false] {
    for i, input in after {
      if out[i] == "" {
        let same = left.search_by(old => {
          old.0.2 == input.2 &&
          (if exact {
            old.0.0 == input.0
          } else {
            // The gap of a corner that is gone goes to no other.
            old.0.1 == input.1 &&
            !old.0.0.has_prefix(CORNER_KEY) &&
            !input.0.has_prefix(CORNER_KEY)
          })
        })
        if same is Some(k) {
          out[i] = left.remove(k).1
        }
      }
    }
  }
  let free = free_input_names(table, after.length())
  let mut used = 0
  out.mapi((i, name) => {
    if name != "" {
      name
    } else if in_turn {
      used += 1
      free[used - 1]
    } else {
      free[i]
    }
  })
}

///|
/// Whether something in `value` is built on the feature `id`.
fn built_on(value : Json, id : UInt64) -> Bool {
  match value {
    Array(items) => items.any(item => built_on(item, id))
    Object(fields) => {
      for name, value in fields {
        let on = if name is ("feature" | "sketch" | "path_sketch") &&
          value is Number(_) {
          whole(Some(value)) == Some(id)
        } else {
          built_on(value, id)
        }
        if on {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
/// Whether a feature of the kind `made` may take the place of one of the kind `old`: only the
/// forms of one command turn into each other.
fn same_command(old : String, made : String) -> Bool {
  old == made ||
  [
    ["surface_boundary", "surface_network"],
    ["sheet_base", "sheet_contour", "sheet_flange"],
  ]
  .iter()
  .any(forms => forms.contains(old) && forms.contains(made))
}

///|
/// The names of a pattern's copies go with the bodies they are copies of: those of a body it
/// doesn't copy any more are left empty for the next (`keep_pattern_names_with_sources`).
fn names_by_source(old : Map[String, Json], made : Map[String, Json]) -> Unit {
  let before = items_at(old, "bodies")
  let now = items_at(made, "bodies")
  let names = items_at(old, "body_names")
  if old.get("pattern_names_in_order") == Some(true) ||
    before.is_empty() ||
    names.is_empty() ||
    now == before ||
    names.length() % before.length() != 0 {
    return
  }
  let per = names.length() / before.length()
  let out = []
  for body in now {
    match before.search(body) {
      Some(j) => out.append(names[j * per:(j + 1) * per])
      None => out.append(Array::make(per, Json::string("")))
    }
  }
  made["body_names"] = Json::array(out)
}

///|
/// Give the feature `id` another definition: `made`, as a new feature would be added. It stays
/// where it is, with its name, its bodies' names and the names of the inputs it still has.
/// Refused for a definition of another kind and for one built on the feature itself. Whether the
/// feature works as it is now shows when the design is built. `give` names those of its own fields,
/// such as `body_names`, that `made` has anew; with `param_names` new inputs take the next free names.
pub fn Design::redefine_feature(
  self : Design,
  id : UInt64,
  made : NewFeature,
  give~ : Array[String] = [],
) -> Unit raise DesignError {
  self.settle()
  let table = self.table()
  self.check_open(table)
  let (_, features, index) = self.timeline_with(id)
  guard features[index] is Object(old) else {
    raise Invalid("damaged design: feature \{index + 1} is not whole")
  }
  let kind = text_at(old, "type")
  let name = text_at(old, "name")
  guard same_command(kind, made.kind) else {
    raise Invalid("\{name} is not a \{made.kind} feature")
  }
  let fields : Map[String, Json] = made.fields.copy()
  fields["type"] = Json::string(made.kind)
  for field in kept_of_feature {
    if !give.contains(field) {
      keep_field(old, fields, field)
    }
  }
  keep_ways(old, fields, kind, name)
  if kind == "pattern" && !give.contains("body_names") {
    names_by_source(old, fields)
  }
  if built_on(Json::object(fields), id) {
    raise Invalid(
      "\{name} can't be built on itself: pick another plane or face",
    )
  }
  let names = matching_names(
    table,
    old,
    fields,
    made.kind,
    in_turn=give.contains("param_names"),
  )
  if names.is_empty() {
    fields.remove("param_names")
  } else {
    fields["param_names"] = Json::array(names.map(n => Json::string(n)))
  }
  let edits = self.edits()
  let place = edits.find([Key("features"), At(index)])
  edits.changes.push((place, edits.shaped(Json::object(fields), place)))
  self.become(self.with_edits(edits))
}

///|
/// The fields of the feature `id` as the design has them: a copy.
pub fn Design::feature_fields(
  self : Design,
  id : UInt64,
) -> Map[String, Json] raise DesignError {
  self.settle()
  let (_, features, index) = self.timeline_with(id)
  guard features[index] is Object(fields) else {
    raise Invalid("damaged design: feature \{index + 1} is not whole")
  }
  fields
}

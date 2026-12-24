// The steps that bring the features of an older design up to date. Ported from
// `Family::upgrade` of `crates/format/src/lib.rs`, `JSON_STEPS` of `crates/doc/src/format.rs` and
// the files in `crates/doc/src/format/`, one for each step, whose names stand here.
//
// The file keeps the format it has: the steps are taken on what is read for building bodies, and
// the original takes them itself when it opens the file.
//
// Not taken here: what a sketch says by itself (`wire_spaces`, and `v69/equation-curve-degrees`,
// which `@sketch.Sketch::open` takes); what no body depends on (looks, drawings, welds,
// parts lists, configurations); `v57/extrude-to-object-keeps-picked-placements`, which notes
// where the parts stand, as they do while the file is read; and the steps that need the model or
// the profiles of a sketch, which are for whoever builds them: `v62/sheet-edge-names`,
// `v62/sheet-face-names`, `v64/projected-profile-boundaries`, `v76/face-extrude-whole-face`,
// `v78/sheet-edge-names-per-component`, `v85/symmetric-thicken-skin-names`,
// `v87/cut-keep-removed-kept-names`, `v88/symmetric-thicken-nested-copy-names` and
// `v99/patch-3d-loop-arc-names`.

///|
/// One change of the format that rewrites older designs.
priv struct FormatStep {
  /// The format that has it, and its name in `format_pending`; none for the first formats' steps.
  since : UInt32
  name : String
  run : (Map[String, Json], UInt32) -> Unit raise DesignError
}

///|
/// The last format whose steps have no names (`HAND_WRITTEN`).
const HAND_WRITTEN : UInt32 = 22

///|
/// Brings what was read of the design's file, its JSON, up to date in place, for building its
/// bodies; the file and the design stay in the format they have. At any format each component
/// without an occurrence also gets one, at the identity in the component it was made in. Raises
/// for what the original refuses to open, and for what this port can't bring up to date yet.
pub fn Design::take_steps(
  self : Design,
  root : Map[String, Json],
) -> Unit raise DesignError {
  take_format_steps(root, self.format)
  place_unplaced(root)
}

///|
/// The most occurrences a design may have.
const MAX_OCCURRENCES : Int32 = 100000

///|
/// Gives each component that has no occurrence one, in the component it was made in and at the
/// identity, whatever the design's format (`place_unplaced_components` of
/// `crates/doc/src/document.rs`). It is not written to the file, which SolidCraft fills in the
/// same way when it opens it: its id is not one to save.
fn place_unplaced(root : Map[String, Json]) -> Unit raise DesignError {
  let components : Map[UInt64, (String, UInt64)] = Map([])
  let order = []
  let mut next = match id_at(root, "next_id") {
    Some(n) if n > 0 => n
    _ => 1
  }
  let past = (id : UInt64) => if id >= next { next = id + 1 }
  for c in items_at(root, "components") {
    if c is Object(c) && id_at(c, "id") is Some(id) {
      past(id)
      if !components.contains(id) {
        components[id] = (text_at(c, "name"), id_at(c, "parent").unwrap_or(0))
        order.push(id)
      }
    }
  }
  if order.is_empty() {
    return
  }
  for f in features_of(root) {
    if id_at(f, "id") is Some(id) {
      past(id)
    }
  }
  // The components in each, and the names given.
  let children : Map[UInt64, Array[UInt64]] = Map([])
  let placed : Set[UInt64] = Set([])
  let names : Set[String] = Set([])
  let occurrences = items_at(root, "occurrences").copy()
  for o in occurrences {
    if o is Object(o) {
      if id_at(o, "id") is Some(id) {
        past(id)
      }
      let component = id_at(o, "component").unwrap_or(0)
      placed.insert(component)
      children
      .get_or_init(id_at(o, "parent").unwrap_or(0), () => [])
      .push(component)
      names.insert(text_at(o, "name"))
    }
  }
  let unplaced = order.filter(id => !placed.contains(id))
  if unplaced.is_empty() {
    return
  }
  let free : Map[String, Int32] = Map([])
  for id in unplaced {
    guard components.get(id) is Some((name, parent)) && id != 0 else {
      raise Invalid("unknown component \{id}")
    }
    let within = {
      let mut at = parent
      let seen : Set[UInt64] = Set([])
      while at != id && at != 0 && !seen.contains(at) {
        seen.insert(at)
        at = match components.get(at) {
          Some((_, up)) => up
          None => 0
        }
      }
      at == id
    }
    if within ||
      (placed.contains(parent) && holds_component(children, id, parent)) {
      raise Invalid("a component can't contain itself")
    }
    if occurrences.length() >= MAX_OCCURRENCES {
      raise Invalid("too many occurrences")
    }
    let mut k = free.get(name).unwrap_or(1)
    while names.contains("\{name}:\{k}") {
      k += 1
    }
    free[name] = k + 1
    names.insert("\{name}:\{k}")
    placed.insert(id)
    children.get_or_init(parent, () => []).push(id)
    occurrences.push({
      "id": id_json(next),
      "component": id_json(id),
      "parent": id_json(parent),
      "name": "\{name}:\{k}",
      "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
    })
    next += 1
  }
  root["occurrences"] = Json::array(occurrences)
  root["next_id"] = id_json(next)
}

///|
/// Whether component `wanted` is `top` or placed in it, however deep.
fn holds_component(
  children : Map[UInt64, Array[UInt64]],
  top : UInt64,
  wanted : UInt64,
) -> Bool {
  let seen : Set[UInt64] = Set([])
  let stack = [top]
  while stack.pop() is Some(at) {
    if at == wanted {
      return true
    }
    if !seen.contains(at) {
      seen.insert(at)
      stack.append(children.get(at).unwrap_or([]))
    }
  }
  false
}

///|
/// The steps a design lists that was saved while its format was being made.
fn applied_steps(root : Map[String, Json], format : UInt32) -> Array[String]? {
  match root.get("format_pending") {
    Some(Array(names)) if format > HAND_WRITTEN =>
      Some(
        names.filter_map(name => if name is String(s) { Some(s) } else { None }),
      )
    _ => None
  }
}

///|
fn is_due(
  applied : Array[String]?,
  format : UInt32,
  since : UInt32,
  name : String,
) -> Bool {
  match applied {
    Some(names) => since >= format && !names.contains(name)
    None => since > format
  }
}

///|
/// `format` is the format the design is of.
fn take_format_steps(
  root : Map[String, Json],
  format : UInt32,
) -> Unit raise DesignError {
  let applied = applied_steps(root, format)
  for step in format_steps {
    if is_due(applied, format, step.since, step.name) {
      (step.run)(root, format)
    }
  }
}

///|
/// The joints of the assembly.
fn joints_of(root : Map[String, Json]) -> Array[Map[String, Json]] {
  guard root.get("assembly") is Some(Object(assembly)) else { return [] }
  items_at(assembly, "joints").filter_map(j => {
    if j is Object(j) {
      Some(j)
    } else {
      None
    }
  })
}

///|
/// Joints were aligned unless flipped; now they mate unless flipped.
fn joints_mate(root : Map[String, Json], _ : UInt32) -> Unit {
  for j in joints_of(root) {
    j["flip"] = Json::boolean(!is_true(j, "flip"))
  }
}

///|
/// The names of the faces and edges picked in a joint.
fn joint_picks_unsure(json : Json, depth : Int32) -> Unit raise DesignError {
  too_deep(depth)
  match json {
    Object(o) => {
      if text_at(o, "type") is ("face" | "edge") &&
        o.contains("at") &&
        o.get("name") is Some(String(name)) &&
        name != "" &&
        !name.has_prefix("?") {
        o["name"] = Json::string("?\{name}")
      }
      for _, value in o {
        joint_picks_unsure(value, depth + 1)
      }
    }
    Array(items) =>
      for item in items {
        joint_picks_unsure(item, depth + 1)
      }
    _ => ()
  }
}

///|
/// The faces joints and named origins sit on were named from geometry: those names find nothing.
fn joint_faces_unsure(
  root : Map[String, Json],
  _ : UInt32,
) -> Unit raise DesignError {
  let mark = (origin : Json?) => {
    guard origin is Some(Object({ "snap": Object(snap), .. })) &&
      text_at(snap, "type") is ("face_center" | "circle_center") &&
      snap.get("face") is Some(String(name)) &&
      name != "" &&
      !name.has_prefix("?") else {
      return
    }
    snap["face"] = Json::string("?\{name}")
  }
  for j in joints_of(root) {
    mark(j.get("a"))
    mark(j.get("b"))
    joint_picks_unsure(Json::object(j), 0)
  }
  if root.get("assembly") is Some(Object(assembly)) {
    for item in items_at(assembly, "origins") {
      if item is Object(item) {
        mark(item.get("origin"))
      }
    }
  }
}

///|
/// The steps in the order they are taken: by format, then by name.
let format_steps : Array[FormatStep] = [
  { since: 4, name: "", run: always(joints_mate), },
  { since: 5, name: "", run: always(joins_reach_all), },
  { since: 14, name: "", run: joint_faces_unsure, },
  { since: 14, name: "", run: always(pieces_in_shell_order), },
  {
    since: 28,
    name: "two-sided-extrude-direction",
    run: always(two_sides_go_on),
  },
  {
    since: 29,
    name: "face-pieces-by-place",
    run: always((root, _) => mark_all(root, "kernel_piece_order")),
  },
  { since: 40, name: "feature-id-refs", run: features_by_id, },
  { since: 49, name: "join-to-body-apart", run: always(joins_leave_the_end), },
  { since: 49, name: "join-touching-bodies", run: always(joins_make_one_body), },
  { since: 49, name: "thread-ends", run: always(thread_tips), },
  { since: 49, name: "thread-hand", run: thread_hands, },
  { since: 50, name: "thread-nominal-size", run: always(threads_by_drill), },
  {
    since: 51,
    name: "two-sided-extrude-fixed-sides",
    run: always(second_sides_follow),
  },
  {
    since: 53,
    name: "hole-sketch-plane-start",
    run: always(holes_start_on_the_skin),
  },
  {
    since: 56,
    name: "pattern-names-by-source",
    run: always(pattern_names_as_made),
  },
  {
    since: 57,
    name: "sweep-walls-named-along-the-path",
    run: always(names_of_sweeps_dropped),
  },
  {
    since: 58,
    name: "extrude-from-slanted-face",
    run: always(starts_are_level),
  },
  {
    since: 58,
    name: "surface-sweep-exact-spline-path",
    run: always(paths_as_samples),
  },
  { since: 62, name: "sheet-edge-names", run: sheet_edges_by_the_model, },
  { since: 62, name: "sheet-face-names", run: sheet_faces_by_the_model, },
  { since: 62, name: "sheet-hem-gap", run: always(hem_gaps_doubled), },
  {
    since: 62,
    name: "sheet-surface-convert",
    run: always(plates_are_recognized),
  },
  {
    since: 64,
    name: "extrude-from-slanted-to-flat",
    run: always(starts_to_ends_are_level),
  },
  {
    since: 64,
    name: "midplane-old-frame",
    run: always((root, _) => mark_midplanes(Json::object(root))),
  },
  {
    since: 67,
    name: "hole-point-face-roles",
    run: always(hole_faces_unnumbered),
  },
  {
    since: 70,
    name: "mass-volume-and-area-units",
    run: always(mass_and_volume_words),
  },
  {
    since: 70,
    name: "split-pieces-by-their-cut-faces",
    run: always((root, _) => mark_all(root, "least_face_piece_order")),
  },
  {
    since: 75,
    name: "variable-fillet-tangent-chain",
    run: always(varied_rounds_stay),
  },
  {
    since: 76,
    name: "extrude-from-curved-face",
    run: always(starts_are_level_on_rounds),
  },
  { since: 76, name: "plain-face-names", run: always(face_names_are_plain), },
  {
    since: 76,
    name: "through-all-side-by-direction",
    run: always(through_all_by_direction),
  },
  {
    since: 77,
    name: "extend-to-face-edge-picks",
    run: always(ends_on_the_snapped_face),
  },
  {
    since: 77,
    name: "extrude-exact-object-pick",
    run: always(picks_are_clamped),
  },
  { since: 77, name: "lineage-frame-moves", run: always(frames_moved_along), },
  {
    since: 77,
    name: "scale-drops-thread-records",
    run: always(scales_keep_threads),
  },
  { since: 77, name: "thread-series", run: thread_forms, },
  {
    since: 78,
    name: "hole-keeps-explicit-direction",
    run: always(holes_turn_inwards),
  },
  {
    since: 80,
    name: "fillet-auto-mitres-first",
    run: always(auto_turns_sweep),
  },
  {
    since: 81,
    name: "split-face-exact-curves",
    run: always(splits_by_polylines),
  },
  {
    since: 81,
    name: "surface-loft-square-ends",
    run: always(loft_ends_sampled),
  },
  {
    since: 84,
    name: "curve-pick-sides-match-loops",
    run: always(sides_match_loops),
  },
  { since: 85, name: "construction-refs-by-id", run: constructions_by_id, },
  {
    since: 85,
    name: "extrude-reference-points-name-no-face",
    run: always(references_name_no_face),
  },
  {
    since: 85,
    name: "tapped-continuous-flanks",
    run: always(tapped_in_half_turns),
  },
  {
    since: 89,
    name: "sheet-steel-rule-by-name",
    run: always(steel_is_the_first_rule),
  },
  {
    since: 90,
    name: "align-flip-against-plane-or-frame",
    run: always(flips_move_only),
  },
  {
    since: 91,
    name: "anchored-auto-projection-names",
    run: always(anchored_names),
  },
  {
    since: 91,
    name: "hole-tapped-drilled-at-size",
    run: always(tapped_then_sized),
  },
  { since: 91, name: "join-split-names", run: always(join_names_split), },
  { since: 92, name: "box-pick-first-body", run: always(first_boxes_picked), },
  { since: 92, name: "old-kernel-face-frame", run: always(old_face_frames), },
  {
    since: 95,
    name: "surface-loft-sampled-sections",
    run: always(loft_sections_sampled),
  },
  { since: 96, name: "new-profile-one-body", run: always(new_profiles_apart), },
  { since: 97, name: "fold-side-as-before", run: always(folds_as_before), },
  // `v99/corner-join-miter` marks what `corner-join-rip` takes back.
  { since: 99, name: "corner-join-rip", run: always(corners_are_ripped), },
  { since: 99, name: "loft-rails-leaning", run: always(lofts_lean), },
  {
    since: 99,
    name: "offset-faces-whole-split-face",
    run: always(offsets_name_pieces),
  },
  { since: 99, name: "projected-curves-whole", run: always(projections_whole), },
]

///|
/// A step no design makes fail.
fn always(
  run : (Map[String, Json], UInt32) -> Unit,
) -> (Map[String, Json], UInt32) -> Unit raise DesignError {
  (root, format) => run(root, format)
}

///|
/// The features of a design; what isn't one is passed over, as the steps do.
fn features_of(
  root : Map[String, Json],
  kinds? : Array[String],
) -> Array[Map[String, Json]] {
  let out = []
  for f in items_at(root, "features") {
    if f is Object(f) &&
      (match kinds {
        None => true
        Some(kinds) =>
          f.get("type") is Some(String(kind)) && kinds.contains(kind)
      }) {
      out.push(f)
    }
  }
  out
}

///|
fn items_at(fields : Map[String, Json], name : String) -> Array[Json] {
  if fields.get(name) is Some(Array(items)) {
    items
  } else {
    []
  }
}

///|
fn fields_at(fields : Map[String, Json], name : String) -> Map[String, Json]? {
  if fields.get(name) is Some(Object(found)) {
    Some(found)
  } else {
    None
  }
}

///|
fn says(fields : Map[String, Json], name : String) -> Bool {
  !(fields.get(name) is (None | Some(Null)))
}

///|
fn is_true(fields : Map[String, Json], name : String) -> Bool {
  fields.get(name) is Some(True)
}

///|
fn is_text(fields : Map[String, Json], name : String, text : String) -> Bool {
  fields.get(name) is Some(String(found)) && found == text
}

///|
fn mark_all(root : Map[String, Json], mark : String) -> Unit {
  for f in features_of(root) {
    f[mark] = true
  }
}

///|
fn id_json(id : UInt64) -> Json {
  Json::number(id.to_double())
}

///|
/// A field that is an id; `whole` takes none for 0.
fn id_at(fields : Map[String, Json], name : String) -> UInt64? {
  if fields.contains(name) {
    whole(fields.get(name))
  } else {
    None
  }
}

///|
/// `v4_to_v5`: features in designs with components keep reaching every body.
fn joins_reach_all(root : Map[String, Json], _ : UInt32) -> Unit {
  if items_at(root, "components").is_empty() {
    return
  }
  for f in features_of(root) {
    if !is_text(f, "type", "sketch") && !says(f, "participants") {
      f["participants"] = ["*"]
    }
  }
}

///|
/// `v13_to_v14`: the pieces of a body in the order they lie in it. The names that step marks are
/// the ones `build` marks when it reads the features.
fn pieces_in_shell_order(root : Map[String, Json], _ : UInt32) -> Unit {
  mark_all(root, "shell_piece_order")
}

///|
/// The extents of the extrudes, and of the surface extrudes with `surfaces`.
fn extents_of(
  root : Map[String, Json],
  surfaces~ : Bool = false,
) -> Array[Map[String, Json]] {
  let kinds = if surfaces {
    ["extrude", "surface_extrude"]
  } else {
    ["extrude"]
  }
  features_of(root, kinds~).filter_map(f => fields_at(f, "extent"))
}

///|
fn two_sides_go_on(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root, surfaces=true) {
    if says(extent, "distance2") && is_text(extent, "direction", "negative") {
      extent["direction"] = "positive"
    }
  }
}

///|
/// `Document::find_feature`: an id written as a number, then a name in any letter case.
priv struct FeatureNames {
  ids : Set[UInt64]
  by_name : Map[String, UInt64]
}

///|
fn FeatureNames::of(root : Map[String, Json]) -> FeatureNames {
  let ids = Set([])
  let by_name = Map([])
  for f in features_of(root) {
    guard id_at(f, "id") is Some(id) && f.get("name") is Some(String(name)) else {
      continue
    }
    ids.insert(id)
    let name = ascii_lower(name)
    if !by_name.contains(name) {
      by_name[name] = id
    }
  }
  { ids, by_name, }
}

///|
fn ascii_lower(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    out.write_char(c.to_ascii_lowercase())
  }
  out.to_string()
}

///|
fn ascii_upper(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    out.write_char(c.to_ascii_uppercase())
  }
  out.to_string()
}

///|
fn FeatureNames::find(self : FeatureNames, name : String) -> UInt64? {
  let digits = name.strip_prefix("+").unwrap_or(name[:])
  if !digits.is_empty() &&
    digits.length() <= 15 &&
    digits.iter().all(c => c.is_ascii_digit()) {
    let mut id = 0UL
    for c in digits {
      id = id * 10UL + (c.to_int() - '0').to_uint64()
    }
    if self.ids.contains(id) {
      return Some(id)
    }
  }
  self.by_name.get(ascii_lower(name))
}

///|
fn too_deep(depth : Int32) -> Unit raise DesignError {
  if depth > 128 {
    raise Invalid("damaged design: nested too deeply")
  }
}

///|
/// Pattern and mirror seeds and construction planes by id, not by name.
fn features_by_id(
  root : Map[String, Json],
  _ : UInt32,
) -> Unit raise DesignError {
  let names = FeatureNames::of(root)
  let makers = Map([])
  for f in features_of(root) {
    if id_at(f, "id") is Some(id) &&
      f.get("name") is Some(String(name)) &&
      f.get("type") is Some(String(kind)) &&
      !(kind is ("sketch" | "construction_plane")) &&
      !makers.contains(name) {
      makers[name] = id
    }
  }
  fn rewrite(json : Json, skip_axis : Bool, depth : Int32) raise DesignError {
    too_deep(depth)
    match json {
      Object(o) => {
        if is_text(o, "type", "construction") {
          if o.get("name") is Some(String(name)) {
            o.remove("name")
            o["feature"] = id_json(names.find(name).unwrap_or(0))
          }
          return
        }
        for key, value in o {
          if !(skip_axis && key == "axis") {
            rewrite(value, false, depth + 1)
          }
        }
      }
      Array(items) =>
        for item in items {
          rewrite(item, false, depth + 1)
        }
      _ => ()
    }
  }
  for f in features_of(root) {
    let kind = text_at(f, "type")
    if kind is ("pattern" | "mirror") {
      let seeds = items_at(f, "features")
      for i, seed in seeds {
        if seed is String(name) {
          let id = match makers.get(name) {
            Some(id) => id
            None => names.find(name).unwrap_or(0)
          }
          seeds[i] = id_json(id)
        }
      }
    }
    rewrite(Json::object(f), kind is ("revolve" | "surface_revolve"), 0)
  }
}

///|
fn joins_leave_the_end(root : Map[String, Json], format : UInt32) -> Unit {
  if format >= 40 {
    return
  }
  for f in features_of(root, kinds=["extrude"]) {
    if is_text(f, "operation", "join") &&
      fields_at(f, "extent") is Some(extent) &&
      says(extent, "to") {
      extent["to_body_apart"] = true
    }
  }
}

///|
fn joins_make_one_body(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root) {
    if text_at(f, "type")
      is ("combine"
      | "pattern"
      | "mirror"
      | "emboss"
      | "rib"
      | "boss"
      | "snap_fit"
      | "rest") ||
      is_text(f, "operation", "join") {
      f["touching"] = "one_body"
    }
  }
}

///|
fn thread_tips(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["thread"]) {
    if is_text(f, "tip", "chamfer") {
      f["tip"] = "both"
    }
    f.remove("ease_in")
  }
}

///|
fn thread_hands(root : Map[String, Json], _ : UInt32) -> Unit raise DesignError {
  for f in features_of(root, kinds=["hole", "thread"]) {
    match f.get("handedness") {
      None => continue
      Some(String("right")) => ()
      Some(String("left")) => f["hand"] = "left"
      Some(other) =>
        raise Invalid(
          "a thread's `handedness` must be right or left, not \{other.stringify()}",
        )
    }
    f.remove("handedness")
  }
}

///|
fn threads_by_drill(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["thread"]) {
    if !says(f, "designation") {
      f["old_auto_size"] = true
    }
  }
}

///|
fn second_sides_follow(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root, surfaces=true) {
    if says(extent, "distance2") &&
      !says(extent, "to") &&
      !is_true(extent, "through_all") &&
      !is_text(extent, "direction", "symmetric") {
      extent["second_follows_first"] = true
    }
  }
}

///|
fn holes_start_on_the_skin(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["hole"]) {
    if fields_at(f, "points") is Some(points) && !is_true(points, "single") {
      f["old_surface_start"] = true
    }
  }
}

///|
fn pattern_names_as_made(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["pattern"]) {
    if items_at(f, "bodies").length() > 1 &&
      !items_at(f, "body_names").is_empty() {
      f["pattern_names_in_order"] = true
    }
  }
}

///|
/// Links by names of the walls of a sweep along several curves: found by their points again.
fn names_of_sweeps_dropped(root : Map[String, Json], _ : UInt32) -> Unit {
  let sweeps = Set([])
  for f in features_of(root, kinds=["sweep"]) {
    if ["path", "path_edges"].any(key => items_at(f, key).length() > 1) &&
      id_at(f, "id") is Some(id) {
      sweeps.insert(id)
    }
  }
  if sweeps.is_empty() {
    return
  }
  for f in features_of(root) {
    guard fields_at(f, "sketch") is Some(sketch) else { continue }
    for link in items_at(sketch, "links") {
      guard link is Object(link) else { continue }
      for key in ["vertex_name", "edge_name", "face_name"] {
        if key == "face_name" && is_true(link, "auto_face") {
          continue
        }
        if link.get(key) is Some(String(name)) && names_face_of(name, sweeps) {
          link.remove(key)
          if key != "face_name" {
            link["name_dropped"] = true
          }
        }
      }
    }
  }
}

///|
/// Whether a name holds a face of one of these features: `F<id>:`, not after a letter or digit.
fn names_face_of(name : String, ids : Set[UInt64]) -> Bool {
  let chars = name.to_array()
  for i, c in chars {
    guard c == 'F' &&
      !(i > 0 &&
      (chars[i - 1].is_ascii_alphabetic() || chars[i - 1].is_ascii_digit())) else {
      continue
    }
    let mut id = 0UL
    let mut end = i + 1
    while end < chars.length() && end <= i + 16 && chars[end].is_ascii_digit() {
      id = id * 10UL + (chars[end].to_int() - '0').to_uint64()
      end += 1
    }
    let digits = end - i - 1
    if digits > 0 &&
      (digits == 1 || chars[i + 1] != '0') &&
      chars.get(end) == Some(':') &&
      ids.contains(id) {
      return true
    }
  }
  false
}

///|
fn starts_are_level(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root) {
    if says(extent, "from") {
      extent["from_level"] = true
    }
  }
}

///|
fn paths_as_samples(root : Map[String, Json], _ : UInt32) -> Unit {
  let wires : Map[UInt64, Set[String]] = Map([])
  for f in features_of(root) {
    if id_at(f, "id") is Some(id) &&
      !wires.contains(id) &&
      fields_at(f, "sketch") is Some(sketch) &&
      sketch.get("wires") is Some(Array(list)) {
      wires[id] = ids_of(list)
    }
  }
  for f in features_of(root, kinds=["surface_sweep"]) {
    if id_at(f, "path_sketch") is Some(sketch) &&
      wires.get(sketch) is Some(ids) &&
      items_at(f, "path").any(c => c is String(c) && ids.contains(c)) {
      f["spline_as_samples"] = true
    }
  }
}

///|
/// The ids of a list of curves.
fn ids_of(list : Array[Json]) -> Set[String] {
  let ids = Set([])
  for item in list {
    if item is Object({ "id": String(id), .. }) {
      ids.insert(id)
    }
  }
  ids
}

///|
/// A hem's gap was its bend's inner radius, half the space it leaves.
fn hem_gaps_doubled(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["sheet_hem"]) {
    if f.get("gap") is Some(String(gap)) {
      f["gap"] = "2 * (\{gap})"
    }
  }
  guard fields_at(root, "sheet") is Some(sheet) else { return }
  for rule in items_at(sheet, "rules") {
    guard rule is Object(rule) else { continue }
    rule["hem_gap"] = match rule.get("hem_gap") {
      Some(String(gap)) => "2 * (\{gap})"
      _ => "0.02 mm"
    }
  }
}

///|
fn plates_are_recognized(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["sheet_convert"]) {
    if ["bends", "faces", "engrave"].any(key => !items_at(f, key).is_empty()) ||
      text_at(f, "direction") != "" {
      continue
    }
    f.remove("bends")
    f["type"] = "sheet_recognize"
  }
}

///|
fn starts_to_ends_are_level(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root) {
    if says(extent, "from") && says(extent, "to") {
      extent["from_level"] = true
    }
  }
}

///|
fn mark_midplanes(json : Json) -> Unit {
  match json {
    Object(o) => {
      if is_text(o, "type", "midplane") && o.contains("a") && o.contains("b") {
        o["old_frame"] = true
      }
      for key, value in o {
        if key != "metadata" {
          mark_midplanes(value)
        }
      }
    }
    Array(items) =>
      for item in items {
        mark_midplanes(item)
      }
    _ => ()
  }
}

///|
fn hole_faces_unnumbered(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["hole"]) {
    if fields_at(f, "points") is Some(points) && !is_true(points, "single") {
      points["legacy_face_roles"] = true
    }
  }
}

///|
/// Lists the parameters called as `words`, units now. The original gives them other names when it
/// opens an older design (`Document::rename_unit_word_params`), which isn't done here: whoever
/// builds the design finds them listed, and what reads one can't be built.
fn unit_names_listed(words : Array[String], root : Map[String, Json]) -> Unit {
  let named : Set[String] = Set([])
  let note = (name : Json?) => {
    if name is Some(String(name)) {
      named.insert(name)
    }
  }
  for key in ["params", "text_params"] {
    for item in items_at(root, key) {
      if item is Object(item) {
        note(item.get("name"))
      }
    }
  }
  for f in features_of(root) {
    for name in items_at(f, "param_names") {
      note(Some(name))
    }
  }
  let listed = items_at(root, "unit_word_params").copy()
  for word in words {
    if named.contains(word) && !listed.contains(Json::string(word)) {
      listed.push(Json::string(word))
    }
  }
  if !listed.is_empty() {
    root["unit_word_params"] = Json::array(listed)
  }
}

///|
/// The words format 70 made units.
let mass_and_volume_units : Array[String] = [
  "g", "kg", "lb", "ml", "mm\u{b3}", "cm\u{b3}", "m\u{b3}", "in\u{b3}", "ft\u{b3}",
  "mm\u{b2}", "cm\u{b2}", "m\u{b2}", "in\u{b2}", "ft\u{b2}",
]

///|
fn mass_and_volume_words(root : Map[String, Json], _ : UInt32) -> Unit {
  unit_names_listed(mass_and_volume_units, root)
}

///|
/// The parameters of an older design whose names became units after it was saved.
fn unit_words(root : Map[String, Json], format : UInt32) -> Array[String] {
  if !is_due(
      applied_steps(root, format),
      format,
      70,
      "mass-volume-and-area-units",
    ) {
    return []
  }
  let listed : Map[String, Json] = Map([])
  for key in ["params", "text_params", "features"] {
    if root.get(key) is Some(value) {
      listed[key] = value
    }
  }
  unit_names_listed(mass_and_volume_units, listed)
  items_at(listed, "unit_word_params").filter_map(word => {
    if word is String(word) {
      Some(word)
    } else {
      None
    }
  })
}

///|
fn varied_rounds_stay(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["fillet"]) {
    if fields_at(f, "style")
      is Some({ "type": String("variable" | "spline"), .. }) {
      f["tangent_chain"] = false
    }
  }
}

///|
fn starts_are_level_on_rounds(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root) {
    if says(extent, "from") {
      extent["from_curved_level"] = true
    }
  }
}

///|
fn face_names_are_plain(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root) {
    if !items_at(f, "face_names").is_empty() {
      f["plain_face_names"] = true
    }
  }
}

///|
fn through_all_by_direction(root : Map[String, Json], format : UInt32) -> Unit {
  if format >= 52 {
    return
  }
  for extent in extents_of(root) {
    if is_true(extent, "through_all") && !says(extent, "to") {
      extent["through_all_by_direction"] = true
    }
  }
}

///|
fn ends_on_the_snapped_face(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root) {
    if is_true(extent, "extend_to_face") && says(extent, "to") {
      extent["to_snapped_face"] = true
    }
  }
}

///|
fn picks_are_clamped(root : Map[String, Json], _ : UInt32) -> Unit {
  for extent in extents_of(root) {
    if ["to", "from", "to2"].any(key => says(extent, key)) {
      extent["pick_clamped"] = true
    }
  }
}

///|
/// Formats 75 and 76 measured the frame of a face held by its name with its body's moves.
fn frames_moved_along(root : Map[String, Json], format : UInt32) -> Unit {
  fn mark(json : Json, depth : Int32) {
    if depth > 64 {
      return
    }
    match json {
      Object(o) => {
        if fields_at(o, "anchor") is Some(anchor) &&
          anchor.get("target")
          is Some(
            Object(
              { "certificate": Object({ "kind": String("lineage"), .. }), .. },
            ),
          ) {
          anchor["moved_frame"] = true
        }
        for key, value in o {
          if !(key is ("anchor" | "sketch")) {
            mark(value, depth + 1)
          }
        }
      }
      Array(items) =>
        for item in items {
          mark(item, depth + 1)
        }
      _ => ()
    }
  }

  if format >= 75 && root.get("features") is Some(features) {
    mark(features, 0)
  }
}

///|
fn scales_keep_threads(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["scale"]) {
    f["keeps_thread_records"] = true
  }
}

///|
fn holes_turn_inwards(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["hole"]) {
    f["mirror_outward"] = true
  }
}

///|
fn auto_turns_sweep(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["fillet"]) {
    if is_text(f, "turn", "auto") {
      f["turn"] = "swept"
    }
  }
}

///|
fn splits_by_polylines(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["split_face"]) {
    if says(f, "sketch") &&
      !is_true(f, "loops") &&
      items_at(f, "wires").is_empty() {
      f["drawn_polylines"] = true
    }
  }
}

///|
/// Whether an end of a surface loft goes on smoothly.
fn is_smooth(f : Map[String, Json]) -> Bool {
  items_at(f, "continuity").any(g => g is String(g) && ascii_lower(g) != "g0")
}

///|
fn loft_ends_sampled(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["surface_loft"]) {
    if is_smooth(f) {
      f["sampled_ends"] = true
    }
  }
}

///|
fn references_name_no_face(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["extrude", "surface_extrude"]) {
    guard fields_at(f, "extent") is Some(extent) else { continue }
    let names = items_at(f, "face_names")
    let to = says(extent, "to")
    if says(extent, "from") && says(extent, "from_ref") {
      let at = if to { 1 } else { 0 }
      if at < names.length() {
        names.remove(at) |> ignore
      }
    }
    if to && says(extent, "to_ref") && !names.is_empty() {
      names.remove(0) |> ignore
    }
  }
}

///|
/// The modelled tapped holes.
fn tapped_holes(root : Map[String, Json]) -> Array[Map[String, Json]] {
  features_of(root, kinds=["hole"]).filter(f => {
    f.get("thread") is Some(String(_)) && is_true(f, "modeled")
  })
}

///|
fn tapped_in_half_turns(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in tapped_holes(root) {
    f["half_turn_flanks"] = true
  }
}

///|
fn tapped_then_sized(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in tapped_holes(root) {
    f["drilled_then_sized"] = true
  }
}

///|
/// The name of the rule sheets had when they named none (`STEEL_RULE_NAME`).
const STEEL_RULE : String = "Steel (mm)"

///|
fn steel_is_the_first_rule(root : Map[String, Json], _ : UInt32) -> Unit {
  guard fields_at(root, "sheet") is Some(sheet) else { return }
  let names = items_at(sheet, "rules").filter_map(rule => {
    if rule is Object({ "name": String(name), .. }) {
      Some(name)
    } else {
      None
    }
  })
  guard names is [first, ..] && !names.contains(STEEL_RULE) else { return }
  for
    f in features_of(root, kinds=[
      "sheet_base", "sheet_contour", "sheet_convert", "sheet_surface_convert", "sheet_recognize",
    ]) {
    if is_text(f, "rule", STEEL_RULE) {
      f["rule"] = Json::string(first)
    }
  }
  if is_text(sheet, "active", STEEL_RULE) {
    sheet.remove("active")
  }
}

///|
fn flips_move_only(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["align"]) {
    if is_true(f, "flip") &&
      ["from_plane", "to_plane", "from_frame", "to_frame"].any(key => {
        says(f, key)
      }) {
      f["flip_moves_only"] = true
    }
  }
}

///|
/// The outline of the face a sketch is on takes the exact name the sketch has for it.
fn anchored_names(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["sketch"]) {
    guard f.get("plane")
      is Some(
        Object(
          {
            "anchor": Object(
              {
                "target": Object(
                  {
                    "certificate": Object(_),
                    "name": String(name),
                    "body": String(body),
                    ..
                  },
                ),
                ..
              },
            ),
            ..
          },
        ),
      ) &&
      fields_at(f, "sketch") is Some(sketch) else {
      continue
    }
    for link in items_at(sketch, "links") {
      if link is Object(link) &&
        is_true(link, "auto_face") &&
        fields_at(link, "source") is Some(source) &&
        is_text(source, "type", "face") &&
        is_text(source, "body", body) &&
        is_text(link, "face_name", "?\{name}") {
        link["face_name"] = Json::string(name)
      }
    }
  }
}

///|
fn join_names_split(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root) {
    let names = items_at(f, "body_names")
    if !names.is_empty() &&
      is_text(f, "operation", "join") &&
      (
        !(f.get("touching") is Some(String(_))) ||
        is_text(f, "touching", "separate")
      ) &&
      !is_text(f, "type", "pattern") &&
      items_at(f, "split_names").is_empty() {
      f["split_names"] = Json::array(names.copy())
    }
  }
}

///|
fn first_boxes_picked(root : Map[String, Json], _ : UInt32) -> Unit {
  let picks = ["faces", "face", "edges", "position", "points", "features"]
  let ids = []
  for f in features_of(root) {
    if !says(f, "body") &&
      picks.any(key => says(f, key)) &&
      id_at(f, "id") is Some(id) {
      ids.push(id_json(id))
    }
  }
  if !ids.is_empty() {
    root["first_box_picks"] = Json::array(ids)
  }
}

///|
/// The kernel of formats up to 48 gave the sketches on faces other frames.
fn old_face_frames(root : Map[String, Json], format : UInt32) -> Unit {
  fn mark(json : Json, depth : Int32) {
    if depth > 128 {
      return
    }
    match json {
      Object(o) => {
        if is_text(o, "type", "face") && fields_at(o, "anchor") is Some(anchor) {
          anchor["old_kernel_frame"] = true
        }
        for key, value in o {
          if !(key
            is ("sketch"
            | "meshes"
            | "step"
            | "configs"
            | "appearances"
            | "materials")) {
            mark(value, depth + 1)
          }
        }
      }
      Array(items) =>
        for item in items {
          mark(item, depth + 1)
        }
      _ => ()
    }
  }

  if format <= 48 {
    mark(Json::object(root), 0)
  }
}

///|
/// Surface lofts through 3D curves of sketches, without rails or smooth ends, went through points
/// of their curves.
fn loft_sections_sampled(root : Map[String, Json], _ : UInt32) -> Unit {
  let planar : Map[UInt64, Set[String]] = Map([])
  for f in features_of(root) {
    guard id_at(f, "id") is Some(id) && fields_at(f, "sketch") is Some(sketch) else {
      continue
    }
    let wires = ids_of(items_at(sketch, "wires"))
    let all = planar.get(id).unwrap_or(Set([]))
    for curve in ids_of(items_at(sketch, "curves")) {
      if !wires.contains(curve) {
        all.insert(curve)
      }
    }
    planar[id] = all
  }
  for f in features_of(root, kinds=["surface_loft"]) {
    guard items_at(f, "rails").is_empty() &&
      !is_smooth(f) &&
      !says(f, "sampled_sections") else {
      continue
    }
    let sections = items_at(f, "sections")
    guard sections.all(s => !(s is Object(s) && says(s, "body"))) else {
      continue
    }
    let in_space = sections.any(s => {
      guard s is Object(s) else { return false }
      let flat = id_at(s, "sketch").bind(id => planar.get(id))
      items_at(s, "curves").any(c => {
        c is String(c) && !(flat is Some(flat) && flat.contains(c))
      })
    })
    if in_space {
      f["sampled_sections"] = true
    }
  }
}

///|
fn new_profiles_apart(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["extrude", "revolve", "sweep"]) {
    if (
        !(f.get("operation") is Some(String(_))) ||
        is_text(f, "operation", "new_body")
      ) &&
      is_text(f, "touching", "one_body") {
      f.remove("touching")
    }
  }
}

///|
fn folds_as_before(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["sheet_fold"]) {
    if !says(f, "stays") && !says(f, "fixed") {
      f["side_as_before"] = true
    }
  }
}

///|
fn corners_are_ripped(root : Map[String, Json], _ : UInt32) -> Unit {
  let rip = (corner : Map[String, Json]) => {
    // What says no kind and has both panels gets one (`corner-join-miter`).
    let paired = corner.contains("covering") && corner.contains("covered")
    if is_text(corner, "kind", "miter") ||
      (paired && !(corner.get("kind") is Some(String(_)))) {
      corner["kind"] = "butt"
    }
  }
  for f in features_of(root, kinds=["sheet_corner_join", "sheet_flange"]) {
    if is_text(f, "type", "sheet_corner_join") {
      rip(f)
    } else {
      for corner in items_at(f, "corners") {
        if corner is Object(corner) {
          rip(corner)
        }
      }
    }
  }
}

///|
fn lofts_lean(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["loft", "surface_loft"]) {
    if items_at(f, "rails").length() > 2 && !says(f, "rails_leaning") {
      f["rails_leaning"] = true
    }
  }
}

///|
fn offsets_name_pieces(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root, kinds=["offset_face"]) {
    if !items_at(f, "face_names").is_empty() {
      f["piece_face_names"] = true
    }
  }
}

///|
fn projections_whole(root : Map[String, Json], _ : UInt32) -> Unit {
  for f in features_of(root) {
    guard fields_at(f, "sketch") is Some(sketch) else { continue }
    for link in items_at(sketch, "links") {
      if link is Object(link) &&
        fields_at(link, "source") is Some(source) &&
        is_text(source, "type", "on_surface") {
        source["whole"] = true
      }
    }
  }
}

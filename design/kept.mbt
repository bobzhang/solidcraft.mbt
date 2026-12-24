// The sizes a design's reduced rounds were saved with: a fillet that may take a smaller radius
// where its own doesn't fit keeps the one it got then, and the file has it in its model cache.
// Ported from `rounds_in_records` and `recorded_round` of `crates/doc/src/saved_radii.rs`, and
// from `keep_saved_radii` and `standing` of `crates/io/src/design.rs` and
// `crates/io/src/design/native_cache.rs`.
//
// Unlike the original this doesn't ask whether another version wrote the cache: the size this one
// wrote is the size it finds. The original says of a fillet whose size isn't in the file that it
// may be another than it was; that isn't said here.

///|
/// The radii a fillet was saved with.
#derive(Eq, Debug)
pub struct KeptRound {
  /// The version of SolidCraft that saved them, as it calls itself, or empty.
  by : String
  /// The middle of each edge it rounded, and the radius that got: finite numbers, the radius more
  /// than 0. Whether they are those of the edges the fillet has is for the reader to check.
  edges : Array[((Double, Double, Double), Double)]
}

///|
/// The largest model cache that is read (`MIN_MANIFEST`).
const MAX_MANIFEST : Int32 = 32 << 20

///|
/// The most edges a fillet can have picked.
const MAX_ROUNDED : Int32 = 100000

///|
/// The radii the file has for the fillets that may reduce theirs (`fit: reduce`) and weren't
/// suppressed, by the fillet's id. None once the design was changed: whoever needs them later takes
/// them when it is opened. The file's cache is read for such a fillet only, and one that is
/// missing, damaged, too large, of a signed file or of another design holds none.
pub fn Design::kept_rounds(self : Design) -> Map[UInt64, KeptRound] {
  let none = Map([])
  guard self.archive is Some(archive) &&
    !self.is_edited() &&
    self.text.contains("\"reduce\"") &&
    !archive.entries.any(e => e.name.has_prefix("provenance/")) &&
    archive.entries.any(e => e.name == "cache/model.json") else {
    return none
  }
  self.rounds_of(archive) catch {
    _ => none
  }
}

///|
/// Whether the design is another than its file's.
pub fn Design::is_edited(self : Design) -> Bool {
  self.edited || !self.pending().is_empty()
}

///|
fn Design::rounds_of(
  self : Design,
  archive : @zip.Archive,
) -> Map[UInt64, KeptRound] raise DesignError {
  let out = Map([])
  guard parse(text_part(archive, "container.json", 4096))
    is Object({ "format": String("solidcraft-container/1"), .. }) else {
    return out
  }
  guard parse(self.text) is Object(root) else { return out }
  let wanted = Set([])
  for f in list_at(root, "features") {
    if f is Object({ "id": id, .. } as f) &&
      may_reduce(f) &&
      whole(Some(id)) is Some(id) &&
      !(f.get("suppressed") is Some(True)) {
      wanted.insert(id)
    }
  }
  if wanted.is_empty() {
    return out
  }
  guard parse(text_part(archive, "cache/model.json", MAX_MANIFEST))
    is Object(
      {
        "format": String(format),
        "producer": String("solidcraft-truck-adapter/4"),
        "kernel": String("solidcore"),
        "document": String(of),
        "model": Object(model),
        ..
      } as manifest,
    ) &&
    format == model_format(model) &&
    of == sha256(@utf8.encode(self.text)) else {
    return out
  }
  let by = match manifest.get("app") {
    Some(String(by)) => by
    _ => ""
  }
  let states = list_at(model, "states")
  for f in list_at(model, "features") {
    if f is Object({ "id": id, "state": state, .. }) &&
      whole(Some(id)) is Some(id) &&
      wanted.contains(id) &&
      whole(Some(state)) is Some(state) &&
      state < states.length().to_uint64() &&
      states[state.to_int()] is Object(state) &&
      recorded_round(state, id) is Some(edges) {
      out[id] = { by, edges, }
    }
  }
  out
}

///|
/// The format of a cache with these records.
fn model_format(records : Map[String, Json]) -> String {
  let has = key => records.get(key) is Some(Number(1, ..))
  let format = "solidcraft-model-cache/10"
  match (has("rib_draft_records"), has("rib_new_body_records")) {
    (true, true) => format + "+rib-draft+rib-new-body"
    (true, false) => format + "+rib-draft"
    (false, true) => format + "+rib-new-body"
    (false, false) => format
  }
}

///|
/// The round of feature `id` in its state: an edge's middle for each radius.
fn recorded_round(
  state : Map[String, Json],
  id : UInt64,
) -> Array[((Double, Double, Double), Double)]? {
  let own = key => {
    match state.get(key) {
      Some(Object(all)) =>
        match all.get(id.to_string()) {
          Some(Array(items)) => Some(items)
          _ => None
        }
      _ => None
    }
  }
  guard own("fitted") is Some(radii) &&
    own("blend_edges") is Some(points) &&
    radii.length() == points.length() &&
    radii.length() is (1..<=MAX_ROUNDED) else {
    return None
  }
  let finite = (x : Double) => !x.is_nan() && !x.is_inf()
  let out = []
  for i, r in radii {
    guard r is Number(r, ..) &&
      finite(r) &&
      r > 0 &&
      points[i] is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) &&
      finite(x) &&
      finite(y) &&
      finite(z) else {
      return None
    }
    out.push(((x, y, z), r))
  }
  Some(out)
}

///|
/// The design with the field `saved_radii` of these fillets, by their ids: the sizes they were
/// saved with, which a fillet with `fit: reduce` keeps while it rounds the same. A fillet that is
/// gone, or is of another kind now, is passed over. (`Document::keep_saved_radii`, which puts them
/// there as soon as it opens a file.)
fn Design::with_saved_radii(
  self : Design,
  saved : Map[UInt64, Json],
) -> Design raise DesignError {
  if saved.is_empty() {
    return self
  }
  guard parse(self.text) is Object(root) else { return self }
  let edits = self.edits()
  for i, f in list_at(root, "features") {
    if f is Object({ "id": id, .. } as f) &&
      whole(Some(id)) is Some(id) &&
      saved.get(id) is Some(value) &&
      may_reduce(f) &&
      f.get("saved_radii") != Some(value) {
      edits.set_field([Key("features"), At(i)], "saved_radii", value)
    }
  }
  if edits.changes.is_empty() {
    self
  } else {
    self.with_edits(edits)
  }
}

///|
/// Whether the feature is a fillet that takes a smaller radius where its own doesn't fit.
fn may_reduce(f : Map[String, Json]) -> Bool {
  f is { "type": String("fillet"), "fit": String("reduce"), .. } &&
  f.get("style") is (None | Some(Object({ "type": String("constant"), .. })))
}

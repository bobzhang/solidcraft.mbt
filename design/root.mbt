// The design as one value, for changes that touch many of its records at once, such as those of
// its components. Only what differs is written into the file's text.

///|
/// All of the design's file as JSON, numbers as the file spells them. Every component has a
/// placement in it: a design of an older version may lack them, and gets them written first.
pub fn Design::root(self : Design) -> Map[String, Json] raise DesignError {
  self.write_missing_occurrences()
  self.settle()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  root
}

///|
/// Make the design what `root` says, which `Design::root` gave and the caller changed. The
/// features stay the same ones in the same order; their fields may differ.
pub fn Design::take_root(
  self : Design,
  root : Map[String, Json],
) -> Unit raise DesignError {
  let had = self.root()
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: what is changed here may not fit it",
    )
  }
  self.check_open(self.table())
  self.check_places()
  let edits = self.edits()
  let ids = list_at(had, "features").map(f => feature_id(f))
  let features = list_at(root, "features")
  guard features.map(f => feature_id(f)) == ids else {
    raise Invalid("these are the features of another design")
  }
  write_fields(edits, [], had, root, but="features")
  for i, f in list_at(had, "features") {
    if f != features[i] && f is Object(before) && features[i] is Object(after) {
      write_fields(edits, [Key("features"), At(i)], before, after)
    }
  }
  if !edits.changes.is_empty() {
    self.become(self.with_edits(edits))
  }
}

///|
fn feature_id(f : Json) -> UInt64? {
  if f is Object(f) {
    whole(f.get("id"))
  } else {
    None
  }
}

///|
/// The fields that `after` has otherwise than `before`, at `path`.
fn write_fields(
  edits : Edits,
  path : Array[@inputs.Step],
  before : Map[String, Json],
  after : Map[String, Json],
  but~ : String = "",
) -> Unit raise DesignError {
  edits.thin_object(path, name => name != but && !after.contains(name))
  for name, value in after {
    if name != but && before.get(name) != Some(value) {
      edits.set_field(path, name, value)
    }
  }
}

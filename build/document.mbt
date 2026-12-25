// The design as its file says it, as far as this package reads it: the features'
// fields, the parameters' values, components and their placements. Ported from
// `crates/doc/src/document.rs`, with the steps of `crates/doc/src/format/` that change
// what these fields mean in an older design.

///|
/// A feature of the timeline.
priv struct Feature {
  id : UInt64
  name : String
  kind : String
  /// The component it is in: 0 is the design itself.
  component : UInt64
  suppressed : Bool
  /// The names its bodies were given.
  body_names : Array[String]
  /// Its fields.
  fields : Map[String, Json]
}

///|
/// A component put in another.
priv struct Occurrence {
  id : UInt64
  name : String
  component : UInt64
  parent : UInt64
  transform : Placement
  /// Where it was made, when a step of the timeline captured it elsewhere.
  base : Placement?
}

///|
priv struct Document {
  /// The number of its format: what older ones left out means what it meant then.
  format : UInt32
  features : Array[Feature]
  /// Where each id is in `features`.
  index : Map[UInt64, Int32]
  /// How many features are not rolled back.
  marker : Int32
  /// Names of bodies that renaming freed: not given again.
  reserved_body_names : Array[String]
  occurrences : Array[Occurrence]
  /// The components whose place was asked for since it was last emptied.
  looked : Set[UInt64]
  /// The parameters' values, with the design's length under `DESIGN_LEN`.
  values : Map[String, @expr.Value]
  /// Why the other parameters have none.
  errors : Map[String, String]
  root : Map[String, Json]
  /// Where flexible occurrences show their parts at the marker, when that is not as in `root`.
  mut poses : Array[@joints.PlacedPose]?
}

///|
/// What the links keep of their designs, and where flexible occurrences show their parts.
fn Document::linked(
  self : Document,
) -> (Array[@joints.LinkTree], Array[@joints.PlacedPose]) raise @joints.JointError {
  let (trees, poses) = @joints.read_linked(self.root)
  (trees, self.poses.unwrap_or(poses))
}

///|
/// The largest design in a package, as `design` reads it.
const MAX_DESIGN : Int32 = 256 << 20

///|
/// The whole number `json` is.
fn whole(json : Json?) -> UInt64? {
  match json {
    Some(Number(_, repr=Some(repr))) => {
      let n = @string.parse_uint64(repr) catch { _ => return None }
      Some(n)
    }
    Some(Number(x, ..)) if x >= 0 && x <= 9007199254740991.0 && x == x.floor() =>
      Some(x.to_uint64())
    _ => None
  }
}

///|
/// The field `name`, `None` for null too.
fn field(fields : Map[String, Json], name : String) -> Json? {
  match fields.get(name) {
    Some(Null) | None => None
    value => value
  }
}

///|
fn is_on(fields : Map[String, Json], name : String) -> Bool {
  fields.get(name) is Some(True)
}

///|
fn list_in(fields : Map[String, Json], name : String) -> Array[Json] {
  match fields.get(name) {
    Some(Array(items)) => items
    _ => []
  }
}

///|
/// The texts of a list, `None` when it holds something else.
fn texts(json : Json) -> Array[String]? {
  guard json is Array(items) else { return None }
  let out = []
  for item in items {
    guard item is String(s) else { return None }
    out.push(s)
  }
  Some(out)
}

///|
/// The JSON of the design's file.
fn root_of(
  design : @design.Design,
) -> Map[String, Json] raise @design.DesignError {
  let bytes = design.save()
  let text = if bytes is [.. b"PK\x03\x04", ..] {
    let archive = @zip.Archive::open(bytes) catch {
      e => raise Invalid("design container: \{e}")
    }
    guard archive.entries.search_by(e => e.name == "document.json") is Some(at) else {
      raise Invalid("design container: missing document.json")
    }
    archive.read(archive.entries[at], MAX_DESIGN) catch {
      e => raise Invalid("design container: \{e}")
    }
  } else {
    bytes
  }
  let text = match text {
    [.. b"\xEF\xBB\xBF", .. rest] => rest
    _ => text[:]
  }
  let text = @utf8.decode(text) catch {
    _ => raise Invalid("design file is not UTF-8 JSON")
  }
  // `design` opened it: it nests no deeper than `parse` can go.
  let json = @json.parse(text, preserve_number_repr=true) catch {
    e => raise Invalid("not a SolidCraft design: \{e}")
  }
  guard json is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  root
}

///|
fn Document::read(
  design : @design.Design,
) -> Document raise @design.DesignError {
  let root = root_of(design)
  design.take_steps(root)
  let features = []
  let index = Map([])
  for i, item in list_in(root, "features") {
    guard item is Object(fields) &&
      fields.get("type") is Some(String(kind)) &&
      whole(fields.get("id")) is Some(id) else {
      raise Invalid("damaged design: feature \{i + 1} is not whole")
    }
    let fields = if design.format < 14 {
      with_older_names_marked(fields, kind)
    } else {
      fields
    }
    if !index.contains(id) {
      index[id] = features.length()
    }
    features.push({
      id,
      name: match fields.get("name") {
        Some(String(name)) => name
        _ => ""
      },
      kind,
      component: whole(fields.get("component")).unwrap_or(0),
      suppressed: is_on(fields, "suppressed"),
      body_names: match fields.get("body_names") {
        Some(names) => texts(names).unwrap_or([])
        None => []
      },
      fields,
    })
  }
  let marker = match field(root, "marker") {
    Some(marker) =>
      match whole(Some(marker)) {
        Some(n) if n < features.length().to_uint64() => n.to_int()
        _ => features.length()
      }
    None => features.length()
  }
  let occurrences = []
  for item in list_in(root, "occurrences") {
    guard item is Object(fields) &&
      whole(fields.get("component")) is Some(component) &&
      fields.get("transform") is Some(transform) &&
      Placement::read(transform) is Some(transform) else {
      raise Invalid("damaged design: a component's placement is not whole")
    }
    occurrences.push({
      id: whole(fields.get("id")).unwrap_or(0),
      name: match fields.get("name") {
        Some(String(name)) => name
        _ => ""
      },
      component,
      parent: whole(fields.get("parent")).unwrap_or(0),
      transform,
      base: match field(fields, "base_transform") {
        Some(base) => Placement::read(base)
        None => None
      },
    })
  }
  match root.get("body_offsets") {
    None => ()
    Some(Object(offsets)) if offsets
      .values()
      .all(o => Placement::read(o) is Some(_)) => ()
    _ => raise Invalid("damaged design: a body's own placement is not whole")
  }
  let (values, errors) = parameter_values(design, root)
  {
    format: design.format,
    features,
    index,
    marker,
    reserved_body_names: match root.get("reserved_body_names") {
      Some(names) => texts(names).unwrap_or([])
      None => []
    },
    occurrences,
    looked: Set([]),
    values,
    errors,
    root,
    poses: None,
  }
}

///|
/// Every parameter's exact value, or why it has none. The list `design` gives has values
/// as they are shown, rounded, so they are worked out again from its expressions
/// (`Document::eval_params` of `crates/doc/src/params.rs`).
fn parameter_values(
  design : @design.Design,
  root : Map[String, Json],
) -> (Map[String, @expr.Value], Map[String, String]) raise @design.DesignError {
  let units = match root.get("units") {
    Some(String(units)) => units
    _ => "mm"
  }
  let scale = match @expr.unit_info(units) {
    Some((Length, scale)) => scale
    _ => 1.0
  }
  // The unit of an input that is not a bare number, when that is not mm.
  let design_unit = units.trim().to_owned()
  let input_unit = if @expr.unit_info(design_unit) is Some((Length, _)) &&
    design_unit != "mm" {
    Some(design_unit)
  } else {
    None
  }
  let defs : Array[@expr.ParamDef] = []
  let errors = Map([])
  let mut measured = false
  for row in design.parameters() {
    if row.text is Some(_) {
      continue
    }
    if row.error is Some(why) {
      errors[row.name] = why
    }
    match row.source {
      Driven => measured = true
      Input =>
        defs.push({
          name: row.name,
          expr: row.expression,
          unit: match input_unit {
            Some(unit) if row.unit == "mm" && !@expr.is_literal(row.expression) =>
              unit
            _ => row.unit
          },
        })
      User | Dimension =>
        defs.push({ name: row.name, expr: row.expression, unit: row.unit, })
    }
  }
  let driven = Map([])
  let unavailable = Map([])
  if measured {
    for i in 0..<design.sketches.length() {
      for c in design.sketch(i).sketch.constraints {
        if c.driven && c.driven_param is Some(name) && !driven.contains(name) {
          if errors.get(name) is Some(why) {
            unavailable[name] = why
          } else if c.kind.value() is Some(v) {
            driven[name] = if c.kind.is_angle() {
              @expr.Value::angle(v)
            } else {
              @expr.Value::length(v)
            }
          }
        }
      }
    }
  }
  let (values, found) = @expr.eval_params(defs, scale, driven~, unavailable~)
  for name, why in found {
    errors[name] = why
  }
  for name in errors.keys() {
    values.remove(name)
  }
  values[@sketch.DESIGN_LEN] = @expr.Value::length(scale)
  (values, errors)
}

///|
/// The number `e` comes to, as a value of `kind` (`val` of `crates/doc/src/eval.rs`): in
/// a length that is not a bare number, one beside a parameter is in the design's unit.
fn Document::val(
  self : Document,
  e : String,
  kind : @expr.Kind,
) -> Double raise Failure {
  let scale = match self.values.get(@sketch.DESIGN_LEN) {
    Some(v) => v.v
    None => 1.0
  }
  let defaults = if kind is Length && scale != 1.0 && !@expr.is_literal(e) {
    { ..@expr.Defaults::default(), len: scale, }
  } else {
    @expr.Defaults::default()
  }
  let mut failed = None
  let value = @expr.eval_with(
    e,
    name => {
      match self.values.get(name) {
        Some(v) => v
        None => {
          if self.errors.get(name) is Some(why) {
            failed = Some((name, why))
          }
          raise @expr.ExprError("unknown parameter `\{name}`")
        }
      }
    },
    defaults~,
  ) catch {
    why =>
      match failed {
        Some((name, why)) => {
          self.check_unit_words()
          raise Invalid("parameter `\{name}`: \{why}")
        }
        None => {
          self.check_unit_words()
          raise Expression(why.message())
        }
      }
  }
  value.to_kind(kind, defaults~) catch {
    why => {
      self.check_unit_words()
      raise Expression(why.message())
    }
  }
}

///|
/// An older design may have parameters with names that are units now, which the original gives
/// other names: an expression that fails there isn't the design's fault.
fn Document::check_unit_words(self : Document) -> Unit raise Failure {
  if list_in(self.root, "unit_word_params") is [String(word), ..] {
    raise NotCovered(
      "an expression of an older design with a parameter called `\{word}`, a unit now,",
    )
  }
}

///|
fn Document::feature(self : Document, id : UInt64) -> Feature? {
  match self.index.get(id) {
    Some(i) => self.features.get(i)
    None => None
  }
}

///|
/// The feature an old design names: an id written as a number, else the first of that name
/// whatever its case (`FeatureIndex::find_feature` of `format/v40/feature-id-refs.rs`).
fn Document::find_feature(self : Document, name : String) -> UInt64 {
  let id = @string.parse_uint64(name) catch { _ => 0 }
  if self.index.contains(id) {
    return id
  }
  let wanted = name.to_lower()
  match self.features.search_by(f => f.name.to_lower() == wanted) {
    Some(i) => self.features[i].id
    None => 0
  }
}

///|
/// The bodies the patterns of bodies among these features copy, through patterns of patterns
/// (`collect_pattern_seed_bodies`).
fn Document::seed_bodies(
  self : Document,
  ids : Array[UInt64],
) -> Set[String] raise Failure {
  let out = Set([])
  let seen = Set([])
  let stack = ids.map(id => (id, 0))
  while stack.pop() is Some((id, depth)) {
    if depth >= MAX_NESTING || seen.contains(id) {
      continue
    }
    seen.insert(id)
    guard self.feature(id) is Some(g) && g.kind == "pattern" else { continue }
    let bodies = g.names("bodies")
    for name in bodies {
      out.insert(name)
    }
    if bodies.is_empty() && !self.is_component_pattern(g) {
      for child in self.seeds(g) {
        stack.push((child, depth + 1))
      }
    }
  }
  out
}

///|
/// The features a pattern or mirror copies, by id; designs before format 40 name them
/// (`FeatureIndex::resolve_seed`). A name of nothing is 0, which no feature has.
fn Document::seeds(self : Document, f : Feature) -> Array[UInt64] raise Failure {
  list_in(f.fields, "features").map(json => {
    match json {
      String(name) if self.format < 40 =>
        match
          self.features.search_by(g => {
            g.name == name && !(g.kind is ("sketch" | "construction_plane"))
          }) {
          Some(i) => self.features[i].id
          None => self.find_feature(name)
        }
      _ =>
        match whole(Some(json)) {
          Some(id) => id
          None =>
            raise Failure::Invalid(
              "damaged design: `features` is not a list of features",
            )
        }
    }
  })
}

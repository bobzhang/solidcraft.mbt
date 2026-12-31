// Design files, `.sc` and `.solidcraft`: their sketches can be read, changed and saved
// back. Reading is ported from `crates/io/src/lib.rs` (`read_design`),
// `crates/io/src/design.rs` and `crates/doc/src/format.rs`.
//
// Unlike the original this reads nothing of a design but its sketches, and says so by
// leaving it alone: features, parameters, assemblies and drawings are neither checked
// nor changed, and are saved byte for byte. What a changed sketch does to the features
// made from it is worked out by SolidCraft when it opens the file.

///|
/// A sketch in the timeline of a design.
#derive(Debug)
pub struct SavedSketch {
  /// The id and the name of the feature.
  id : UInt64
  name : String
  /// The id of the component it is in: 0 is the design itself.
  component : UInt64
  suppressed : Bool
  /// The place of the feature in the timeline.
  priv feature : Int32
  priv place : Span
  /// Its text in place of the one in the file.
  priv mut changed : String?
  /// The new expressions of the parameters its dimensions have, by name.
  priv mut parameters : Map[String, String]
}

///|
/// An open design file.
pub struct Design {
  /// The number of its format, which saving keeps.
  format : UInt32
  /// A later version of SolidCraft than the one ported saved it.
  newer : Bool
  /// Its sketches, in the order of the timeline.
  sketches : Array[SavedSketch]
  priv mut bytes : Bytes
  priv mut archive : @zip.Archive?
  /// The design's JSON, and whether a byte order mark comes before it.
  priv mut text : String
  priv marked : Bool
  /// The text is no longer that of the file.
  priv mut edited : Bool
  /// The parameters of `text`, once something asked for them.
  priv mut table : Table?
  /// In a package, the drawings that take the place of its own.
  priv mut drawn : Array[Json]?
  /// Files for the package that were given with drawings, by name. Which of them go into it, the
  /// drawings say as it is saved.
  priv files : Map[String, Bytes]
  /// Whether it has been told which walls its drawings are on (`tell_walls`).
  priv mut walls_told : WallsTold
  /// The text before the first change since the drawings came, as long as their walls aren't told. Every
  /// design made of this one has it too.
  priv mut unchanged : String?
}

///|
/// The whole number a field holds, 0 when there is none.
fn whole(value : Json?) -> UInt64? {
  match value {
    None => Some(0)
    Some(Number(x, ..)) if x >= 0 && x <= 9007199254740991.0 && x == x.floor() =>
      Some(x.to_uint64())
    _ => None
  }
}

///|
/// Open the bytes of a design file: a package, or plain JSON. Raises for what is no
/// design. The sketches themselves are read by `sketch`, so one that is damaged does
/// not keep the others from being read.
pub fn Design::open(bytes : Bytes) -> Design raise DesignError {
  if bytes.length() > MAX_DESIGN {
    raise Invalid("design file too large")
  }
  let (archive, text, marked) = if is_container(bytes) {
    let archive = open_container(bytes)
    check_marker(archive)
    (Some(archive), text_part(archive, "document.json", MAX_DESIGN), false)
  } else if bytes is [.. b"AC1", ..] {
    raise Invalid("this is a DWG file, which SolidCraft can't read")
  } else {
    // Some editors put a byte order mark before the text.
    let (json, marked) = match bytes {
      [.. b"\xEF\xBB\xBF", .. rest] => (rest, true)
      _ => (bytes[:], false)
    }
    let text = @utf8.decode(json) catch {
      _ => raise Invalid("design file is not UTF-8 JSON")
    }
    (None, text, marked)
  }
  let value = parse(text) catch {
    Invalid(why) => raise Invalid("not a SolidCraft design: \{why}")
  }
  guard value is Object(fields) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  if !["format", "name", "features"].any(mark => fields.contains(mark)) {
    raise Invalid("not a SolidCraft design")
  }
  let (format, changes) = read_format(fields)
  guard fields.get("features") is Some(Array(features)) else {
    raise Invalid("damaged design: `features` is not a list")
  }
  if features.length() > MAX_FEATURES {
    raise Invalid("document too large")
  }
  let sketches = sketches_in(text, features)
  let newer = is_newer(format, changes)
  let design : Design = {
    format,
    newer,
    sketches,
    bytes,
    archive,
    text,
    marked,
    edited: false,
    table: None,
    drawn: None,
    walls_told: NotAsked,
    unchanged: None,
    files: Map([]),
  }
  let words = unit_words(fields, format)
  if !words.is_empty() {
    design.free_unit_words(words)
  }
  design
}

///|
/// The sketches among the features of the design `text`.
fn sketches_in(
  text : String,
  features : Array[Json],
) -> Array[SavedSketch] raise DesignError {
  guard field(text, past_spaces(text, 0), "features") is Some(list) else {
    raise Invalid("damaged design: `features` is not a list")
  }
  let places = items(text, list.start)
  let sketches = []
  for i, feature in features {
    guard feature is Object(feature) &&
      feature.get("type") is Some(String("sketch")) else {
      continue
    }
    guard feature.get("name") is Some(String(name)) &&
      feature.contains("id") &&
      whole(feature.get("id")) is Some(id) &&
      whole(feature.get("component")) is Some(component) &&
      places.get(i) is Some(place) &&
      field(text, place.start, "sketch") is Some(place) else {
      raise Invalid("damaged design: feature \{i + 1} is not a whole sketch")
    }
    let suppressed = feature.get("suppressed") is Some(True)
    sketches.push({
      id,
      name,
      component,
      suppressed,
      feature: i,
      place,
      changed: None,
      parameters: Map([]),
    })
  }
  sketches
}

///|
/// The text of a sketch in the file.
fn Design::text_of(self : Design, sketch : SavedSketch) -> String {
  self.text[sketch.place.start:sketch.place.end].to_owned()
}

///|
fn Design::at(self : Design, index : Int32) -> SavedSketch raise DesignError {
  guard self.sketches.get(index) is Some(saved) else {
    raise Invalid("the design has no sketch \{index}")
  }
  saved
}

///|
/// The sketch `index` of the file as it was, read.
fn Design::original(
  self : Design,
  saved : SavedSketch,
) -> @sketch.Opened raise DesignError {
  let mut text = self.text_of(saved)
  if self.format < 10 {
    text = wire_spaces(parse(text)).stringify()
  }
  @sketch.Sketch::open(text) catch {
    e => raise Invalid("\{saved.name}: \{said(e)}")
  }
}

///|
fn said(error : @sketch.SketchError) -> String {
  match error {
    Invalid(why) => why
    e => repr(e)
  }
}

///|
/// The sketch `index` of `sketches`, as it is now. Each call reads it again: a change
/// to it stays outside the design until `replace`.
pub fn Design::sketch(
  self : Design,
  index : Int32,
) -> @sketch.Opened raise DesignError {
  let saved = self.at(index)
  match saved.changed {
    Some(text) =>
      @sketch.Sketch::open(text) catch {
        e => raise Invalid("\{saved.name}: \{said(e)}")
      }
    None => self.original(saved)
  }
}

///|
/// Put `sketch` in the place of the sketch `index`. Refused: a sketch that would not
/// open again, and one in whose place the file has something this does not know (see
/// `Opened::unknown`) and that would be lost.
///
/// A dimension with another value gives its parameter that value, and with it everything
/// in the design that uses the parameter. Refused when the parameter is a formula or
/// one of the design's configurations. What an expression inside the sketch gives (a
/// point's `exprs`, a pattern's) SolidCraft works out again, whatever the sketch has.
pub fn Design::replace(
  self : Design,
  index : Int32,
  sketch : @sketch.Sketch,
) -> Followed raise DesignError {
  let saved = self.at(index)
  let old = self.original(saved)
  // The file has it already, maybe in other words.
  if old.sketch == sketch {
    saved.changed = None
    saved.parameters = Map([])
    return { changed: [], placed: [], left: [], }
  }
  let parameters = self.parameter_changes(old.sketch, sketch) catch {
    Invalid(why) => raise Invalid("\{saved.name}: \{why}")
  }
  for i, other in self.sketches {
    for name, expr in parameters {
      if i != index &&
        other.parameters.get(name) is Some(theirs) &&
        theirs != expr {
        raise Invalid(
          "\{saved.name}: \{other.name} gives `\{name}` another value, \{theirs}",
        )
      }
    }
  }
  let text = self.written(saved, old, sketch) catch {
    Invalid(why) => raise Invalid("\{saved.name}: \{why}")
  }
  let had = (saved.changed, saved.parameters)
  saved.changed = Some(text)
  saved.parameters = parameters
  // What else uses the parameters follows.
  let nothing : Followed = { changed: [], placed: [], left: [], }
  if parameters.is_empty() {
    return nothing
  }
  let next = self.with_text(spliced(self.text, self.pending()))
  let followed = {
    errdefer {
      saved.changed = had.0
      saved.parameters = had.1
    }
    next.follow(self.table())
  }
  if followed != nothing {
    self.become(next)
  }
  followed
}

///|
/// The text for `sketch`, which `opened` was, in the place of `saved`.
fn Design::written(
  self : Design,
  saved : SavedSketch,
  opened : @sketch.Opened,
  sketch : @sketch.Sketch,
) -> String raise DesignError {
  // The first designs counted a sketch's ids in one number, which nothing reads now.
  let unknown = opened.unknown.filter(at => self.newer || at != "next_id")
  if !unknown.is_empty() {
    raise Invalid(
      "saving it would lose what this version doesn't know: \{unknown.join(", ")}",
    )
  }
  self.laid_out(saved, sketch)
}

///|
/// `sketch` as it goes in the place of the saved one: on lines indented as the line
/// there, or on one line where the sketch was. A package has its keys in order and no
/// white space. Raises for a sketch that would not open again.
fn Design::laid_out(
  self : Design,
  saved : SavedSketch,
  sketch : @sketch.Sketch,
) -> String raise DesignError {
  let old = self.text[saved.place.start:saved.place.end]
  let text = if self.archive is Some(_) {
    sorted(sketch.to_json()).stringify()
  } else if old.contains_char('\n') {
    on_lines(self.text, saved.place, sketch.save())
  } else {
    @jsontext.compact(sketch.save())
  }
  let _ = @sketch.Sketch::open(text) catch {
    e => raise Invalid("the sketch would not open again: \{said(e)}")
  }
  text
}

///|
/// The value with the keys of its objects in order, as the original has them in a
/// package.
fn sorted(value : Json) -> Json {
  match value {
    Object(fields) => {
      let keys = fields.keys().to_array()
      keys.sort_by((a, b) => a.lexical_compare(b))
      let out = Map([])
      for key in keys {
        if fields.get(key) is Some(value) {
          out[key] = sorted(value)
        }
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(sorted))
    other => other
  }
}

///|
/// The bytes of the file with the replaced sketches; without any, the file as it was.
/// Everything else is kept as it is written there, but for what a package has of the
/// old design: its caches, which SolidCraft makes again, and its log of signatures.
///
/// `saved_radii`: what fillets that may reduce their radius are to keep, by their ids, as a
/// design holds it (`with_saved_radii`). It goes into a changed design only, whose cache, where
/// the file had it, is gone.
pub fn Design::save(
  self : Design,
  saved_radii~ : Map[UInt64, Json] = Map([]),
) -> Bytes raise DesignError {
  self.settle_for_walls()
  let changes = self.pending()
  if changes.is_empty() && !self.edited {
    return self.bytes
  }
  let text = spliced(self.text, changes)
  let text = if saved_radii.is_empty() {
    text
  } else {
    self.with_text(text).with_saved_radii(saved_radii).text
  }
  // What a package keeps in files of its own.
  let parts = Map([])
  let text = if self.archive is Some(_) {
    self.parted(text, parts)
  } else {
    text
  }
  let document = @utf8.encode(text, bom=self.marked)
  if document.length() > MAX_DESIGN {
    raise Invalid("document too large")
  }
  match self.archive {
    Some(archive) => {
      for name, bytes in self.new_files(text) {
        parts[name] = bytes
      }
      with_document(
        archive,
        document,
        self.drawing_parts(),
        parts,
        self.dropped_files(archive, text),
      )
    }
    None => self.packed(text, document)
  }
}

///|
/// The design's JSON as it is now. Its own words: what a package would keep in files of its own may
/// be in it.
pub fn Design::json_text(self : Design) -> String {
  spliced(self.text, self.pending())
}

///|
/// What the replaced sketches change in the text.
fn Design::pending(self : Design) -> Array[(Span, String)] {
  let changes = []
  let parameters = Map([])
  for saved in self.sketches {
    if saved.changed is Some(text) {
      changes.push((saved.place, text))
    }
    for name, expr in saved.parameters {
      parameters[name] = expr
    }
  }
  for name, expr in parameters {
    if self.parameter(name) is Some(parameter) {
      changes.push((parameter.place, Json::string(expr).stringify()))
    }
  }
  changes
}

///|
/// Make what the replaced sketches change part of the text.
fn Design::settle(self : Design) -> Unit raise DesignError {
  let changes = self.pending()
  if !changes.is_empty() {
    self.become(self.with_text(spliced(self.text, changes)))
  }
}

///|
/// The design with another text.
fn Design::with_text(self : Design, text : String) -> Design raise DesignError {
  guard parse(text) is Object(fields) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let sketches = sketches_in(text, list_at(fields, "features"))
  {
    ..self,
    sketches,
    text,
    edited: self.edited || text != self.text,
    unchanged: if self.unchanged is None &&
      text != self.text &&
      self.walls_to_ask() {
      Some(self.text)
    } else {
      self.unchanged
    },
    table: None,
  }
}

///|
/// Take over what `next`, made of this design, is.
///
/// `tell`: what the drawings are on is told first, by the design as it was.
fn Design::become(self : Design, next : Design, tell~ : Bool = true) -> Unit {
  let next = next.numbered() catch { _ => next }
  let next = if tell { next.with_walls_told() } else { next }
  self.walls_told = next.walls_told
  self.unchanged = next.unchanged
  self.text = next.text
  self.edited = next.edited
  self.table = next.table
  self.drawn = next.drawn
  self.bytes = next.bytes
  self.archive = next.archive
  for name, bytes in next.files {
    self.files[name] = bytes
  }
  // Whoever has the list of sketches sees their changes.
  let sketches = next.sketches.copy()
  self.sketches.clear()
  self.sketches.append(sketches)
}

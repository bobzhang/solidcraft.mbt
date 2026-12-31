// A Form made from sketch curves or edges of a body: a round pipe along them, or their closed profile
// extruded. Ported from `crates/doc/src/forms/pipe.rs` and the settings in
// `crates/feature-forms/src/{pipe_network/build,profile_extrusion}.rs`. What the curves are and the
// cage made of them is in the package `formpaths`.

///|
/// The most curves that a Form is made from.
const MAX_CURVES : Int32 = 128

///|
/// The most faces of an extrusion's cage: a new Form is shown at level 2, 16 quads to a face of its
/// cage, within the budget of its mesh.
pub const MAX_EXTRUDED_FACES : Int32 = 1875

///|
/// An edge of a body by its name, and a point on it for when the name isn't found.
#derive(Eq)
pub(all) struct NamedEdge {
  name : String
  pick : @values.Vec3
}

///|
/// Which curves a Form is made from.
#derive(Eq)
pub(all) enum PipeSource {
  Sketch(sketch~ : UInt64, curves~ : Array[String])
  Edges(body~ : String, edges~ : Array[NamedEdge])
}

///|
/// What one segment of a pipe has of its own. `None` takes the pipe's.
#derive(Eq)
pub(all) struct SegmentOverride {
  diameter : Double?
  samples : Int32?
}

///|
/// How a pipe is made.
#derive(Eq)
pub(all) struct PipeSettings {
  /// 0.1 to 10000 mm.
  diameter : Double
  /// Eight faces round the pipe for each, 1 to 12.
  section_density : Int32
  /// Stations for each source curve on average, 1 to 20.
  path_samples : Int32
  /// By the key of the segment, which `formpaths` gives it.
  overrides : Map[String, SegmentOverride]
}

///|
/// How a profile is extruded.
#derive(Eq, @debug.Debug)
pub(all) struct ExtrudeSettings {
  /// How far the profile goes along the normal of its plane, 0.001 to 10000 mm either way.
  distance : Double
  /// Half of the distance to each side of the profile's plane.
  symmetric : Bool
  /// Segments round the profile, 3 to 256. Closed ends raise an odd number by one.
  segments : Int32
  /// Segments along the distance, 1 to 64.
  layers : Int32
  /// The change of direction in degrees, 1 to 180, above which the profile has a sharp corner.
  corner_angle : Double
  /// Close both ends.
  caps : Bool
}

///|
/// The curves a Form is made from, and how.
#derive(Eq)
pub(all) struct Pipe {
  source : PipeSource
  /// Of a round pipe. An extrusion has the defaults here and saves none.
  settings : PipeSettings
  /// The cage is made anew from the curves until an edit changes it.
  follow_path : Bool
  /// The curves are a closed profile that is extruded.
  extrude : ExtrudeSettings?
}

///|
pub fn PipeSettings::new() -> PipeSettings {
  { diameter: 10, section_density: 1, path_samples: 3, overrides: Map([]), }
}

///|
pub fn ExtrudeSettings::new() -> ExtrudeSettings {
  {
    distance: 20,
    symmetric: false,
    segments: 16,
    layers: 2,
    corner_angle: 30,
    caps: true,
  }
}

///|
fn is_name(name : String, most : Int32) -> Bool {
  !name.is_empty() && name.length() <= most && !name.contains("\u{0}")
}

///|
fn between(x : Double, low : Double, high : Double) -> Bool {
  x >= low && x <= high
}

///|
pub fn PipeSettings::validate(self : PipeSettings) -> Unit raise FormError {
  let samples = (n : Int32) => n >= 1 && n <= 20
  let mut good = between(self.diameter, 0.1, 10000) &&
    self.section_density >= 1 &&
    self.section_density <= 12 &&
    samples(self.path_samples) &&
    self.overrides.length() <= MAX_CURVES
  let mut letters = 0
  for key, own in self.overrides {
    letters += key.length()
    if !is_name(key, 131072) ||
      (own.diameter is Some(d) && !between(d, 0.1, 10000)) ||
      (own.samples is Some(n) && !samples(n)) {
      good = false
    }
  }
  if !good || letters > 131072 {
    refuse(
      "pipe diameter must be 0.1..10000 mm, section density 1..12 and path samples 1..20, with bounded segment overrides",
    )
  }
}

///|
/// Refuse settings that no profile can be extruded with.
pub fn ExtrudeSettings::validate(
  self : ExtrudeSettings,
) -> Unit raise FormError {
  if !(between(self.distance.abs(), 1.0e-3, 10000) &&
    self.segments >= 3 &&
    self.segments <= 256 &&
    self.layers >= 1 &&
    self.layers <= 64 &&
    between(self.corner_angle, 1, 180)) {
    refuse(
      "Form Extrude takes a distance of 0.001 to 10000 mm either way, 3 to 256 segments around the profile, 1 to 64 along the distance and a corner angle of 1 to 180 degrees",
    )
  }
  let sides = self.segments * self.layers
  if sides > MAX_EXTRUDED_FACES {
    refuse(
      "the sides of this extrusion have \{sides} cage faces and a Form Extrude takes at most \{MAX_EXTRUDED_FACES}: use fewer segments around the profile or along the distance",
    )
  }
}

///|
pub fn PipeSource::validate(self : PipeSource) -> Unit raise FormError {
  let distinct = (names : Array[String]) => {
    Set::from_array(names).length() == names.length()
  }
  match self {
    Sketch(sketch~, curves~) => {
      if curves.length() > MAX_CURVES {
        deny(
          "a Form takes at most 128 sketch curves as its source: draw a run of short lines as one spline through its points",
        )
      }
      if sketch == 0 ||
        curves.is_empty() ||
        !curves.all(id => is_name(id, 1024)) ||
        !distinct(curves) {
        deny(
          "a Form's sketch source needs 1..128 distinct bounded curve identities",
        )
      }
    }
    Edges(body~, edges~) => {
      if edges.length() > MAX_CURVES {
        deny("select at most 128 edges as the source of a Form")
      }
      if !is_name(body, 4096) ||
        edges.is_empty() ||
        !edges.all(e => is_name(e.name, 4096) && bounded(e.pick)) ||
        !distinct(edges.map(e => e.name)) {
        deny(
          "the source edges of a Form need valid persistent names and finite anchor points",
        )
      }
    }
  }
}

///|
/// Whether both name the same curves, wherever the points on their edges are.
pub fn PipeSource::same(self : PipeSource, other : PipeSource) -> Bool {
  match (self, other) {
    (Edges(body=a, edges=m), Edges(body=b, edges=n)) =>
      a == b && m.map(e => e.name) == n.map(e => e.name)
    _ => self == other
  }
}

///|
/// The source with the points on its edges moved, as into the frame of a component.
pub fn PipeSource::moved(
  self : PipeSource,
  matrix : @geom.Matrix,
) -> PipeSource {
  match self {
    Edges(body~, edges~) =>
      Edges(
        body~,
        edges=edges.map(e => { ..e, pick: matrix.apply_point(e.pick), }),
      )
    Sketch(..) => self
  }
}

///|
pub fn Pipe::validate(self : Pipe) -> Unit raise FormError {
  self.source.validate()
  match self.extrude {
    Some(settings) => settings.validate()
    None => self.settings.validate()
  }
}

///|
pub fn Pipe::to_json(self : Pipe) -> Json {
  let out : Map[String, Json] = Map([])
  out["source"] = match self.source {
    Sketch(sketch~, curves~) =>
      {
        "kind": "sketch",
        "sketch": Json::number(sketch.to_double()),
        "curves": Json::array(curves.map(id => Json::string(id))),
      }
    Edges(body~, edges~) =>
      {
        "kind": "edges",
        "body": Json::string(body),
        "edges": Json::array(
          edges.map(e => {
            "name": Json::string(e.name),
            "pick": point_json(e.pick),
          }),
        ),
      }
  }
  if self.extrude is None {
    let s = self.settings
    let own : Map[String, Json] = Map([])
    let keys = s.overrides.keys().to_array()
    keys.sort_by((a, b) => a.lexical_compare(b))
    for key in keys {
      let { diameter, samples, } = s.overrides[key]
      own[key] = {
        "diameter": match diameter {
          Some(d) => Json::number(d)
          None => null
        },
        "samples": match samples {
          Some(n) => whole_json(n)
          None => null
        },
      }
    }
    out["settings"] = {
      "diameter": Json::number(s.diameter),
      "section_density": whole_json(s.section_density),
      "path_samples": whole_json(s.path_samples),
      "overrides": Json::object(own),
    }
  }
  out["follow_path"] = Json::boolean(self.follow_path)
  if self.extrude is Some(s) {
    out["generator"] = {
      "extrude": {
        "distance": Json::number(s.distance),
        "symmetric": Json::boolean(s.symmetric),
        "segments": whole_json(s.segments),
        "layers": whole_json(s.layers),
        "corner_angle": Json::number(s.corner_angle),
        "caps": Json::boolean(s.caps),
      },
    }
  }
  Json::object(out)
}

///|
fn text_of(json : Json?, what : String) -> String raise FormError {
  match json {
    Some(String(text)) => text
    _ => unreadable(what)
  }
}

///|
/// A field that may be left out, and then has its default.
fn[T] given(
  o : Map[String, Json],
  name : String,
  default : T,
  read : (Json, String) -> T raise FormError,
) -> T raise FormError {
  match o.get(name) {
    None => default
    Some(json) => read(json, name)
  }
}

///|
fn yes_or_no(json : Json, what : String) -> Bool raise FormError {
  match json {
    True => true
    False => false
    _ => unreadable(what)
  }
}

///|
fn settings_of(json : Json) -> PipeSettings raise FormError {
  let o = fields(Some(json), "pipe settings", [
    "diameter", "section_density", "path_samples", "overrides",
  ])
  let base = PipeSettings::new()
  let overrides = Map([])
  if o.get("overrides") is Some(json) {
    guard json is Object(all) && all.length() <= MAX_CURVES else {
      unreadable("segment overrides")
    }
    for key, own in all {
      let own = fields(Some(own), "segment override", ["diameter", "samples"])
      overrides[key] = {
        diameter: match own.get("diameter") {
          None | Some(Null) => None
          Some(d) => Some(real(Some(d), "diameter"))
        },
        samples: match own.get("samples") {
          None | Some(Null) => None
          Some(n) => Some(whole(n, "samples"))
        },
      }
    }
  }
  {
    diameter: given(o, "diameter", base.diameter, (v, w) => real(Some(v), w)),
    section_density: given(o, "section_density", base.section_density, whole),
    path_samples: given(o, "path_samples", base.path_samples, whole),
    overrides,
  }
}

///|
fn extrude_of(json : Json) -> ExtrudeSettings raise FormError {
  let generator = fields(Some(json), "generator", ["extrude"])
  let o = fields(generator.get("extrude"), "extrusion", [
    "distance", "symmetric", "segments", "layers", "corner_angle", "caps",
  ])
  let base = ExtrudeSettings::new()
  {
    distance: given(o, "distance", base.distance, (v, w) => real(Some(v), w)),
    symmetric: given(o, "symmetric", base.symmetric, yes_or_no),
    segments: given(o, "segments", base.segments, whole),
    layers: given(o, "layers", base.layers, whole),
    corner_angle: given(o, "corner_angle", base.corner_angle, (v, w) => {
      real(Some(v), w)
    }),
    caps: given(o, "caps", base.caps, yes_or_no),
  }
}

///|
/// As a design has it. What the numbers say is checked by `validate`.
pub fn Pipe::of_json(json : Json) -> Pipe raise FormError {
  let o = fields(Some(json), "pipe", [
    "source", "settings", "follow_path", "generator",
  ])
  let source = match o.get("source") {
    Some({ "kind": "sketch", .. } as json) => {
      let s = fields(Some(json), "pipe source", ["kind", "sketch", "curves"])
      let id = real(s.get("sketch"), "sketch")
      if id < 0.0 || id > 9007199254740992.0 || id.floor() != id {
        unreadable("sketch")
      }
      PipeSource::Sketch(
        sketch=id.to_uint64(),
        curves=list(s.get("curves"), "curves", MAX_POINTS).map(id => {
          text_of(Some(id), "curve")
        }),
      )
    }
    Some({ "kind": "edges", .. } as json) => {
      let s = fields(Some(json), "pipe source", ["kind", "body", "edges"])
      Edges(
        body=text_of(s.get("body"), "body"),
        edges=list(s.get("edges"), "edges", MAX_POINTS).map(json => {
          let e = fields(Some(json), "edge", ["name", "pick"])
          guard e.get("pick") is Some(pick) else { unreadable("edge") }
          {
            name: text_of(e.get("name"), "edge"),
            pick: vector_of(pick, "edge"),
          }
        }),
      )
    }
    _ => unreadable("pipe source")
  }
  let extrude = match o.get("generator") {
    None | Some(Null) => None
    Some(json) => Some(extrude_of(json))
  }
  let settings = match o.get("settings") {
    None | Some(Null) =>
      if extrude is Some(_) {
        PipeSettings::new()
      } else {
        unreadable("pipe without `settings`")
      }
    Some(json) => settings_of(json)
  }
  let follow_path = match o.get("follow_path") {
    Some(json) => yes_or_no(json, "follow_path")
    None => unreadable("pipe without `follow_path`")
  }
  { source, settings, follow_path, extrude, }
}

///|
/// The definition once an edit has changed its cage, which its curves no longer make anew then.
fn Definition::sculpted(self : Definition) -> Definition {
  match self.pipe {
    Some(pipe) if pipe.follow_path =>
      { ..self, pipe: Some({ ..pipe, follow_path: false, }), }
    _ => self
  }
}

///|
/// The definition of a new Form of `cage`, made from `pipe`. `size` is what its parameters say of it.
pub fn Definition::of_pipe(
  pipe : Pipe,
  cage : Cage,
  placement : Placement,
  size : Double,
) -> Definition {
  {
    placement,
    cage,
    parameters: Parameters::new("pipe", dimensions=(size, size, size)),
    symmetry: None,
    frozen: [],
    result: None,
    imported: None,
    hierarchy: None,
    pipe: Some(pipe),
  }
}

///|
/// Why a Form whose cage was changed isn't made anew from its curves.
fn sculpted_words(pipe : Pipe) -> String {
  if pipe.extrude is Some(_) {
    "changing a sculpted extrusion requires explicit regeneration from its profile"
  } else {
    "changing a sculpted pipe requires explicit regeneration from its path"
  }
}

///|
/// Make the Form anew from curves, as one step: `made` gives the cage `pipe` makes of them. A Form that is
/// made from curves already keeps its place; `placement` is for another. One whose cage was edited
/// since is only made anew when `regenerate`; the same request as before changes nothing then. Frozen
/// points must stay where they are when the curves are still the same ones. `size` is the diameter of a
/// pipe, or how far a profile is extruded.
pub fn Form::adopt_pipe(
  self : Form,
  pipe : Pipe,
  made : () -> Cage raise FormError,
  placement : Placement,
  size : Double,
  regenerate~ : Bool = false,
) -> Unit raise FormError {
  if !self.parts.is_empty() {
    deny("finish staged Forms before adopting a pipe source")
  }
  pipe.validate()
  let old = self.definition.pipe
  if old is Some(old) && !old.follow_path && !regenerate {
    if old.source == pipe.source &&
      old.settings == pipe.settings &&
      old.extrude == pipe.extrude {
      return
    }
    deny(sculpted_words(old))
  }
  let cage = made()
  let next = Definition::of_pipe(
    { ..pipe, follow_path: true, },
    cage,
    if old is Some(_) {
      self.definition.placement
    } else {
      placement
    },
    size,
  )
  let next = if old is Some(old) &&
    old.source.same(pipe.source) &&
    !self.definition.frozen.is_empty() {
    let frozen = self.kept_frozen(cage, None, None)
    { ..next, frozen, }.sculpted()
  } else {
    next
  }
  self.adopt(next, true)
}

// Ported from crates/geom/src/gdt.rs and crates/doc/src/drawing/gdt.rs: the tolerance frames and the
// datum features a drawing stores, and what a frame may say in its standard on what it controls.

///|
/// The most tolerance frames, and the most datum features, a drawing has.
const MAX_FEATURE_FRAMES : Int32 = 10000

///|
const MAX_DATUM_FEATURES : Int32 = 1000

///|
/// The letters a datum takes, in the order they are given.
const DATUM_LETTERS : String = "ABCDEFGHJKLMNPRSTUVWXYZ"

///|
/// What a frame tolerates.
#derive(Eq)
priv enum Characteristic {
  Straightness
  Flatness
  Roundness
  Cylindricity
  LineProfile
  SurfaceProfile
  Parallelism
  Perpendicularity
  Angularity
  Position
  Concentricity
  Symmetry
  CircularRunout
  TotalRunout
}

///|
/// Each with the word a design stores and its sign in a text.
let characteristics : ReadOnlyArray[(Characteristic, String, String)] = [
  (Straightness, "straightness", "⏤"),
  (Flatness, "flatness", "⏥"),
  (Roundness, "roundness", "○"),
  (Cylindricity, "cylindricity", "⌭"),
  (LineProfile, "line_profile", "⌒"),
  (SurfaceProfile, "surface_profile", "⌓"),
  (Parallelism, "parallelism", "∥"),
  (Perpendicularity, "perpendicularity", "⟂"),
  (Angularity, "angularity", "∠"),
  (Position, "position", "⌖"),
  (Concentricity, "concentricity", "◎"),
  (Symmetry, "symmetry", "⌯"),
  (CircularRunout, "circular_runout", "↗"),
  (TotalRunout, "total_runout", "⌰"),
]

///|
fn Characteristic::read(word : String) -> Characteristic raise DrawingError {
  match characteristics.iter().find_first(one => one.1 == word) {
    Some(one) => one.0
    None =>
      raise Invalid(
        "a characteristic is one of " +
        characteristics.map(one => one.1).join(", "),
      )
  }
}

///|
fn Characteristic::entry(
  self : Characteristic,
) -> (Characteristic, String, String) {
  characteristics
  .iter()
  .find_first(one => one.0 == self)
  .unwrap_or(characteristics[0])
}

///|
fn Characteristic::is_form(self : Characteristic) -> Bool {
  self is (Straightness | Flatness | Roundness | Cylindricity)
}

///|
fn Characteristic::needs_datum(self : Characteristic) -> Bool {
  self
  is (Parallelism
  | Perpendicularity
  | Angularity
  | Concentricity
  | Symmetry
  | CircularRunout
  | TotalRunout)
}

///|
/// The condition a tolerance or a datum holds at.
priv enum Material {
  Maximum
  Least
}

///|
fn Material::sign(self : Material?) -> String {
  match self {
    None => ""
    Some(Maximum) => "Ⓜ"
    Some(Least) => "Ⓛ"
  }
}

///|
fn Material::read(json : Json?) -> Material? raise DrawingError {
  match json {
    None => None
    Some(String("maximum")) => Some(Maximum)
    Some(String("least")) => Some(Least)
    _ => damaged("unknown material condition")
  }
}

///|
fn Material::to_json(self : Material?) -> Json {
  match self {
    None => Json::null()
    Some(Maximum) => "maximum"
    Some(Least) => "least"
  }
}

///|
priv enum ZoneShape {
  Width
  Diameter
  SphericalDiameter
}

///|
/// A tolerance frame as its standard reads it, its lengths in millimetres.
priv struct ToleranceFrame {
  asme : Bool
  characteristic : Characteristic
  /// It is on a size, not on a surface.
  size : Bool
  value : Double
  shape : ZoneShape
  material : Material?
  projected : Double?
  datums : Array[(String, Material?)]
}

///|
/// Refuses what isn't one or two capitals without I, O and Q.
fn check_datum_letters(letters : String) -> Unit raise DrawingError {
  require(
    letters.length() >= 1 &&
    letters.length() <= 2 &&
    letters.iter().all(c => DATUM_LETTERS.contains_char(c)),
    "a datum identifier is one or two capital ASCII letters, excluding I, O and Q",
  )
}

///|
fn gdt_length(v : Double) -> Bool {
  v >= 1.0e-9 && v <= 10000.0
}

///|
/// Refuses what the standard doesn't let a frame say there.
fn ToleranceFrame::check(self : ToleranceFrame) -> Unit raise DrawingError {
  let what = self.characteristic
  require(
    self.datums.length() <= 3,
    "at most three ordered datum compartments are supported",
  )
  require(
    !self.asme || !(what is (Concentricity | Symmetry)),
    "concentricity and symmetry are not supported by ASME Y14.5-2018",
  )
  require(
    !what.is_form() || self.datums.is_empty(),
    "form tolerances have no datum references",
  )
  require(
    !what.needs_datum() || !self.datums.is_empty(),
    "this characteristic requires a datum reference",
  )
  for i, datum in self.datums {
    check_datum_letters(datum.0)
    for j in 0..<i {
      require(
        self.datums[j].0 != datum.0,
        "a datum cannot recur in an ordered datum system",
      )
    }
  }
  require(
    !self.size ||
    what
    is (Straightness
    | Flatness
    | Parallelism
    | Perpendicularity
    | Angularity
    | Position
    | Concentricity
    | Symmetry),
    "this characteristic controls a surface in the supported subset",
  )
  require(
    !(what is (Position | Concentricity | Symmetry)) || self.size,
    "this characteristic requires a derived feature of size in the supported subset",
  )
  require(
    self.shape is Width ||
    (
      self.size &&
      what
      is (Straightness
      | Parallelism
      | Perpendicularity
      | Angularity
      | Position
      | Concentricity)
    ),
    "a diameter zone is not supported for this feature and characteristic",
  )
  require(
    !(self.shape is SphericalDiameter) || what is Position,
    "a spherical zone is supported only for position",
  )
  require(
    !(what is Concentricity) || self.shape is Diameter,
    "the supported ISO concentricity/coaxiality indication uses a diameter zone",
  )
  require(
    self.material is None ||
    (
      self.size &&
      what
      is (Straightness
      | Flatness
      | Parallelism
      | Perpendicularity
      | Angularity
      | Position)
    ),
    "a material modifier is supported only for a size feature's straightness, flatness, orientation or position",
  )
  require(
    gdt_length(self.value) ||
    (self.value == 0.0 && self.material is Some(Maximum)),
    "tolerance is finite, 1e-9 to 10000 mm, or zero at maximum material",
  )
  if self.projected is Some(height) {
    require(
      self.asme && what is Position,
      "an in-frame projected height is supported only for ASME position",
    )
    require(
      !(self.shape is SphericalDiameter),
      "a spherical zone cannot be projected",
    )
    require(
      gdt_length(height),
      "projected height is finite and 1e-9 to 10000 mm",
    )
  }
}

///|
/// A length as a frame writes it: up to four decimals without zeros at their end. One that reads
/// as 0 is refused.
fn tolerance_text(v : Double, what : String) -> String raise DrawingError {
  let text = fixed(v, 4)
  let text = text.trim_end(chars="0").to_owned().trim_end(chars=".").to_owned()
  let text = if text == "" { "0" } else { text }
  require(text != "0" || v == 0.0, what)
  text
}

///|
/// The texts of the frame's compartments, its numbers times `per_mm`.
fn ToleranceFrame::cells(
  self : ToleranceFrame,
  per_mm : Double,
) -> Array[String] raise DrawingError {
  self.check()
  let zone = tolerance_text(
    if self.value == 0.0 {
      0.0
    } else {
      self.value * per_mm
    },
    "formatted positive tolerance must not round to zero",
  )
  let height = match self.projected {
    Some(height) =>
      tolerance_text(
        height * per_mm,
        "formatted projected height must not round to zero",
      )
    None => ""
  }
  self.compartments(zone, height)
}

///|
/// What the frame says, its numbers in millimetres as they are saved.
fn ToleranceFrame::text(self : ToleranceFrame) -> String {
  let height = match self.projected {
    Some(height) => plain(height)
    None => ""
  }
  let zone = if self.value == 0.0 { "0" } else { plain(self.value) }
  self.compartments(zone, height).join(" | ")
}

///|
/// The frame's compartments round its two numbers.
fn ToleranceFrame::compartments(
  self : ToleranceFrame,
  zone : String,
  height : String,
) -> Array[String] {
  let shape = match self.shape {
    Width => ""
    Diameter => "⌀"
    SphericalDiameter => "S⌀"
  }
  let height = if self.projected is None { "" } else { "Ⓟ" + height }
  [
    self.characteristic.entry().2,
    shape + zone + Material::sign(self.material) + height,
    ..self.datums.map(datum => datum.0 + Material::sign(datum.1)),
  ]
}

///|
/// What a frame or a datum is on.
priv enum Controls {
  /// An edge of the view, its leader's end at a part of its length.
  Edge(ModelEdge, Double?)
  /// The outline of a face, its leader's end on paper from the view's centre.
  Face(Vec2)
  /// A size dimension of the same view.
  Size(UInt64)
}

///|
priv struct FeatureFrame {
  id : UInt64
  view : UInt64
  controls : Controls
  /// Its lower left corner, from its view's centre.
  at : Vec2
  /// Read by ASME until its drawing's standard is known.
  frame : ToleranceFrame
}

///|
priv struct DatumFeature {
  id : UInt64
  view : UInt64
  controls : Controls
  /// The middle of its box's lower side, from its view's centre.
  at : Vec2
  letters : String
}

///|
fn read_paper_place(json : Json) -> Vec2 raise DrawingError {
  let p = as_numbers(json, 2, "its place")
  require(
    is_paper_coordinate(p[0]) && is_paper_coordinate(p[1]),
    "its place is at most 5000 mm on paper",
  )
  vec2(p[0], p[1])
}

///|
fn Controls::read(json : Json) -> Controls raise DrawingError {
  match variant_of(json, "what a frame controls") {
    ("edge", inner) => {
      let f = fields_of(inner, "an edge a frame controls", ["edge", "along"])
      let along = given(f, "along").map(t => as_number(t, "where a leader ends"))
      require(
        !(along is Some(t) && !(t >= 0.0 && t <= 1.0)),
        "where its leader ends along its edge is a part of it from 0 to 1",
      )
      let edge = read_model_edge(needed(f, "edge"))
      check_note_name(edge.body)
      Edge(edge, along)
    }
    ("face", inner) => {
      let f = fields_of(inner, "a face a frame controls", ["face", "end"])
      let face = fields_of(needed(f, "face"), "a face", [
        "body", "origin_feature", "name", "path",
      ])
      check_note_name(as_text(needed(face, "body"), "a body's name"))
      check_note_name(as_text(needed(face, "name"), "a face's name"))
      ignore(read_number_id(needed(face, "origin_feature")))
      ignore(read_path(face))
      Face(read_paper_place(needed(f, "end")))
    }
    ("dimension", id) => Size(as_id(id))
    _ => damaged("unknown thing a frame controls")
  }
}

///|
fn FeatureFrame::read(json : Json) -> FeatureFrame raise DrawingError {
  let f = fields_of(json, "a feature control frame", [
    "id", "view", "controls", "at", "characteristic", "zone", "datums",
  ])
  let zone = fields_of(needed(f, "zone"), "a tolerance zone", [
    "value_mm", "shape", "material", "projected_height_mm",
  ])
  let datums = match given(f, "datums") {
    None => []
    Some(json) =>
      as_list(json, "a frame's datums").map(one => {
        let d = fields_of(one, "a datum reference", ["identifier", "material"])
        let letters = as_text(needed(d, "identifier"), "a datum's letters")
        check_datum_letters(letters)
        (letters, Material::read(given(d, "material")))
      })
  }
  require(datums.length() <= 3, "a frame names at most three datums")
  let controls = Controls::read(needed(f, "controls"))
  {
    id: as_id(needed(f, "id")),
    view: as_id(needed(f, "view")),
    controls,
    at: read_paper_place(needed(f, "at")),
    frame: {
      asme: true,
      characteristic: Characteristic::read(
        as_text(needed(f, "characteristic"), "a characteristic"),
      ),
      size: controls is Size(_),
      value: as_number(needed(zone, "value_mm"), "its tolerance"),
      shape: match needed(zone, "shape") {
        String("width") => Width
        String("diameter") => Diameter
        String("spherical_diameter") => SphericalDiameter
        _ => damaged("unknown shape of a tolerance zone")
      },
      material: Material::read(given(zone, "material")),
      projected: given(zone, "projected_height_mm").map(json => {
        as_number(json, "its projected height")
      }),
      datums,
    },
  }
}

///|
fn DatumFeature::read(json : Json) -> DatumFeature raise DrawingError {
  let f = fields_of(json, "a datum feature", [
    "id", "view", "controls", "at", "letters",
  ])
  let letters = as_text(needed(f, "letters"), "a datum's letters")
  check_datum_letters(letters)
  {
    id: as_id(needed(f, "id")),
    view: as_id(needed(f, "view")),
    controls: Controls::read(needed(f, "controls")),
    at: read_paper_place(needed(f, "at")),
    letters,
  }
}

///|
/// The drawing's tolerance frames, read by its standard.
fn Drawing::feature_frames(
  self : Drawing,
) -> Array[FeatureFrame] raise DrawingError {
  let asme = self.is_asme()
  self
  .stored("feature_frames")
  .map(json => {
    let one = FeatureFrame::read(json)
    { ..one, frame: { ..one.frame, asme, }, }
  })
}

///|
fn Drawing::datum_features(
  self : Drawing,
) -> Array[DatumFeature] raise DrawingError {
  self.stored("datum_features").map(DatumFeature::read)
}

///|
/// The rules of the stored frames and datums. What only makes a frame wrong to read is told by
/// `gdt_findings`, not refused.
fn Drawing::check_gdt(self : Drawing) -> Unit raise DrawingError {
  let on = (view : UInt64, controls : Controls) => {
    require(
      self.view(view) is Some(_),
      "it is on view \{encode_id(view)}, which the drawing doesn't have",
    )
    if controls is Size(id) {
      guard self
        .stored("dimensions")
        .iter()
        .find_first(d => stored_id(d) == Some(id))
        is Some(Object(fields)) else {
        raise Invalid(
          "it controls dimension \{encode_id(id)}, which the drawing doesn't have",
        )
      }
      require(
        as_id(needed(fields, "view")) == view,
        "a dimension it controls is in its own view",
      )
      require(
        is_size(fields),
        "it controls a size dimension, not an angle or a set",
      )
    }
  }
  for
    list in [
      ("feature_frames", "feature control frame", MAX_FEATURE_FRAMES),
      ("datum_features", "datum feature", MAX_DATUM_FEATURES),
    ] {
    let (key, name, most) = list
    let items = self.stored(key)
    require(items.length() <= most, "a drawing has at most \{most} \{name}s")
    for json in items {
      let id = stored_id(json).map(encode_id).unwrap_or("")
      try {
        if key == "feature_frames" {
          let one = FeatureFrame::read(json)
          on(one.view, one.controls)
        } else {
          let one = DatumFeature::read(json)
          on(one.view, one.controls)
        }
      } catch {
        Invalid(why) => {
          let why = match why.strip_prefix("damaged drawing: ") {
            Some(why) => why.to_owned()
            None => why
          }
          raise Invalid("\{name} \{id}: \{why}")
        }
        // One of another kind is told where it would be drawn.
        NotYet(_) => ()
      }
    }
  }
}

///|
/// Whether a stored dimension measures a size: not an angle or a set of dimensions.
fn is_size(dimension : Map[String, Json]) -> Bool {
  match dimension.get("kind") {
    Some(Object(kind)) =>
      !["angle", "chain", "baseline", "ordinate"]
      .iter()
      .any(k => kind.contains(k))
    _ => false
  }
}

///|
/// Why a frame or a datum needs a look, by its id: a datum that isn't on the drawing, letters on
/// two, or a frame its standard refuses.
pub fn Drawing::gdt_findings(
  self : Drawing,
) -> Array[(UInt64, String)] raise DrawingError {
  let out = []
  let datums = self.datum_features()
  for one in self.feature_frames() {
    try one.frame.check() catch {
      e => out.push((one.id, e.message()))
    } noraise {
      _ => ()
    }
    for datum in one.frame.datums {
      if !datums.iter().any(d => d.letters == datum.0) {
        out.push(
          (one.id, "no datum feature on the drawing is lettered \{datum.0}"),
        )
      }
    }
  }
  let seen : Set[String] = Set([])
  for one in datums {
    if seen.contains(one.letters) {
      out.push((one.id, "another datum feature is lettered \{one.letters} too"))
    }
    seen.insert(one.letters)
  }
  out
}

///|
/// The next letters no datum of the drawing has: A to Z without I, O and Q, then two.
fn next_datum_letters(taken : Array[String]) -> String raise DrawingError {
  let letters = DATUM_LETTERS.to_array()
  for a in letters {
    if !taken.contains(a.to_string()) {
      return a.to_string()
    }
  }
  for a in letters {
    for b in letters {
      if !taken.contains("\{a}\{b}") {
        return "\{a}\{b}"
      }
    }
  }
  raise Invalid("every datum letter is taken")
}

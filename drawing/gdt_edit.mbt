// Ported from crates/engine/src/cmd/drawing_gdt.rs: putting tolerance frames and datums on a view,
// changing them, and choosing the standard a drawing reads in.

///|
/// What a frame or a datum is put on: an edge picked on the view, or a size dimension of it.
pub(all) enum GdtOn {
  Picked(Picked)
  Dimension(UInt64)
}

///|
/// What a tolerance frame says: its characteristic's word (`position`), its tolerance in
/// millimetres, `material` one of `none`, `maximum` and `least`, and the letters of its datums, the
/// primary first, each with its own material.
pub(all) struct FrameSpec {
  characteristic : String
  tolerance : Double
  diameter : Bool
  material : String
  projected : Double?
  datums : Array[(String, String)]
}

///|
fn material_word(word : String) -> Material? raise DrawingError {
  match word {
    "none" => None
    "maximum" => Some(Maximum)
    "least" => Some(Least)
    other => raise Invalid("there is no material condition `\{other}`")
  }
}

///|
/// The record's fields for `spec`, right for the drawing's standard on what it is on.
fn Drawing::frame_fields(
  self : Drawing,
  spec : FrameSpec,
  size : Bool,
) -> Array[(String, Json)] raise DrawingError {
  let datums = self.datum_features()
  let frame : ToleranceFrame = {
    asme: self.is_asme(),
    characteristic: Characteristic::read(spec.characteristic),
    size,
    value: spec.tolerance,
    shape: if spec.diameter {
      Diameter
    } else {
      Width
    },
    material: material_word(spec.material),
    projected: spec.projected,
    datums: spec.datums.map(datum => {
      check_datum_letters(datum.0)
      require(
        datums.iter().any(d => d.letters == datum.0),
        "no datum feature on the drawing is lettered \{datum.0}: add it first",
      )
      (datum.0, material_word(datum.1))
    }),
  }
  frame.check()
  [
    ("characteristic", Json::string(spec.characteristic)),
    (
      "zone",
      {
        "value_mm": number(frame.value),
        "shape": if spec.diameter {
          "diameter"
        } else {
          "width"
        },
        "material": Material::to_json(frame.material),
        "projected_height_mm": match frame.projected {
          Some(height) => number(height)
          None => Json::null()
        },
      },
    ),
    (
      "datums",
      Json::array(
        frame.datums.map(datum => {
          "identifier": Json::string(datum.0),
          "material": Material::to_json(datum.1),
        }),
      ),
    ),
  ]
}

///|
/// The stored form of what a frame or a datum on `view` is on, and whether that is a size.
fn Drawing::controls_json(
  self : Drawing,
  view : UInt64,
  on : GdtOn,
) -> (Json, Bool) raise DrawingError {
  guard self.view(view) is Some(_) else {
    raise Invalid("the drawing has no view \{encode_id(view)}")
  }
  match on {
    Picked(pick) => {
      guard pick.note_end() is ("edge", edge) else {
        raise Invalid("a frame or a datum goes on an edge or a size dimension")
      }
      ({ "edge": { "edge": edge } }, false)
    }
    Dimension(id) => {
      guard self
        .stored("dimensions")
        .iter()
        .find_first(d => stored_id(d) == Some(id))
        is Some(Object(fields)) else {
        raise Invalid("the drawing has no dimension \{encode_id(id)}")
      }
      require(
        as_id(needed(fields, "view")) == view,
        "a dimension it controls is in its own view",
      )
      require(
        is_size(fields),
        "a frame or datum goes on a size dimension, not an angle or a set",
      )
      ({ "dimension": id_json(id) }, true)
    }
  }
}

///|
/// The drawing with a tolerance frame on `on`, its lower left corner at `at` on the sheet, and its
/// id.
pub fn Drawing::add_feature_frame(
  self : Drawing,
  view : UInt64,
  on : GdtOn,
  at : Vec2,
  spec : FrameSpec,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let (controls, size) = self.controls_json(view, on)
  let id = self.new_id(ids)
  let place = at - self.view_centre(view)
  let record : Map[String, Json] = Map([
    ("id", id_json(id)),
    ("view", id_json(view)),
    ("controls", controls),
    ("at", [number(place.x), number(place.y)]),
  ])
  for field in self.frame_fields(spec, size) {
    // No datums aren't written.
    if !(field.1 is Array([])) {
      record[field.0] = field.1
    }
  }
  let next = self.with_fields([
    (
      "feature_frames",
      sorted_records([..self.stored("feature_frames"), Json::object(record)]),
    ),
  ])
  (next, id)
}

///|
/// The drawing with a datum on `on`, the middle of its box's lower side at `at` on the sheet, and
/// its id. Without `letters` it takes the next free ones.
pub fn Drawing::add_datum_feature(
  self : Drawing,
  view : UInt64,
  on : GdtOn,
  at : Vec2,
  ids : IdSource,
  letters? : String,
) -> (Drawing, UInt64) raise DrawingError {
  let (controls, _) = self.controls_json(view, on)
  let taken = self.datum_features().map(d => d.letters)
  let letters = match letters {
    Some(letters) => letters
    None => next_datum_letters(taken)
  }
  check_free_letters(letters, taken)
  let id = self.new_id(ids)
  let place = at - self.view_centre(view)
  let next = self.with_fields([
    (
      "datum_features",
      sorted_records(
        [
          ..self.stored("datum_features"),
          {
            "id": id_json(id),
            "view": id_json(view),
            "controls": controls,
            "at": [number(place.x), number(place.y)],
            "letters": Json::string(letters),
          },
        ],
      ),
    ),
  ])
  (next, id)
}

///|
fn check_free_letters(
  letters : String,
  taken : Array[String],
) -> Unit raise DrawingError {
  check_datum_letters(letters)
  require(
    !taken.contains(letters),
    "datum \{letters} is already on the drawing: choose another letter",
  )
}

///|
/// The drawing with the frame or datum `id` changed.
fn Drawing::changed_gdt(
  self : Drawing,
  id : UInt64,
  change : (String, Map[String, Json]) -> Unit raise DrawingError,
) -> Drawing raise DrawingError {
  for key in ["feature_frames", "datum_features"] {
    let items = self.stored(key)
    if items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
      items[i] is Object(fields) {
      let fields = fields.copy()
      change(key, fields)
      items[i] = Json::object(fields)
      return self.with_fields([(key, Json::array(items))])
    }
  }
  raise Invalid("the drawing has no frame or datum \{encode_id(id)}")
}

///|
/// The drawing with frame or datum `id` at `at` on the sheet.
pub fn Drawing::move_gdt(
  self : Drawing,
  id : UInt64,
  at : Vec2,
) -> Drawing raise DrawingError {
  self.changed_gdt(id, (_, fields) => {
    let place = at - self.view_centre(as_id(needed(fields, "view")))
    fields["at"] = [number(place.x), number(place.y)]
  })
}

///|
/// The drawing with frame `id` saying `spec`.
pub fn Drawing::set_feature_frame(
  self : Drawing,
  id : UInt64,
  spec : FrameSpec,
) -> Drawing raise DrawingError {
  self.changed_gdt(id, (key, fields) => {
    require(key == "feature_frames", "a datum has letters, not a tolerance")
    let size = Controls::read(needed(fields, "controls")) is Size(_)
    for field in self.frame_fields(spec, size) {
      if field.1 is Array([]) {
        fields.remove(field.0)
      } else {
        fields[field.0] = field.1
      }
    }
  })
}

///|
/// The drawing with datum `id` lettered `letters`. Frames naming its old letters keep them and are
/// told by `gdt_findings`.
pub fn Drawing::set_datum_letters(
  self : Drawing,
  id : UInt64,
  letters : String,
) -> Drawing raise DrawingError {
  check_free_letters(
    letters,
    self.datum_features().filter(d => d.id != id).map(d => d.letters),
  )
  self.changed_gdt(id, (key, fields) => {
    require(key == "datum_features", "a frame has no letters of its own")
    fields["letters"] = Json::string(letters)
  })
}

///|
/// The drawing without frame or datum `id`. Frames naming a datum that goes stay.
pub fn Drawing::remove_gdt(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let changes = []
  for key in ["feature_frames", "datum_features"] {
    let items = self.stored(key)
    let kept = items.filter(item => stored_id(item) != Some(id))
    if kept.length() < items.length() {
      changes.push((key, Json::array(kept)))
    }
  }
  require(
    !changes.is_empty(),
    "the drawing has no frame or datum \{encode_id(id)}",
  )
  self.with_fields(changes)
}

///|
fn gdt_standard_word(asme : Bool) -> Json {
  if asme {
    "asme_y14_5_2018"
  } else {
    "iso1101_2017_iso5459_2024"
  }
}

///|
/// Whether the drawing reads in ASME Y14.5, not in ISO.
pub fn Drawing::reads_asme(self : Drawing) -> Bool {
  self.is_asme()
}

///|
/// The sheets with the border zones of the drawing's standard or profile, not those they were
/// saved with.
fn Drawing::sheets_with_own_zones(self : Drawing) -> Json {
  Json::array(
    self
    .stored("sheets")
    .map(sheet => {
      match sheet {
        Object({ "saved_zones": _, .. } as fields) => {
          let fields = fields.copy()
          fields.remove("saved_zones")
          Json::object(fields)
        }
        _ => sheet
      }
    }),
  )
}

///|
/// The drawing reading in ASME Y14.5-2018, or in ISO 1101 and ISO 5459. Its sheets take the
/// standard's border zones with it.
pub fn Drawing::set_gdt_standard(
  self : Drawing,
  asme : Bool,
) -> Drawing raise DrawingError {
  self.with_fields([
    ("gdt_standard", gdt_standard_word(asme)),
    ("sheets", self.sheets_with_own_zones()),
  ])
}

///|
/// What a frame on a surface, or on a size, may say in the drawing's standard: each
/// characteristic's word with why it can't be, "" when it can.
pub fn Drawing::gdt_choices(
  self : Drawing,
  size : Bool,
) -> Array[(String, String)] {
  let asme = self.is_asme()
  characteristics
  .iter()
  .map(one => {
    let mut why = ""
    for way in [(false, true), (false, false), (true, true), (true, false)] {
      let (round, datum) = way
      let frame : ToleranceFrame = {
        asme,
        characteristic: one.0,
        size,
        value: 0.1,
        shape: if round {
          Diameter
        } else {
          Width
        },
        material: None,
        projected: None,
        datums: if datum {
          [("A", None)]
        } else {
          []
        },
      }
      try frame.check() catch {
        e => if why == "" { why = e.message() }
      } noraise {
        _ => return (one.1, "")
      }
    }
    (one.1, why)
  })
  .collect()
}

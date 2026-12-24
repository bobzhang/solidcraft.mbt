///|
/// What an expression must evaluate to.
#derive(Eq, Hash, Debug)
pub(all) enum Kind {
  Length
  Angle
  Unitless
  Mass
  Volume
  Area
}

///|
/// Every kind there is.
pub let all_kinds : ReadOnlyArray[Kind] = [
  Length,
  Angle,
  Unitless,
  Mass,
  Volume,
  Area,
]

///|
/// The kind of a value in this unit; a length for an unknown one.
pub fn Kind::from_unit(unit : String) -> Kind {
  match unit_info(unit) {
    Some((kind, _)) => kind
    None => Length
  }
}

///|
/// The unit a new parameter of this kind gets (`mm`, `deg`, `kg`, `mm³`, `mm²`
/// or none). A mass shows in kilograms, though it is worked out in grams.
pub fn Kind::default_unit(self : Kind) -> String {
  match self {
    Length => "mm"
    Angle => "deg"
    Unitless => ""
    Mass => "kg"
    Volume => "mm³"
    Area => "mm²"
  }
}

///|
/// The powers of length, angle and mass of a value of this kind.
fn Kind::dims(self : Kind) -> Dims {
  match self {
    Length => (1, 0, 0)
    Angle => (0, 1, 0)
    Unitless => (0, 0, 0)
    Mass => (0, 0, 1)
    Volume => (3, 0, 0)
    Area => (2, 0, 0)
  }
}

///|
/// The kind of a value with these powers, if it is of one (a length times an
/// angle is not).
fn Kind::of_dims(dims : Dims) -> Kind? {
  for kind in all_kinds {
    if kind.dims() == dims {
      return Some(kind)
    }
  }
  None
}

///|
/// The kind as a message names it.
fn Kind::word(self : Kind) -> String {
  match self {
    Length => "a length"
    Angle => "an angle"
    Unitless => "a unit-less number"
    Mass => "a mass"
    Volume => "a volume"
    Area => "an area"
  }
}

///|
/// The name the kind is saved under.
fn Kind::saved_name(self : Kind) -> String {
  match self {
    Length => "length"
    Angle => "angle"
    Unitless => "unitless"
    Mass => "mass"
    Volume => "volume"
    Area => "area"
  }
}

///|
pub impl ToJson for Kind with fn to_json(self) {
  Json::string(self.saved_name())
}

///|
pub impl @json.FromJson for Kind with fn from_json(json, path) {
  if json is String(name) {
    for kind in all_kinds {
      if kind.saved_name() == name {
        return kind
      }
    }
  }
  raise @json.JsonDecodeError((path, "expected a kind of value"))
}

///|
pub extend Kind with ToJson::{to_json}

///|
/// Units a parameter or an expression may use: name, kind and size (mm,
/// radians, grams, mm³ or mm²). A unit's name can't be a parameter's. Left out
/// on purpose: `l`, `L` and `t` (common names of a length or a thickness),
/// powers in ASCII such as `m3` (an M3 screw; `cm^3` works) and `oz` (a mass or
/// a volume?).
pub let units : ReadOnlyArray[(String, Kind, Double)] = [
  ("mm", Length, 1.0),
  ("cm", Length, 10.0),
  ("m", Length, 1000.0),
  ("um", Length, 0.001),
  ("\u{b5}m", Length, 0.001),
  ("in", Length, 25.4),
  ("inch", Length, 25.4),
  ("ft", Length, 304.8),
  ("yd", Length, 914.4),
  ("km", Length, 1000000.0),
  ("mil", Length, 0.0254),
  ("nm", Length, 1.0e-6),
  ("deg", Angle, pi / 180.0),
  ("rad", Angle, 1.0),
  ("g", Mass, 1.0),
  ("kg", Mass, 1000.0),
  ("lb", Mass, 453.59237),
  ("ml", Volume, 1000.0),
  ("mm³", Volume, 1.0),
  ("cm³", Volume, 1000.0),
  ("m³", Volume, 1.0e9),
  ("in³", Volume, 16387.064),
  ("ft³", Volume, 28316846.592),
  ("mm²", Area, 1.0),
  ("cm²", Area, 100.0),
  ("m²", Area, 1.0e6),
  ("in²", Area, 645.16),
  ("ft²", Area, 92903.04),
]

///|
/// Constants an expression may use.
pub let constants : ReadOnlyArray[String] = ["pi", "PI"]

///|
const INCH_MM : Double = 25.4

///|
const FOOT_MM : Double = 304.8

///|
/// The unit an expression names, in its listed spelling or with a Greek mu.
fn find_unit(name : String) -> (Kind, Double)? {
  let name = canonical_unit(name)
  for unit in units {
    if unit.0 == name {
      return Some((unit.1, unit.2))
    }
  }
  None
}

///|
/// Kind and size (mm, radians, grams, mm³ or mm² per unit) of a parameter's
/// unit; empty means unit-less.
pub fn unit_info(unit : String) -> (Kind, Double)? {
  match trim(unit) {
    "" | "none" | "unitless" => Some((Unitless, 1.0))
    "°" | "degree" | "degrees" => Some((Angle, pi / 180.0))
    name => find_unit(name.to_owned())
  }
}

///|
/// The spelling [`units`] lists a unit under. The micro prefix is typed as the
/// micro sign (U+00B5, what the Option key gives on a Mac) or as the Greek
/// letter mu (U+03BC, what a Greek layout and most text on the web use): both
/// are a micrometre.
pub fn canonical_unit(name : String) -> String {
  if name == "\u{3bc}m" {
    "\u{b5}m"
  } else {
    name
  }
}

///|
/// Why `unit` can't be a parameter's unit (None = it is one), naming every unit
/// there is.
pub fn unit_problem(unit : String) -> String? {
  if unit_info(unit) is Some(_) {
    return None
  }
  let names = units.map(u => u.0).join(", ")
  Some("unknown unit `\{unit}` (\{names} or none)")
}

///|
fn is_unit(name : String) -> Bool {
  find_unit(name) is Some(_)
}

///|
/// Whether `id` names a length unit of this size in millimetres, whatever its
/// spelling (`in` and `inch`).
fn is_length_unit(id : String, mm : Double) -> Bool {
  find_unit(id) is Some((Length, size)) && size == mm
}

///|
fn is_constant(id : String) -> Bool {
  constants.contains(id)
}

///|
/// What kind of word the expression language reserves `name` as: `unit`,
/// `constant` or `function` (None: free for a parameter).
pub fn reserved_kind(name : String) -> String? {
  if is_unit(name) {
    Some("unit")
  } else if is_constant(name) {
    Some("constant")
  } else if functions.any(f => f.0 == name) {
    Some("function")
  } else {
    None
  }
}

///|
/// Is this a name the expression language reserves (unit, constant or
/// function)?
pub fn is_reserved(name : String) -> Bool {
  reserved_kind(name) is Some(_)
}

///|
/// How unit-less numbers are read: by default in each kind's default unit
/// ([`Kind::default_unit`]), so a bare number means what it shows as.
#derive(Eq, Debug)
pub(all) struct Defaults {
  /// Millimetres per unit-less length number.
  len : Double
  /// Radians per unit-less angle number.
  ang : Double
  /// Grams per unit-less mass number (1000 by default: kilograms).
  mass : Double
  /// Cubic millimetres per unit-less volume number.
  vol : Double
  /// Square millimetres per unit-less area number.
  area : Double
}

///|
/// Millimetres, degrees, kilograms, mm³ and mm².
pub fn Defaults::default() -> Defaults {
  { len: 1.0, ang: pi / 180.0, mass: 1000.0, vol: 1.0, area: 1.0, }
}

///|
pub impl Default for Defaults with fn default() {
  Defaults::default()
}

///|
/// Defaults for a parameter with this unit (`in` reads bare numbers as inches,
/// `kg` as kilograms); the document's length unit covers lengths for the other
/// kinds.
pub fn Defaults::for_unit(unit : String, doc_len : Double) -> Defaults {
  // An area or a volume follows the length, as its square or cube.
  let d = {
    ..Defaults::default(),
    len: doc_len,
    area: doc_len * doc_len,
    vol: doc_len * doc_len * doc_len,
  }
  match unit_info(unit) {
    Some((Length, s)) => { ..d, len: s, }
    Some((Angle, s)) => { ..d, ang: s, }
    Some((Mass, s)) => { ..d, mass: s, }
    Some((Volume, s)) => { ..d, vol: s, }
    Some((Area, s)) => { ..d, area: s, }
    Some((Unitless, _)) | None => d
  }
}

///|
/// The size of a unit-less number read as a value of this kind.
fn Defaults::scale(self : Defaults, kind : Kind) -> Double {
  match kind {
    Length => self.len
    Angle => self.ang
    Unitless => 1.0
    Mass => self.mass
    Volume => self.vol
    Area => self.area
  }
}

///|
/// The length unit of a design with these units: `mm` unless they name another
/// length unit.
pub fn length_unit_or_mm(design_units : String) -> String {
  let unit = trim(design_units).to_owned()
  if unit_info(unit) is Some((Length, _)) {
    unit
  } else {
    "mm"
  }
}

///|
/// The unit a value of this kind shows in for a design in `design_units`: a
/// length in the design's unit ([`length_unit_or_mm`]), an area or a volume in
/// its square or cube when the table has one (`in²`, `ft³`), and anything else
/// in its kind's default.
pub fn unit_for_design(kind : Kind, design_units : String) -> String {
  let length = length_unit_or_mm(design_units)
  let unit = match kind {
    Length => return length
    Area => length + "²"
    Volume => length + "³"
    _ => return kind.default_unit()
  }
  if unit_info(unit) is Some((k, _)) && k == kind {
    unit
  } else {
    kind.default_unit()
  }
}

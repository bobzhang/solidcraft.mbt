// Parameter expressions: `2 * width + 5 mm`, `angle / 2`, `sqrt(a^2 + b^2)`,
// `atan2(h; w)`.
//
// Values carry a simple dimension (powers of length, angle and mass; a volume
// is a length³ and an area a length²). Lengths are millimetres, angles radians
// and masses grams internally. A unit-less number added to a dimensioned value
// takes that value's unit: the parameter's own unit when it has one
// (`width + 5` adds 5 in for an inch parameter, `load + 1` 1 kg for a kilogram
// one), else its kind's default unit: millimetres, degrees, kilograms, mm³ and
// mm². A unit-less final result takes the expected unit (`2` for an inch
// parameter is 2 in). Trigonometric functions take an angle; a unit-less
// argument is read as degrees.
//
// Positions in a text are UTF-16 offsets throughout, always between characters;
// only the length limit counts UTF-8 bytes.

///|
/// An expression a feature holds, as the user wrote it (`2 * width + 5 mm`):
/// kept as text and evaluated with the design's parameters. It is saved as a
/// plain string.
#derive(Eq, Hash, Debug, Default)
pub(all) struct Expr(String)

///|
/// The expression's text.
pub fn Expr::as_str(self : Expr) -> String {
  self.0
}

///|
pub impl Show for Expr with fn output(self, logger) {
  logger.write_string(self.0)
}

///|
/// In code point order.
pub impl Compare for Expr with fn compare(self, other) {
  compare_code_points(self.0, other.0)
}

///|
pub impl ToJson for Expr with fn to_json(self) {
  Json::string(self.0)
}

///|
pub impl @json.FromJson for Expr with fn from_json(json, path) {
  match json {
    String(s) => Expr(s)
    _ => raise @json.JsonDecodeError((path, "expected a string"))
  }
}

///|
pub extend Expr with Show::{to_string}

///|
pub extend Expr with ToJson::{to_json}

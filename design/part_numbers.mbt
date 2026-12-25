// Part numbers built from parameters, and the quantities of a bill of materials. Ported from
// `refreshed_part_numbers` of `crates/doc/src/metadata.rs` and `amount` of
// `crates/doc/src/bom/quantity.rs`.

///|
const BUILT_NUMBER = "part_number_expression"

///|
const MAX_AMOUNT = 1.0e9

///|
/// Units of weight and volume, in which nothing is counted yet.
let heavy : Array[String] = ["g", "kg", "lb", "ml", "mm³", "cm³", "m³"]

///|
/// What a text such as `'STRIP-' + number(k, 0)` comes to with the parameters as they are.
pub fn Design::words(self : Design, text : String) -> String raise DesignError {
  self.table().words(text)
}

///|
fn Table::words(self : Table, text : String) -> String raise DesignError {
  let lookup = @paramtext.TextLookup::new(self.texts)
  lookup.eval_words(text, self.values, self.units, has_parameter=name => {
    self.has(name)
  }) catch {
    e => raise Invalid(e.message())
  }
}

///|
/// Raises where `text` is no quantity of a bill of materials: a number of pieces or a length,
/// above 0.
pub fn Design::check_quantity(
  self : Design,
  text : String,
) -> Unit raise DesignError {
  ignore(self.quantity(text))
}

///|
/// The quantity of a bill of materials that `text` comes to, and whether it is a length in mm
/// rather than a number of pieces.
pub fn Design::quantity(
  self : Design,
  text : String,
) -> (Double, Bool) raise DesignError {
  let values = self.table().values
  let not_yet = "not supported yet: mass and volume quantities"
  let value = @expr.eval_with(text, name => {
    match values.get(name) {
      Some(value) => value
      None =>
        raise ExprError(
          if heavy.contains(name) {
            not_yet
          } else {
            "unknown parameter `\{name}`"
          },
        )
    }
  }) catch {
    e => raise Invalid(e.message())
  }
  let what = value.describe()
  match (value.len, value.ang, value.mass) {
    (0, 0, 0) | (1, 0, 0) => ()
    (2, 0, 0) => raise Invalid("not supported yet: area quantities")
    (3, 0, 0) | (0, 0, 1) => raise Invalid(not_yet)
    _ =>
      raise Invalid("a quantity is a number of pieces or a length, not \{what}")
  }
  if !(value.v > 0 && value.v <= MAX_AMOUNT) {
    raise Invalid("a quantity is above 0 and at most 1e9")
  }
  (value.v, value.len == 1)
}

///|
/// The design with each part number that is built from parameters worked out from them again. One
/// that can't be stays as it was.
fn Design::numbered(self : Design) -> Design raise DesignError {
  if !self.text.contains(BUILT_NUMBER) || self.newer {
    return self
  }
  let table = self.table()
  guard parse(self.text) is Object(root) else { return self }
  let edits = self.edits()
  let renew = (path : Array[@inputs.Step], owner : Json?) => {
    guard owner is Some(Object({ "metadata": Object(kept), .. })) &&
      kept.get(BUILT_NUMBER) is Some(String(text)) &&
      text != "" else {
      return
    }
    let number = table.words(text) catch { _ => return }
    if number != text_at(kept, "part_number") {
      let path = [..path, Key("metadata")]
      if number == "" {
        edits.thin_object(path, name => name == "part_number")
      } else {
        edits.set_field(path, "part_number", Json::string(number))
      }
    }
  }
  renew([], Some(Json::object(root)))
  for i, c in items_at(root, "components") {
    renew([Key("components"), At(i)], Some(c))
  }
  if edits.changes.is_empty() {
    self
  } else {
    self.with_edits(edits)
  }
}

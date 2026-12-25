///|
/// The value of the parameter `name` in mm; refused where it has none or isn't a length.
pub fn Design::length_parameter(
  self : Design,
  name : String,
) -> Double raise DesignError {
  self.settle()
  let table = self.table()
  if table.errors.get(name) is Some(why) {
    raise Invalid("`\{name}` has no value: \{why}")
  }
  guard table.values.get(name) is Some(value) else {
    raise Invalid("There is no parameter `\{name}`.")
  }
  value.to_kind(Length) catch {
    ExprError(why) => raise Invalid("`\{name}` must be a length: \{why}")
  }
}

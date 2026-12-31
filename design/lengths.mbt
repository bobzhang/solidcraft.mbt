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

///|
/// What an expression comes to as a length in mm. A bare number is in mm; what the parameters
/// make of one that has no unit is in the design's unit, as in the inputs of features.
pub fn Design::length(self : Design, text : String) -> Double raise DesignError {
  self.settle()
  let table = self.table()
  let defaults = if @expr.is_literal(text) {
    @expr.Defaults::default()
  } else {
    { ..@expr.Defaults::default(), len: doc_len(table.units), }
  }
  @expr.eval_with(text, defaults~, name => table.read(name)).to_kind(
    Length,
    defaults~,
  ) catch {
    ExprError(why) => raise Invalid(why)
  }
}

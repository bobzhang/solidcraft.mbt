// The other places of a design that read parameters, which `uses` finds.

///|
/// Every place outside features' inputs and sketches that holds an expression.
fn Table::places(self : Table) -> Array[@uses.Place] raise DesignError {
  @uses.places(
    Json::object(self.document),
    @set.Set::from_array(self.texts.map(p => p.name)),
  ) catch {
    why => raise Invalid("damaged design: \{why}")
  }
}

///|
/// Does the original list the place as a user of the parameter.
fn reads_name(place : @uses.Place, name : String) -> Bool {
  place.reads_parameter(name) ||
  (place.reads is Text && @paramtext.references(place.text).contains(name))
}

///|
/// The text of the place after `old` is renamed; `is_text` when that is a text parameter.
fn renamed(
  place : @uses.Place,
  old : String,
  new : String,
  is_text : Bool,
  word : Bool,
) -> String {
  let text = place.text
  match place.reads {
    Name => if text == old { new } else { text }
    Text | TextOverride | UnlistedText =>
      @paramtext.rename_reference(text, old, new)
    TypedOverride => text
    NumericOverride if is_text => text
    // These are the curve's own, and the rule's own thickness.
    Curve if old == "step" || old == "t" => text
    RuleField(field) if old == "Thickness" && field != "thickness" => text
    _ if word => @expr.rename_word(text, old, new)
    _ => @expr.rename_reference(text, old, new)
  }
}

///|
/// What the original calls the text at the place when a new name makes it too long.
fn Table::called(self : Table, place : @uses.Place) -> String {
  match place.path[:] {
    [Key("features"), At(i), ..] => {
      let part = if place.reads is Text {
        "thread size"
      } else {
        "joint expression"
      }
      "feature `\{self.features[i].name}` \{part}"
    }
    [Key("occurrences"), ..] => "occurrence move expression"
    [Key("sheet") | Key("plastic"), ..] => "rule expression"
    [Key("assembly"), ..] =>
      match place.reads {
        Curve => "motion study curve expression"
        NumericOverride | TextOverride => "motion study override"
        _ => "assembly expression"
      }
    _ => place.user
  }
}

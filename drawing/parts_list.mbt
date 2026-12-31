// Ported from crates/doc/src/drawing/table.rs, crates/engine/src/drawing_table_paper.rs and
// crates/doc/src/display_units.rs: the rows a parts list on a sheet takes from the design's bill of
// materials.

///|
/// The bill of materials behind a parts list, with the placements each row counts.
fn Drawing::listed(
  self : Drawing,
  list : PartsList,
  mass : Bool,
  subject : () -> Result[Subject, DrawingError],
) -> (@bom.Bom, @bom.Tree) raise DrawingError {
  if self.sources.iter().any(s => s.id == list.source && s.path is Some(_)) {
    raise NotYet("a parts list of another design's file")
  }
  let tree = subject().unwrap_or_error().tree()
  let listed = tree.list(list.request(mass), members=true) catch {
    Invalid(why) => raise Invalid(why)
    NotYet(what) => raise NotYet(what)
  }
  (listed, tree)
}

///|
fn PartsList::request(self : PartsList, mass : Bool) -> @bom.Request {
  {
    source: self.component,
    view: @bom.View::parse(self.levels).unwrap_or(PartsOnly),
    group: if self.by_definition {
      Definition
    } else {
      PartNumber
    },
    fold: self.fold,
    mass,
    purchased_contents: self.purchased_contents,
    suppressed_parts: false,
  }
}

///|
/// The rows of parts list `list`, which is table `table` of the drawing.
fn Drawing::parts_rows(
  self : Drawing,
  table : SheetTable,
  list : PartsList,
  subject : () -> Result[Subject, DrawingError],
) -> Array[TableRow] raise DrawingError {
  let weighed = table.table.columns
    .iter()
    .any(column => column.content.iter().any(part => part is Field(_, "mass")))
  let (listed, tree) = self.listed(list, weighed, subject)
  let hardware = if list.hardware && subject().unwrap_or_error().has_hardware() {
    tree.press_in_hardware(listed) catch {
      Invalid(why) => raise Invalid(why)
      NotYet(what) => raise NotYet(what)
    }
  } else {
    []
  }
  let (unit, _) = self.length_unit(subject().unwrap_or_error().units())
  let balloons = self.ballooned(table, listed, tree)
  let rows = listed
    .rows_deep()
    .map(one => {
      let (item, row) = one
      let item = @bom.item_text(item)
      // The free properties first, so that none takes the place of a value below.
      let fields = Map::from_array(row.properties)
      fields.remove("quantity")
      fields.remove("mass")
      fields["item"] = item
      fields["part_number"] = row.part_number
      fields["name"] = row.names.join("; ")
      fields["description"] = row.description
      fields["revision"] = row.revision
      fields["material"] = row.materials.join("; ")
      fields["count"] = row.count.to_string()
      if !row.finish.is_empty() {
        fields["finish"] = row.finish
      }
      // In one of the row it is listed under, as a list reads; `count` has them all.
      match row.each_quantity.unwrap_or(row.quantity) {
        Count => fields["quantity"] = row.each.to_string()
        Pieces(n) => fields["quantity"] = "\{n}"
        Length(mm) => fields["quantity"] = length_text(mm, unit)
        Mixed | Invalid => ()
      }
      if row.mass is Grams(grams) &&
        shown_value(
          grams / list.mass.grams,
          1.0,
          list.mass.decimals,
          plain_numbers,
        )
        is Some((text, _)) {
        fields["mass"] = text.replace_all(old="\u{2212}", new="-")
      }
      fields[BALLOONED] = balloons.get(item).unwrap_or(0).to_string()
      {
        key: row.key.text(),
        assembly: row.assembly,
        purchased: row.bom_type is Purchased,
        fields,
      }
    })
  for h in hardware {
    rows.push(Hardware::counted(h).row())
  }
  rows
}

///|
/// A length with two decimals and its unit; inches with three, or four where the fourth says
/// something.
fn length_text(mm : Double, unit : String) -> String {
  let (scale, unit) = match unit {
    "cm" => (0.1, "cm")
    "m" => (0.001, "m")
    "in" => (1.0 / 25.4, "in")
    "ft" => (1.0 / 304.8, "ft")
    _ => (1.0, "mm")
  }
  let value = mm * scale
  let decimals = if unit != "in" {
    2
  } else {
    let fourth = ((value * 10000.0).round() - (value * 1000.0).round() * 10.0).abs()
    if fourth >= 0.5 {
      4
    } else {
      3
    }
  }
  "\{fixed(value, decimals)} \{unit}"
}

///|
/// The design's parts and what each holds, worked out once.
fn Subject::tree(self : Subject) -> @bom.Tree raise DrawingError {
  if self.parts is Some(known) {
    return known
  }
  let tree = @bom.Tree::of(self.model) catch {
    Invalid(why) => raise Invalid(why)
    NotYet(what) => raise NotYet(what)
  }
  self.parts = Some(tree)
  tree
}

///|
/// The unit the design shows its lengths in.
fn Subject::units(self : Subject) -> String {
  match self.root.get("units") {
    Some(String(unit)) => unit
    _ => "mm"
  }
}

///|
/// Whether the design presses hardware into a sheet.
fn Subject::has_hardware(self : Subject) -> Bool {
  self
  .list("features")
  .iter()
  .any(item => {
    item is Object(fields) &&
    fields
    .iter()
    .any(field => {
      field.0.contains("hardware") ||
      (
        field.0 == "type" &&
        field.1 is String(kind) &&
        kind.contains("hardware")
      )
    })
  })
}

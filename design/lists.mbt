// The parameters of the user as a list in a file of their own. Ported from `params_csv`
// and `import_params` in `crates/doc/src/params.rs`; the text of the lists is read and
// written by `paramtext`.

///|
/// The parameters of the user as CSV.
pub fn Design::parameters_csv(self : Design) -> String raise DesignError {
  self.settle()
  let table = self.table()
  let rows : Array[@paramtext.CsvRow] = []
  for row in table.rows() {
    if row.source is User {
      rows.push({
        name: row.name,
        unit: row.unit,
        expression: match table.text(row.name) {
          Some(i) if row.text is Some(_) => {
            let p = table.texts[i]
            @paramtext.exported(p.text, p.built)
          }
          _ => row.expression
        },
        value: if row.display_value is None {
          row.value
        } else {
          row.display_value
        },
        comment: row.comment,
        favorite: row.favorite,
      })
    }
  }
  @paramtext.write_rows(rows)
}

///|
/// Take parameters from a list, CSV with a header or JSON: those that are there change,
/// others are added. All of it is checked before anything changes.
pub fn Design::import_parameters(
  self : Design,
  text : String,
) -> Followed raise DesignError {
  self.by_hand(design => design.take_list(text))
}

///|
fn Design::take_list(
  self : Design,
  text : String,
) -> Followed raise DesignError {
  let draft = self.draft()
  let table = draft.table
  let rows = @paramtext.read_rows(text) catch {
    why => raise Invalid(why.message())
  }
  // A name may come twice: the later row changes what the earlier one says.
  let last : Map[String, Int32] = Map([])
  let as_text = []
  for i, row in rows {
    if too_long(row.expression) {
      raise Invalid("expression too long")
    }
    let was = match last.get(row.name) {
      Some(earlier) => as_text[earlier]
      None => table.text(row.name) is Some(_)
    }
    as_text.push(row.unit.map_or(was, @paramtext.is_text_unit))
    last[row.name] = i
  }
  let order = @paramtext.import_order(rows, name => table.text(name) is Some(_)) catch {
    why => raise Invalid(why.message())
  }
  let values = table.values.copy()
  let units : Map[String, String] = Map([])
  let comments : Map[String, String] = Map([])
  let len = doc_len(table.units)
  for i in order {
    let row = rows[i]
    let name = row.name
    // A new parameter takes the unit of what it reads, which comes before it.
    let unit = match row.unit {
      Some(unit) => Some(unit)
      None =>
        match units.get(name) {
          Some(unit) => Some(unit)
          None if table.has(name) || as_text[i] => None
          None => Some(infer_unit(values, row.expression, table.units))
        }
    }
    if unit is Some(unit) {
      units[name] = unit
    }
    if row.comment is Some(comment) {
      comments[name] = comment
    }
    if !as_text[i] {
      let kept = match (table.input(name), table.param(name)) {
        (Some(input), _) => input.input.kind.default_unit()
        (None, Some(at)) => table.params[at].unit
        _ => ""
      }
      let def : @expr.ParamDef = {
        name,
        expr: row.expression,
        unit: unit.unwrap_or(kept),
      }
      match (Some(@expr.eval_def(def, look(values), len)) catch { _ => None }) {
        Some(value) => values[name] = value
        None => values.remove(name)
      }
    }
  }
  // New ones are listed in the order they first come in.
  let seen = Map([])
  let marks = []
  for row in rows {
    if row.favorite is Some(on) {
      marks.push((row.name.trim().to_owned(), on))
    }
    if seen.contains(row.name) {
      continue
    }
    seen[row.name] = ()
    let final_row = rows[last.get(row.name).unwrap_or(0)]
    draft.set(
      row.name,
      final_row.expression,
      units.get(row.name),
      comments.get(row.name),
      values,
    )
  }
  for mark in marks {
    if !table.has(mark.0) && !seen.contains(mark.0) {
      raise Invalid("unknown parameter `\{mark.0}`")
    }
  }
  draft.set_favorites(marks)
  draft.done()
}

// The rows as `assembly.bom` gives them, as JSON and as CSV, and the views numbered in a design.
// Ported from `crates/engine/src/cmd/bom.rs` and `crates/doc/src/csv.rs`.

///|
fn grams(mass : Mass) -> Json {
  match mass {
    Grams(grams) => Json::number(grams)
    _ => Json::null()
  }
}

///|
/// The rows as `assembly.bom` gives them: in all levels one after another, each followed by the
/// rows under it; otherwise a row's children are in it.
pub fn Bom::rows_json(self : Bom, request : Request) -> Array[Json] {
  if request.view == AllLevels {
    self
    .rows_deep()
    .map(r => self.row_json(r.1, r.0, request.mass, nested=false))
  } else {
    self.rows.map(r => self.row_json(r, [r.item], request.mass, nested=true))
  }
}

///|
fn Bom::row_json(
  self : Bom,
  row : Row,
  item : Array[Int32],
  mass : Bool,
  nested~ : Bool,
) -> Json {
  let out : Map[String, Json] = {
    "part_number": Json::string(row.part_number),
    "description": Json::string(row.description),
    "revision": Json::string(row.revision),
    "bom_type": Json::string(row.bom_type.word()),
    "count": Json::number(row.count.to_double()),
    "definition": Json::string(row.names.join("; ")),
    "material": Json::string(row.materials.join("; ")),
    "finish": Json::string(row.finish),
  }
  if item.length() <= 1 {
    out["item"] = Json::number(row.item.to_double())
    out["components"] = Json::array(
      row.components.map(id => Json::number(id.to_double())),
    )
    let free : Map[String, Json] = Map([])
    for p in row.properties {
      free[p.0] = Json::string(p.1)
    }
    out["properties"] = Json::object(free)
  } else {
    out["item"] = Json::string(item_text(item))
    out["each"] = Json::number(row.each.to_double())
  }
  if mass {
    out["mass_g"] = grams(row.mass)
  }
  match row.quantity {
    Count => ()
    Pieces(n) => {
      out["quantity"] = Json::number(n)
      out["quantity_unit"] = "pieces"
    }
    Length(mm) => {
      out["quantity"] = Json::number(mm)
      out["quantity_unit"] = "mm"
    }
    Mixed => {
      out["quantity"] = Json::null()
      out["quantity_unknown"] = "mixed"
    }
    Invalid => {
      out["quantity"] = Json::null()
      out["quantity_unknown"] = "invalid"
    }
  }
  for
    flag in [
      ("provisional", self.numbered && row.provisional),
      ("locked", row.locked),
      ("duplicate", row.duplicate),
    ] {
    if flag.1 {
      out[flag.0] = true
    }
  }
  if row.static_material {
    out["static"] = ["material"]
  }
  if nested && !row.children.is_empty() {
    out["children"] = Json::array(
      row.children.map(c => {
        self.row_json(c, [..item, c.item], mass, nested=true)
      }),
    )
  }
  Json::object(out)
}

///|
/// The digits of a number that isn't 0, without zeros at the end, and where its point is: before
/// the first of them at 0, `at` digits after it above that.
fn digits_of(x : Double) -> (String, Int32) {
  let text = x.abs().to_string().to_lower()
  let (text, power) = match text.split_once("e") {
    Some((digits, power)) => {
      let power = power.to_owned()
      let down = power.has_prefix("-")
      let mut n = 0
      for c in power {
        if c is ('0'..<='9') {
          n = n * 10 + (c.to_int() - '0')
        }
      }
      (digits.to_owned(), if down { -n } else { n })
    }
    None => (text, 0)
  }
  let (whole, part) = match text.split_once(".") {
    Some((whole, part)) => (whole.to_owned(), part.to_owned())
    None => (text, "")
  }
  let mut digits = whole + part
  let mut at = whole.length() + power
  while digits.has_prefix("0") && digits.length() > 1 {
    digits = digits[1:].to_owned()
    at -= 1
  }
  while digits.has_suffix("0") && digits.length() > 1 {
    digits = digits[:digits.length() - 1].to_owned()
  }
  (digits, at)
}

///|
/// A number written out in full, as Rust's `Display` does.
fn plain_text(x : Double) -> String {
  if x == 0.0 {
    return "0"
  }
  let (digits, at) = digits_of(x)
  let sign = if x < 0.0 { "-" } else { "" }
  if at <= 0 {
    "\{sign}0.\{"0".repeat(-at)}\{digits}"
  } else if at >= digits.length() {
    "\{sign}\{digits}\{"0".repeat(at - digits.length())}"
  } else {
    "\{sign}\{digits[:at]}.\{digits[at:]}"
  }
}

///|
/// A number as the app writes one in JSON: `1290.0`, `1.29e-9`.
fn json_text(x : Double) -> String {
  if x == 0.0 {
    return "0.0"
  }
  let (digits, at) = digits_of(x)
  if at > -5 && at <= 16 {
    let text = plain_text(x)
    return if at >= digits.length() { "\{text}.0" } else { text }
  }
  let sign = if x < 0.0 { "-" } else { "" }
  let rest = if digits.length() > 1 { ".\{digits[1:]}" } else { "" }
  "\{sign}\{digits[:1]}\{rest}e\{at - 1}"
}

///|
/// Whether `text`, after any `'` and spaces it starts with, starts as a spreadsheet's formula
/// does.
fn starts_a_formula(text : String) -> Bool {
  for c in text {
    match c {
      '\'' | ' ' => continue
      '='
      | '+'
      | '-'
      | '@'
      | '\t'
      | '\r'
      | '\n'
      | '＝'
      | '＋'
      | '－'
      | '＠' => return true
      _ => return false
    }
  }
  false
}

///|
/// Whether `text` is a finite number and nothing else.
fn is_number(text : String) -> Bool {
  if !text.iter().all(c => c is ('0'..<='9' | '.' | '+' | '-' | 'e' | 'E')) {
    return false
  }
  let body = if text is ['+' | '-', .. rest] { rest } else { text[:] }
  if body is (['+' | '-', ..] | []) {
    return false
  }
  let x = @string.parse_double(body) catch { _ => return false }
  x.abs() < @double.infinity
}

///|
/// A text field of a CSV file, always in quotes; one a spreadsheet would run as a formula is
/// written as text.
pub fn csv_quoted(text : String) -> String {
  let text = if starts_a_formula(text) && !is_number(text) {
    "'\{text}"
  } else {
    text
  }
  "\"\{text.replace_all(old="\"", new="\"\"")}\""
}

///|
/// The list as CSV: each row followed by the rows listed under it, with its mass in grams at the
/// end where `mass` was asked for.
pub fn Bom::csv(self : Bom, mass : Bool) -> String {
  let out = StringBuilder()
  let line = (fields : Array[String]) => {
    out.write_string(fields.map(csv_quoted).join(","))
    out.write_char('\n')
  }
  let head = [
    "item", "part_number", "description", "revision", "count", "definition", "material",
    "quantity", "finish",
  ]
  if mass {
    head.push("mass_g")
  }
  line(head)
  for shown in self.rows_deep() {
    let (item, r) = shown
    let fields = [
      item_text(item),
      r.part_number,
      r.description,
      r.revision,
      r.count.to_string(),
      r.names.join("; "),
      r.materials.join("; "),
      match r.quantity {
        Pieces(n) => plain_text(n)
        Length(mm) => "\{plain_text(mm)} mm"
        _ => ""
      },
      r.finish,
    ]
    if mass {
      fields.push(
        match r.mass {
          Grams(g) => json_text(g)
          _ => ""
        },
      )
    }
    line(fields)
  }
  out.to_string()
}

///|
/// The components listed whose links were read before links kept which of their parts are switched
/// off: the list may count such parts.
pub fn Bom::older_links(self : Bom, tree : Tree) -> Array[String] {
  let listed = Set([])
  for shown in self.rows_deep() {
    for id in shown.1.components {
      listed.insert(id)
    }
  }
  let links = fields_at(tree.root, "links")
  let out = []
  for c in objects(tree.root, "components") {
    guard links.get(id_at(c, "id").to_string()) is Some(Object(link)) else {
      continue
    }
    let kept = fields_at(link, "tree")
    let parts = fields_at(kept, "components")
    if kept.get("suppressing") is (None | Some(Null)) &&
      parts.values().any(id => listed.contains(whole(Some(id)).unwrap_or(0))) {
      out.push(text_at(c, "name"))
    }
  }
  out
}

///|
/// Puts a numbering into a design's file.
fn put_numbers(root : Map[String, Json], items : Array[Json]) -> Unit {
  let assembly = fields_at(root, "assembly").copy()
  if items.is_empty() {
    assembly.remove("item_numbers")
  } else {
    assembly["item_numbers"] = Json::array(items)
  }
  if assembly.is_empty() {
    root.remove("assembly")
  } else {
    root["assembly"] = Json::object(assembly)
  }
}

///|
fn put_numbering(root : Map[String, Json], new : ItemNumbers) -> Unit {
  let out = []
  let mut put = false
  for json in items_at(fields_at(root, "assembly"), "item_numbers") {
    if !put &&
      read_numbers(json) is Some(old) &&
      old.request.source == new.request.source &&
      old.request.view == new.request.view {
      out.push(new.to_json())
      put = true
    } else {
      out.push(json)
    }
  }
  if !put {
    out.push(new.to_json())
  }
  put_numbers(root, out)
}

///|
fn change(
  model : @build.Model,
  put : (Map[String, Json]) -> Unit,
) -> Unit raise BomError {
  @timeline.changing(model, () => {
    let root = model.design.root()
    put(root)
    model.design.take_root(root)
    model.update()
  }) catch {
    e => raise Invalid(@timeline.said(e))
  }
}

///|
/// Numbers the view `request` lists as `how` says and saves its numbers in the design. Whether
/// that changed it.
pub fn number(
  model : @build.Model,
  request : Request,
  how : Numbering,
) -> Bool raise BomError {
  guard Tree::of(model).numbering(request, how) is Some(new) else {
    return false
  }
  change(model, root => put_numbering(root, new))
  true
}

///|
/// Saves the numbers a view shows if it has none saved: what placing it on a sheet does, so what
/// is printed doesn't move.
pub fn keep_shown_numbers(
  model : @build.Model,
  request : Request,
) -> Unit raise BomError {
  let tree = Tree::of(model)
  if saved_in(tree.root, request) is Some(_) {
    return
  }
  if tree.numbering(request, Renumber(start=1, step=1, by_item=false))
    is Some(new) {
    change(model, root => put_numbering(root, new))
  }
}

///|
/// After a change of the design, saves the numbers of the rows that are new in its numbered views.
/// Whether the design changed.
pub fn record(model : @build.Model) -> Bool raise BomError {
  let root = model.design.copy().root() catch { e => raise Invalid("\{e}") }
  if items_at(fields_at(root, "assembly"), "item_numbers").is_empty() {
    return false
  }
  guard Tree::of(model).recorded() is Some(items) else { return false }
  change(model, root => put_numbers(root, items))
  true
}

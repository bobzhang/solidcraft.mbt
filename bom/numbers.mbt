// Item numbers: a view is numbered once someone numbers it, and from then on its rows' numbers
// are saved in the design, each under its row's key. Ported from `crates/doc/src/bom/numbers.rs`.

///|
/// The highest item number.
pub const MAX_ITEM : Int32 = 999_999

///|
/// One row's saved item number.
#derive(Eq)
priv struct ItemNumber {
  key : RowKey
  number : Int32
  locked : Bool
}

///|
/// The item numbers saved for one view of one assembly, with the options it was numbered with.
#derive(Eq)
priv struct ItemNumbers {
  request : Request
  items : Array[ItemNumber]
}

///|
/// How a view is numbered.
pub(all) enum Numbering {
  /// Each row without a saved number keeps the one it shows; only a numbered view has any.
  NewRows
  /// Every row from `start` by `step`, level by level: in the list's own order, or in that of
  /// the numbers they have, which closes the gaps. Locked rows keep theirs, which are skipped.
  Renumber(start~ : Int32, step~ : Int32, by_item~ : Bool)
  /// One row, by its item as the view shows it now: its number and its lock.
  One(row~ : Array[Int32], item~ : Int32?, locked~ : Bool?)
}

///|
fn read_member(json : Json?) -> Member? {
  guard json is Some(Object(f)) && whole(f.get("component")) is Some(component) else {
    return None
  }
  BomType::parse(text_at(f, "bom_type")).map(bom_type => {
    component,
    bom_type,
  })
}

///|
/// The numbering a design has saved as `json`; none for one that isn't one.
fn read_numbers(json : Json) -> ItemNumbers? {
  guard json is Object(f) && View::parse(text_at(f, "levels")) is Some(view) else {
    return None
  }
  let items = []
  for item in objects(f, "items") {
    guard read_member(item.get("member")) is Some(own) &&
      whole(item.get("number")) is Some(number) &&
      number <= 0x7fffffff else {
      continue
    }
    let parents = items_at(item, "parents").filter_map(m => read_member(Some(m)))
    items.push(ItemNumber::{
      key: { parents, own, },
      number: number.to_int(),
      locked: item.get("locked") == Some(true),
    })
  }
  Some({
    request: {
      source: id_at(f, "source"),
      view,
      group: Group::parse(text_at(f, "group_by")).unwrap_or(PartNumber),
      fold: f.get("group_children") == Some(true),
      mass: false,
      purchased_contents: f.get("show_purchased_contents") == Some(true),
      suppressed_parts: f.get("show_suppressed_parts") == Some(true),
    },
    items,
  })
}

///|
fn Member::to_json(self : Member) -> Json {
  {
    "component": Json::number(self.component.to_double()),
    "bom_type": Json::string(self.bom_type.word()),
  }
}

///|
fn ItemNumbers::to_json(self : ItemNumbers) -> Json {
  let r = self.request
  let out : Map[String, Json] = {
    "source": Json::number(r.source.to_double()),
    "levels": Json::string(r.view.word()),
    "group_by": Json::string(r.group.word()),
  }
  for
    flag in [
      ("group_children", r.fold),
      ("show_purchased_contents", r.purchased_contents),
      ("show_suppressed_parts", r.suppressed_parts),
    ] {
    if flag.1 {
      out[flag.0] = true
    }
  }
  out["items"] = Json::array(
    self.items.map(item => {
      let one : Map[String, Json] = Map([])
      if !item.key.parents.is_empty() {
        one["parents"] = Json::array(item.key.parents.map(m => m.to_json()))
      }
      one["member"] = item.key.own.to_json()
      one["number"] = Json::number(item.number.to_double())
      if item.locked {
        one["locked"] = true
      }
      Json::object(one)
    }),
  )
  Json::object(out)
}

///|
/// The numbering saved for the view `request` lists; the first where a damaged file has two.
fn saved_in(root : Map[String, Json], request : Request) -> ItemNumbers? {
  for json in items_at(fields_at(root, "assembly"), "item_numbers") {
    if read_numbers(json) is Some(saved) &&
      saved.request.source == request.source &&
      saved.request.view == request.view {
      return Some(saved)
    }
  }
  None
}

///|
/// Numbers `rows` as `saved` says: each its saved number, else the next at its level; then each
/// level by item number, duplicates marked. Whether the view is numbered.
fn number_rows(rows : Array[Row], saved : ItemNumbers?) -> Bool {
  guard saved is Some(saved) else { return false }
  let numbers : Map[RowKey, ItemNumber] = Map([])
  let highest : Map[Array[Member], Int32] = Map([])
  for item in saved.items {
    if item.number < 1 || item.number > MAX_ITEM || numbers.contains(item.key) {
      continue
    }
    numbers[item.key] = item
    let h = highest.get(item.key.parents).unwrap_or(0)
    highest[item.key.parents] = Int32::max(h, item.number)
  }
  number_level(rows, numbers, highest)
  true
}

///|
fn number_level(
  rows : Array[Row],
  numbers : Map[RowKey, ItemNumber],
  highest : Map[Array[Member], Int32],
) -> Unit {
  for row in rows {
    match numbers.get(row.key) {
      Some(saved) => {
        row.item = saved.number
        row.locked = saved.locked
        row.provisional = false
      }
      None => {
        let h = highest.get(row.key.parents).unwrap_or(0) + 1
        highest[row.key.parents] = h
        row.item = h
      }
    }
    number_level(row.children, numbers, highest)
  }
  sort_stably(rows, (a, b) => a.item.compare(b.item))
  let uses : Map[Int32, Int32] = Map([])
  for row in rows {
    uses[row.item] = uses.get(row.item).unwrap_or(0) + 1
  }
  for row in rows {
    row.duplicate = uses.get(row.item).unwrap_or(0) > 1
  }
}

///|
/// The view `request` asks for, numbered as `how` says: the numbering to save, or none when that
/// changes nothing.
fn Tree::numbering(
  self : Tree,
  request : Request,
  how : Numbering,
) -> ItemNumbers? raise BomError {
  let request = { ..request, mass: false, }
  let old = saved_in(self.root, request)
  let bom = self.list(request)
  let mut items : Array[ItemNumber] = []
  match how {
    NewRows => {
      guard old is Some(old) else { return None }
      let room = MAX_PLACEMENTS - old.items.length()
      let new = []
      for shown in bom.rows_deep() {
        let row = shown.1
        if row.provisional && row.item <= MAX_ITEM && new.length() < room {
          new.push(ItemNumber::{
            key: row.key,
            number: row.item,
            locked: false,
          })
        }
      }
      if new.is_empty() {
        return None
      }
      items = [..old.items, ..new]
    }
    One(row~, item~, locked~) => {
      if item is None && locked is None {
        raise Invalid("give `item`, `locked` or both")
      }
      if item is Some(n) && (n < 1 || n > MAX_ITEM) {
        raise Invalid("an item number is 1 to \{MAX_ITEM}, not \{n}")
      }
      let shown = bom.rows_deep()
      guard shown.iter().find_first(s => s.0 == row) is Some((_, target)) else {
        raise Invalid("unknown item \{item_text(row)}")
      }
      // Rows not listed now keep what was saved for them; listed ones the number they show.
      let listed = Set::from_iter(shown.iter().map(s => s.1.key))
      if old is Some(old) {
        items = old.items.filter(i => !listed.contains(i.key))
      }
      for s in shown {
        let r = s.1
        let mut one = ItemNumber::{
          key: r.key,
          number: r.item,
          locked: r.locked,
        }
        if r.key == target.key {
          one = {
            ..one,
            number: item.unwrap_or(one.number),
            locked: locked.unwrap_or(one.locked),
          }
        }
        items.push(one)
      }
    }
    Renumber(start~, step~, by_item~) => {
      for given in [("start", start), ("step", step)] {
        if given.1 < 1 || given.1 > MAX_ITEM {
          raise Invalid("`\{given.0}` is 1 to \{MAX_ITEM}, not \{given.1}")
        }
      }
      renumber(bom.rows, start, step, by_item, items)
    }
  }
  sort_stably(items, (a, b) => a.key.order(b.key))
  let new = { request, items, }
  if old == Some(new) {
    None
  } else {
    Some(new)
  }
}

///|
/// `rows` and the levels under them numbered from `start` by `step`, each level on its own.
fn renumber(
  rows : Array[Row],
  start : Int32,
  step : Int32,
  by_item : Bool,
  out : Array[ItemNumber],
) -> Unit raise BomError {
  if !by_item {
    sort_stably(rows, (a, b) => a.order(b))
  }
  let locked = Set([])
  for row in rows {
    if row.locked {
      locked.insert(row.item)
    }
  }
  let mut next = start
  for row in rows {
    if !row.locked {
      while locked.contains(next) {
        next += step
      }
      if next > MAX_ITEM {
        raise Invalid("numbering from \{start} by \{step} passes \{MAX_ITEM}")
      }
      row.item = next
      next += step
    }
    out.push({ key: row.key, number: row.item, locked: row.locked, })
    renumber(row.children, start, step, by_item, out)
  }
}

///|
/// Each numbered view of the design with its new rows' numbers saved, and a component's views
/// dropped once it is gone: the numberings to save, or none when nothing changed. A view that
/// can't be listed now is left as it is.
fn Tree::recorded(self : Tree) -> Array[Json]? {
  let all = items_at(fields_at(self.root, "assembly"), "item_numbers")
  let out = []
  let mut changed = false
  let views = []
  for json in all {
    guard read_numbers(json) is Some(saved) else {
      out.push(json)
      continue
    }
    let (source, view) = (saved.request.source, saved.request.view)
    if (source != 0 && !self.components.contains(source)) ||
      views.contains((source, view.word())) {
      changed = true
      continue
    }
    views.push((source, view.word()))
    let new = self.numbering(saved.request, NewRows) catch { _ => None }
    match new {
      Some(new) => {
        changed = true
        out.push(new.to_json())
      }
      None => out.push(json)
    }
  }
  if changed {
    Some(out)
  } else {
    None
  }
}

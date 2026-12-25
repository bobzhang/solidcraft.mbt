// The bill of materials of an assembly (the design, or one component's definition): the rows of
// a view, typed. Ported from `crates/doc/src/bom.rs`.

///|
/// Why a list can't be made or numbered.
pub(all) suberror BomError {
  /// What the app refuses too.
  Invalid(String)
  /// What this port doesn't do yet.
  NotYet(String)
}

///|
pub fn BomError::message(self : BomError) -> String {
  match self {
    Invalid(why) => why
    NotYet(what) => "This port can't do that yet: \{what}"
  }
}

///|
pub impl Show for BomError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// How a component counts where it is placed.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum BomType {
  Normal
  /// No row of its own: what it holds counts as if it were placed directly there.
  Phantom
  /// Shown, but counted nowhere, nor is what it holds.
  Reference
  /// Bought: one row, nothing inside it listed.
  Purchased
  /// Made as one item that doesn't come apart: one row, its purchased parts beside it.
  Inseparable
}

///|
extend BomType with Compare::{compare}

///|
pub fn BomType::word(self : BomType) -> String {
  match self {
    Normal => "normal"
    Phantom => "phantom"
    Reference => "reference"
    Purchased => "purchased"
    Inseparable => "inseparable"
  }
}

///|
pub fn BomType::parse(word : String) -> BomType? {
  ([Normal, Phantom, Reference, Purchased, Inseparable] : Array[BomType])
  .iter()
  .find_first(t => t.word() == word)
}

///|
#derive(Eq, Debug)
pub(all) enum View {
  /// Parts only: every part at any depth, counted through its subassemblies.
  PartsOnly
  /// The assembly's direct contents, a subassembly as one row.
  FirstLevel
  /// The assembly's direct contents, each subassembly with its own rows under it, to any depth.
  AllLevels
}

///|
/// The word files and commands use.
pub fn View::word(self : View) -> String {
  match self {
    PartsOnly => "flat"
    FirstLevel => "top"
    AllLevels => "all"
  }
}

///|
pub fn View::parse(word : String) -> View? {
  ([PartsOnly, FirstLevel, AllLevels] : Array[View])
  .iter()
  .find_first(v => v.word() == word)
}

///|
/// What one row gathers.
#derive(Eq, Debug)
pub(all) enum Group {
  /// The definitions that share a part number; one without a number is a row of its own.
  PartNumber
  /// One definition.
  Definition
}

///|
pub fn Group::word(self : Group) -> String {
  match self {
    PartNumber => "part_number"
    Definition => "definition"
  }
}

///|
pub fn Group::parse(word : String) -> Group? {
  ([PartNumber, Definition] : Array[Group])
  .iter()
  .find_first(g => g.word() == word)
}

///|
/// What a bill of materials lists.
#derive(Eq, Debug)
pub(all) struct Request {
  /// The assembly listed: a component, or 0 for the design.
  source : UInt64
  view : View
  group : Group
  /// A normal part with a part number is one row, and what it holds is listed under it.
  fold : Bool
  /// Weigh each row and the assembly.
  mass : Bool
  /// In all levels, what a purchased part holds is listed under it too.
  purchased_contents : Bool
  /// A part a configuration switches off is listed as placed.
  suppressed_parts : Bool
}

///|
/// The design's parts only, by part number.
pub fn Request::usual() -> Request {
  {
    source: 0,
    view: PartsOnly,
    group: PartNumber,
    fold: false,
    mass: false,
    purchased_contents: false,
    suppressed_parts: false,
  }
}

///|
/// A component as one placement counts: its id, and the type it counts as there.
#derive(Eq, Compare, Hash, Debug)
pub(all) struct Member {
  component : UInt64
  bom_type : BomType
}

///|
extend Member with Compare::{compare}

///|
/// A row's identity: the members of the rows it is listed under, outermost first, and its own
/// lowest member. A row's part number and contents don't change it.
#derive(Eq, Hash, Debug)
pub(all) struct RowKey {
  parents : Array[Member]
  own : Member
}

///|
fn RowKey::order(self : RowKey, other : RowKey) -> Int32 {
  for i in 0..<Int32::min(self.parents.length(), other.parents.length()) {
    let c = self.parents[i].compare(other.parents[i])
    if c != 0 {
      return c
    }
  }
  let c = self.parents.length().compare(other.parents.length())
  if c != 0 {
    c
  } else {
    self.own.compare(other.own)
  }
}

///|
/// The key as text, for what names a row by a word: a table's overrides.
pub fn RowKey::text(self : RowKey) -> String {
  [..self.parents, self.own]
  .map(m => "\{id_text(m.component)}:\{m.bom_type.word()}")
  .join("/")
}

///|
/// An id as files spell it: 13 characters of base32.
fn id_text(id : UInt64) -> String {
  let letters = "0123456789abcdefghjkmnpqrstvwxyz"
  let out = StringBuilder()
  for i in 0..<13 {
    let digit = (id >> (60 - 5 * i)) & 31
    out.write_char(letters[digit.to_int()].unsafe_to_char())
  }
  out.to_string()
}

///|
/// What one of a row's parts stands for when it is weighed, so that the rows of any list add up
/// to the assembly once.
#derive(Eq, Hash, Debug)
pub(all) enum Holds {
  /// Its own bodies and everything placed inside it.
  All
  /// Its own bodies alone.
  Own
  /// Everything but its purchased parts, which are listed beside it.
  AllButPurchased
}

///|
#derive(Eq, Debug)
pub(all) enum Mass {
  NotAsked
  Grams(Double)
  Unknown(Unknown)
}

///|
/// Why a mass isn't known.
#derive(Eq, Debug)
pub(all) enum Unknown {
  NothingToWeigh
  /// A body in it can't be measured, or measures inside out.
  Unmeasurable
  /// The definitions the row gathers weigh differently.
  Differs
}

///|
/// One row of a view.
pub struct Row {
  key : RowKey
  /// Its item number among the rows it is listed with.
  mut item : Int32
  /// Its item number isn't saved yet.
  mut provisional : Bool
  mut locked : Bool
  /// Another row listed with it has the same item number.
  mut duplicate : Bool
  bom_type : BomType
  /// Its first definition places others.
  assembly : Bool
  stands_for : Holds
  /// The definitions it gathers, by id, and their names, each once.
  components : Array[UInt64]
  names : Array[String]
  part_number : String
  description : String
  revision : String
  finish : String
  /// The definitions' free properties, by name; where several give one name, the first's.
  properties : Array[(String, String)]
  /// The materials of what one of its parts stands for, in body order; for an assembly the one
  /// all of it shares, else none.
  mut materials : Array[String]
  /// Its material was typed in for the component.
  mut static_material : Bool
  /// How many are listed: in all, and in one of the row it is listed under.
  count : Int64
  each : Int64
  /// What its placements add up to, and those in one of the row it is listed under where there
  /// are several such.
  quantity : Quantity
  each_quantity : Quantity?
  /// The placements it counts, by their occurrence paths from the assembly listed.
  members : Array[Array[UInt64]]
  mut mass : Mass
  children : Array[Row]
}

///|
/// A view's rows.
pub struct Bom {
  source : UInt64
  rows : Array[Row]
  /// Every placement listed, and each copy of a part copied as bodies.
  occurrences : Int64
  /// What the assembly weighs, measured and not added up from the rows.
  mass : Mass
  /// Its item numbers are saved.
  numbered : Bool
  /// Where each member's row is: its place among the rows, then among each one's children.
  priv index : Map[Array[UInt64], Array[Int32]]
}

///|
/// Why a placement is counted in no row.
#derive(Eq, Debug)
pub(all) enum Unlisted {
  /// No placement below the assembly listed has that path.
  NotFound
  /// It counts as a reference, or is inside one.
  Reference
  /// It has no row of its own and isn't part of what the row around it stands for.
  NoRow
}

///|
/// Every row, each followed by the rows under it, with its item numbers from the top: `[1, 2]`
/// reads 1.2.
pub fn Bom::rows_deep(self : Bom) -> Array[(Array[Int32], Row)] {
  let out = []
  let stack = self.rows.rev().map(r => ([r.item], r))
  while stack.pop() is Some((item, row)) {
    for child in row.children.rev() {
      stack.push(([..item, child.item], child))
    }
    out.push((item, row))
  }
  out
}

///|
/// Item numbers as one reads them: `[1, 2]` is "1.2".
pub fn item_text(item : Array[Int32]) -> String {
  item.map(n => n.to_string()).join(".")
}

///|
/// The row a placement is counted in, by its path from the assembly listed: the one that lists
/// it, else that of the part it is inside when it is part of what that row stands for. `tree` is
/// the one the list was made from, with its members.
fn Bom::row_of(
  self : Bom,
  tree : Tree,
  path : Array[UInt64],
) -> Result[(Array[Int32], Row), Unlisted] {
  if path.length() > MAX_PLACEMENT_DEPTH {
    return Err(NotFound)
  }
  let members = []
  let mut component = self.source
  for id in path {
    guard tree.contents(component).iter().find_first(p => p.occurrence == id)
      is Some(placed) else {
      return Err(NotFound)
    }
    if placed.what.bom_type is Reference {
      return Err(Reference)
    }
    members.push(placed.what)
    component = placed.what.component
  }
  for n = path.length(); n > 0; n = n - 1 {
    guard self.index.get(path[:n].to_owned()) is Some(at) else { continue }
    guard self.row_at(at) is Some((item, row)) else { return Err(NoRow) }
    return if members[n:].iter().all(m => tree.adds_to(row.stands_for, m)) {
      Ok((item, row))
    } else {
      Err(NoRow)
    }
  }
  Err(NoRow)
}

///|
fn Bom::row_at(self : Bom, at : Array[Int32]) -> (Array[Int32], Row)? {
  let item = []
  let mut level = self.rows
  let mut found : Row? = None
  for i in at {
    guard level.get(i) is Some(row) else { return None }
    item.push(row.item)
    level = row.children
    found = Some(row)
  }
  found.map(row => (item, row))
}

///|
/// The item ("1.2") of the row a placement is counted in, by its path from the top of the
/// design: a balloon's.
pub fn Bom::item_of(
  self : Bom,
  tree : Tree,
  path : Array[UInt64],
) -> Result[String, Unlisted] {
  guard tree.below(self.source, path) is Some(below) else {
    return Err(NotFound)
  }
  match self.row_of(tree, below) {
    Ok((item, _)) => Ok(item_text(item))
    Err(why) => Err(why)
  }
}

///|
/// The row of [`Bom::item_of`].
pub fn Bom::row_at_path(
  self : Bom,
  tree : Tree,
  path : Array[UInt64],
) -> Result[Row, Unlisted] {
  guard tree.below(self.source, path) is Some(below) else {
    return Err(NotFound)
  }
  match self.row_of(tree, below) {
    Ok((_, row)) => Ok(row)
    Err(why) => Err(why)
  }
}

///|
/// Where each member's row is.
fn index_of(rows : Array[Row]) -> Map[Array[UInt64], Array[Int32]] {
  let index = Map([])
  let stack = rows.mapi((i, r) => ([i], r))
  while stack.pop() is Some((at, row)) {
    for path in row.members {
      index[path] = at
    }
    for i, child in row.children {
      stack.push(([..at, i], child))
    }
  }
  index
}

///|
/// The order of two texts by their characters.
fn text_order(a : String, b : String) -> Int32 {
  let (x, y) = (a.iter(), b.iter())
  for ;; {
    match (x.next(), y.next()) {
      (None, None) => return 0
      (None, _) => return -1
      (_, None) => return 1
      (Some(a), Some(b)) => if a != b { return a.compare(b) }
    }
  }
}

///|
fn[T] list_order(a : Array[T], b : Array[T], one : (T, T) -> Int32) -> Int32 {
  for i in 0..<Int32::min(a.length(), b.length()) {
    let c = one(a[i], b[i])
    if c != 0 {
      return c
    }
  }
  a.length().compare(b.length())
}

///|
/// The order a level lists its rows in until it is numbered: by part number; rows without one
/// after them, by name; one part's rows by type.
fn Row::order(self : Row, other : Row) -> Int32 {
  let c = self.part_number.is_empty().compare(other.part_number.is_empty())
  if c != 0 {
    return c
  }
  let c = text_order(self.part_number, other.part_number)
  if c != 0 {
    return c
  }
  let c = list_order(self.names, other.names, text_order)
  if c != 0 {
    return c
  }
  let c = list_order(self.components, other.components, (a, b) => a.compare(b))
  if c != 0 {
    return c
  }
  self.bom_type.compare(other.bom_type)
}

///|
/// Sorts in place, equals staying in their order.
fn[T] sort_stably(items : Array[T], order : (T, T) -> Int32) -> Unit {
  let numbered = items.mapi((i, item) => (i, item))
  numbered.sort_by((a, b) => {
    let c = order(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  for i, item in numbered {
    items[i] = item.1
  }
}

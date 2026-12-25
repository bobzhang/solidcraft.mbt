// The rows of a view: which placements count, in which row, and what each row holds. Ported
// from `classify`, `walk`, `level`, `row`, `kits` and `list_with` of `crates/doc/src/bom.rs`.

///|
/// How a walk lists what it passes.
priv enum Walk {
  /// What the view lists.
  Listed
  /// Inside an inseparable part in parts only: just its purchased parts, at any depth.
  PurchasedOnly
}

///|
/// What a placed component is like, as far as listing it goes.
priv struct Look {
  /// It places components of its own.
  contents : Bool
  /// It has bodies of its own.
  bodies : Bool
  /// It is a part with a part number in a list that folds.
  folded : Bool
  /// What it holds is listed under it if it is purchased.
  open_purchased : Bool
  /// It is switched off, in a list that doesn't ask for those.
  off : Bool
}

///|
/// How one placement counts.
priv struct Step {
  /// It is counted in a row here.
  row : Bool
  /// How what it holds is walked; none: not at all.
  inside : Walk?
  /// What it holds is listed as its row's children.
  kit : Bool
  /// What its row stands for when weighed.
  holds : Holds
}

///|
/// How a placement counts in `view`: the one rule every list and every mass read.
fn classify(view : View, walk : Walk, bom_type : BomType, look : Look) -> Step {
  let nothing = { row: false, inside: None, kit: false, holds: All, }
  let row = (holds : Holds) => { ..nothing, row: true, holds, }
  let contents = (walk : Walk) => if look.contents { Some(walk) } else { None }
  if look.off {
    return nothing
  }
  match (bom_type, walk) {
    (Reference, _) => nothing
    (Phantom, Listed) =>
      { row: look.bodies, inside: Some(Listed), kit: false, holds: Own, }
    (Phantom, PurchasedOnly) => { ..nothing, inside: Some(walk), }
    (Purchased, Listed) if view == AllLevels && look.open_purchased =>
      { ..row(All), inside: contents(Listed), kit: true, }
    (Purchased, _) => row(All)
    (_, PurchasedOnly) => { ..nothing, inside: contents(PurchasedOnly), }
    (Inseparable, Listed) =>
      if look.folded {
        { ..row(All), inside: contents(PurchasedOnly), kit: true, }
      } else if view == PartsOnly {
        { ..row(AllButPurchased), inside: contents(PurchasedOnly), }
      } else {
        row(All)
      }
    (Normal, Listed) =>
      if look.folded {
        { ..row(All), inside: contents(Listed), kit: true, }
      } else {
        match view {
          PartsOnly =>
            {
              row: !look.contents || look.bodies,
              inside: contents(Listed),
              kit: false,
              holds: Own,
            }
          FirstLevel => row(All)
          AllLevels => { ..row(All), inside: contents(Listed), kit: true, }
        }
      }
  }
}

///|
/// Whether a placement of `bom_type` inside a part adds to what the part's row stands for: a
/// reference adds nothing, and what the list shows beside the row isn't weighed with it.
fn adds(holds : Holds, bom_type : BomType) -> Bool {
  match holds {
    Own => false
    All => bom_type != Reference
    AllButPurchased => !(bom_type is (Reference | Purchased))
  }
}

///|
/// One placement a list counts in a row.
priv struct Entry {
  what : Member
  holds : Holds
  /// The folded placement, by its place in the entries, whose children it is among.
  kit : Int32?
  /// Its occurrence path, kept when the list keeps its members.
  path : Array[UInt64]
}

///|
priv struct Frame {
  component : UInt64
  depth : Int32
  path : Array[UInt64]
  walk : Walk
  kit : Int32?
}

///|
/// Every placement below `request.source` that `request` counts in a row, in one walk under one
/// budget.
fn walk(
  tree : Tree,
  request : Request,
  members : Bool,
) -> Array[Entry] raise BomError {
  let entries : Array[Entry] = []
  let mut visited = 0
  let stack = [
    Frame::{
      component: request.source,
      depth: 0,
      path: [],
      walk: Listed,
      kit: None,
    },
  ]
  while stack.pop() is Some(frame) {
    for placed in tree.contents(frame.component) {
      visited += 1
      if frame.depth >= MAX_PLACEMENT_DEPTH || visited > MAX_PLACEMENTS {
        raise too_big()
      }
      let component = placed.what.component
      // What a folded part holds is listed as parts only lists it, and isn't folded again; in
      // all levels what any row holds is listed in all levels again.
      let (view, folds) = match frame.kit {
        Some(_) =>
          (if request.view == AllLevels { AllLevels } else { PartsOnly }, false)
        None => (request.view, request.fold)
      }
      let numbered = tree.components
        .get(component)
        .bind(c => property(c, "part_number"))
        is Some(_)
      let step = classify(view, frame.walk, placed.what.bom_type, {
        contents: tree.children.contains(component),
        bodies: tree.bodies.contains(component),
        folded: folds && numbered,
        open_purchased: request.purchased_contents,
        off: !request.suppressed_parts && tree.switched_off(component),
      })
      let path = if members { [..frame.path, placed.occurrence] } else { [] }
      let here = entries.length()
      if step.row {
        entries.push({
          what: placed.what,
          holds: step.holds,
          kit: frame.kit,
          path,
        })
      }
      if step.inside is Some(walk) {
        let kit = if step.kit { Some(here) } else { frame.kit }
        stack.push({ component, depth: frame.depth + 1, path, walk, kit, })
      }
    }
  }
  entries
}

///|
/// The placements a list counts, what each folded or all-levels row holds, and each one's kit.
priv struct Listing {
  entries : Array[Entry]
  /// What each entry holds: the entries listed as its children.
  kids : Array[Array[Int32]]
  kits : Array[Int32]
}

///|
/// What a row gathers by: a part number, or the definition.
#derive(Eq, Hash)
priv enum Gathers {
  Number(String)
  Definition(UInt64)
}

///|
/// What a row of `what` gathers by; none for an occurrence of a component that isn't there.
fn Tree::gathers(self : Tree, what : Member, group : Group) -> Gathers? {
  self.components
  .get(what.component)
  .map(c => {
    match property(c, "part_number") {
      Some(number) if group == PartNumber => Number(number)
      _ => Definition(what.component)
    }
  })
}

///|
/// Each entry's kit, as a number: two have the same when what they hold is the same parts, counted
/// as the same types, each holding the same again all the way down.
fn Tree::kits(
  self : Tree,
  entries : Array[Entry],
  kids : Array[Array[Int32]],
) -> Array[Int32] {
  let kit_ids : Map[Array[Int32], Int32] = Map([])
  let placed_ids : Map[(Gathers?, BomType, Int32), Int32] = Map([])
  let placed = Array::make(entries.length(), 0)
  let kits = Array::make(entries.length(), 0)
  // An entry's children come after it, so theirs are known first.
  for i = entries.length() - 1; i >= 0; i = i - 1 {
    let held = []
    for k in kids[i] {
      for _ in 0..<self.per_placement(entries[k].what.component) {
        held.push(placed[k])
      }
    }
    held.sort()
    let kit = match kit_ids.get(held) {
      Some(kit) => kit
      None => {
        let next = kit_ids.length()
        kit_ids[held] = next
        next
      }
    }
    kits[i] = kit
    let what = entries[i].what
    let key = (self.gathers(what, PartNumber), what.bom_type, kit)
    placed[i] = match placed_ids.get(key) {
      Some(id) => id
      None => {
        let next = placed_ids.length()
        placed_ids[key] = next
        next
      }
    }
  }
  kits
}

///|
/// The rows of one level: the placements `at`, gathered as `group` says, listed under the rows
/// `parents` names, `per` of them in all. The rows under these are gathered as `under` says.
fn Tree::level(
  self : Tree,
  listing : Listing,
  at : Array[Int32],
  group : Group,
  under : Group,
  parents : Array[Member],
  per : Int64,
) -> Array[Row] {
  let grouped : Map[(Gathers, BomType, Int32), Array[Int32]] = Map([])
  for i in at {
    let what = listing.entries[i].what
    guard self.gathers(what, group) is Some(by) else { continue }
    let key = (by, what.bom_type, listing.kits[i])
    match grouped.get(key) {
      Some(all) => all.push(i)
      None => grouped[key] = [i]
    }
  }
  let rows = []
  for key, all in grouped {
    rows.push((key.2, self.row(listing, all, under, parents, per)))
  }
  // Rows that read alike differ in their kits alone.
  rows.sort_by((a, b) => {
    let c = a.1.order(b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  rows.mapi((i, r) => {
    r.1.item = i + 1
    r.1
  })
}

///|
/// One row: the placements `at` of one part, type and kit.
fn Tree::row(
  self : Tree,
  listing : Listing,
  at : Array[Int32],
  under : Group,
  parents : Array[Member],
  per : Int64,
) -> Row {
  let listed = at.map(i => listing.entries[i])
  let components = []
  for entry in listed {
    components.push(entry.what.component)
  }
  components.sort()
  components.dedup()
  let own = { component: components[0], bom_type: listed[0].what.bom_type, }
  // A placement whose part was copied as bodies counts each copy too.
  let amounts = (entry : Entry) => {
    Array::make(
      self.per_placement(entry.what.component),
      self.amounts.get(entry.what.component),
    )
  }
  let mut count = 0L
  let all_amounts = []
  let by_parent : Map[Int32, Array[Amount??]] = Map([])
  let inside = []
  for i, entry in listed {
    count += self.per_placement(entry.what.component).to_int64()
    let own = amounts(entry)
    all_amounts.append(own)
    let kit = entry.kit.unwrap_or(-1)
    match by_parent.get(kit) {
      Some(all) => all.append(own)
      None => by_parent[kit] = own
    }
    inside.append(listing.kids[at[i]])
  }
  let quantity = add_up(all_amounts)
  let each_quantity = if per > 1 {
    let kits = by_parent.keys().to_array()
    kits.sort()
    Some(in_one(quantity, kits.map(k => by_parent.get(k).unwrap_or([]))))
  } else {
    None
  }
  let members = listed.filter(e => !e.path.is_empty()).map(e => e.path)
  members.sort_by((a, b) => list_order(a, b, (x, y) => x.compare(y)))
  let names = []
  let mut description = ""
  let mut revision = ""
  let mut finish = ""
  let properties : Map[String, String] = Map([])
  let mut part_number = ""
  for i, id in components {
    guard self.components.get(id) is Some(c) else { continue }
    if i == 0 {
      part_number = property(c, "part_number").unwrap_or("")
    }
    push_once(names, text_at(c, "name"))
    if description == "" {
      description = property(c, "description").unwrap_or("")
    }
    if revision == "" {
      revision = property(c, "revision").unwrap_or("")
    }
    if finish == "" {
      finish = property(c, "finish").unwrap_or("")
    }
    for key, value in fields_at(c, "properties") {
      if value is String(value) && !properties.contains(key) {
        properties[key] = value
      }
    }
  }
  // The property of its own wins over a free one of that name, whichever definition has it.
  if finish == "" {
    finish = properties.get("finish").unwrap_or("")
  }
  let properties = properties.to_array()
  properties.sort_by((a, b) => text_order(a.0, b.0))
  {
    key: { parents, own, },
    item: 0,
    provisional: true,
    locked: false,
    duplicate: false,
    bom_type: own.bom_type,
    assembly: self.children.contains(own.component),
    stands_for: listed[0].holds,
    components,
    names,
    part_number,
    description,
    revision,
    finish,
    properties,
    materials: [],
    static_material: false,
    count,
    each: count / Int64::max(per, 1),
    quantity,
    each_quantity,
    members,
    mass: NotAsked,
    children: self.level(listing, inside, under, under, [..parents, own], count),
  }
}

///|
/// The row of a design that places nothing but has bodies of its own: the design is the part.
fn Tree::design_row(self : Tree, request : Request) -> Row? {
  if request.source != 0 ||
    !self.children.is_empty() ||
    self.own_bodies(0).is_empty() {
    return None
  }
  let text = (key : String) => property(self.root, key).unwrap_or("")
  let own : Member = { component: 0, bom_type: Normal, }
  Some({
    key: { parents: [], own, },
    item: 1,
    provisional: true,
    locked: false,
    duplicate: false,
    bom_type: Normal,
    assembly: false,
    stands_for: All,
    components: [0],
    names: [text_at(self.root, "name")],
    part_number: text("part_number"),
    description: text("description"),
    revision: text("revision"),
    finish: text("finish"),
    properties: [],
    materials: [],
    static_material: false,
    count: 1,
    each: 1,
    quantity: add_up([self.amounts.get(0)]),
    each_quantity: None,
    members: [],
    mass: NotAsked,
    children: [],
  })
}

///|
/// Each row's materials, and its children's.
fn Tree::name_materials(self : Tree, rows : Array[Row]) -> Unit raise BomError {
  for row in rows {
    self.name_materials(row.children)
    let mut typed_in : String? = None
    for id in row.components {
      if typed_in is None {
        typed_in = self.static_material(id)
      }
    }
    if typed_in is Some(material) {
      row.materials = [material]
      row.static_material = true
      continue
    }
    let names = []
    let mut assembly = false
    for id in row.components {
      assembly = assembly ||
        (row.stands_for != Own && !self.adding(id, row.stands_for).is_empty())
      for name in self.materials_of(id, row.stands_for, 0) {
        push_once(names, name)
      }
    }
    row.materials = if assembly && names.length() > 1 { [] } else { names }
  }
}

///|
/// Each row's mass, and its children's.
fn Tree::weigh_rows(self : Tree, rows : Array[Row]) -> Unit raise BomError {
  for row in rows {
    let weighed = []
    for id in row.components {
      weighed.push(self.weigh(id, row.stands_for, 0))
    }
    row.mass = agree(weighed)
    self.weigh_rows(row.children)
  }
}

///|
/// The rows `request` lists, with the assembly's total; with `members`, each row's placements,
/// which [`Bom::item_of`] reads.
pub fn Tree::list(
  self : Tree,
  request : Request,
  members~ : Bool = false,
) -> Bom raise BomError {
  if request.source != 0 && !self.components.contains(request.source) {
    raise Invalid("unknown component \{request.source}")
  }
  let entries = walk(self, request, members)
  let kids : Array[Array[Int32]] = Array::makei(entries.length(), _ => [])
  let top = []
  for i, entry in entries {
    match entry.kit {
      Some(of) => kids[of].push(i)
      None => top.push(i)
    }
  }
  let listing = { entries, kids, kits: self.kits(entries, kids), }
  // What a folded part holds is gathered by part number in any list.
  let under = if request.view == AllLevels { request.group } else { PartNumber }
  let rows = self.level(listing, top, request.group, under, [], 1)
  if self.design_row(request) is Some(row) {
    rows.push(row)
  }
  let numbered = number_rows(rows, saved_in(self.root, request))
  self.name_materials(rows)
  let mut mass : Mass = NotAsked
  if request.mass {
    self.weigh_rows(rows)
    mass = agree([self.weigh(request.source, All, 0)])
  }
  let bom = {
    source: request.source,
    rows,
    occurrences: 0,
    mass,
    numbered,
    index: if members {
      index_of(rows)
    } else {
      Map([])
    },
  }
  let mut occurrences = 0L
  for item in bom.rows_deep() {
    occurrences += item.1.count
  }
  { ..bom, occurrences, }
}

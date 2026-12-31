// The original's tests of bills of materials (`crates/doc/src/bom_tests.rs`), on designs written
// as their files hold them.

///|
/// A design as its file has it, with bodies that weigh what they are given.
priv struct Doc {
  components : Array[Map[String, Json]]
  occurrences : Array[Map[String, Json]]
  features : Array[Json]
  root : Map[String, Json]
  bodies : Array[(UInt64, Part)]
  mut next : Int32
}

///|
fn Doc::new() -> Doc {
  {
    components: [],
    occurrences: [],
    features: [],
    root: { "name": "Design" },
    bodies: [],
    next: 1,
  }
}

///|
fn Doc::add(self : Doc, name : String, parent : UInt64) -> (UInt64, UInt64) {
  let id = self.next
  self.next += 1
  self.components.push({
    "id": Json::number(id.to_double()),
    "name": Json::string(name),
    "metadata": Json::empty_object(),
  })
  let id = id.to_uint64()
  (id, self.place(id, parent))
}

///|
fn Doc::place(self : Doc, component : UInt64, parent : UInt64) -> UInt64 {
  let id = self.next
  self.next += 1
  self.occurrences.push({
    "id": Json::number(id.to_double()),
    "component": Json::number(component.to_double()),
    "parent": Json::number(parent.to_double()),
  })
  id.to_uint64()
}

///|
fn Doc::set(
  self : Doc,
  component : UInt64,
  key : String,
  value : String,
) -> Unit {
  for c in self.components {
    if id_at(c, "id") == component {
      let m = fields_at(c, "metadata").copy()
      m[key] = Json::string(value)
      c["metadata"] = Json::object(m)
    }
  }
}

///|
fn Doc::number(self : Doc, component : UInt64, number : String) -> Unit {
  self.set(component, "part_number", number)
}

///|
fn Doc::counts_as(self : Doc, occurrence : UInt64, kind : String) -> Unit {
  for o in self.occurrences {
    if id_at(o, "id") == occurrence {
      o["bom_type"] = Json::string(kind)
    }
  }
}

///|
/// A step of a component: a body of 1000 mm³, or nothing where the step is off.
fn Doc::boxed(self : Doc, component : UInt64, off~ : Bool = false) -> Unit {
  self.features.push({
    "id": Json::number(self.next.to_double()),
    "component": Json::number(component.to_double()),
    "type": "box",
    "suppressed": Json::boolean(off),
    "body_names": [Json::string("Body\{self.next}")],
  })
  if !off {
    self.bodies.push(
      (
        component,
        {
          name: "Body\{self.next}",
          maker: component,
          volume: () => Some(1000.0),
          pressed: () => [],
          holes: None,
          missing: false,
        },
      ),
    )
  }
  self.next += 1
}

///|
fn Doc::tree(self : Doc) -> Tree raise {
  let root = self.root.copy()
  root["components"] = Json::array(self.components.map(c => Json::object(c)))
  root["occurrences"] = Json::array(self.occurrences.map(o => Json::object(o)))
  root["features"] = Json::array(self.features)
  Tree::new(root, self.bodies, text => {
    match text {
      "4" => (4.0, false)
      "2.5 m" => (2500.0, true)
      "500 mm" => (500.0, true)
      "1.5 m" => (1500.0, true)
      _ => raise Invalid("not a quantity")
    }
  })
}

///|
fn Doc::list(self : Doc, request : Request) -> Bom raise {
  self.tree().list(request, members=true)
}

///|
fn in_view(view : View) -> Request {
  { ..Request::usual(), view, }
}

///|
fn folded(view : View) -> Request {
  { ..in_view(view), fold: true, }
}

///|
let all_views : Array[View] = [PartsOnly, FirstLevel, AllLevels]

///|
/// Each row with those under it: item, names, type, how many in all and in one of the row above.
fn rows(bom : Bom) -> Array[String] {
  bom
  .rows_deep()
  .map(r => {
    "\{item_text(r.0)} \{r.1.names.join("; ")}, \{r.1.bom_type.word()}, \{r.1.count}/\{r.1.each}"
  })
}

///|
/// Each row's item, names, and its flags: provisional, locked, duplicate.
fn items(bom : Bom) -> Array[String] {
  bom
  .rows_deep()
  .map(r => {
    let row = r.1
    let flags = [
      (row.provisional, " p"),
      (row.locked, " l"),
      (row.duplicate, " d"),
    ]
    "\{item_text(r.0)} \{row.names.join("; ")}\{flags.map(f => if f.0 { f.1 } else { "" }).join("")}"
  })
}

///|
fn[T] why(work : () -> T raise) -> String {
  try work() catch {
    e => "\{e}"
  } noraise {
    _ => "done"
  }
}

///|
test "an empty assembly lists nothing and weighs nothing" {
  let doc = Doc::new()
  let empty = doc.list({ ..Request::usual(), mass: true, })
  assert_true(empty.rows.is_empty())
  assert_true(empty.mass == Unknown(NothingToWeigh))
  assert_true(doc.list(Request::usual()).mass == NotAsked)
  let (part, _) = doc.add("Part", 0)
  for view in all_views {
    assert_true(doc.list({ ..in_view(view), source: part, }).rows.is_empty())
  }
  assert_eq(
    why(() => doc.list({ ..Request::usual(), source: 999, })),
    "unknown component 999",
  )
}

///|
test "a row is named by its lowest member and gathers by part number" {
  let doc = Doc::new()
  let (a, oa) = doc.add("A", 0)
  let (b, ob) = doc.add("B", 0)
  doc.number(a, "P")
  doc.number(b, "P")
  let bom = doc.list(Request::usual())
  assert_eq(rows(bom), ["1 A; B, normal, 2/2"])
  assert_true(
    bom.rows[0].key ==
    { parents: [], own: { component: a, bom_type: Normal, }, },
  )
  assert_eq(bom.rows[0].members, [[oa], [ob]])
  doc.number(a, "Q")
  assert_eq(
    doc.list(Request::usual()).rows.map(r => {
      (r.part_number, r.key.own.component)
    }),
    [("P", b), ("Q", a)],
  )
}

///|
test "one part number counted as two types is two rows" {
  let doc = Doc::new()
  let (a, _) = doc.add("Made", 0)
  let (b, _) = doc.add("Bought", 0)
  doc.number(a, "P")
  doc.number(b, "P")
  doc.set(b, "bom_type", "purchased")
  doc.counts_as(doc.place(a, 0), "purchased")
  for view in all_views {
    assert_eq(rows(doc.list(in_view(view))), [
      "1 Made, normal, 1/1", "2 Made; Bought, purchased, 2/2",
    ])
  }
}

///|
test "a phantom in a phantom puts what it holds into its level" {
  let doc = Doc::new()
  let (kit, _) = doc.add("Kit", 0)
  let (inner, _) = doc.add("Set", kit)
  ignore(doc.place(inner, kit))
  let (screw, _) = doc.add("Screw", inner)
  ignore(doc.place(screw, inner))
  ignore(doc.place(screw, 0))
  doc.set(kit, "bom_type", "phantom")
  doc.set(inner, "bom_type", "phantom")
  for view in all_views {
    let bom = doc.list(in_view(view))
    assert_eq(rows(bom), ["1 Screw, normal, 5/5"])
    assert_eq(bom.rows[0].members.length(), 5)
  }
}

///|
test "a reference counts nowhere, and its own list lists what it holds" {
  let doc = Doc::new()
  let (fixture, at) = doc.add("Fixture", 0)
  ignore(doc.add("Pin", fixture))
  doc.set(fixture, "bom_type", "reference")
  for view in all_views {
    let bom = doc.list({ ..in_view(view), mass: true, })
    assert_true(bom.rows.is_empty() && bom.occurrences == 0)
    assert_eq(rows(doc.list({ ..in_view(view), source: fixture, })), [
      "1 Pin, normal, 1/1",
    ])
  }
  doc.set(fixture, "bom_type", "normal")
  assert_eq(rows(doc.list(Request::usual())), ["1 Pin, normal, 1/1"])
  doc.counts_as(at, "reference")
  assert_true(doc.list(Request::usual()).rows.is_empty())
}

///|
test "a list walks 64 levels and refuses a 65th" {
  let doc = Doc::new()
  let mut parent = 0UL
  for level in 1..<=64 {
    parent = doc.add("L\{level}", parent).0
  }
  let bom = doc.list(Request::usual())
  assert_eq(rows(bom), ["1 L64, normal, 1/1"])
  assert_eq(bom.rows[0].members[0].length(), 64)
  assert_eq(
    doc.list(in_view(AllLevels)).rows_deep().last().map(r => r.0.length()),
    Some(64),
  )
  ignore(doc.add("L65", parent))
  let too_deep = "the assembly is deeper than 64 levels or has more than 100000 placements"
  assert_eq(why(() => doc.list(Request::usual())), too_deep)
  assert_eq(why(() => doc.list(in_view(AllLevels))), too_deep)
}

///|
test "one budget of placements covers the whole list, folded parts included" {
  let doc = Doc::new()
  let (a, _) = doc.add("A", 0)
  for _ in 1..<1000 {
    ignore(doc.place(a, 0))
  }
  let (b, _) = doc.add("B", a)
  for _ in 1..<99 {
    ignore(doc.place(b, a))
  }
  assert_eq(rows(doc.list(Request::usual())), ["1 B, normal, 99000/99000"])
  doc.number(a, "A-1")
  let kit = doc.list(folded(PartsOnly))
  assert_eq(rows(kit), ["1 A, normal, 1000/1000", "1.1 B, normal, 99000/99"])
  assert_eq(kit.occurrences, 100_000)
  assert_true(kit.rows[0].stands_for == All)
  ignore(doc.add("C", 0))
  for request in [Request::usual(), folded(PartsOnly), folded(FirstLevel)] {
    assert_true(why(() => doc.list(request)) != "done")
  }
  assert_eq(doc.list(in_view(FirstLevel)).occurrences, 1001)
}

///|
test "kits are told apart by what they hold, to any depth" {
  let doc = Doc::new()
  let bolt = (name : String) => {
    let (id, _) = doc.add(name, 0)
    doc.number(id, "BOLT")
    id
  }
  let bolts = [1, 2, 3, 4].map(i => bolt("Bolt \{i}"))
  let (plain, _) = doc.add("Plain", bolts[0])
  let (spelled, _) = doc.add("Spelled", bolts[1])
  doc.number(spelled, "#\{plain}")
  let (pq, _) = doc.add("PQ", bolts[2])
  doc.number(pq, "P×1\nQ")
  let (p, _) = doc.add("P", bolts[3])
  let (q, _) = doc.add("Q", bolts[3])
  doc.number(p, "P")
  doc.number(q, "Q")
  let kits = () => {
    doc.list(folded(PartsOnly)).rows
    .filter(r => r.part_number == "BOLT")
    .map(r => r.components)
  }
  assert_eq(kits().length(), 4)
  let again = bolt("Bolt 5")
  let (p2, _) = doc.add("P again", again)
  let (q2, _) = doc.add("Q again", again)
  doc.number(p2, "P")
  doc.number(q2, "Q")
  assert_true(kits().contains([bolts[3], again]))
  // The same parts counted as another type are another kit.
  let other = bolt("Bolt 6")
  let (p3, _) = doc.add("P third", other)
  let (q3, bought) = doc.add("Q third", other)
  doc.number(p3, "P")
  doc.number(q3, "Q")
  doc.counts_as(bought, "purchased")
  assert_true(kits().contains([bolts[3], again]) && kits().contains([other]))
  // They differ two levels below.
  let doc = Doc::new()
  let (a, _) = doc.add("A", 0)
  let (b, _) = doc.add("B", 0)
  let (x1, _) = doc.add("X1", a)
  let (x2, _) = doc.add("X2", b)
  let (deep, _) = doc.add("Bolt", x1)
  for n in [(a, "P"), (b, "P"), (x1, "X"), (x2, "X"), (deep, "BOLT")] {
    doc.number(n.0, n.1)
  }
  assert_eq(rows(doc.list(in_view(AllLevels))), [
    "1 A, normal, 1/1", "1.1 X1, normal, 1/1", "1.1.1 Bolt, normal, 1/1", "2 B, normal, 1/1",
    "2.1 X2, normal, 1/1",
  ])
  let (deep2, _) = doc.add("Bolt 2", x2)
  doc.number(deep2, "BOLT")
  assert_eq(rows(doc.list(in_view(AllLevels))), [
    "1 A; B, normal, 2/2", "1.1 X1; X2, normal, 2/1", "1.1.1 Bolt; Bolt 2, normal, 2/1",
  ])
}

///|
test "what a folded part holds is listed as parts only lists it" {
  let doc = Doc::new()
  let (machine, _) = doc.add("Machine", 0)
  let (gearbox, _) = doc.add("Gearbox", machine)
  let (shaft, _) = doc.add("Shaft", gearbox)
  ignore(doc.place(shaft, gearbox))
  ignore(doc.add("Pin", gearbox))
  for n in [(machine, "M-1"), (gearbox, "GB-1"), (shaft, "SH-1")] {
    doc.number(n.0, n.1)
  }
  for view in ([PartsOnly, FirstLevel] : Array[View]) {
    assert_eq(rows(doc.list(folded(view))), [
      "1 Machine, normal, 1/1", "1.1 Shaft, normal, 2/2", "1.2 Pin, normal, 1/1",
    ])
  }
  let all = doc.list(folded(AllLevels))
  assert_eq(rows(all), [
    "1 Machine, normal, 1/1", "1.1 Gearbox, normal, 1/1", "1.1.1 Shaft, normal, 2/2",
    "1.1.2 Pin, normal, 1/1",
  ])
  assert_eq(all.rows_deep().map(r => r.1.assembly), [true, true, false, false])
}

///|
/// One of each type, holding parts of several types.
fn mixed() -> (Doc, Map[String, UInt64], Map[String, UInt64]) {
  let doc = Doc::new()
  let ids : Map[String, UInt64] = Map([])
  let at : Map[String, UInt64] = Map([])
  for
    part in [
      ("Bolt", "", "purchased"),
      ("Nut", "Bolt", "normal"),
      ("Frame", "", "inseparable"),
      ("Plate", "Frame", "normal"),
      ("Clip", "Frame", "purchased"),
      ("Weld kit", "Frame", "phantom"),
      ("Rivet", "Weld kit", "normal"),
      ("Insert", "Weld kit", "purchased"),
      ("Fixture", "", "reference"),
      ("Pin", "Fixture", "normal"),
      ("Set", "", "phantom"),
      ("Screw", "Set", "normal"),
      ("Sub", "", "normal"),
      ("Washer", "Sub", "normal"),
    ] {
    let (name, parent, kind) = part
    let (id, occurrence) = doc.add(name, ids.get(parent).unwrap_or(0))
    doc.set(id, "bom_type", kind)
    ids[name] = id
    at[name] = occurrence
  }
  doc.number(ids["Sub"], "SUB-1")
  (doc, ids, at)
}

///|
test "the row a placement is counted in" {
  let (doc, _, at) = mixed()
  let tree = doc.tree()
  let find = (bom : Bom, names : Array[String]) => {
    match bom.row_of(tree, names.map(n => at[n])) {
      Ok((_, row)) => row.names.join("; ")
      Err(NotFound) => "not found"
      Err(Reference) => "reference"
      Err(NoRow) => "no row"
    }
  }
  let flat = tree.list(Request::usual(), members=true)
  for
    c in [
      (["Bolt"], "Bolt"),
      (["Bolt", "Nut"], "Bolt"),
      (["Frame", "Plate"], "Frame"),
      (["Frame", "Clip"], "Clip"),
      (["Frame", "Weld kit"], "Frame"),
      (["Frame", "Weld kit", "Rivet"], "Frame"),
      (["Frame", "Weld kit", "Insert"], "Insert"),
      (["Fixture"], "reference"),
      (["Fixture", "Pin"], "reference"),
      (["Set"], "no row"),
      (["Set", "Screw"], "Screw"),
      (["Sub"], "no row"),
      (["Sub", "Washer"], "Washer"),
      ([], "no row"),
      (["Nut"], "not found"),
    ] {
    assert_eq(find(flat, c.0), c.1)
  }
  assert_true(
    flat.rows.map(r => r.stands_for) ==
    [All, All, AllButPurchased, All, Own, Own],
  )
  let top = tree.list(in_view(FirstLevel), members=true)
  assert_eq(find(top, ["Sub", "Washer"]), "Sub")
  assert_eq(find(top, ["Frame", "Clip"]), "Frame")
  let all = tree.list(in_view(AllLevels), members=true)
  let path = (names : Array[String]) => names.map(n => at[n])
  assert_true(all.item_of(tree, path(["Sub", "Washer"])) == Ok("1.1"))
  let (_, ids, _) = mixed()
  let own = tree.list({ ..Request::usual(), source: ids["Sub"], }, members=true)
  assert_true(own.item_of(tree, path(["Sub", "Washer"])) == Ok("1"))
  assert_true(own.item_of(tree, path(["Sub"])) == Err(NoRow))
  assert_true(own.item_of(tree, path(["Bolt"])) == Err(NotFound))
  assert_true(own.item_of(tree, []) == Err(NotFound))
  assert_true(all.item_of(tree, Array::make(65, at["Bolt"])) == Err(NotFound))
}

///|
test "each placement is in one row or none" {
  let (doc, ids, _) = mixed()
  ignore(doc.place(ids["Sub"], 0))
  ignore(doc.place(ids["Bolt"], 0))
  ignore(doc.place(ids["Washer"], ids["Sub"]))
  let tree = doc.tree()
  for view in all_views {
    for fold in [false, true] {
      for group in ([PartNumber, Definition] : Array[Group]) {
        let bom = tree.list({ ..in_view(view), fold, group, }, members=true)
        let seen = Set([])
        for r in bom.rows_deep() {
          assert_eq(r.1.count, r.1.members.length().to_int64())
          for path in r.1.members {
            assert_false(seen.contains(path))
            seen.insert(path)
            guard bom.row_of(tree, path) is Ok((_, found)) else {
              fail("no row")
            }
            assert_true(found.key == r.1.key)
          }
        }
        assert_eq(seen.length().to_int64(), bom.occurrences)
      }
    }
  }
}

///|
test "a damaged structure is listed or refused, never followed forever" {
  let doc = Doc::new()
  let (a, _) = doc.add("A", 0)
  ignore(doc.place(999, 0))
  assert_eq(rows(doc.list(Request::usual())), ["1 A, normal, 1/1"])
  ignore(doc.place(a, a))
  assert_true(why(() => doc.list(Request::usual())) != "done")
  assert_true(why(() => doc.list(in_view(FirstLevel))) != "done")
}

///|
test "a row has a mass only when its definitions are weighed and agree" {
  let steel : Weighed = Some((392.5, 1))
  let aluminium : Weighed = Some((6.48, 1))
  let surface : Weighed = Some((0.0, 1))
  let empty : Weighed = Some((0.0, 0))
  assert_true(agree([steel, steel]) == Grams(392.5))
  assert_true(agree([steel, aluminium]) == Unknown(Differs))
  assert_true(agree([surface, surface]) == Grams(0.0))
  assert_true(agree([surface, steel]) == Unknown(Differs))
  assert_true(agree([steel, empty]) == Unknown(Differs))
  assert_true(agree([empty, steel]) == Unknown(Differs))
  assert_true(agree([empty, empty]) == Unknown(NothingToWeigh))
  assert_true(agree([aluminium, None, steel]) == Unknown(Unmeasurable))
  assert_true(agree([]) == Unknown(NothingToWeigh))
}

///|
let once : Numbering = Renumber(start=1, step=1, by_item=false)

///|
/// Numbers a view as [`number`] does; whether that changed anything.
fn Doc::numbered(self : Doc, request : Request, how : Numbering) -> Bool raise {
  guard self.tree().numbering(request, how) is Some(new) else { return false }
  put_numbering(self.root, new)
  true
}

///|
fn Doc::recorded(self : Doc) -> Bool raise {
  guard self.tree().recorded() is Some(items) else { return false }
  put_numbers(self.root, items)
  true
}

///|
fn three_parts() -> (Doc, Array[(UInt64, UInt64)]) {
  let doc = Doc::new()
  let parts = ["A", "B", "C"].map(name => doc.add(name, 0))
  for i, part in parts {
    doc.number(part.0, "P\{i + 1}")
  }
  (doc, parts)
}

///|
test "a numbered view keeps its numbers, and new rows take the next" {
  let (doc, parts) = three_parts()
  let shown = () => items(doc.list(Request::usual()))
  assert_eq(shown(), ["1 A p", "2 B p", "3 C p"])
  assert_false(doc.recorded())
  assert_true(doc.numbered(Request::usual(), once))
  assert_false(doc.numbered(Request::usual(), once))
  assert_eq(shown(), ["1 A", "2 B", "3 C"])
  let (d, _) = doc.add("D", 0)
  doc.number(d, "P0")
  assert_eq(shown().last(), Some("4 D p"))
  assert_true(doc.recorded())
  assert_false(doc.recorded())
  assert_eq(shown().last(), Some("4 D"))
  // B gone leaves a gap; back, it has its number again.
  let b = parts[1].0
  doc.occurrences.retain(o => id_at(o, "component") != b)
  assert_eq(shown(), ["1 A", "3 C", "4 D"])
  assert_false(doc.recorded())
  assert_true(
    doc.numbered(Request::usual(), One(row=[1], item=None, locked=Some(true))),
  )
  assert_true(
    doc.numbered(Request::usual(), One(row=[1], item=None, locked=Some(false))),
  )
  ignore(doc.add("E", 0))
  assert_true(doc.recorded())
  ignore(doc.place(b, 0))
  assert_eq(shown(), ["1 A", "2 B", "3 C", "4 D", "5 E"])
  doc.occurrences.retain(o => id_at(o, "component") != b)
  assert_true(
    doc.numbered(Request::usual(), Renumber(start=1, step=1, by_item=true)),
  )
  assert_eq(shown(), ["1 A", "2 C", "3 D", "4 E"])
  assert_true(
    doc.numbered(Request::usual(), Renumber(start=10, step=5, by_item=false)),
  )
  assert_eq(shown(), ["10 D", "15 A", "20 C", "25 E"])
  ignore(doc.place(b, 0))
  assert_eq(shown().last(), Some("26 B p"))
}

///|
test "a renumber keeps locked numbers and gives no two rows one" {
  let (doc, _) = three_parts()
  let (d, _) = doc.add("D", 0)
  doc.number(d, "P4")
  let shown = () => items(doc.list(Request::usual()))
  assert_true(
    doc.numbered(
      Request::usual(),
      One(row=[3], item=Some(2), locked=Some(true)),
    ),
  )
  assert_eq(shown(), ["1 A", "2 B d", "2 C l d", "4 D"])
  for
    c in [
      ((1, 1), ["1 A", "2 C l", "3 B", "4 D"]),
      ((2, 1), ["2 C l", "3 A", "4 B", "5 D"]),
      ((1, 2), ["1 A", "2 C l", "3 B", "5 D"]),
    ] {
    let ((start, step), want) = c
    assert_true(
      doc.numbered(Request::usual(), Renumber(start~, step~, by_item=false)),
    )
    assert_eq(shown(), want)
  }
}

///|
test "all levels are numbered within each parent, and saved as the app does" {
  let doc = Doc::new()
  let (frame, _) = doc.add("Frame", 0)
  let (bolt, _) = doc.add("Bolt", 0)
  doc.number(frame, "F")
  doc.number(bolt, "B")
  let (beam, _) = doc.add("Beam", frame)
  doc.number(beam, "F1")
  let all = in_view(AllLevels)
  assert_true(doc.numbered(all, once))
  assert_eq(items(doc.list(all)), ["1 Bolt", "2 Frame", "2.1 Beam"])
  assert_eq(
    doc.root["assembly"].stringify(),
    "{\"item_numbers\":[{\"source\":0,\"levels\":\"all\",\"group_by\":\"part_number\",\"items\":[{\"member\":{\"component\":\{frame},\"bom_type\":\"normal\"},\"number\":2},{\"member\":{\"component\":\{bolt},\"bom_type\":\"normal\"},\"number\":1},{\"parents\":[{\"component\":\{frame},\"bom_type\":\"normal\"}],\"member\":{\"component\":\{beam},\"bom_type\":\"normal\"},\"number\":1}]}]}",
  )
  let (plate, _) = doc.add("Plate", frame)
  doc.number(plate, "F0")
  assert_eq(items(doc.list(all)).last(), Some("2.2 Plate p"))
  assert_true(doc.recorded())
  assert_false(doc.list(Request::usual()).numbered)
  assert_true(doc.numbered(all, Renumber(start=5, step=5, by_item=false)))
  assert_eq(items(doc.list(all)), [
    "5 Bolt", "10 Frame", "10.5 Plate", "10.10 Beam",
  ])
  // A component's own list is numbered apart from the design's.
  let own = { ..all, source: frame, }
  assert_false(doc.list(own).numbered)
  assert_true(doc.numbered(own, once))
  assert_eq(items(doc.list(own)), ["1 Plate", "2 Beam"])
  // It goes with its component.
  doc.components.retain(c => id_at(c, "id") != frame)
  assert_true(doc.recorded())
  assert_eq(
    items_at(fields_at(doc.root, "assembly"), "item_numbers").length(),
    1,
  )
}

///|
test "numbers outside their range are refused, and rows are found as shown" {
  let (doc, _) = three_parts()
  let refused = (how : Numbering) => {
    why(() => doc.numbered(Request::usual(), how))
  }
  assert_eq(
    refused(Renumber(start=0, step=1, by_item=false)),
    "`start` is 1 to 999999, not 0",
  )
  assert_eq(
    refused(Renumber(start=1, step=1000000, by_item=false)),
    "`step` is 1 to 999999, not 1000000",
  )
  assert_eq(
    refused(Renumber(start=999998, step=1, by_item=false)),
    "numbering from 999998 by 1 passes 999999",
  )
  assert_eq(
    refused(One(row=[1, 1], item=Some(1), locked=None)),
    "unknown item 1.1",
  )
  assert_eq(
    refused(One(row=[1], item=Some(0), locked=None)),
    "an item number is 1 to 999999, not 0",
  )
  assert_true(
    doc.numbered(
      Request::usual(),
      Renumber(start=999997, step=1, by_item=false),
    ),
  )
}

///|
test "a row's quantity adds up its placements" {
  let doc = Doc::new()
  let (cable, _) = doc.add("Cable", 0)
  doc.set(cable, "bom_quantity", "2.5 m")
  ignore(doc.place(cable, 0))
  let (pack, _) = doc.add("Pack", 0)
  doc.set(pack, "bom_quantity", "4")
  let (hose, _) = doc.add("Hose", 0)
  let (hose_b, _) = doc.add("Hose B", 0)
  doc.number(hose, "H-1")
  doc.number(hose_b, "H-1")
  doc.set(hose, "bom_quantity", "500 mm")
  let (kit, _) = doc.add("Kit", 0)
  ignore(doc.place(kit, 0))
  ignore(doc.place(pack, kit))
  let (lost, _) = doc.add("Lost", 0)
  doc.set(lost, "bom_quantity", "gone")
  let of = (view : View, name : String) => {
    doc
    .list(in_view(view))
    .rows_deep()
    .filter(r => r.1.names.join("; ") == name)
    .map(r => (r.1.quantity, r.1.each_quantity))
  }
  assert_true(of(PartsOnly, "Cable") == [(Length(5000.0), None)])
  assert_true(of(PartsOnly, "Pack") == [(Pieces(12.0), None)])
  assert_true(of(PartsOnly, "Hose; Hose B") == [(Mixed, None)])
  assert_true(of(PartsOnly, "Lost") == [(Invalid, None)])
  assert_true(
    of(AllLevels, "Pack") ==
    [(Pieces(8.0), Some(Pieces(4.0))), (Pieces(4.0), None)],
  )
  assert_true(of(AllLevels, "Kit") == [(Count, None)])
}

///|
test "a part a configuration switches off counts nowhere" {
  let doc = Doc::new()
  let (on, _) = doc.add("On", 0)
  let (off, _) = doc.add("Off", 0)
  doc.boxed(on)
  doc.boxed(off, off=true)
  for view in all_views {
    let bom = doc.list({ ..in_view(view), mass: true, })
    assert_eq(rows(bom), ["1 On, normal, 1/1"])
    let shown = doc.list({
      ..in_view(view),
      mass: true,
      suppressed_parts: true,
    })
    assert_eq(rows(shown), ["1 Off, normal, 1/1", "2 On, normal, 1/1"])
    assert_true(shown.rows[0].mass == Unknown(NothingToWeigh))
    assert_true(bom.mass == Grams(1.29) && shown.mass == bom.mass)
  }
}

///|
test "a switched-off part leaves its subassembly and its kit" {
  let doc = Doc::new()
  let (sub, at_sub) = doc.add("Sub", 0)
  doc.boxed(sub, off=true)
  let (off, at_off) = doc.add("Off", sub)
  doc.boxed(off, off=true)
  assert_true(doc.list(Request::usual()).rows.is_empty())
  assert_eq(rows(doc.list(in_view(AllLevels))), ["1 Sub, normal, 1/1"])
  let tree = doc.tree()
  assert_true(
    tree.list(in_view(AllLevels), members=true).item_of(tree, [at_sub, at_off]) ==
    Err(NoRow),
  )
  let (kit, _) = doc.add("Kit", 0)
  doc.number(kit, "K-1")
  doc.boxed(kit)
  let (pin, _) = doc.add("Pin", kit)
  doc.boxed(pin)
  ignore(doc.place(off, kit))
  assert_eq(rows(doc.list(folded(PartsOnly))), [
    "1 Kit, normal, 1/1", "1.1 Pin, normal, 1/1",
  ])
  assert_eq(rows(doc.list({ ..folded(PartsOnly), suppressed_parts: true, })), [
    "1 Kit, normal, 1/1", "1.1 Off, normal, 1/1", "1.2 Pin, normal, 1/1", "2 Off, normal, 1/1",
  ])
}

///|
test "materials: a part's own, the one an assembly shares, and those typed in" {
  let doc = Doc::new()
  let (sub, _) = doc.add("Sub", 0)
  let (a, _) = doc.add("A", sub)
  let (b, _) = doc.add("B", sub)
  doc.boxed(a)
  doc.boxed(b)
  let names = doc.bodies.map(b => b.1.name)
  let set : Map[String, Json] = Map([(names[0], "steel"), (names[1], "Oak")])
  doc.root["materials"] = Json::object(set)
  let said = (view : View) => {
    doc
    .list({ ..in_view(view), mass: true, })
    .rows_deep()
    .map(r => (r.1.names.join(""), r.1.materials.join("; "), r.1.mass))
  }
  assert_true(
    said(AllLevels) ==
    [
      ("Sub", "", Grams(7.85 + 0.75)),
      ("A", "Steel", Grams(7.85)),
      ("B", "Oak", Grams(0.75)),
    ],
  )
  // A material typed in names only: the mass stays the bodies'.
  doc.set(b, "material", "Steel")
  assert_true(said(FirstLevel) == [("Sub", "Steel", Grams(7.85 + 0.75))])
  doc.set(sub, "material", "Weldment")
  assert_true(doc.list(in_view(FirstLevel)).rows[0].static_material)
  assert_eq(doc.list(in_view(FirstLevel)).rows[0].materials, ["Weldment"])
}

///|
test "a design that is one part lists itself" {
  let doc = Doc::new()
  doc.boxed(0)
  doc.root["metadata"] = {
    "material": "CRS, 16 ga",
    "finish": "Zinc plate, clear",
  }
  let bom = doc.list(Request::usual())
  assert_eq(rows(bom), ["1 Design, normal, 1/1"])
  assert_eq(bom.rows[0].materials, ["CRS, 16 ga"])
  assert_eq(bom.rows[0].finish, "Zinc plate, clear")
}

///|
test "numbers and fields as the files have them" {
  assert_eq(
    [1290.0, 1.29e-9, 0.0001, 0.00001, 7.85, 1.0e16, 1.0e17, 0.0].map(json_text),
    ["1290.0", "1.29e-9", "0.0001", "0.00001", "7.85", "1e16", "1e17", "0.0"],
  )
  assert_eq([4.0, 2.5, 1.0e-7, 1.0e21].map(plain_text), [
    "4", "2.5", "0.0000001", "1000000000000000000000",
  ])
  assert_eq(["=1+1", "-5", " '=x", "a\"b", "＝1", "+inf"].map(csv_quoted), [
    "\"'=1+1\"", "\"-5\"", "\"' '=x\"", "\"a\"\"b\"", "\"'＝1\"", "\"'+inf\"",
  ])
  assert_eq(id_text(1), "0000000000001")
}

///|
test "a closed body without a volume is faulty" {
  let of = (volume : Double, area : Double) => {
    let at = @values.vec3(0.0, 0.0, 0.0)
    encloses({ volume, area, centre: at, min: at, max: at, })
  }
  assert_true(of(1.0, 6.0) && of(1.0e-9, 1.0))
  for
    one in [
      (0.0, 591.0),
      (-3.0, 20.0),
      (@double.not_a_number, 6.0),
      (1.0, @double.not_a_number),
      (@double.infinity, 6.0),
      (1.0e-9, 1.0e4),
    ] {
    assert_true(!of(one.0, one.1))
  }
}

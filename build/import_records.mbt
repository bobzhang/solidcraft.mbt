// The bodies of a linked design, kept in this one as SolidCraft's own records. Ported from
// `records_import` of `crates/kernel-solidcore/src/step_in/records.rs` and `linked_tool_from` and
// `link_role` of `crates/doc/src/lineage.rs`.
//
// Records of a file another program wrote (`native` is off) go through a kernel that isn't here.

///|
/// The deepest nesting of pieces a carried name is read through.
const MAX_LINK_DEPTH : Int32 = 32

///|
/// The number a name is known by: FNV-1a of its UTF-8, in hexadecimal.
fn name_digest(name : String) -> String {
  let mut h : UInt64 = 0xcbf2_9ce4_8422_2325
  for b in @utf8.encode(name) {
    h = (h ^ b.to_uint64()) * 0x0100_0000_01b3
  }
  h.to_string(radix=16).pad_start(16, '0')
}

///|
/// The role of a face that the linked design named `name`. The pieces of a face stay told apart
/// by the faces around them, named the same way. `piece_role` keeps what says that a Split Face or
/// a Fold made a piece, which older designs left out.
fn link_role(
  feature : UInt64,
  name : String,
  depth : Int32,
  piece_role : Bool,
) -> String {
  guard depth < MAX_LINK_DEPTH && piece_split(name) is Some((stem, around)) else {
    return "link:\{name_digest(name)}"
  }
  let mut role = link_role(feature, stem, depth + 1, piece_role)
  if name[stem.length():].has_prefix("#[") {
    let around = split_top_level(around.unwrap_or("")).map(a => {
      let prefix = if !piece_role || !is_piece_role(a) {
        ""
      } else if a.split_once(":") is Some((_, r)) && r.has_prefix("split:") {
        "split:"
      } else {
        "fold:"
      }
      "F\{feature}:\{prefix}\{link_role(feature, a, depth + 1, piece_role)}"
    })
    role += "#[\{around.join(",")}]"
  }
  if name.rev_find("#") is Some(i) && all_digits(name[i + 1:]) {
    role += "#\{name[i + 1:]}"
  }
  role
}

///|
/// The roles of an imported body's faces: after their names in the linked design where those are
/// known, and by their places in the file.
fn linked_roles(
  feature : UInt64,
  count : Int32,
  carried : Array[String],
) -> Array[Array[String]] {
  Array::makei(count, k => {
    let numbered = "face:\{k}"
    match carried.get(k) {
      Some(name) if !name.is_empty() => {
        let first = link_role(feature, name, 0, true)
        let older = link_role(feature, name, 0, false)
        if first == older {
          [first, numbered]
        } else {
          [first, older, numbered]
        }
      }
      _ => [numbered]
    }
  })
}

///|
/// One body of the records, or why it isn't there.
fn record_body(record : Map[String, Json]) -> @brep.Brep raise Failure {
  if record.get("brep") is (None | Some(Null)) && record.contains("mesh") {
    raise Failure::NotCovered("a linked body of triangles")
  }
  guard record.get("brep") is Some(Object(_) as json) else {
    raise Failure::Invalid("no record")
  }
  let brep = @brep.Brep::from_json(json) catch {
    e => raise Failure::Invalid("the record is invalid: \{e}")
  }
  let origins = list_in(record, "face_origin").length()
  if origins != brep.faces.length() {
    raise Failure::Invalid(
      "\{origins} face origins for \{brep.faces.length()} faces",
    )
  }
  brep.validate() catch {
    e => raise Failure::Invalid("the record is invalid: \{e}")
  }
  brep
}

///|
/// The deepest products an import may have, and the most products and bodies.
const MAX_PRODUCT_DEPTH : Int32 = 32

///|
const MAX_PRODUCTS : Int32 = 100_000

///|
/// Whether every product names bodies that are there (`check_tree`).
fn check_products(tree : Array[Json], count : Int32) -> Unit raise Failure {
  let todo = tree.map(n => (n, 0))
  todo.rev_in_place()
  let mut visits = 0
  while todo.pop() is Some((node, depth)) {
    if depth > MAX_PRODUCT_DEPTH {
      raise Failure::Invalid(
        "invalid input: an import's product tree nested too deeply",
      )
    }
    visits += 1
    if visits > MAX_PRODUCTS {
      raise Failure::Invalid(
        "invalid input: an import's product tree of more than \{MAX_PRODUCTS} products",
      )
    }
    let node = object_in(Some(node))
    if list_in(node, "bodies").any(b => {
        !(whole(Some(b)) is Some(b) && b < count.to_uint64())
      }) {
      let name = if node.get("name") is Some(String(name)) { name } else { "" }
      raise Failure::Invalid(
        "invalid input: product `\{name}` names a body the import does not have",
      )
    }
    for child in list_in(node, "children").rev() {
      todo.push((child, depth + 1))
    }
  }
}

///|
/// For each body that came in, `came` of the records, its place among the ones the step keeps
/// names for; then the places of those that did not. A body is known by its item in the file, or
/// by its place in its product where the design has no items. None when the products aren't the
/// same any more (`realign_import` of `crates/engine/src/cmd/file_import.rs`).
fn stored_places(
  stored : Array[Json],
  tree : Array[Json],
  came : Array[Int32],
) -> (Array[Int32?], Array[Int32])? raise Failure {
  if stored.is_empty() {
    return None
  }
  let places : Array[Int32?] = came.map(_ => None)
  let left_out = []
  let taken : Set[Int32] = Set([])
  let todo = [(stored, tree)]
  while todo.pop() is Some((was, now)) {
    if was.length() != now.length() {
      return None
    }
    for i, a in was {
      let (a, b) = (object_in(Some(a)), object_in(Some(now[i])))
      if a.get("name") != b.get("name") {
        return None
      }
      let numbers = (node : Map[String, Json], key : String) => {
        list_in(node, key).filter_map(n => whole(Some(n)).map(n => n.to_int()))
      }
      let (olds, news) = (numbers(a, "bodies"), numbers(b, "bodies"))
      let items = numbers(a, "items")
      let items = if items.length() == olds.length() {
        items
      } else if news.length() == olds.length() {
        news
      } else {
        raise Failure::NotCovered(
          "a linked design whose bodies are not the ones it was saved with",
        )
      }
      for j, old in olds {
        if taken.contains(old) {
          return None
        }
        taken.insert(old)
        match came.search(items[j]) {
          Some(k) if news.contains(items[j]) => {
            if places[k] is Some(_) {
              return None
            }
            places[k] = Some(old)
          }
          _ => left_out.push(old)
        }
      }
      todo.push((list_in(a, "children"), list_in(b, "children")))
    }
  }
  Some((places, left_out))
}

///|
/// The bodies of a linked design.
fn Run::import_records(
  self : Run,
  f : Feature,
  records : Map[String, Json],
) -> Unit raise Failure {
  if !is_on(records, "native") {
    raise Failure::NotCovered("an import that is no STEP file")
  }
  if f.fields.get("body_index") is Some(index) && !(index is Null) {
    raise Failure::Invalid(
      "a body_index selects from STEP text, which this import does not hold",
    )
  }
  let bodies = list_in(records, "bodies").map(b => object_in(Some(b)))
  if bodies.any(b => {
      b.get("placement") is Some(Array(_)) || whole(b.get("copy_of")) is Some(_)
    }) {
    raise Failure::NotCovered("a linked body placed by its file")
  }
  if bodies.length() > MAX_PRODUCTS {
    raise Failure::Invalid(
      "invalid input: an import of \{bodies.length()} bodies (at most \{MAX_PRODUCTS})",
    )
  }
  check_products(list_in(records, "tree"), bodies.length())
  let notes = []
  let made = []
  let own = []
  let came = []
  for k, record in bodies {
    let name = match record.get("name") {
      Some(String(name)) => name
      _ => ""
    }
    let brep = record_body(record) catch {
      Failure::NotCovered(_) as e => raise e
      e => {
        let shown = if name.is_empty() { "body \{k + 1}" } else { name }
        notes.push("\{shown}: not imported: \{e.message()}")
        continue
      }
    }
    made.push(brep)
    own.push(name)
    came.push(k)
  }
  let skip : Set[UInt64] = Set([])
  for i in list_in(f.fields, "skip") {
    guard whole(Some(i)) is Some(i) else {
      raise Failure::Invalid("damaged design: `skip` is not a list of numbers")
    }
    skip.insert(i)
  }
  // What the step keeps by the bodies' places, for the ones that came in.
  let (given, faces, skip) = match
    stored_places(
      list_in(f.fields, "components"),
      list_in(records, "tree"),
      came,
    ) {
    None => (f.body_names, list_in(f.fields, "link_faces"), skip)
    Some((places, left_out)) => {
      let all = list_in(f.fields, "link_faces")
      let new_skip : Set[UInt64] = Set([])
      for k, old in places {
        if old is Some(old) && skip.contains(old.to_uint64()) {
          new_skip.insert(k.to_uint64())
        }
      }
      (
        [..places, ..left_out.map(k => Some(k))].map(old => {
          match old {
            Some(old) => f.body_names.get(old).unwrap_or("")
            None => ""
          }
        }),
        places.map(old => {
          match old {
            Some(old) => all.get(old).unwrap_or([])
            None => []
          }
        }),
        new_skip,
      )
    }
  }
  let carried = made.mapi((k, _) => {
    match faces.get(k) {
      Some(list) => texts(list).unwrap_or([])
      None => []
    }
  })
  let components = object_in(self.document.root.get("body_components"))
  for k, name in import_names(self.names(), given, own, skip) {
    guard name is Some(name) else { continue }
    let brep = made[k]
    let roles = linked_roles(f.id, brep.faces.length(), carried[k])
    let names = self.names_in(name, made_names(roles, f.id))
    self.add(
      f,
      name,
      Shape::new(Some(brep), names),
      component=whole(components.get(name)).unwrap_or(f.component),
      file_look=FileLook::of_record(bodies[came[k]], names),
    )
  }
  let said = list_in(records, "warnings").filter_map(w => {
    match w {
      String(w) => Some(record_said(w))
      _ => None
    }
  })
  if import_warning([..said, ..notes]) is Some(warning) {
    self.notes.push(warning)
  }
}

///|
/// What a record's note says, without the mark of the body or file it is about.
fn record_said(note : String) -> String {
  if (note.has_prefix("[body #") || note.has_prefix("[file")) &&
    note.split_once("] ") is Some((_, said)) {
    said.to_owned()
  } else {
    note
  }
}

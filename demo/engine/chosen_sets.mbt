// Bodies, faces and edges kept under a name in the design, to choose again. Ported from
// crates/engine/src/cmd/named_selection.rs.

///|
const MAX_SETS : Int32 = 1000

///|
/// The sets of the design as `{sets: [{name, items: [{type, body, face?, edge?}], lost}]}`:
/// `body` is its number on the page, and `lost` counts what isn't found any more, or is of a kind
/// the page doesn't choose.
#export_name("chosen_sets")
pub fn chosen_sets() -> String {
  let answer = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let names : Map[Int32, Array[String]] = Map([])
    let sets = list_of(s.model.design.root().get("named_selections")).filter_map(set => {
        guard set is Object(set) else { return None }
        let items = []
        let mut lost = 0
        for item in list_of(set.get("items")) {
          match found_again(s, fields_of(Some(item)), names) {
            Some(item) => items.push(item)
            None => lost += 1
          }
        }
        Some(
          Json::object({
            "name": Json::string(typed(set, "name")),
            "items": Json::array(items),
            "lost": Json::number(lost.to_double()),
          }),
        )
      },
    )
    Json::object({ "sets": Json::array(sets) })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// The step that made a body.
fn maker_of(s : Session, b : @build.Shown) -> Double? {
  guard b.features.get(0) is Some(i) && s.model.features().get(i) is Some(f) else {
    return None
  }
  Some(f.id.to_double())
}

///|
/// A kept item as it is now: a body of the same name made by the same step, and on it the face or
/// edge of the same name.
fn found_again(
  s : Session,
  item : Map[String, Json],
  edges : Map[Int32, Array[String]],
) -> Json? {
  let kind = typed(item, "type")
  let named = match kind {
    "body" => typed(item, "name")
    "face" | "edge" => typed(item, "body")
    _ => return None
  }
  guard !(item.get("gone") is Some(True)) &&
    s.shown.search_by(b => b.name == named) is Some(at) else {
    return None
  }
  let b = s.shown[at]
  if item.get("made_by") is Some(Number(id, ..)) && maker_of(s, b) != Some(id) {
    return None
  }
  let out : Map[String, Json] = {
    "type": Json::string(kind),
    "body": Json::number(at.to_double()),
  }
  if kind != "body" {
    let name = typed(item, "name")
    let near = vec(item.get("point"))
    let index = if name == "" {
      None
    } else if near is Some(near) {
      // Where the name is in doubt, the place it was picked at decides.
      let found = if kind == "face" {
        s.model.locate_face(b, name, near)
      } else {
        b.locate_edge(name, near).0
      }
      match found {
        At(index, ..) => Some(index)
        _ => None
      }
    } else if kind == "face" {
      b.faces.search_by(f => f.name == name)
    } else {
      if !edges.contains(at) {
        edges[at] = b.edge_names()
      }
      edges[at].search(name)
    }
    guard index is Some(index) else { return None }
    out[kind] = Json::number(index.to_double())
  }
  Some(Json::object(out))
}

///|
/// Change the sets: `{"do": "save", "name", "items": [{type, body, face?, edge?, point?}]}` with
/// no name for the usual one, `"update"` with `set` and `items`, `"rename"` with `set` and `name`,
/// or `"delete"` with `set`.
#export_name("chosen_set")
pub fn chosen_set(text : String) -> String {
  changed(solve=false, s => {
    let asked = fields_of(Some(@json.parse(text)))
    let root = s.model.design.root()
    let sets = list_of(root.get("named_selections")).copy()
    let taken = (name : String) => {
      sets.iter().any(o => typed(fields_of(Some(o)), "name") == name)
    }
    let name = view_name(asked, "name")
    let at = () => {
      guard sets.search_by(o => {
          typed(fields_of(Some(o)), "name") == typed(asked, "set")
        })
        is Some(i) else {
        raise Unfit("The selection is not there any more.")
      }
      i
    }
    match typed(asked, "do") {
      "save" => {
        let items = items_to_keep(s, asked)
        if sets.length() >= MAX_SETS {
          raise Unfit("The design keeps \{MAX_SETS} selections already.")
        }
        let set : Map[String, Json] = Map([])
        if name == "" {
          let what = in_words(items)
          let mut n = sets.length() + 1
          while taken("Selection\{n} – \{what}") {
            n += 1
          }
          set["name"] = Json::string("Selection\{n} – \{what}")
          set["items"] = Json::array(items)
          set["generated"] = Json::boolean(true)
        } else {
          if taken(name) {
            raise Unfit("Another selection is called \{name}.")
          }
          set["name"] = Json::string(name)
          set["items"] = Json::array(items)
        }
        sets.push(Json::object(set))
      }
      "update" => {
        let i = at()
        let set = fields_of(Some(sets[i])).copy()
        let items = items_to_keep(s, asked)
        // A name made here says what is in it, and follows.
        let was = typed(set, "name")
        if set.get("generated") is Some(True) &&
          was.find(" – ") is Some(end) &&
          was[:end] is [.. "Selection", .. number] &&
          number.length() > 0 &&
          number.iter().all(c => c is ('0'..<='9')) {
          let new = "Selection\{number} – \{in_words(items)}"
          if new == was || !taken(new) {
            set["name"] = Json::string(new)
          }
        }
        set["items"] = Json::array(items)
        sets[i] = Json::object(set)
      }
      "rename" => {
        let i = at()
        if name == "" {
          raise Unfit("Give the selection a name.")
        }
        let set = fields_of(Some(sets[i])).copy()
        if name != typed(set, "name") {
          if taken(name) {
            raise Unfit("Another selection is called \{name}.")
          }
          set["name"] = Json::string(name)
          set.remove("generated")
          sets[i] = Json::object(set)
        }
      }
      "delete" => sets.remove(at()) |> ignore
      _ => raise Unfit("Nothing was asked.")
    }
    if sets.is_empty() {
      root.remove("named_selections")
    } else {
      root["named_selections"] = Json::array(sets)
    }
    s.model.design.take_root(root)
  })
}

///|
/// The items as designs save them, each with the step that made its body, and a face or edge with
/// its name.
fn items_to_keep(s : Session, asked : Map[String, Json]) -> Array[Json] raise {
  let list = list_of(asked.get("items"))
  if list.is_empty() {
    raise Unfit("Nothing is chosen.")
  }
  if list.length() > 10000 {
    raise Unfit("A selection holds at most 10,000 things.")
  }
  let names : Map[Int32, Array[String]] = Map([])
  list.map(item => {
    let item = fields_of(Some(item))
    let kind = typed(item, "type")
    let at = whole_or(item, "body", -1)
    guard s.shown.get(at) is Some(b) else {
      raise Unfit("The body is not there any more.")
    }
    let out : Map[String, Json] = { "type": Json::string(kind) }
    match kind {
      "body" => out["name"] = Json::string(b.name)
      "face" | "edge" => {
        let index = whole_or(item, kind, -1)
        guard b.brep is Some(brep) && index >= 0 else {
          raise Unfit("\{b.title} has no such \{kind}.")
        }
        let (name, point) = if kind == "face" {
          guard b.faces.get(index) is Some(face) else {
            raise Unfit("\{b.title} has no such face.")
          }
          (
            face.name,
            match item.get("point") {
              Some(Array(_) as at) => Some(at)
              _ => b.face_middle(index).map(point_json)
            },
          )
        } else {
          guard brep.edges.get(index) is Some(edge) else {
            raise Unfit("\{b.title} has no such edge.")
          }
          if !names.contains(at) {
            names[at] = b.edge_names()
          }
          (
            names[at][index],
            match item.get("point") {
              Some(Array(_) as at) => Some(at)
              _ => {
                let line = @tess.curve_points(
                  edge.parameters(),
                  edge.interval,
                  { chord: 0.1, angle: Some(0.3), },
                )
                // The middle of a straight edge has no point of its own.
                match line {
                  [a, b] => Some(point_json((a + b).scale(0.5)))
                  _ => line.get(line.length() / 2).map(point_json)
                }
              }
            },
          )
        }
        guard point is Some(Array([_, _, _]) as point) && name != "" else {
          raise Unfit(
            "That \{kind} of \{b.title} has no name to find it by again.",
          )
        }
        out["body"] = Json::string(b.name)
        out["index"] = Json::number(index.to_double())
        out["point"] = point
        out["name"] = Json::string(name)
      }
      _ => raise Unfit("Only bodies, faces and edges can be kept here.")
    }
    if maker_of(s, b) is Some(id) {
      out["made_by"] = Json::number(id)
    }
    Json::object(out)
  })
}

///|
/// What the items are: "2 bodies, 1 face".
fn in_words(items : Array[Json]) -> String {
  let count = (kind : String) => {
    items.filter(i => typed(fields_of(Some(i)), "type") == kind).length()
  }
  [("body", "bodies"), ("face", "faces"), ("edge", "edges")]
  .filter_map(words => {
    let n = count(words.0)
    if n == 0 {
      None
    } else {
      Some("\{n} \{if n == 1 { words.0 } else { words.1 }}")
    }
  })
  .join(", ")
}

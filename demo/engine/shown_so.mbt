// How bodies and placements are drawn beyond being there or not, kept in the design: without their
// edge lines (`body.edge_lines`), or turned off (`occurrence.enable`), see-through and clicked through.

///|
/// The names in the design's list `edgeless_bodies`.
fn edgeless(s : Session) -> Set[String] {
  Set::from_iter(
    list_of(s.model.setting("edgeless_bodies"))
    .iter()
    .filter_map(name => if name is String(name) { Some(name) } else { None }),
  )
}

///|
/// The placements turned off, each by the ids of the occurrences that lead to it.
fn turned_off(s : Session) -> Array[Array[UInt64]] {
  match s.model.setting("visibility") {
    Some(Object(fields)) => paths_in(listed(fields, "disabled_occurrences"))
    _ => []
  }
}

///|
fn paths_in(all : Array[Json]) -> Array[Array[UInt64]] {
  all.filter_map(path => {
    if path is Array(ids) {
      Some(ids.map(id => file_id(id)))
    } else {
      None
    }
  })
}

///|
/// `{"act": "edges", "bodies": [titles], "show"}` draws bodies with or without their edge lines;
/// `{"act": "enable", "paths": [[ids]], "on"}` turns placements on or off with all that is in them.
#export_name("show_so")
pub fn show_so(text : String) -> String {
  changed(shapes=false, solve=false, s => {
    guard @json.parse(text) is Object({ "act": String(act), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let root = s.model.design.root()
    match act {
      "edges" => {
        let names = edgeless(s)
        for title in list_of(asked.get("bodies")) {
          guard title is String(title) else { continue }
          let name = own_name(s, title)
          if asked.get("show") is Some(True) {
            names.remove(name)
          } else {
            names.insert(name)
          }
        }
        if names.is_empty() {
          root.remove("edgeless_bodies")
        } else {
          let names = names.to_array()
          names.sort()
          root["edgeless_bodies"] = Json::array(names.map(n => Json::string(n)))
        }
      }
      "enable" => {
        let on = asked.get("on") is Some(True)
        let fields = visibility_of(root)
        let list = listed(fields, "disabled_occurrences")
        for path in paths_in(list_of(asked.get("paths"))) {
          guard s.shown.any(b => below(path, b.path)) else {
            raise Unfit("The part is not there any more.")
          }
          let there = paths_in(list)
          match (there.search(path), on) {
            (Some(at), true) => list.remove(at) |> ignore
            (None, false) =>
              list.push(
                Json::array(
                  path.map(id => Json::number(id.to_double(), repr="\{id}")),
                ),
              )
            _ => ()
          }
        }
        if list.is_empty() {
          fields.remove("disabled_occurrences")
        } else {
          fields["disabled_occurrences"] = Json::array(list)
        }
        root["visibility"] = Json::object(fields)
      }
      _ => raise Unfit("Nothing was asked.")
    }
    s.model.design.take_root(root)
  })
}

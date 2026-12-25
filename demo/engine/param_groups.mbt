// The order of the parameters and the groups they are listed in. Ported from
// crates/doc/src/params.rs (`move_user_param` and the plain groups; a namespace, whose name is
// part of its parameters' names, is refused).

///|
/// Put the parameter `name` before or after `target` in the list.
fn move_parameter(
  root : Map[String, Json],
  name : String,
  target : String,
  after : Bool,
) -> Unit raise Unfit {
  let list = list_of(root.get("params")).copy()
  let find = (name : String) => {
    list.search_by(p => {
      p is Object(p) &&
      typed(p, "name") == name &&
      !(p.get("model") is Some(True))
    })
  }
  guard find(name) is Some(from) && find(target) is Some(_) else {
    raise Unfit("Only parameters with a number can be moved.")
  }
  guard name != target else { return }
  let moved = list.remove(from)
  let to = match find(target) {
    Some(i) => if after { i + 1 } else { i }
    None => list.length()
  }
  list.insert(to, moved)
  root["params"] = Json::array(list)
}

///|
/// The groups with their names, and the group of each parameter in one.
fn parameter_groups(
  root : Map[String, Json],
) -> (Array[Map[String, Json]], Map[String, Json]) {
  let kept = fields_of(root.get("user_parameter_groups"))
  let groups = list_of(kept.get("groups")).filter_map(g => {
    match g {
      Object(g) => Some(g.copy())
      _ => None
    }
  })
  (groups, fields_of(kept.get("members")).copy())
}

///|
/// Change the groups: `do` is "create" with `label` and a parameter `name` or none, "rename"
/// with `group` and `label`, "delete" with `group`, or "assign" with `name` and `group`, 0 for
/// none.
fn change_parameter_groups(
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise Unfit {
  let (groups, members) = parameter_groups(root)
  let chosen = number_in(asked, "group")
  let label = view_name(asked, "label")
  let name = typed(asked, "name")
  let group = groups.iter().find_first(g => number_in(g, "id") == chosen)
  let named = (parent : Double) => {
    if label == "" ||
      label.iter().any(c => c.to_int() < 32 || c.to_int() == 127) {
      raise Unfit("Give the group a name.")
    }
    for g in groups {
      if typed(g, "name") == label &&
        number_in(g, "parent") == parent &&
        number_in(g, "id") != chosen {
        raise Unfit("There is a group \{label} already.")
      }
    }
  }
  let plain = (g : Map[String, Json]) => {
    if g.get("namespace") is Some(True) {
      raise Unfit(
        "The name of \{typed(g, "name")} is part of its parameters' names. This port can't change such a group yet.",
      )
    }
  }
  let gone = "The group is not there any more."
  match asked.get("do") {
    Some(String("create")) => {
      named(0.0)
      guard root.get("next_id") is Some(Number(id, ..)) else {
        raise Unfit("The design has no number for a new group.")
      }
      root["next_id"] = Json::number(id + 1.0)
      groups.push({ "id": Json::number(id), "name": Json::string(label) })
      if name != "" {
        if name.contains(".") {
          raise Unfit("\{name} stays in the group its name begins with.")
        }
        members[name] = Json::number(id)
      }
    }
    Some(String("rename")) => {
      guard group is Some(g) else { raise Unfit(gone) }
      plain(g)
      named(number_in(g, "parent"))
      g["name"] = Json::string(label)
    }
    Some(String("delete")) => {
      guard group is Some(g) else { raise Unfit(gone) }
      plain(g)
      if groups.any(g => number_in(g, "parent") == chosen) {
        raise Unfit("There are groups in this one. Move them out first.")
      }
      groups.retain(g => number_in(g, "id") != chosen)
      members.retain((_, id) => !(id is Number(id, ..) && id == chosen))
    }
    Some(String("assign")) => {
      if name.contains(".") {
        raise Unfit("\{name} stays in the group its name begins with.")
      }
      if chosen == 0.0 {
        members.remove(name)
      } else {
        guard group is Some(g) else { raise Unfit(gone) }
        plain(g)
        members[name] = Json::number(chosen)
      }
    }
    _ => raise Unfit("Nothing was asked.")
  }
  if groups.is_empty() && members.is_empty() {
    root.remove("user_parameter_groups")
    return
  }
  let out : Map[String, Json] = {
    "groups": Json::array(groups.map(g => Json::object(g))),
  }
  if !members.is_empty() {
    out["members"] = Json::object(members)
  }
  root["user_parameter_groups"] = Json::object(out)
}

///|
/// The groups for the page.
fn parameter_groups_json(root : Map[String, Json]) -> Json {
  let (groups, members) = parameter_groups(root)
  Json::object({
    "groups": Json::array(groups.map(g => Json::object(g))),
    "members": Json::object(members),
  })
}

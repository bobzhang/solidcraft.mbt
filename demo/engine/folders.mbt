// The groups the browser keeps bodies in. Ported from crates/engine/src/cmd/browser.rs
// (`browser.group`, `ungroup`, `rename_group`, `move`) and crates/doc/src/browser_tree.rs.

///|
const DEEPEST_GROUP : Int32 = 8

///|
/// The groups of a design with the order of what is in them, being changed.
priv struct Folders {
  groups : Array[Map[String, Json]]
  order : Map[String, Json]
}

///|
fn Folders::of(groups : Json?, order : Json?) -> Folders {
  {
    groups: list_of(groups).filter_map(g => {
      match g {
        Object(g) => Some(g.copy())
        _ => None
      }
    }),
    order: fields_of(order).copy(),
  }
}

///|
fn number_in(of : Map[String, Json], key : String) -> Double {
  match of.get(key) {
    Some(Number(x, ..)) => x
    _ => 0.0
  }
}

///|
fn Folders::group(self : Folders, id : Double) -> Map[String, Json]? {
  self.groups
  .iter()
  .find_first(g => number_in(g, "id") == id && holds_bodies(g))
}

///|
fn holds_bodies(g : Map[String, Json]) -> Bool {
  g.get("folder") == Some("bodies")
}

///|
/// How deep a group sits: 1 at the top.
fn Folders::level(self : Folders, id : Double) -> Int32 {
  let mut level = 0
  let mut at = id
  while at != 0.0 && level <= DEEPEST_GROUP {
    level += 1
    at = match self.group(at) {
      Some(g) => number_in(g, "parent")
      None => 0.0
    }
  }
  level
}

///|
/// How many levels a group and those in it take.
fn Folders::height(self : Folders, id : Double, left : Int32) -> Int32 {
  let mut most = 0
  if left > 0 {
    for g in self.groups {
      if number_in(g, "parent") == id && holds_bodies(g) {
        let high = self.height(number_in(g, "id"), left - 1)
        if high > most {
          most = high
        }
      }
    }
  }
  most + 1
}

///|
/// Whether a group is `outer` or lies in it.
fn Folders::within(self : Folders, id : Double, outer : Double) -> Bool {
  let mut at = id
  for _ in 0..<=DEEPEST_GROUP {
    if at == outer {
      return true
    }
    at = match self.group(at) {
      Some(g) => number_in(g, "parent")
      None => return false
    }
  }
  false
}

///|
fn Folders::list(
  self : Folders,
  component : Double,
  holder : Double,
) -> Array[Json] {
  if holder == 0.0 {
    list_of(self.order.get("\{component.to_int64()}/bodies"))
  } else {
    match self.group(holder) {
      Some(g) => list_of(g.get("items"))
      None => []
    }
  }
}

///|
fn Folders::set_list(
  self : Folders,
  component : Double,
  holder : Double,
  list : Array[Json],
) -> Unit {
  if holder != 0.0 {
    if self.group(holder) is Some(g) {
      g["items"] = Json::array(list)
    }
  } else if list.is_empty() {
    self.order.remove("\{component.to_int64()}/bodies")
  } else {
    self.order["\{component.to_int64()}/bodies"] = Json::array(list)
  }
}

///|
/// What a group has in it, or for 0 the top of a component's bodies, as the browser lists it:
/// a number is a group, a text a body. Groups its list doesn't name come after the last it does.
fn Folders::entries(
  self : Folders,
  component : Double,
  holder : Double,
) -> Array[Json] {
  let mine : Array[Double] = []
  for g in self.groups {
    if holds_bodies(g) &&
      number_in(g, "component") == component &&
      number_in(g, "parent") == holder {
      mine.push(number_in(g, "id"))
    }
  }
  let out : Array[Json] = []
  let named : Set[Double] = Set([])
  let mut after = 0
  for e in self.list(component, holder) {
    match e {
      Number(id, ..) =>
        if mine.contains(id) && !named.contains(id) {
          named.insert(id)
          out.push(Json::number(id))
          after = out.length()
        }
      _ => out.push(e)
    }
  }
  for id in mine {
    if !named.contains(id) {
      out.insert(after, Json::number(id))
      after += 1
    }
  }
  out
}

///|
fn same_entry(a : Json, b : Json) -> Bool {
  match (a, b) {
    (Number(x, ..), Number(y, ..)) => x == y
    (String(x), String(y)) => x == y
    _ => false
  }
}

///|
/// Take entries out of every list of a component's bodies.
fn Folders::take_out(
  self : Folders,
  component : Double,
  gone : Array[Json],
) -> Unit {
  let stays = (e : Json) => !gone.iter().any(g => same_entry(e, g))
  for g in self.groups {
    if holds_bodies(g) && number_in(g, "component") == component {
      g["items"] = Json::array(list_of(g.get("items")).filter(stays))
    }
  }
  if self.order.contains("\{component.to_int64()}/bodies") {
    self.set_list(component, 0.0, self.list(component, 0.0).filter(stays))
  }
}

///|
/// The groups of bodies for the page, `{"tops": {component: entries}, "groups": [{"id", "name",
/// "component", "parent", "entries"}]}`, or null where there are none.
fn folders_shown(s : Session) -> Json {
  let folders = Folders::of(
    s.model.setting("browser_groups"),
    s.model.setting("browser_order"),
  )
  let tops : Map[String, Json] = Map([])
  let groups = []
  for g in folders.groups {
    guard holds_bodies(g) else { continue }
    let component = number_in(g, "component")
    tops[component.to_int64().to_string()] = Json::array(
      folders.entries(component, 0.0),
    )
    groups.push(
      Json::object({
        "id": Json::number(number_in(g, "id")),
        "name": Json::string(typed(g, "name")),
        "component": Json::number(component),
        "parent": Json::number(number_in(g, "parent")),
        "entries": Json::array(folders.entries(component, number_in(g, "id"))),
      }),
    )
  }
  for key, _ in folders.order {
    if key.strip_suffix("/bodies") is Some(component) &&
      !tops.contains(component.to_owned()) &&
      (@string.parse_int64(component) catch { _ => -1L }) >= 0L {
      tops[component.to_owned()] = Json::array(
        folders.entries(
          (@string.parse_int64(component) catch { _ => 0L }).to_double(),
          0.0,
        ),
      )
    }
  }
  if tops.is_empty() {
    Json::null()
  } else {
    { "tops": Json::object(tops), "groups": Json::array(groups) }
  }
}

///|
/// Change the groups: `{"do": "create", "bodies": [index], "name", "parent"}`, `"rename"` and
/// `"ungroup"` with `"group"`, `"order"` with `"bodies"` or `"groups"` and `"by"`, or `"move"` with `"bodies"` or `"groups"` into `"group"`, 0 or
/// nothing for the top.
#export_name("body_folder")
pub fn body_folder(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let root = s.model.design.root()
    let folders = Folders::of(
      root.get("browser_groups"),
      root.get("browser_order"),
    )
    let chosen = number_in(asked, "group")
    let gone = "The group is not there any more."
    match what {
      "create" => {
        let parent = number_in(asked, "parent")
        let (bodies, own) = bodies_to_group(s, asked)
        let component = match (own, folders.group(parent)) {
          (Some(own), Some(g)) if number_in(g, "component") != own =>
            raise Unfit(
              "The bodies belong to another component than the group.",
            )
          (_, Some(g)) => number_in(g, "component")
          (Some(own), None) => own
          (None, None) => 0.0
        }
        if folders.level(parent) >= DEEPEST_GROUP {
          raise Unfit("Groups go at most 8 levels deep.")
        }
        let mut name = view_name(asked, "name")
        if name == "" {
          let there = folders.groups.filter(holds_bodies)
          let mut n = there.length() + 1
          while there.iter().any(g => typed(g, "name") == "Group\{n}") {
            n += 1
          }
          name = "Group\{n}"
        }
        guard root.get("next_id") is Some(Number(id, ..)) else {
          raise Unfit("The design has no number for a new group.")
        }
        root["next_id"] = Json::number(id + 1.0)
        folders.take_out(component, bodies)
        let made : Map[String, Json] = {
          "id": Json::number(id),
          "name": Json::string(name),
          "component": Json::number(component),
          "folder": "bodies",
          "items": Json::array(bodies),
        }
        if parent != 0.0 {
          made["parent"] = Json::number(parent)
        }
        folders.groups.push(made)
      }
      "rename" => {
        guard folders.group(chosen) is Some(g) else { raise Unfit(gone) }
        let name = view_name(asked, "name")
        if name == "" {
          raise Unfit("Give the group a name.")
        }
        g["name"] = Json::string(name)
      }
      "ungroup" => {
        guard folders.group(chosen) is Some(g) else { raise Unfit(gone) }
        let (component, holder) = (
          number_in(g, "component"),
          number_in(g, "parent"),
        )
        let inside = folders.entries(component, chosen)
        let list = folders
          .entries(component, holder)
          .filter(e => !inside.iter().any(i => same_entry(e, i)))
        let out = []
        for e in list {
          if e is Number(id, ..) && id == chosen {
            out.append(inside)
          } else {
            out.push(e)
          }
        }
        for child in folders.groups {
          if number_in(child, "parent") == chosen {
            if holder == 0.0 {
              child.remove("parent")
            } else {
              child["parent"] = Json::number(holder)
            }
          }
        }
        folders.groups.retain(g => number_in(g, "id") != chosen)
        folders.set_list(component, holder, out)
      }
      "move" => {
        let (moved, own) = bodies_to_group(s, asked)
        let mut component = own
        for e in list_of(asked.get("groups")) {
          guard e is Number(id, ..) && folders.group(id) is Some(g) else {
            raise Unfit(gone)
          }
          if component is Some(c) && c != number_in(g, "component") {
            raise Unfit("They belong to different components.")
          }
          component = Some(number_in(g, "component"))
          if chosen != 0.0 && folders.within(chosen, id) {
            raise Unfit("A group can't go into itself.")
          }
          if folders.level(chosen) + folders.height(id, DEEPEST_GROUP + 1) >
            DEEPEST_GROUP {
            raise Unfit("Groups go at most 8 levels deep.")
          }
          moved.push(Json::number(id))
        }
        guard component is Some(component) else {
          raise Unfit("Click the bodies first.")
        }
        if chosen != 0.0 {
          guard folders.group(chosen) is Some(g) else { raise Unfit(gone) }
          if number_in(g, "component") != component {
            raise Unfit("The group belongs to another component.")
          }
        }
        folders.set_list(component, chosen, folders.entries(component, chosen))
        folders.take_out(component, moved)
        for e in moved {
          if e is Number(id, ..) && folders.group(id) is Some(g) {
            if chosen == 0.0 {
              g.remove("parent")
            } else {
              g["parent"] = Json::number(chosen)
            }
          }
        }
        folders.set_list(
          component,
          chosen,
          [..folders.list(component, chosen), ..moved],
        )
      }
      // A body, or a group by `groups`, one place up (`by` -1) or down in the list it is in.
      "order" => {
        let (moved, own) = bodies_to_group(s, asked)
        let (component, one) = match (own, list_of(asked.get("groups"))) {
          (Some(own), _) => (own, moved[0])
          (None, [Number(id, ..) as one, ..]) if folders.group(id) is Some(g) =>
            (number_in(g, "component"), one)
          _ => raise Unfit("Click the bodies first.")
        }
        let is_one = (e : Json) => same_entry(e, one)
        let holder = match one {
          Number(id, ..) =>
            folders.group(id).map(g => number_in(g, "parent")).unwrap_or(0.0)
          _ =>
            folders.groups
            .iter()
            .find_first(g => {
              holds_bodies(g) &&
              number_in(g, "component") == component &&
              list_of(g.get("items")).any(is_one)
            })
            .map(g => number_in(g, "id"))
            .unwrap_or(0.0)
        }
        let list = folders.entries(component, holder)
        // Bodies that no list names come after, in the order they are made.
        if holder == 0.0 {
          for b in s.shown {
            let name = Json::string(b.name)
            if b.component.to_double() == component &&
              !list.any(e => same_entry(e, name)) &&
              !folders.groups.any(g => {
                holds_bodies(g) &&
                number_in(g, "component") == component &&
                list_of(g.get("items")).any(e => same_entry(e, name))
              }) {
              list.push(name)
            }
          }
        }
        guard list.search_by(is_one) is Some(at) else { raise Unfit(gone) }
        let to = at + number_in(asked, "by").to_int()
        if to >= 0 && to < list.length() {
          let one = list.remove(at)
          list.insert(to, one)
          folders.set_list(component, holder, list)
        }
      }
      _ => raise Unfit("Nothing was asked.")
    }
    if folders.groups.is_empty() {
      root.remove("browser_groups")
    } else {
      root["browser_groups"] = Json::array(
        folders.groups.map(g => Json::object(g)),
      )
    }
    keep_table(root, "browser_order", folders.order)
    s.model.design.take_root(root)
  })
}

///|
/// The bodies named by `bodies`, each once, and the component they belong to.
fn bodies_to_group(
  s : Session,
  asked : Map[String, Json],
) -> (Array[Json], Double?) raise Unfit {
  let out : Array[Json] = []
  let mut component : Double? = None
  for i in list_of(asked.get("bodies")) {
    guard i is Number(i, ..) && s.shown.get(i.to_int()) is Some(b) else {
      raise Unfit("The body is not there any more.")
    }
    let own = b.component.to_double()
    if component is Some(c) && c != own {
      raise Unfit("Bodies of different components can't share a group.")
    }
    component = Some(own)
    if !out.iter().any(e => same_entry(e, Json::string(b.name))) {
      out.push(Json::string(b.name))
    }
  }
  (out, component)
}

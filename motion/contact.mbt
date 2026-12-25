// Contact sets: parts that may touch but not go through each other while joints move. Ported from
// `contact.*` of `crates/engine/src/cmd/motion.rs`.

///|
/// Parts that stop each other.
#derive(Eq, Debug)
pub(all) struct ContactSet {
  id : UInt64
  name : String
  occurrences : Array[UInt64]
  /// Left out for now.
  suppressed : Bool
}

///|
/// Whether contact stops joints, and between which parts.
#derive(Eq, Debug)
pub(all) struct Contacts {
  enabled : Bool
  /// Between all parts, not only those of a set.
  all : Bool
  sets : Array[ContactSet]
}

///|
/// Which parts stop joints: those of the sets, all, or none.
pub(all) enum ContactUse {
  Sets
  All
  Off
}

///|
pub fn contacts(model : @build.Model) -> Contacts raise @joints.JointError {
  contacts_of(model.joints())
}

///|
fn contacts_of(assembly : @joints.Assembly) -> Contacts {
  let on = (name : String) => assembly.rest.get(name) is Some(True)
  let sets = match assembly.rest.get("contact_sets") {
    Some(Array(items)) =>
      items.filter_map(item => {
        guard item is Object(set) else { return None }
        Some({
          id: number_of(set, "id").to_uint64(),
          name: match set.get("name") {
            Some(String(name)) => name
            _ => ""
          },
          occurrences: match set.get("occurrences") {
            Some(Array(ids)) =>
              ids.filter_map(id => {
                if id is Number(id, ..) {
                  Some(id.to_uint64())
                } else {
                  None
                }
              })
            _ => []
          },
          suppressed: set.get("suppressed") is Some(True),
        })
      })
    _ => []
  }
  { enabled: on("contact_enabled"), all: on("contact_all"), sets, }
}

///|
/// The joints with other contacts, as the original writes them: what is left out is off or empty.
fn with_contacts(
  assembly : @joints.Assembly,
  contacts : Contacts,
) -> @joints.Assembly {
  let rest = Map::from_iter(assembly.rest.iter())
  let put = (name : String, value : Json, there : Bool) => {
    if there {
      rest[name] = value
    } else {
      rest.remove(name)
    }
  }
  let sets = contacts.sets.map(set => {
    let out : Map[String, Json] = {
      "id": Json::number(set.id.to_double()),
      "name": Json::string(set.name),
      "occurrences": Json::array(
        set.occurrences.map(id => Json::number(id.to_double())),
      ),
    }
    if set.suppressed {
      out["suppressed"] = true
    }
    Json::object(out)
  })
  put("contact_sets", Json::array(sets), !sets.is_empty())
  put("contact_enabled", true, contacts.enabled)
  put("contact_all", true, contacts.all)
  { ..assembly, rest, }
}

///|
/// Changes the contacts, with an id for a new set.
fn[T] change_contacts(
  model : @build.Model,
  change : (@joints.Setting, Contacts, UInt64) -> (T, Contacts) raise @joints.JointError,
) -> T raise @joints.JointError {
  model.change_joints((setting, assembly, id) => {
    let (out, contacts) = change(setting, contacts_of(assembly), id)
    (out, setting.as_it_is(with_contacts(assembly, contacts)), true, [])
  })
}

///|
/// Which parts stop joints from here on.
pub fn use_contacts(
  model : @build.Model,
  which : ContactUse,
) -> Unit raise @joints.JointError {
  change_contacts(model, (_, contacts, _) => {
    let contacts = match which {
      Sets => { ..contacts, enabled: true, }
      All => { ..contacts, enabled: true, all: true, }
      Off => { ..contacts, enabled: false, all: false, }
    }
    ((), contacts)
  })
}

///|
/// Makes a contact set, or changes the one that `set` (an id or a name) says: `name`,
/// `occurrences` (ids or names, two or more) and `suppressed`. A new one turns contact on.
pub fn save_contacts(
  model : @build.Model,
  asked : Map[String, Json],
) -> ContactSet raise @joints.JointError {
  change_contacts(model, (setting, contacts, id) => {
    let sets = contacts.sets.copy()
    let at = match asked.get("set") {
      None => None
      which => Some(find_set(sets, which))
    }
    let name = match asked.get("name") {
      Some(String(name)) => name.trim().to_owned()
      _ => ""
    }
    if name.iter().count() > 128 {
      raise @joints.JointError::Invalid("`name` must be 1…128 characters")
    }
    let given = if at is None || asked.contains("occurrences") {
      Some(members(setting, asked))
    } else {
      None
    }
    if given is Some(list) && list.length() < 2 {
      raise @joints.JointError::Invalid(
        "a contact set needs two or more occurrences",
      )
    }
    match at {
      Some(i) => {
        let old = sets[i]
        let set = {
          ..old,
          name: if name == "" {
            old.name
          } else {
            name
          },
          occurrences: given.unwrap_or(old.occurrences),
          suppressed: match asked.get("suppressed") {
            Some(True) => true
            Some(False) => false
            _ => old.suppressed
          },
        }
        sets[i] = set
        (set, { ..contacts, sets, })
      }
      None => {
        if sets.length() >= 10000 {
          raise @joints.JointError::Invalid("too many contact sets")
        }
        let mut n = 1
        while sets.any(s => s.name == "Contact Set\{n}") {
          n += 1
        }
        let set = {
          id,
          name: if name == "" {
            "Contact Set\{n}"
          } else {
            name
          },
          occurrences: given.unwrap_or([]),
          suppressed: false,
        }
        sets.push(set)
        (set, { ..contacts, enabled: true, sets, })
      }
    }
  })
}

///|
/// Deletes a contact set, by its id or its name, and tells its name.
pub fn delete_contacts(
  model : @build.Model,
  which : Json,
) -> String raise @joints.JointError {
  change_contacts(model, (_, contacts, _) => {
    let sets = contacts.sets.copy()
    let gone = sets.remove(find_set(sets, Some(which)))
    (gone.name, { ..contacts, sets, })
  })
}

///|
fn find_set(
  sets : Array[ContactSet],
  which : Json?,
) -> Int32 raise @joints.JointError {
  let (key, by_number) = match which {
    Some(Number(n, ..)) => (n.to_string(), true)
    Some(String(name)) => (name, false)
    _ => raise Invalid("`set` must be an id or a name")
  }
  let found = []
  for i, set in sets {
    if set.id.to_string() == key || (!by_number && set.name == key) {
      found.push(i)
    }
  }
  match found {
    [i] => i
    [] => raise Invalid("no contact set `\{key}`")
    several => {
      let ids = several.map(i => sets[i].id)
      ids.sort()
      raise Invalid(
        "ambiguous contact set `\{key}`; matching IDs: \{ids.map(id => id.to_string()).join(", ")}; use a numeric contact set ID",
      )
    }
  }
}

///|
/// The occurrences that `occurrences` lists, each once.
fn members(
  setting : @joints.Setting,
  asked : Map[String, Json],
) -> Array[UInt64] raise @joints.JointError {
  guard asked.get("occurrences") is Some(Array(list)) else {
    raise Invalid("`occurrences` must list occurrences")
  }
  if list.length() > 10000 {
    raise Invalid("too many occurrences")
  }
  let out = []
  for item in list {
    let id = occurrence_of(setting, item)
    if id == 0 {
      raise Invalid("the root is not an occurrence")
    }
    if !out.contains(id) {
      out.push(id)
    }
  }
  out
}

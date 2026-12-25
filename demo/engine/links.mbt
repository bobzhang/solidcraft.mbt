// Designs linked from files, for the page. Package components does the work; the page gives the
// files, since the engine can't read any.

///|
/// The files the page gave, by the path a link names them with.
let given_files : Ref[Map[String, Bytes]] = Ref(Map([]))

///|
/// Take the files in the memory, one after the other, in the place of those from before. `names`
/// is a JSON list with `[path, length]` of each.
#export_name("link_files")
pub fn link_files(length : Int32, names : String) -> String {
  try {
    let all = received(length)
    let files : Map[String, Bytes] = Map([])
    let mut at = 0
    for one in list_of(Some(@json.parse(names))) {
      guard one is Array([String(path), Number(size, ..)]) &&
        at + size.to_int() <= length else {
        raise Unfit("The files did not arrive whole.")
      }
      let to = at + size.to_int()
      files[path] = all[at:to].to_owned()
      at = to
    }
    given_files.val = files
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// The file of a path among those given.
fn file_given(path : String) -> Bytes raise Unfit {
  guard given_files.val.get(path) is Some(bytes) else {
    raise Unfit("Choose the file \{path} first.")
  }
  bytes
}

///|
fn id_list(ids : Array[UInt64]) -> Json {
  Json::array(ids.map(id => Json::number(id.to_double())))
}

///|
fn sentences(all : Array[String]) -> Json {
  Json::array(all.map(s => Json::string(s)))
}

///|
/// Change the linked designs as `act` says; none for another act.
/// - `insert_design`: `path`, `name`, `parent` (else the active component), `structure`: keep its
///   components, `flexible`: and its joints; answers `{component, occurrence, notes}`
/// - `update_link`: `component`; `relink`: `component`, `path`
/// - `link_mode`: `component`, `structure`, `flexible`, `occurrence`
///
/// Those three answer `{changed, notes}`. The files are those of `link_files`.
/// - `extract`: `component` becomes a design of its own, for the file `path`, which `used_file`
///   gives then; answers `{path, notes, copies}`, the components that build the same
/// - `replace_with_link`: `components` give way to the linked `component`; answers `{notes}`
fn change_links(
  s : Session,
  act : String,
  given : Map[String, Json],
) -> String? raise {
  let model = s.model
  let flag = (name : String) => {
    match given.get(name) {
      Some(True) => Some(true)
      Some(False) => Some(false)
      _ => None
    }
  }
  let which = () => {
    guard id_of(given.get("component")) is Some(id) else {
      raise Unfit("Say which component.")
    }
    id
  }
  let path = text_of(given.get("path"))
  let made = match act {
    "insert_design" => {
      let name = text_of(given.get("name"))
      let made = @components.insert_design(
        model,
        s.active,
        file_given(path),
        path~,
        name?=if name == "" { None } else { Some(name) },
        parent?=id_of(given.get("parent")),
        structure?=flag("structure"),
        flexible=flag("flexible") == Some(true),
      )
      return Some(
        Json::object({
          "component": Json::number(made.component.to_double()),
          "occurrence": Json::number(made.occurrence.to_double()),
          "notes": sentences(made.said),
        }).stringify(),
      )
    }
    "update_link" => {
      let component = which()
      @components.update_link(
        model,
        component,
        file_given(@components.linked_file(model, component)),
      )
    }
    "extract" => {
      let made = @components.extract(model, which(), path)
      written.val = Map([(path, made.bytes)])
      return Some(
        Json::object({
          "path": Json::string(path),
          "notes": sentences([..made.notices, ..made.warnings].map(sentence)),
          "copies": id_list(made.copies),
        }).stringify(),
      )
    }
    "replace_with_link" => {
      let all = list_of(given.get("components")).filter_map(id => {
        id_of(Some(id))
      })
      let made = @components.replace_with_link(model, all, which())
      return Some(
        Json::object({ "notes": sentences(made.warnings.map(sentence)) }).stringify(),
      )
    }
    "relink" => @components.relink(model, which(), path, file_given(path))
    "link_mode" =>
      @components.set_link_mode(
        model,
        which(),
        path => file_given(path),
        structure?=flag("structure"),
        flexible?=flag("flexible"),
        occurrence?=id_of(given.get("occurrence")),
      )
    _ => return None
  }
  Some(
    Json::object({
      "changed": Json::boolean(made.changed),
      "notes": sentences(made.said),
    }).stringify(),
  )
}

///|
/// The links to designs as a JSON list: `component`, `path`, `structure`, `flexible` (occurrences),
/// and `changed`: whether the given file is another than the one the link read, null without one.
#export_name("links")
pub fn links() -> String {
  guard session.val is Some(s) else { return "[]" }
  try {
    let all = @components.links(s.model, path => given_files.val.get(path))
    Json::array(
      all.map(l => {
        Json::object({
          "component": Json::number(l.component.to_double()),
          "path": Json::string(l.path),
          "structure": Json::boolean(l.structure),
          "flexible": id_list(l.flexible),
          "changed": match l.changed {
            Some(changed) => Json::boolean(changed)
            None => Json::null()
          },
        })
      }),
    ).stringify()
  } catch {
    _ => "[]"
  }
}

///|
/// Why the component can't be made a design of its own, or "".
#export_name("extract_refusal")
pub fn extract_refusal(component : String) -> String {
  guard session.val is Some(s) else { return Json::string("").stringify() }
  let why = @components.extract_refusal(
    s.model,
    @string.parse_uint64(component),
  ).unwrap_or("") catch {
    e => reason(e)
  }
  Json::string(why).stringify()
}

///|
/// The components that build the same bodies as the linked one: `{copies}` or `{error}`.
#export_name("component_copies")
pub fn component_copies(component : String) -> String {
  let out = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let all = @components.copies(s.model, @string.parse_uint64(component))
    Json::object({ "copies": id_list(all) })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  out.stringify()
}

///|
/// The designs among the given files that link the one at `path`, and what became of each when
/// their links were read again: `{steps: [{path, depth, status, uses, notes, error}], notes,
/// files}`. With `dry` none is written; `files` names those `used_file` gives. Or `{error}`.
#export_name("where_used")
pub fn where_used(path : String, dry : Bool) -> String {
  try {
    let found = @components.where_used(given_files.val, path)
    let made = @components.propagate(given_files.val, path, dry_run=dry)
    written.val = made.files
    Json::object({
      "steps": Json::array(
        made.steps.map(step => {
          let uses = match
            found.parents.iter().find_first(p => p.path == step.path) {
            Some(p) => p.uses
            None => []
          }
          Json::object({
            "path": Json::string(step.path),
            "depth": Json::number(step.depth.to_double()),
            "status": match step.status {
              Planned => "planned"
              Updated => "updated"
              Unchanged => "unchanged"
              Failed => "failed"
              Skipped => "skipped"
            },
            "uses": sentences(uses),
            "notes": sentences(step.warnings),
            "error": match step.error {
              Some(why) => Json::string(why)
              None => Json::null()
            },
          })
        }),
      ),
      "notes": sentences(made.warnings),
      "files": sentences(made.files.keys().collect()),
    }).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}

///|
/// The designs `where_used` wrote.
let written : Ref[Map[String, Bytes]] = Ref(Map([]))

///|
/// Put one of the designs `where_used` wrote in the memory; "" or why not.
#export_name("used_file")
pub fn used_file(path : String) -> String {
  guard written.val.get(path) is Some(bytes) else {
    return "There is no such file."
  }
  try {
    put(bytes)
    ""
  } catch {
    e => reason(e)
  }
}

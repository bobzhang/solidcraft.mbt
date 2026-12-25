// Joint origins with names of their own, kept in the design for the joints made from them. Ported
// from `joint_origin`, `origin_frame` and `delete_origins` of `crates/engine/src/cmd/joints.rs`.

///|
/// A named joint origin.
pub(all) struct NamedOrigin {
  name : String
  origin : Origin
  /// Robot exports write it as a frame of its own (a tool tip, a sensor mount).
  export_frame : Bool
}

///|
/// The named origins of the design, in their order.
pub fn Assembly::origins(
  self : Assembly,
) -> Array[NamedOrigin] raise JointError {
  guard self.rest.get("origins") is Some(Array(list)) else { return [] }
  list.map(item => {
    guard item is Object({ "name": String(name), "origin": origin, .. } as o) else {
      raise Invalid("a named joint origin")
    }
    {
      name,
      origin: Origin::read(origin),
      export_frame: o.get("export_frame") == Some(true),
    }
  })
}

///|
/// The origin of a name: what a joint made from it takes as its side. The joint keeps that also
/// when the name is deleted.
pub fn Assembly::named_origin(
  self : Assembly,
  name : String,
) -> Origin raise JointError {
  match self.origins().iter().find_first(o => o.name == name) {
    Some(o) => o.origin
    None => raise Invalid("no joint origin `\{name}`")
  }
}

///|
fn Assembly::with_origins(self : Assembly, list : Array[Json]) -> Assembly {
  let rest = self.rest.copy()
  if list.is_empty() {
    rest.remove("origins")
  } else {
    rest["origins"] = Json::array(list)
  }
  { ..self, rest, }
}

///|
fn Assembly::origin_items(self : Assembly) -> Array[Json] {
  if self.rest.get("origins") is Some(Array(list)) {
    list
  } else {
    []
  }
}

///|
/// The assembly with one more named origin (`joint.origin`), and the name it has: `name`, or the
/// first free `Joint Origin1`, `Joint Origin2` and so on.
pub fn Assembly::name_origin(
  self : Assembly,
  origin : Origin,
  name? : String,
  export_frame~ : Bool = false,
) -> (Assembly, String) raise JointError {
  let taken = Set::from_iter(self.origins().iter().map(o => o.name))
  let name = match name.map(n => n.trim().to_owned()) {
    Some(name) if !name.is_empty() => name
    _ => {
      let mut k = 1
      while taken.contains("Joint Origin\{k}") {
        k += 1
      }
      "Joint Origin\{k}"
    }
  }
  if taken.contains(name) {
    raise Invalid("there is already a joint origin `\{name}`")
  }
  let item : Map[String, Json] = {
    "name": Json::string(name),
    "origin": origin.to_json(),
  }
  if export_frame {
    item["export_frame"] = true
  }
  (self.with_origins([..self.origin_items(), Json::object(item)]), name)
}

///|
/// Whether robot exports write a named origin as a frame (`joint.origin_frame`).
pub fn Assembly::frame_origin(
  self : Assembly,
  name : String,
  frame : Bool,
) -> Assembly raise JointError {
  ignore(self.named_origin(name))
  let mut done = false
  self.with_origins(
    self
    .origin_items()
    .map(item => {
      if !done && item is Object(o) && o.get("name") == Some(Json::string(name)) {
        done = true
        let o = o.copy()
        if frame {
          o["export_frame"] = true
        } else {
          o.remove("export_frame")
        }
        Json::object(o)
      } else {
        item
      }
    }),
  )
}

///|
/// Without the origins of these names. Joints made from them stay as they are.
pub fn Assembly::forget_origins(
  self : Assembly,
  names : Array[String],
) -> Assembly raise JointError {
  let sorted = names.copy()
  sorted.sort_by((a, b) => a[:].lexical_compare(b[:]))
  for name in sorted {
    ignore(self.named_origin(name))
  }
  self.with_origins(
    self
    .origin_items()
    .filter(item => {
      !(item is Object({ "name": String(name), .. }) && names.contains(name))
    }),
  )
}

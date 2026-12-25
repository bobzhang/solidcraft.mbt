// What the parts of an assembly weigh, for the page.

///|
fn tensor_json(t : Array[Array[Double]]) -> Json {
  Json::array(t.map(row => Json::array(row.map(x => Json::number(x)))))
}

///|
fn weight_json(m : @inspect.Masses) -> Map[String, Json] {
  let out : Map[String, Json] = {
    "volume": Json::number(m.volume),
    "mass": Json::number(m.mass),
    "center": if m.bodies.is_empty() {
      Json::null()
    } else {
      point_json(m.centre)
    },
    "no_inertia": reasons(m.no_inertia),
  }
  if m.inertia is Some(inertia) && !m.bodies.is_empty() {
    out["inertia"] = tensor_json(inertia)
    if m.principal is Some((moments, axes)) {
      out["principal_moments"] = Json::array(moments.map(x => Json::number(x)))
      out["principal_axes"] = Json::array(axes.map(point_json))
    }
  }
  out
}

///|
fn path_json(path : Array[UInt64]) -> Json {
  Json::array(path.map(id => Json::number(id.to_double())))
}

///|
/// `inspect` with `{command: "part_properties"}`: `paths`, each the occurrences down to a part from
/// the top of the design, `[]` for the design; or `bodies` picked (`[{key}]`), for the parts they
/// are in; or `component`, at its first place. `descendants` false leaves out what is inside them;
/// `about` is a point [x, y, z]. Lengths are in mm, masses in g, inertias in g·mm². Answers the
/// totals, `rows` for each of the parts with the columns of its `frame`, and `bodies`; for one component the `override` given to it.
fn part_properties(s : Session, asked : Map[String, Json]) -> Json raise {
  let paths = []
  for item in list_of(asked.get("paths")) {
    guard places_in(Some(item)) is Some(path) else {
      raise Unfit("`paths` must be lists of occurrences")
    }
    paths.push(path)
  }
  for body in bodies_asked(s, asked.get("bodies")) {
    if body.1 is Some(path) && !paths.contains(path) {
      paths.push(path)
    }
  }
  let component = id_of(asked.get("component"))
  if component is Some(id) {
    paths.push(
      if id == 0 {
        []
      } else {
        guard @components.paths(s.model, id).get(0) is Some(first) else {
          raise Unfit("The component is not placed.")
        }
        first.0
      },
    )
  }
  if paths.is_empty() {
    raise Unfit("Say which parts.")
  }
  let found = @inspect.part_properties(
    s.model,
    paths,
    descendants=!(asked.get("descendants") is Some(False)),
  )
  let out = weight_json(found.mass)
  let count = (n : Int32) => Json::number(n.to_double())
  out["placements"] = count(found.placements)
  out["area"] = Json::number(found.area)
  if found.bounds is Some((lo, hi)) {
    out["min"] = point_json(lo)
    out["max"] = point_json(hi)
  }
  out["faces"] = count(found.faces)
  out["edges"] = count(found.edges)
  out["vertices"] = count(found.vertices)
  out["open"] = count(found.open)
  out["skipped"] = reasons(found.unmeasured)
  if found.partial_inertia is Some(t) {
    out["partial_inertia"] = tensor_json(t)
  }
  if asked.get("about") is Some(at) {
    guard at is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
      raise Unfit("`about` must be a point [x, y, z] in mm")
    }
    if found.mass.about(@values.vec3(x, y, z)) is Some(t) {
      out["inertia_about"] = tensor_json(t)
    }
  }
  out["rows"] = Json::array(
    found.rows.map(row => {
      Json::object({
        "path": path_json(row.path),
        "name": Json::string(row.name),
        "frame": tensor_json(row.frame.columns),
        "bodies": count(row.bodies),
        "mass": Json::number(row.mass),
        "volume": Json::number(row.volume),
        "area": Json::number(row.area),
      })
    }),
  )
  out["bodies"] = Json::array(
    found.bodies.map(b => {
      let body : Map[String, Json] = {
        "body": Json::string(b.title),
        "component": Json::number(b.component.to_double()),
        "path": path_json(b.path),
        "area": Json::number(b.area),
        "min": point_json(b.lo),
        "max": point_json(b.hi),
      }
      if b.mass is Some(m) {
        body["material"] = Json::string(m.material)
        body["density"] = Json::number(m.density)
        body["volume"] = Json::number(m.volume)
        body["mass"] = Json::number(m.mass)
        body["center"] = point_json(m.centre)
        if m.inertia is Some(t) {
          body["inertia"] = tensor_json(t)
        }
      }
      Json::object(body)
    }),
  )
  if component is Some(id) &&
    @components.physical_override(s.model, id) is Some(o) {
    out["override"] = Json::object(o)
  }
  Json::object(out)
}

///|
/// `inspect` with `{command: "assembly_mass"}`: every part with its own bodies at its first place,
/// and `groups`, the parts that move as one.
fn assembly_mass(model : @build.Model) -> Json raise {
  let found = @inspect.assembly_masses(model)
  let weight = (m : @inspect.Masses?) => {
    match m {
      Some(m) => Json::object(weight_json(m))
      None => Json::null()
    }
  }
  let out : Map[String, Json] = {
    "parts": Json::array(
      found.parts.map(p => {
        Json::object({
          "occurrence": Json::number(p.occurrence.to_double()),
          "name": Json::string(p.name),
          "component": Json::number(p.component.to_double()),
          "path": path_json(p.path),
          "group": Json::number(p.group.to_double()),
          "fixed": Json::boolean(p.fixed),
          "mass": weight(p.mass),
          "local_center": match p.local_centre {
            Some(at) => point_json(at)
            None => Json::null()
          },
        })
      }),
    ),
    "groups": Json::array(
      found.groups.map(g => {
        Json::object({
          "occurrences": path_json(g.occurrences),
          "fixed": Json::boolean(g.fixed),
          "mass": weight(g.mass),
        })
      }),
    ),
    "skipped": reasons(found.skipped),
    "repeated": texts(found.repeated),
  }
  if found.ungrouped is Some(why) {
    out["ungrouped"] = Json::string(sentence(why))
  }
  Json::object(out)
}

///|
/// Give a component a mass by hand, as `component` says.
fn override_mass(
  model : @build.Model,
  component : UInt64,
  given : Map[String, Json],
) -> Unit raise {
  let numbers = (name : String) => {
    match given.get(name) {
      None | Some(Null) => None
      Some(Array(values)) =>
        Some(
          values.map(v => {
            guard v is Number(x, ..) else {
              raise Unfit("`\{name}` must be numbers")
            }
            x
          }),
        )
      _ => raise Unfit("`\{name}` must be numbers")
    }
  }
  let mass = match given.get("mass") {
    None | Some(Null) => None
    Some(Number(x, ..)) if x.abs() <= 1.0e9 => Some(x)
    _ => raise Unfit("`mass` must be a usable number")
  }
  let has_mass = model
    .bodies()
    .iter()
    .any(b => b.component == component && !b.sheet)
  @components.set_physical_override(
    model,
    component,
    mass,
    com?=numbers("com"),
    inertia?=numbers("inertia"),
    has_mass~,
  )
}

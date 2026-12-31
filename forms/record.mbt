// A Form as a design file keeps it: the `definition` of its timeline step. Ported from `Definition`
// of `crates/doc/src/forms.rs`.

///|
/// The fields that a saved Form may have, and whether this port can build them.
let known_fields : Array[(String, Bool)] = [
  ("placement", true),
  ("cage", true),
  ("parameters", true),
  ("symmetry", true),
  ("frozen", true),
  ("result", true),
  ("imported", true),
  ("hierarchy", false),
  ("pipe", false),
  ("profile", false),
  ("matching", false),
]

///|
fn point_json(p : @values.Vec3) -> Json {
  Json::array([Json::number(p.x), Json::number(p.y), Json::number(p.z)])
}

///|
fn whole_json(i : Int32) -> Json {
  Json::number(i.to_double())
}

///|
fn indices_json(l : Array[Int32]) -> Json {
  Json::array(l.map(whole_json))
}

///|
pub fn Definition::to_json(self : Definition) -> Json {
  let out : Map[String, Json] = Map([])
  if self.imported is Some((file, object)) {
    out["imported"] = Json::object(
      Map([("file", Json::string(file)), ("object", Json::string(object))]),
    )
  }
  if !self.placement.is_identity() {
    let (x, y, z) = self.placement.axes
    out["placement"] = Json::object(
      Map([
        ("origin", point_json(self.placement.origin)),
        ("axes", Json::array([point_json(x), point_json(y), point_json(z)])),
      ]),
    )
  }
  let cage = Map([
    ("points", Json::array(self.cage.points.map(point_json))),
    ("faces", Json::array(self.cage.faces.map(indices_json))),
  ])
  if !self.cage.edge_creases.is_empty() {
    cage["edge_creases"] = Json::array(
      self.cage.edge_creases.map(c => {
        Json::object(
          Map([
            ("edge", indices_json([c.a, c.b])),
            ("sharpness", Json::number(c.sharpness)),
          ]),
        )
      }),
    )
  }
  if !self.cage.vertex_creases.is_empty() {
    cage["vertex_creases"] = Json::array(
      self.cage.vertex_creases.map(c => {
        Json::object(
          Map([
            ("vertex", whole_json(c.vertex)),
            ("sharpness", Json::number(c.sharpness)),
          ]),
        )
      }),
    )
  }
  out["cage"] = Json::object(cage)
  let p = self.parameters
  out["parameters"] = Json::object(
    Map([
      ("kind", Json::string(p.kind)),
      (
        "dimensions",
        point_json(@values.vec3(p.dimensions.0, p.dimensions.1, p.dimensions.2)),
      ),
      ("segments", indices_json([p.segments.0, p.segments.1, p.segments.2])),
      ("radii", Json::array([Json::number(p.radii.0), Json::number(p.radii.1)])),
      ("path", Json::array(p.path.map(point_json))),
    ]),
  )
  if self.symmetry is Some(s) {
    let symmetry = Map([
      ("axis", whole_json(s.axis)),
      ("origin", Json::number(s.origin)),
    ])
    if s.normal is Some(n) {
      symmetry["normal"] = point_json(n)
    }
    symmetry["partners"] = indices_json(s.partners)
    if s.circular is Some(c) {
      symmetry["circular"] = Json::object(
        Map([
          ("point", point_json(c.point)),
          ("direction", point_json(c.direction)),
          ("sectors", whole_json(c.sectors)),
        ]),
      )
    }
    out["symmetry"] = Json::object(symmetry)
  }
  if !self.frozen.is_empty() {
    out["frozen"] = indices_json(self.frozen)
  }
  match self.result {
    Some(Solid) => out["result"] = Json::string("solid")
    Some(Surface) => out["result"] = Json::string("surface")
    None => ()
  }
  Json::object(out)
}

///|
fn[T] unreadable(what : String) -> T raise FormError {
  deny("a saved Form that can't be read: \{what}")
}

///|
fn real(json : Json?, what : String) -> Double raise FormError {
  match json {
    Some(Number(x, ..)) if x.is_finite() => x
    _ => unreadable(what)
  }
}

///|
fn whole(json : Json, what : String) -> Int32 raise FormError {
  let x = real(Some(json), what)
  if x.floor() != x || x < 0.0 || x > 2147483647.0 {
    unreadable(what)
  }
  x.to_int()
}

///|
fn list(
  json : Json?,
  what : String,
  most : Int32,
) -> Array[Json] raise FormError {
  match json {
    Some(Array(l)) if l.length() <= most => l
    Some(Array(_)) => unreadable("too many \{what}")
    _ => unreadable(what)
  }
}

///|
fn vector_of(json : Json, what : String) -> @values.Vec3 raise FormError {
  match json {
    [x, y, z] =>
      @values.vec3(
        real(Some(x), what),
        real(Some(y), what),
        real(Some(z), what),
      )
    _ => unreadable(what)
  }
}

///|
fn fields(
  json : Json?,
  what : String,
  names : Array[String],
) -> Map[String, Json] raise FormError {
  match json {
    Some(Object(o)) => {
      for name, _ in o {
        if !names.contains(name) {
          unreadable("\{what} with `\{name}`")
        }
      }
      o
    }
    _ => unreadable(what)
  }
}

///|
/// A saved Form. Refused for one with parts that aren't built here, and for a damaged one; what the
/// numbers say is checked by `validate`.
pub fn Definition::of_json(json : Json) -> Definition raise FormError {
  let o = fields(Some(json), "definition", known_fields.map(f => f.0))
  for field in known_fields {
    if !field.1 && o.get(field.0) is Some(value) && !(value is Null) {
      let what = match field.0 {
        "hierarchy" => "local refinement"
        "pipe" => "a pipe"
        "profile" => "a face that it replaces"
        _ => "a matched opening"
      }
      deny("a Form with \{what} isn't built here yet")
    }
  }
  let cage = match o.get("cage") {
    Some(Object(c)) => c
    _ => unreadable("cage")
  }
  let points = list(cage.get("points"), "points", MAX_POINTS).map(p => {
    vector_of(p, "point")
  })
  let faces = list(cage.get("faces"), "faces", MAX_FACES).map(f => {
    list(Some(f), "corners", 32).map(v => whole(v, "corner"))
  })
  let edge_creases = match cage.get("edge_creases") {
    None => []
    Some(l) =>
      list(Some(l), "creases", MAX_EVAL_FACES).map(c => {
        guard c is Object(c) && c.get("edge") is Some([a, b]) else {
          unreadable("crease")
        }
        {
          a: whole(a, "crease"),
          b: whole(b, "crease"),
          sharpness: real(c.get("sharpness"), "crease"),
        }
      })
  }
  let vertex_creases = match cage.get("vertex_creases") {
    None => []
    Some(l) =>
      list(Some(l), "creases", MAX_POINTS).map(c => {
        guard c is Object(c) && c.get("vertex") is Some(v) else {
          unreadable("crease")
        }
        {
          vertex: whole(v, "crease"),
          sharpness: real(c.get("sharpness"), "crease"),
        }
      })
  }
  let p = fields(o.get("parameters"), "parameters", [
    "kind", "dimensions", "segments", "radii", "path",
  ])
  let base = Parameters::new(
    match p.get("kind") {
      None => "box"
      Some(String(kind)) => kind
      _ => unreadable("kind")
    },
  )
  let base = match p.get("dimensions") {
    None => base
    Some(d) => {
      let d = vector_of(d, "dimensions")
      { ..base, dimensions: (d.x, d.y, d.z), }
    }
  }
  let base = match p.get("segments") {
    None => base
    Some([a, b, c]) =>
      {
        ..base,
        segments: (
          whole(a, "segments"),
          whole(b, "segments"),
          whole(c, "segments"),
        ),
      }
    _ => unreadable("segments")
  }
  let base = match p.get("radii") {
    None => base
    Some([a, b]) =>
      { ..base, radii: (real(Some(a), "radii"), real(Some(b), "radii")), }
    _ => unreadable("radii")
  }
  let parameters = match p.get("path") {
    None => base
    Some(l) =>
      {
        ..base,
        path: list(Some(l), "path points", MAX_POINTS).map(p => {
          vector_of(p, "path point")
        }),
      }
  }
  let placement = match o.get("placement") {
    None => Placement::new()
    Some(json) => {
      let o = fields(Some(json), "placement", ["origin", "axes"])
      guard o.get("axes") is Some([x, y, z]) && o.get("origin") is Some(at) else {
        unreadable("placement")
      }
      {
        origin: vector_of(at, "placement"),
        axes: (
          vector_of(x, "placement"),
          vector_of(y, "placement"),
          vector_of(z, "placement"),
        ),
      }
    }
  }
  {
    placement,
    cage: { points, faces, edge_creases, vertex_creases, },
    parameters,
    symmetry: match o.get("symmetry") {
      None | Some(Null) => None
      Some(json) => Some(symmetry_of(json))
    },
    frozen: match o.get("frozen") {
      None => []
      Some(l) => {
        let ids = list(Some(l), "frozen points", MAX_POINTS).map(v => {
          whole(v, "frozen point")
        })
        ids.sort()
        ids.dedup()
        ids
      }
    },
    result: match o.get("result") {
      None | Some(Null) => None
      Some(String("solid")) => Some(Solid)
      Some(String("surface")) => Some(Surface)
      _ => unreadable("result")
    },
    imported: match o.get("imported") {
      None | Some(Null) => None
      Some(json) => {
        let o = fields(Some(json), "origin", ["file", "object"])
        guard (o.get("file"), o.get("object"))
          is (Some(String(file)), Some(String(object))) else {
          unreadable("origin")
        }
        Some((file, object))
      }
    },
  }
}

///|
fn symmetry_of(json : Json) -> Symmetry raise FormError {
  let o = fields(Some(json), "symmetry", [
    "axis", "origin", "normal", "partners", "circular",
  ])
  guard o.get("axis") is Some(axis) else { unreadable("symmetry") }
  {
    axis: whole(axis, "symmetry"),
    origin: real(o.get("origin"), "symmetry"),
    normal: match o.get("normal") {
      None | Some(Null) => None
      Some(n) => Some(vector_of(n, "symmetry"))
    },
    partners: list(o.get("partners"), "partners", MAX_POINTS).map(v => {
      whole(v, "partner")
    }),
    circular: match o.get("circular") {
      None | Some(Null) => None
      Some(json) => {
        let c = fields(Some(json), "symmetry axis", [
          "point", "direction", "sectors",
        ])
        guard (c.get("point"), c.get("direction"), c.get("sectors"))
          is (Some(point), Some(direction), Some(sectors)) else {
          unreadable("symmetry axis")
        }
        Some({
          point: vector_of(point, "symmetry axis"),
          direction: vector_of(direction, "symmetry axis"),
          sectors: whole(sectors, "symmetry axis"),
        })
      }
    },
  }
}

///|
/// The definition of a Form in a design that is opened: a circular symmetry that isn't the cage's
/// own is turned off, and the sentence says so. A damaged record stays, for the Form to report.
pub fn Definition::opened(self : Definition) -> (Definition, String?) {
  guard self.symmetry is Some({ circular: Some(_), .. } as symmetry) else {
    return (self, None)
  }
  symmetry.validate(self.cage) catch {
    _ => return (self, None)
  }
  try symmetry.validate_reflection(self.cage) catch {
    FormError(why) => {
      let why = match why.strip_prefix("subdivision: ") {
        Some(rest) => rest.to_owned()
        None => why
      }
      (
        { ..self, symmetry: None, },
        Some(
          "its saved circular symmetry does not match its cage (\{why}); symmetry was turned off",
        ),
      )
    }
  } noraise {
    _ => (self, None)
  }
}

// A cage with local refinement as a design file keeps it. Ported from the fields of
// `crates/feature-forms/src/hierarchy.rs`.

///|
fn Cage::to_json(self : Cage) -> Json {
  let cage = Map([
    ("points", Json::array(self.points.map(point_json))),
    ("faces", Json::array(self.faces.map(indices_json))),
  ])
  if !self.edge_creases.is_empty() {
    cage["edge_creases"] = Json::array(self.edge_creases.map(edge_crease_json))
  }
  if !self.vertex_creases.is_empty() {
    cage["vertex_creases"] = Json::array(
      self.vertex_creases.map(vertex_crease_json),
    )
  }
  Json::object(cage)
}

///|
fn edge_crease_json(c : EdgeCrease) -> Json {
  Json::object(
    Map([
      ("edge", indices_json([c.a, c.b])),
      ("sharpness", Json::number(c.sharpness)),
    ]),
  )
}

///|
fn vertex_crease_json(c : VertexCrease) -> Json {
  Json::object(
    Map([
      ("vertex", whole_json(c.vertex)),
      ("sharpness", Json::number(c.sharpness)),
    ]),
  )
}

///|
fn details_json(details : Array[Detail]) -> Json {
  Json::array(
    details.map(d => {
      Json::object(
        Map([("vertex", whole_json(d.vertex)), ("delta", point_json(d.delta))]),
      )
    }),
  )
}

///|
fn edges_json(edges : Array[(Int32, Int32)]) -> Json {
  Json::array(edges.map(e => indices_json([e.0, e.1])))
}

///|
fn LevelSharpness::to_json(self : LevelSharpness) -> Json {
  Json::object(
    Map([
      ("level", whole_json(self.level)),
      ("edges", Json::array(self.edges.map(edge_crease_json))),
      ("vertices", Json::array(self.vertices.map(vertex_crease_json))),
    ]),
  )
}

///|
fn LevelExtrusion::to_json(self : LevelExtrusion) -> Json {
  let out = Map([
    ("level", whole_json(self.level)),
    ("first_vertex", whole_json(self.first_vertex)),
    ("delta", point_json(self.delta)),
  ])
  if !self.cells.is_empty() {
    out["cells"] = Json::array(self.cells.map(indices_json))
  }
  if !self.edges.is_empty() {
    out["edges"] = edges_json(self.edges)
  }
  if !self.face_offsets.is_empty() {
    out["face_offsets"] = Json::array(self.face_offsets.map(point_json))
  }
  if !self.edge_offsets.is_empty() {
    out["edge_offsets"] = Json::array(self.edge_offsets.map(point_json))
  }
  if !self.details.is_empty() {
    out["details"] = details_json(self.details)
  }
  if self.sharpness is Some(s) {
    out["sharpness"] = s.to_json()
  }
  Json::object(out)
}

///|
pub fn Hierarchy::to_json(self : Hierarchy) -> Json {
  let controls : Map[String, Json] = Map([])
  for c in self.controls {
    controls[c.0.to_string()] = whole_json(c.1)
  }
  let out = Map([
    ("base", self.base.to_json()),
    ("depth", whole_json(self.depth)),
    (
      "leaves",
      Json::array(
        self.leaves.map(leaf => {
          let (a, b, c, d) = leaf.domain
          Json::object(
            Map([
              ("root", whole_json(leaf.root)),
              ("domain", indices_json([a, b, c, d])),
              ("active", Json::boolean(leaf.active)),
            ]),
          )
        }),
      ),
    ),
    ("details", Json::array(self.details.map(details_json))),
    ("controls", Json::object(controls)),
  ])
  if !self.sharpness.is_empty() {
    out["sharpness"] = Json::array(self.sharpness.map(s => s.to_json()))
  }
  if !self.dissolved_edges.is_empty() {
    out["dissolved_edges"] = edges_json(self.dissolved_edges)
  }
  if !self.extrusions.is_empty() {
    out["extrusions"] = Json::array(self.extrusions.map(op => op.to_json()))
  }
  if self.quad_caps is [first, .. others] {
    out["quad_cap"] = first.to_json()
    if !others.is_empty() {
      out["additional_quad_caps"] = Json::array(
        others.to_owned().map(cap => cap.to_json()),
      )
    }
  }
  if !self.retired_quad_caps.is_empty() {
    out["retired_quad_caps"] = indices_json(self.retired_quad_caps)
  }
  if !self.detached_leaves.is_empty() {
    out["detached_leaves"] = indices_json(self.detached_leaves)
  }
  if self.collapse is Some(site) {
    out["boundary_collapse"] = site.to_json()
  }
  if self.trim_wall is Some(wall) {
    out["trim_wall"] = wall.to_json()
  }
  Json::object(out)
}

///|
fn QuadCap::to_json(self : QuadCap) -> Json {
  Json::object(
    Map([
      ("face", whole_json(self.face)),
      (
        "sides",
        Json::array(
          self.sides.map(side => {
            Json::object(
              Map([
                ("edge", indices_json([side.edge.0, side.edge.1])),
                ("owner", whole_json(side.owner)),
              ]),
            )
          }),
        ),
      ),
    ]),
  )
}

///|
fn QuadCap::of_json(json : Json) -> QuadCap raise FormError {
  let o = fields(Some(json), "quad cap", ["face", "sides"])
  let sides = list(o.get("sides"), "quad cap", 4).map(side => {
    let side = fields(Some(side), "quad cap", ["edge", "owner"])
    guard side.get("edge") is Some([a, b]) else { unreadable("quad cap") }
    {
      edge: (whole(a, "quad cap"), whole(b, "quad cap")),
      owner: whole_of(side.get("owner"), "quad cap"),
    }
  })
  if sides.length() != 4 {
    unreadable("quad cap")
  }
  { face: whole_of(o.get("face"), "quad cap"), sides, }
}

///|
/// A cage in a saved Form; what its numbers say is checked by `validate`.
fn Cage::of_json(json : Json?) -> Cage raise FormError {
  guard json is Some(Object(cage)) else { unreadable("cage") }
  let points = list(cage.get("points"), "points", MAX_POINTS).map(p => {
    vector_of(p, "point")
  })
  let faces = list(cage.get("faces"), "faces", MAX_FACES).map(f => {
    list(Some(f), "corners", 32).map(v => whole(v, "corner"))
  })
  let edge_creases = match cage.get("edge_creases") {
    None => []
    l => edge_creases_from(l)
  }
  let vertex_creases = match cage.get("vertex_creases") {
    None => []
    l => vertex_creases_from(l)
  }
  { points, faces, edge_creases, vertex_creases, }
}

///|
fn edge_creases_from(l : Json?) -> Array[EdgeCrease] raise FormError {
  list(l, "creases", MAX_EVAL_FACES).map(c => {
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

///|
fn vertex_creases_from(l : Json?) -> Array[VertexCrease] raise FormError {
  list(l, "creases", MAX_POINTS).map(c => {
    guard c is Object(c) && c.get("vertex") is Some(v) else {
      unreadable("crease")
    }
    {
      vertex: whole(v, "crease"),
      sharpness: real(c.get("sharpness"), "crease"),
    }
  })
}

///|
fn details_from(l : Json?) -> Array[Detail] raise FormError {
  list(l, "details", MAX_POINTS).map(d => {
    let d = fields(Some(d), "detail", ["vertex", "delta"])
    guard (d.get("vertex"), d.get("delta")) is (Some(vertex), Some(delta)) else {
      unreadable("detail")
    }
    { vertex: whole(vertex, "detail"), delta: vector_of(delta, "detail"), }
  })
}

///|
fn edges_from(
  l : Json?,
  what : String,
) -> Array[(Int32, Int32)] raise FormError {
  list(l, "edges", MAX_LEAVES * 4).map(e => {
    guard e is [a, b] else { unreadable(what) }
    (whole(a, what), whole(b, what))
  })
}

///|
fn vectors_from(
  l : Json?,
  what : String,
) -> Array[@values.Vec3] raise FormError {
  match l {
    None => []
    l => list(l, what, MAX_LEAVES).map(v => vector_of(v, what))
  }
}

///|
fn whole_of(json : Json?, what : String) -> Int32 raise FormError {
  match json {
    Some(json) => whole(json, what)
    None => unreadable(what)
  }
}

///|
fn LevelSharpness::of_json(json : Json) -> LevelSharpness raise FormError {
  let o = fields(Some(json), "level creases", ["level", "edges", "vertices"])
  {
    level: whole_of(o.get("level"), "crease level"),
    edges: edge_creases_from(o.get("edges")),
    vertices: vertex_creases_from(o.get("vertices")),
  }
}

///|
fn LevelExtrusion::of_json(json : Json) -> LevelExtrusion raise FormError {
  let o = fields(Some(json), "extrusion", [
    "level", "first_vertex", "cells", "edges", "delta", "face_offsets", "edge_offsets",
    "details", "sharpness",
  ])
  {
    level: whole_of(o.get("level"), "extrusion level"),
    first_vertex: whole_of(o.get("first_vertex"), "extrusion point"),
    cells: match o.get("cells") {
      None => []
      l =>
        list(l, "cells", MAX_LEAVES).map(group => {
          list(Some(group), "cells", MAX_EVAL_FACES).map(c => whole(c, "cell"))
        })
    },
    edges: match o.get("edges") {
      None => []
      l => edges_from(l, "extruded edge")
    },
    delta: match o.get("delta") {
      Some(v) => vector_of(v, "extrusion")
      None => unreadable("extrusion")
    },
    face_offsets: vectors_from(o.get("face_offsets"), "face offsets"),
    edge_offsets: vectors_from(o.get("edge_offsets"), "edge offsets"),
    details: match o.get("details") {
      None => []
      l => details_from(l)
    },
    sharpness: match o.get("sharpness") {
      None | Some(Null) => None
      Some(s) => Some(LevelSharpness::of_json(s))
    },
  }
}

///|
/// A saved refinement. Refused for a damaged one; what the numbers
/// say is checked when it is evaluated.
pub fn Hierarchy::of_json(json : Json) -> Hierarchy raise FormError {
  let names = [
    "base", "depth", "leaves", "details", "controls", "sharpness", "dissolved_edges",
    "extrusions", "quad_cap", "additional_quad_caps", "retired_quad_caps", "detached_leaves",
    "boundary_collapse", "trim_wall",
  ]
  let o = fields(Some(json), "hierarchy", names)
  let controls = match o.get("controls") {
    Some(Object(c)) if c.length() <= MAX_POINTS => {
      let out = []
      for name, level in c {
        guard name.length() <= 9 &&
          name.length() > 0 &&
          name.iter().all(c => c is ('0'..<='9')) else {
          unreadable("control")
        }
        let mut id = 0
        for c in name {
          id = id * 10 + (c.to_int() - 48)
        }
        out.push((id, whole(level, "control")))
      }
      out.sort_by((a, b) => a.0.compare(b.0))
      out
    }
    _ => unreadable("controls")
  }
  {
    base: Cage::of_json(o.get("base")),
    depth: whole_of(o.get("depth"), "depth"),
    leaves: list(o.get("leaves"), "leaves", MAX_LEAVES).map(leaf => {
      let leaf = fields(Some(leaf), "leaf", ["root", "domain", "active"])
      guard leaf.get("domain") is Some([a, b, c, d]) else { unreadable("leaf") }
      {
        root: whole_of(leaf.get("root"), "leaf"),
        domain: (
          whole(a, "leaf"),
          whole(b, "leaf"),
          whole(c, "leaf"),
          whole(d, "leaf"),
        ),
        active: match leaf.get("active") {
          Some(True) => true
          Some(False) => false
          _ => unreadable("leaf")
        },
      }
    }),
    details: list(o.get("details"), "levels", MAX_DEPTH + 1).map(l => {
      details_from(Some(l))
    }),
    controls,
    sharpness: match o.get("sharpness") {
      None => []
      l => list(l, "levels", MAX_DEPTH + 1).map(LevelSharpness::of_json)
    },
    dissolved_edges: match o.get("dissolved_edges") {
      None => []
      l => edges_from(l, "dissolved edge")
    },
    extrusions: match o.get("extrusions") {
      None => []
      l => list(l, "extrusions", MAX_EXTRUSIONS).map(LevelExtrusion::of_json)
    },
    quad_caps: match (o.get("quad_cap"), o.get("additional_quad_caps")) {
      (None | Some(Null), None | Some([])) => []
      (Some(first), None) => [QuadCap::of_json(first)]
      (Some(first), others) =>
        [
          QuadCap::of_json(first),
          ..list(others, "quad caps", MAX_QUAD_CAPS - 1).map(QuadCap::of_json),
        ]
      _ => unreadable("quad cap")
    },
    retired_quad_caps: match o.get("retired_quad_caps") {
      None => []
      l =>
        list(l, "quad caps", MAX_LEAVES).map(id => whole(id, "retired quad cap"))
    },
    detached_leaves: match o.get("detached_leaves") {
      None => []
      l =>
        list(l, "detached leaves", MAX_LEAVES).map(id => {
          whole(id, "detached leaf")
        })
    },
    collapse: match o.get("boundary_collapse") {
      None | Some(Null) => None
      Some(site) => Some(Collapse::of_json(site))
    },
    trim_wall: match o.get("trim_wall") {
      None | Some(Null) => None
      Some(wall) => Some(TrimWall::of_json(wall))
    },
  }
}

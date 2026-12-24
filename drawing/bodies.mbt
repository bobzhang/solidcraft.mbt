// The bodies of a design as its drawings show them: every body the design places, hidden ones
// too (`shown` and `measure` of crates/engine/src/drawing_view.rs).

///|
/// The bodies a design's views draw, their geometry shared between places and views.
pub struct Bodies {
  bodies : Array[ViewBody]
  /// The views already worked out, by what they depend on.
  priv drawn : Map[String, Result[ViewPicture, DrawingError]]
  /// What dimensions look up: the bodies as shown, their edges by name, and the design's unit.
  priv parts : Array[Part]
  priv names : Map[String, @build.NamedEdges]
  /// While a dimension is read: its edges whose names tell them apart by a number alone, with all
  /// that are named so, and which are taken for now.
  priv doubtful : Map[String, Array[Int32]]
  priv chosen : Map[String, Int32]
  priv unit : String
  /// Of bodies that are cut: which faces of each the cut made.
  priv caps : Array[Array[Int32]]
  /// The bodies as each cut leaves them, and each body alone.
  priv cuts : Map[String, Bodies]
  priv cut_parts : Map[String, CutPart]
}

///|
/// The bodies of `model` for its views, or why they can't be drawn. What `before` has worked out
/// of the bodies that are still the same is kept.
pub fn Bodies::of(
  model : @build.Model,
  before? : Bodies,
) -> Bodies raise DrawingError {
  let shown = model.bodies()
  require(!shown.is_empty(), "the view's source has no bodies")
  let root = design_root(model.design)
  let references = reference_occurrences(root)
  if notes_threads(root) {
    raise NotYet("a view of a design with threads that are noted, not cut")
  }
  // A shown body's own geometry is already where its part is; the views place it themselves.
  let own : Map[String, @build.Body] = Map([])
  for body in model.own_bodies() {
    own[body.name] = body
  }
  let shapes : Array[(@brep.Brep, Shape)] = match before {
    Some(before) => before.bodies.map(b => (b.shape.brep, b.shape))
    None => []
  }
  let bodies = []
  let parts : Array[Part] = []
  for body in shown {
    if body.not_final is Some(why) {
      raise NotYet(
        "a view of the body \"\{body.name}\", which isn't built as the design says: \{why}",
      )
    }
    if body.path.iter().any(id => references.contains(id)) {
      raise NotYet("a view with reference parts (\"\{body.name}\")")
    }
    guard own.get(body.name)
      is Some({ shape: { brep: Some(brep), faces, .. }, .. } as shape_of) else {
      raise NotYet(
        "a view of the body \"\{body.name}\", which has no exact faces (a mesh)",
      )
    }
    let kept = shapes.iter().find_first(s => physical_equal(s.0, brep))
    let shape = match kept {
      Some((_, shape)) => shape
      None => {
        let shape = Shape::of(brep, @build.split_lines(brep, faces))
        shapes.push((brep, shape))
        shape
      }
    }
    let column = (v : Vec3) => body.place.vector(v)
    let rotation = (
      column(vec3(1.0, 0.0, 0.0)),
      column(vec3(0.0, 1.0, 0.0)),
      column(vec3(0.0, 0.0, 1.0)),
    )
    if !rigid(rotation) {
      raise NotYet(
        "a view of the body \"\{body.name}\", placed mirrored or scaled",
      )
    }
    bodies.push(
      (
        {
          name: body.name,
          shape,
          rotation,
          translation: body.place.point(vec3_zero),
        } : ViewBody),
    )
    parts.push({
      name: body.name,
      feature: shape_of.feature,
      path: body.path,
      own: shape_of,
      place: body.place,
    })
  }
  {
    bodies,
    drawn: Map([]),
    parts,
    names: Map([]),
    doubtful: Map([]),
    chosen: Map([]),
    caps: [],
    cuts: Map([]),
    cut_parts: Map([]),
    unit: match root.get("units") {
      Some(String(unit)) => unit
      _ => "mm"
    },
  }
}

///|
/// Whether a feature of the design notes a thread, whose lines a view shows by convention.
fn notes_threads(root : Map[String, Json]) -> Bool {
  guard root.get("features") is Some(Array(features)) else { return false }
  features
  .iter()
  .any(feature => {
    guard feature is Object(fields) && !(fields.get("suppressed") is Some(True)) else {
      return false
    }
    given(fields, "thread") is Some(_) ||
    (fields.get("type") is Some(String(kind)) && kind.contains("thread"))
  })
}

///|
/// The ids of the placements that count as reference parts.
fn reference_occurrences(fields : Map[String, Json]) -> Array[UInt64] {
  let types : Map[Int64, Bool] = Map([])
  if fields.get("components") is Some(Array(components)) {
    for c in components {
      if c
        is Object(
          {
            "id": Number(id, ..),
            "metadata": Object({ "bom_type": String(kind), .. }),
            ..
          },
        ) {
        types[id.to_int64()] = kind == "reference"
      }
    }
  }
  let out = []
  if fields.get("occurrences") is Some(Array(occurrences)) {
    for o in occurrences {
      guard o is Object({ "id": Number(id, ..), .. } as fields) else {
        continue
      }
      let reference = match (fields.get("bom_type"), fields.get("component")) {
        (Some(String(kind)), _) => kind == "reference"
        (_, Some(Number(c, ..))) => types.get(c.to_int64()).unwrap_or(false)
        _ => false
      }
      if reference {
        out.push(id.to_int64().reinterpret_as_uint64())
      }
    }
  }
  out
}

///|
/// Whether the columns are a turn: square to each other, of length one and right-handed.
fn rigid(m : (Vec3, Vec3, Vec3)) -> Bool {
  let (x, y, z) = m
  let one = (v : Double) => (v - 1.0).abs() <= 1.0e-9
  let none = (v : Double) => v.abs() <= 1.0e-9
  one(x.dot(x)) &&
  one(y.dot(y)) &&
  one(z.dot(z)) &&
  none(x.dot(y)) &&
  none(y.dot(z)) &&
  none(z.dot(x)) &&
  x.cross(y).dot(z) > 0.0
}

///|
/// The box of the bodies on the plane of a view, in its own coordinates.
pub fn Bodies::measure(
  self : Bodies,
  basis : Plane,
) -> Aabb2 raise DrawingError {
  let on_plane = []
  for body in self.bodies {
    let (cx, cy, cz) = body.rotation
    let offset = body.translation - basis.origin
    let axis = (a : Vec3) => {
      (vec3(cx.dot(a), cy.dot(a), cz.dot(a)), offset.dot(a))
    }
    let (ax, ox) = axis(basis.x)
    let (ay, oy) = axis(basis.y)
    for p in body.shape.rough(body.name) {
      on_plane.push(vec2(p.dot(ax) + ox, p.dot(ay) + oy))
    }
  }
  Aabb2::from_iter(on_plane.iter())
}

///|
/// The bodies seen on `basis` at `scale`, the middle of their box at `at` on paper.
pub fn Bodies::frame(
  self : Bodies,
  basis : Plane,
  scale : Scale,
  at : Vec2,
) -> ViewFrame raise DrawingError {
  let model = self.measure(basis)
  require(!model.is_empty(), "the view's source has no bodies")
  ViewFrame::new(basis, scale, (model.min + model.max).scale(0.5), at)
}

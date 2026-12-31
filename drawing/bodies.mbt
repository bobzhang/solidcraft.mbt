// The bodies of a design as its drawings show them: every body the design places, hidden ones
// too (`shown` and `measure` of crates/engine/src/drawing_view.rs).

///|
/// The bodies a design's views draw, their geometry shared between places and views.
pub struct Bodies {
  priv model : @build.Model
  /// The flat patterns of its flat pattern views, as each is turned.
  priv flats : Map[String, FlatLines]
  priv flat_places : Map[String, FlatFeatures]
  /// Whether it stands for a flat pattern view, on which nothing points at the model.
  priv unfolded : Bool
  bodies : Array[ViewBody]
  /// The views already worked out, by what they depend on.
  priv drawn : Map[String, Result[ViewPicture, DrawingError]]
  /// What dimensions look up: the bodies as shown, their edges by name, and the design's unit.
  priv parts : Array[Part]
  priv names : Map[String, @build.NamedEdges]
  /// What tells whether a point is on a face of a body, made when asked for.
  priv casters : Map[String, @boolean.Caster]
  /// While a dimension is read: its edges whose names tell them apart by a number alone, with all
  /// that are named so, and which are taken for now.
  priv doubtful : Map[String, Array[Int32]]
  /// The first occurrence of each component: a reference without a path is to its body there.
  priv firsts : Set[UInt64]
  priv chosen : Map[String, Int32]
  /// The names are those of a version up to 21.2: one with a number may be of any edge or face there.
  priv until_21 : Bool
  priv unit : String
  /// The features that round or chamfer edges.
  priv dressings : Array[UInt64]
  /// Of bodies that are cut: which faces of each the cut made.
  priv caps : Array[Array[Int32]]
  /// The bodies as each cut leaves them, and each body alone.
  priv cuts : Map[String, Bodies]
  priv cut_parts : Map[String, CutPart]
  /// Whether they are cut along a line with turns.
  priv stepped : Bool
  /// Their triangles, once a shaded view asked for them.
  priv meshes : Ref[Array[@pixels.Solid]?]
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
    let reference = body.path.iter().any(id => references.contains(id))
    guard own.get(body.name)
      is Some({ shape: { brep: Some(brep), faces, .. }, .. } as shape_of) else {
      raise NotYet(
        "a view of the body \"\{body.name}\", which has no exact faces (a mesh)",
      )
    }
    if shape_of.threads_doubt is Some(why) {
      raise NotYet("a view of the body \"\{body.name}\": \{why}")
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
          title: body.title,
          shape,
          rotation,
          translation: body.place.point(vec3_zero),
          reference,
          threads: shape_of.threads.filter_map(ViewThread::of),
        } : ViewBody),
    )
    parts.push({
      name: body.name,
      feature: shape_of.feature,
      path: body.path,
      own: shape_of,
      shape,
      place: body.place,
      reference,
    })
  }
  {
    model,
    flats: Map([]),
    flat_places: Map([]),
    unfolded: false,
    bodies,
    drawn: Map([]),
    parts,
    names: Map([]),
    casters: Map([]),
    doubtful: Map([]),
    chosen: Map([]),
    until_21: false,
    caps: [],
    cuts: Map([]),
    cut_parts: Map([]),
    stepped: false,
    meshes: Ref(None),
    dressings: dressings_of(root),
    firsts: first_occurrences(root),
    unit: match root.get("units") {
      Some(String(unit)) => unit
      _ => "mm"
    },
  }
}

///|
fn dressings_of(root : Map[String, Json]) -> Array[UInt64] {
  guard root.get("features") is Some(Array(features)) else { return [] }
  features.filter_map(feature => {
    match feature {
      Object({ "type": "fillet" | "chamfer", "id": Number(id, ..), .. }) if id >=
        0.0 => Some(id.to_uint64())
      _ => None
    }
  })
}

///|
/// Whether a later rounding or chamfer may have turned round the way the original runs an edge of
/// a rounding.
fn Bodies::may_be_turned(self : Bodies, edge : ModelEdge) -> Bool {
  guard edge.name.contains("blend(") else { return false }
  // The features its name tells: `F3:…`.
  let mut newest = 0UL
  for part in edge.name.split("F") {
    let mut id = 0UL
    for c in part {
      guard c is ('0'..<='9') && id < 1000000000000UL else { break }
      id = id * 10UL + (c.to_int() - '0'.to_int()).to_uint64()
    }
    if id > newest {
      newest = id
    }
  }
  self.dressings.any(id => id > newest)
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
/// The box of the bodies on the plane of a view, in its own coordinates: without the reference
/// parts, when there are others.
pub fn Bodies::measure(
  self : Bodies,
  basis : Plane,
) -> Aabb2 raise DrawingError {
  let model = self.bodies.filter(b => !b.reference)
  box_of(if model.is_empty() { self.bodies } else { model }, basis)
}

///|
/// The box of what a view shows: each side of the bodies' own box moved `percent` of the way
/// towards the box with the reference parts.
fn Bodies::shows(
  self : Bodies,
  basis : Plane,
  percent : Double,
) -> Aabb2 raise DrawingError {
  let model = self.measure(basis)
  let parts = self.bodies.filter(b => b.reference)
  if percent <= 0.0 || parts.is_empty() {
    return model
  }
  let all = model.union(box_of(parts, basis))
  let part = percent / 100.0
  let side = (from : Double, to : Double) => {
    if from == to {
      from
    } else {
      from * (1.0 - part) + to * part
    }
  }
  {
    min: vec2(side(model.min.x, all.min.x), side(model.min.y, all.min.y)),
    max: vec2(side(model.max.x, all.max.x), side(model.max.y, all.max.y)),
  }
}

///|
fn box_of(bodies : Array[ViewBody], basis : Plane) -> Aabb2 raise DrawingError {
  let on_plane = []
  for body in bodies {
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

///|
/// The first occurrence of each component of the design.
fn first_occurrences(root : Map[String, Json]) -> Set[UInt64] {
  let out = Set([])
  let seen : Set[UInt64] = Set([])
  if root.get("occurrences") is Some(Array(occurrences)) {
    for one in occurrences {
      if one is Object({ "id": id, "component": component, .. }) {
        let id = read_number_id(id) catch { _ => continue }
        let component = read_number_id(component) catch { _ => continue }
        if seen.insert_and_check(component) {
          out.insert(id)
        }
      }
    }
  }
  out
}

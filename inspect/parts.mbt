// What the parts of an assembly weigh: one placement or several with what is inside them
// (crates/engine/src/cmd/component_properties.rs), and each placement with those it moves as one
// with (crates/engine/src/cmd/mass_properties.rs).

///|
/// One body of a part.
pub struct PartBody {
  /// Its place in `Model::bodies`.
  body : Int32
  title : String
  component : UInt64
  path : Array[UInt64]
  area : Double
  lo : @values.Vec3
  hi : @values.Vec3
  /// None for a surface: it encloses no volume.
  mass : BodyMass?
}

///|
/// What one of the placements measured together adds.
pub struct PartRow {
  path : Array[UInt64]
  name : String
  /// Where its frame stands in the design.
  frame : @build.Placement
  bodies : Int32
  mass : Double
  volume : Double
  area : Double
}

///|
/// Placements measured as one.
pub struct Parts {
  /// How many placements, those inside included.
  placements : Int32
  bodies : Array[PartBody]
  mass : Masses
  /// With some body's inertia not known, that of the others about the same centre.
  partial_inertia : Tensor?
  area : Double
  /// The box around the bodies; none without any.
  bounds : (@values.Vec3, @values.Vec3)?
  faces : Int32
  edges : Int32
  vertices : Int32
  /// The surfaces, which add an area only.
  open : Int32
  /// The bodies left out, by title, and why.
  unmeasured : Array[(String, String)]
  rows : Array[PartRow]
}

///|
/// A placement of the design as its file has it.
priv struct Seat {
  id : UInt64
  component : UInt64
  parent : UInt64
  name : String
  grounded : Bool
  /// It counts nowhere, nor does what is in it.
  reference : Bool
}

///|
fn id_at(fields : Map[String, Json], key : String) -> UInt64 {
  match fields.get(key) {
    Some(Number(n, ..)) if n >= 0.0 && n < 18446744073709551616.0 =>
      n.to_uint64()
    _ => 0
  }
}

///|
fn seats(root : Map[String, Json]) -> Array[Seat] {
  let types : Map[UInt64, String] = Map([])
  for item in list_at(root, "components") {
    if item is Object(c) && c.get("metadata") is Some(Object(properties)) {
      types[id_at(c, "id")] = text_at(properties, "bom_type")
    }
  }
  list_at(root, "occurrences").filter_map(item => {
    guard item is Object(o) else { return None }
    let component = id_at(o, "component")
    let own = text_at(o, "bom_type")
    let kind = if own != "" { own } else { types.get(component).unwrap_or("") }
    Some({
      id: id_at(o, "id"),
      component,
      parent: id_at(o, "parent"),
      name: text_at(o, "name"),
      grounded: yes(o, "grounded"),
      reference: kind == "reference",
    })
  })
}

///|
fn root_of(model : @build.Model) -> Map[String, Json] raise Refused {
  model.design.root() catch {
    e => raise Refused(e.to_string())
  }
}

///|
/// The placements `paths` as one, each a path of occurrences from the top of the design (`[]` for
/// the design), with those inside them unless `descendants` is false. What counts as a reference
/// inside them is left out, as in a parts list, and so are the bodies left out of the mass.
pub fn part_properties(
  model : @build.Model,
  paths : Array[Array[UInt64]],
  descendants~ : Bool = true,
) -> Parts raise Refused {
  let spots = seats(root_of(model))
  let standings = model.standings()
  let asked : Array[Array[UInt64]] = []
  for path in paths {
    if !path.is_empty() && !standings.iter().any(place => place.0 == path) {
      raise Refused("The part is not placed there.")
    }
    if !asked.contains(path) {
      asked.push(path)
    }
  }
  for a in asked {
    if asked.iter().any(b => a.length() > b.length() && a.has_prefix(b)) {
      let name = spots
        .iter()
        .find_first(o => Some(o.id) == a.last())
        .map_or("", o => o.name)
      raise Refused(
        "\{name} is inside another of the parts measured, so its bodies would count twice.",
      )
    }
  }
  let references = Set::from_iter(
    spots.iter().filter(o => o.reference).map(o => o.id),
  )
  let under = (path : Array[UInt64]) => {
    asked.search_by(root => {
      path.has_prefix(root) &&
      (descendants || path.length() == root.length()) &&
      !path[root.length():].iter().any(id => references.contains(id))
    })
  }
  let placements = standings
    .iter()
    .filter(place => under(place.0) is Some(_))
    .count() +
    (if asked.contains([]) { 1 } else { 0 })
  let shown = model.bodies()
  let materials = Materials::of(model)
  let which = []
  for i, b in shown {
    if under(b.path) is Some(_) && materials.adds_mass(b.name) {
      which.push(i)
    }
  }
  let mass = weigh(model, shown, which)
  let weights = Map::from_iter(mass.bodies.iter().map(b => (b.body, b)))
  let unmeasured = mass.skipped.filter(s => {
    !which.iter().any(i => is_open(shown[i]) && shown[i].title == s.0)
  })
  let sheets : Map[Int32, Double] = Map([])
  let counted : Map[Int32, (Int32, Int32, Int32)] = Map([])
  let bodies = []
  let rows = asked.map(path => PartRow::{
    path,
    name: spots
    .iter()
    .find_first(o => Some(o.id) == path.last())
    .map_or("", o => o.name),
    frame: standings
    .iter()
    .find_first(place => place.0 == path)
    .map_or(@build.Placement::identity(), place => place.1),
    bodies: 0,
    mass: 0.0,
    volume: 0.0,
    area: 0.0,
  })
  let mut area = 0.0
  let far = 1.0e300
  let mut lo = @values.vec3(far, far, far)
  let mut hi = lo.scale(-1.0)
  let mut open = 0
  let mut faces = 0
  let mut edges = 0
  let mut vertices = 0
  for i in which {
    let b = shown[i]
    if b.brep is None && b.mesh is None {
      continue
    }
    let weight = weights.get(i)
    let own = match weight {
      Some(w) => w.area
      None => {
        guard is_open(b) else { continue }
        match (b.mesh, sheets.get(b.own_revision)) {
          (Some(mesh), _) => mesh.body().area()
          (None, Some(own)) => own
          (None, None) => {
            guard b.brep is Some(brep) else { continue }
            let own = @tess.measure(brep).area catch {
                e => {
                  unmeasured.push((b.title, e.message()))
                  continue
                }
              }
            sheets[b.own_revision] = own
            own
          }
        }
      }
    }
    guard b.bounds() is Some((from, to)) else {
      unmeasured.push((b.title, "its box isn't known"))
      continue
    }
    let n = match counted.get(b.own_revision) {
      Some(n) => n
      None => {
        let n = match (b.mesh, b.brep) {
          (Some(mesh), _) => mesh.body().counts()
          (None, Some(brep)) =>
            try {
              let n = @counts.merged(
                brep,
                keep=@build.split_lines(brep, b.faces),
              )
              (n.faces, n.edges, n.vertices)
            } catch {
              _ =>
                (
                  brep.faces.length(),
                  brep.edges.length(),
                  brep.vertices.length(),
                )
            }
          (None, None) => continue
        }
        counted[b.own_revision] = n
        n
      }
    }
    faces += n.0
    edges += n.1
    vertices += n.2
    if weight is None {
      open += 1
    }
    area += own
    lo = @values.vec3(lo.x.fmin(from.x), lo.y.fmin(from.y), lo.z.fmin(from.z))
    hi = @values.vec3(hi.x.fmax(to.x), hi.y.fmax(to.y), hi.z.fmax(to.z))
    if under(b.path) is Some(at) {
      let row = rows[at]
      rows[at] = {
        ..row,
        bodies: row.bodies + 1,
        mass: row.mass + weight.map_or(0.0, w => w.mass),
        volume: row.volume + weight.map_or(0.0, w => w.volume),
        area: row.area + own,
      }
    }
    bodies.push({
      body: i,
      title: b.title,
      component: b.component,
      path: b.path,
      area: own,
      lo: from,
      hi: to,
      mass: weight,
    })
  }
  {
    placements,
    bodies,
    mass,
    partial_inertia: if mass.no_inertia.is_empty() {
      None
    } else {
      known_inertia(mass)
    },
    area,
    bounds: if bodies.is_empty() {
      None
    } else {
      Some((lo, hi))
    },
    faces,
    edges,
    vertices,
    open,
    unmeasured,
    rows,
  }
}

///|
/// The inertia, about the centre of them all, of the bodies whose own is known.
fn known_inertia(masses : Masses) -> Tensor? {
  let mut sum : Tensor? = None
  for b in masses.bodies {
    if b.inertia is Some(own) {
      let own = shifted(own, b.mass, b.centre - masses.centre)
      sum = Some(
        match sum {
          Some(sum) => tensor((r, c) => sum[r][c] + own[r][c])
          None => own
        },
      )
    }
  }
  sum.bind(t => if finite(t) { Some(t) } else { None })
}

///|
/// An inertia about the middle of a mass, taken about `point`.
pub fn Masses::about(self : Masses, point : @values.Vec3) -> Tensor? {
  if self.bodies.is_empty() {
    return None
  }
  self.inertia.map(t => shifted(t, self.mass, point - self.centre))
}

///|
/// What one placement's own bodies weigh; the design's for the occurrence 0.
pub struct PartMass {
  occurrence : UInt64
  name : String
  component : UInt64
  path : Array[UInt64]
  /// The group it moves with, by its place among them.
  group : Int32
  /// It is the design or grounded.
  fixed : Bool
  /// Where its frame stands.
  frame : @build.Placement
  /// None without a body that has a volume.
  mass : Masses?
  /// The centre of its mass in its own frame.
  local_centre : @values.Vec3?
}

///|
/// The placements that move as one: those that rigid joints and groups tie together, and what
/// stands in another part with no joint on it.
pub struct GroupMass {
  occurrences : Array[UInt64]
  /// It holds the design or a grounded part.
  fixed : Bool
  mass : Masses?
}

///|
pub struct AssemblyMass {
  parts : Array[PartMass]
  /// None where it can't be said what moves together; `ungrouped` says why.
  groups : Array[GroupMass]
  ungrouped : String?
  /// The bodies that add no mass, by title, and why.
  skipped : Array[(String, String)]
  /// The components placed several times that hold others: those are listed at the first place.
  repeated : Array[String]
}

///|
fn some_mass(
  bodies : Array[BodyMass],
  unknown : Array[(String, String)],
) -> Masses? {
  if bodies.is_empty() {
    None
  } else {
    let titles = bodies.map(b => b.title)
    Some(together(bodies, [], unknown.filter(u => titles.contains(u.0))))
  }
}

///|
/// The mass of every placement at its first place, and of those that move together
/// (`assembly.mass_properties`).
pub fn assembly_masses(model : @build.Model) -> AssemblyMass raise Refused {
  let root = root_of(model)
  let spots = seats(root)
  let standings = Map::from_iter(model.standings().iter())
  let first : Map[UInt64, Seat] = Map([])
  for o in spots {
    if !first.contains(o.component) {
      first[o.component] = o
    }
  }
  // Each at its first place: through the first placement of each component above it.
  let first_path = (o : Seat) => {
    let path = [o.id]
    let mut parent = o.parent
    while parent != 0 && path.length() < 1000 && first.get(parent) is Some(up) {
      path.push(up.id)
      parent = up.parent
    }
    path.rev_in_place()
    path
  }
  let listed = [
    {
      id: 0UL,
      component: 0UL,
      parent: 0UL,
      name: text_at(root, "name"),
      grounded: true,
      reference: false,
    },
  ]
  let paths : Array[Array[UInt64]] = [[]]
  let frames = [@build.Placement::identity()]
  let in_order = spots.copy()
  in_order.sort_by_key(o => o.id)
  for o in in_order {
    let path = first_path(o)
    if standings.get(path) is Some(at) {
      listed.push(o)
      paths.push(path)
      frames.push(at)
    }
  }
  let shown = model.bodies()
  let materials = Materials::of(model)
  let which = []
  for i, b in shown {
    if materials.adds_mass(b.name) && paths.contains(b.path) {
      which.push(i)
    }
  }
  let all = weigh(model, shown, which)
  let parts = []
  for k, o in listed {
    let own = all.bodies.filter(b => shown[b.body].path == paths[k])
    let mass = some_mass(own, all.no_inertia)
    parts.push({
      occurrence: o.id,
      name: o.name,
      component: o.component,
      path: paths[k],
      group: k,
      fixed: o.grounded,
      frame: frames[k],
      mass,
      local_centre: mass.bind(m => seen_from(frames[k], m.centre)),
    })
  }
  let (roots, ungrouped) = (moving_groups(model, listed, paths), None) catch {
    e => ([], Some(e.message()))
  }
  let groups = []
  let at : Map[Int32, Int32] = Map([])
  for k, root in roots {
    if !at.contains(root) {
      at[root] = groups.length()
      let members = []
      for i, other in roots {
        if other == root {
          members.push(i)
        }
      }
      groups.push({
        occurrences: members.map(i => listed[i].id),
        fixed: members.any(i => listed[i].grounded),
        mass: some_mass(
          members
          .iter()
          .flat_map(i => parts[i].mass.map_or([], m => m.bodies).iter())
          .collect(),
          all.no_inertia,
        ),
      })
    }
    parts[k] = { ..parts[k], group: at[root], }
  }
  let holders = Set::from_iter(spots.iter().map(o => o.parent))
  let repeated = []
  for item in list_at(root, "components") {
    if item is Object(c) &&
      holders.contains(id_at(c, "id")) &&
      spots.iter().filter(o => o.component == id_at(c, "id")).count() > 1 {
      repeated.push(text_at(c, "name"))
    }
  }
  { parts, groups, ungrouped, skipped: all.skipped, repeated, }
}

///|
/// A point as the frame has it.
fn seen_from(frame : @build.Placement, point : @values.Vec3) -> @values.Vec3? {
  guard inverse(linear(frame)) is Some(back) else { return None }
  let at = frame.columns[3]
  let d = point - @values.vec3(at[0], at[1], at[2])
  Some(
    column(back, 0).scale(d.x) +
    column(back, 1).scale(d.y) +
    column(back, 2).scale(d.z),
  )
}

///|
/// For each placement listed the first of those it moves as one with.
fn moving_groups(
  model : @build.Model,
  listed : Array[Seat],
  paths : Array[Array[UInt64]],
) -> Array[Int32] raise @joints.JointError {
  let groups = Array::makei(listed.length(), i => i)
  fn root(i : Int32) -> Int32 {
    if groups[i] == i {
      i
    } else {
      root(groups[i])
    }
  }

  let join = (a : Int32, b : Int32) => {
    let (a, b) = (root(a), root(b))
    groups[Int32::max(a, b)] = Int32::min(a, b)
  }
  let index : Map[UInt64, Int32] = Map([])
  for i, o in listed {
    index[o.id] = i
  }
  let assembly = model.joints()
  let jointed : Set[Int32] = Set([])
  if !assembly.joints.is_empty() || !assembly.rigid_groups.is_empty() {
    let setting = model.joint_setting()
    let joints = [..assembly.joints, ..setting.rigid_group_joints(assembly)].filter(j => {
        !j.suppressed
      },
    )
    let sides = joints.iter().flat_map(j => [j.a, j.b].iter()).collect()
    let inside = setting.sides_inside(assembly, sides)
    let anchors = []
    for k, side in sides {
      let at = match inside[k] {
        Apart => index.get(side.occurrence)
        With(top~) => index.get(top)
        Moved(inner~, ..) => {
          let full = [
            ..index.get(side.occurrence).map_or([], i => paths[i]),
            ..side.inside,
          ]
          match (full.search(inner), index.get(inner)) {
            (Some(cut), Some(i)) if paths[i] == full[:cut + 1].to_owned() =>
              Some(i)
            _ => None
          }
        }
        OtherPlace(..) => None
      }
      if at is Some(i) {
        jointed.insert(i)
      }
      anchors.push(at)
    }
    for k, j in joints {
      if j.kind is Rigid &&
        anchors[2 * k] is Some(a) &&
        anchors[2 * k + 1] is Some(b) {
        join(a, b)
      }
    }
  }
  for k, path in paths {
    if path.length() >= 2 &&
      !jointed.contains(k) &&
      index.get(path[path.length() - 2]) is Some(parent) {
      join(k, parent)
    }
  }
  Array::makei(groups.length(), root)
}

///|
/// Whether it is a skin without an inside: a surface, or a mesh that isn't closed.
fn is_open(b : @build.Shown) -> Bool {
  b.sheet || (b.mesh is Some(mesh) && !mesh.body().closed)
}

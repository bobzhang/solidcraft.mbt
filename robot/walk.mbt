// The tree of links and joints, ported from `walk_scope` and `Tree` of crates/io/src/urdf.rs. A
// linked design is one link here: its own joints are not looked into.

///|
/// The most placements a robot may have.
const MOST_PLACEMENTS : Int32 = 5000

///|
/// A joint that can be used, with its frame on A's part.
priv struct Usable {
  joint : @joints.Joint
  frame : Mat
}

///|
priv struct Tree {
  setting : @joints.Setting
  parts : Map[UInt64, Part]
  names : Names
  links : Array[Link]
  joints : Array[RobotJoint]
  notes : Array[Note]
  /// Where every occurrence is in the world, and the way to it, at its first place.
  worlds : Map[UInt64, Mat]
  paths : Map[UInt64, Array[UInt64]]
  occurrences : Map[UInt64, @joints.Part]
  /// The first occurrence of each component, and how many it has.
  first_of : Map[UInt64, UInt64]
  counts : Map[UInt64, Int32]
  /// The link of each occurrence in the tree and that link's frame in the world; 0 is the base.
  placed : Map[UInt64, (Int32, Mat)]
  joint_names : Map[UInt64, String]
  /// The joints' values now.
  values : Map[UInt64, Array[Double]]
}

///|
fn Tree::warn(self : Tree, text : String) -> Unit {
  self.notes.push(Text(text))
}

///|
fn Tree::world(self : Tree, occurrence : UInt64) -> Mat {
  self.worlds.get(occurrence).unwrap_or(Mat::identity())
}

///|
fn Tree::path(self : Tree, occurrence : UInt64) -> Array[UInt64] {
  self.paths.get(occurrence).unwrap_or([])
}

///|
/// What a link holds of `part` with the component's coordinates at `at` in it.
fn held(part : Part?, at : Mat) -> (Array[Collision], Inertial) {
  guard part is Some(part) else { return ([], token()) }
  let collision : Array[Collision] = part.collision.map(shape => {
    match shape {
      AsMesh(file, m) => AsMesh(file, at.times(m))
      AsBox(m, size) => AsBox(at.times(m), size)
      AsCylinder(m, radius, length) => AsCylinder(at.times(m), radius, length)
      AsSphere(m, radius) => AsSphere(at.times(m), radius)
    }
  })
  (collision, weigh_link(part.weights, part.said, at).unwrap_or(token()))
}

///|
/// A link for the placement `path` of `o` with the frame `frame`, the component's coordinates at
/// `at`, both in the world. It has the component's name when that is placed once.
fn Tree::link(
  self : Tree,
  o : @joints.Part,
  path : Array[UInt64],
  frame : Mat,
  at : Mat,
) -> Int32? {
  guard frame.inverse() is Some(back) else { return None }
  let mesh_at = back.times(at)
  let raw = match self.setting.names.get(o.component) {
    Some(name) if self.counts.get(o.component) == Some(1) => name
    _ => o.name
  }
  let part = self.parts.get(o.component)
  let (collision, inertial) = held(part, mesh_at)
  self.links.push({
    name: self.names.take(raw),
    path,
    mesh_at,
    visual: part.bind(p => p.visual),
    collision,
    color: part.bind(p => p.color),
    inertial: Some(inertial),
  })
  Some(self.links.length() - 1)
}

///|
/// An empty link: a frame, or what is between the steps of a joint.
fn Tree::bare(self : Tree, name : String, inertial : Inertial?) -> Int32 {
  self.links.push({
    name: self.names.take(name),
    path: [],
    mesh_at: Mat::identity(),
    visual: None,
    collision: [],
    color: None,
    inertial,
  })
  self.links.length() - 1
}

///|
/// The link `child` held on `parent` at `origin` of it by the joint `name`.
fn Tree::hold(
  self : Tree,
  name : String,
  parent : Int32,
  child : Int32,
  origin : Mat,
) -> Unit {
  self.joints.push({
    name,
    parent,
    child,
    origin,
    step: Fixed,
    axis: vec3_z,
    limit: None,
    source: None,
    now: 0.0,
    ball: false,
    dynamics: { effort: None, velocity: None, damping: None, friction: None, },
  })
}

///|
fn Tree::fixed(
  self : Tree,
  parent : Int32,
  child : Int32,
  origin : Mat,
) -> Unit {
  let name = self.names.take("\{self.links[child].name}_fixed")
  self.hold(name, parent, child, origin)
}

///|
/// The link of what an occurrence stands in, when that is in the tree: the base for the design,
/// or that of its parent's first place.
fn Tree::parent_of(self : Tree, o : @joints.Part) -> (Int32, Mat)? {
  if o.parent == 0 {
    Some((0, Mat::identity()))
  } else {
    self.first_of.get(o.parent).bind(id => self.placed.get(id))
  }
}

///|
/// Hold an occurrence where it is on its parent, or on the base.
fn Tree::fix(self : Tree, id : UInt64, to_base : Bool) -> Int32? {
  guard self.occurrences.get(id) is Some(o) else { return None }
  let parent = if to_base {
    Some((0, Mat::identity()))
  } else {
    self.parent_of(o)
  }
  guard parent is Some((parent, frame)) && frame.inverse() is Some(back) else {
    return None
  }
  let world = self.world(id)
  guard self.link(o, self.path(id), world, world) is Some(link) else {
    return None
  }
  self.fixed(parent, link, back.times(world))
  self.placed[id] = (link, world)
  Some(link)
}

///|
/// Put in the parts that joints reach from those in `queue`, breadth first.
fn Tree::spread(
  self : Tree,
  queue : Array[UInt64],
  usable : Array[Usable],
  on : Map[UInt64, Array[Int32]],
  taken : Set[Int32],
) -> Unit {
  let mut head = 0
  while head < queue.length() {
    let from = queue[head]
    head += 1
    for k in on.get(from).unwrap_or([]) {
      if taken.contains(k) {
        continue
      }
      taken.insert(k)
      let { joint: j, frame, } = usable[k]
      let on_b = j.a.occurrence == from
      let child = if on_b { j.b.occurrence } else { j.a.occurrence }
      if self.placed.contains(child) {
        if self.placed.get(j.a.occurrence) is Some((a, at)) &&
          self.placed.get(j.b.occurrence) is Some((b, _)) &&
          at.inverse() is Some(back) {
          let own = back.times(self.world(j.a.occurrence).times(frame))
          self.notes.push(Loop(j.name, j.kind, a, b, own))
        }
      } else if self.attach(j, frame, from, child, on_b) {
        queue.push(child)
      }
    }
  }
  queue.clear()
}

///|
/// Hang `child` on `from`, which is in the tree, by the joint `j`; `on_b`: it is the B side.
fn Tree::attach(
  self : Tree,
  j : @joints.Joint,
  frame : Mat,
  from : UInt64,
  child : UInt64,
  on_b : Bool,
) -> Bool {
  let steps = match steps_of(j.kind) {
    Some(steps) => steps
    None => {
      self.notes.push(Relation(j.name, j.kind))
      []
    }
  }
  let values = self.values.get(j.id).unwrap_or([])
  let motion = steps.fold(init=Mat::identity(), (m, s) => {
    m.times(s.step.motion(s.axis, values.get(s.value).unwrap_or(0.0)))
  })
  let at_a = self.world(j.a.occurrence).times(frame)
  let moved = at_a.times(motion)
  // The joint's frame on the parent's side, the child's, and the steps from the parent's side.
  let (joint_at, child_at, steps) = if on_b {
    (at_a, moved, steps)
  } else {
    (moved, at_a, steps.rev().map(s => { ..s, axis: -s.axis, }))
  }
  guard self.placed.get(from) is Some((parent, parent_at)) &&
    parent_at.inverse() is Some(back) &&
    self.occurrences.get(child) is Some(o) &&
    self.link(o, self.path(child), child_at, self.world(child)) is Some(link) else {
    return false
  }
  self.placed[child] = (link, child_at)
  self.chain(j, parent, link, back.times(joint_at), steps, values)
  true
}

///|
/// The joint `j` between two links: one joint of the robot for each step, with an empty link
/// between each and the next. The last has the joint's name.
fn Tree::chain(
  self : Tree,
  j : @joints.Joint,
  parent : Int32,
  child : Int32,
  origin : Mat,
  steps : Array[Motion],
  values : Array[Double],
) -> Unit {
  let name = self.joint_names.get(j.id).unwrap_or(j.name)
  if steps.is_empty() {
    self.hold(name, parent, child, origin)
    return
  }
  let mut from = parent
  for k, s in steps {
    let last = k == steps.length() - 1
    let to = if last {
      child
    } else {
      self.bare("\{j.name}_link\{k + 1}", Some(token()))
    }
    let limit = match j.limits.get(s.value) {
      Some(Some((lo, hi))) if @values.is_finite(lo) && @values.is_finite(hi) =>
        Some((Double::min(lo, hi), Double::max(lo, hi)))
      _ => {
        if s.step is Prismatic {
          self.notes.push(Unlimited(j.name))
        }
        None
      }
    }
    let (dynamics, bad) = dynamics_of(j, s.value)
    if bad {
      self.warn(
        "joint `\{j.name}`: dynamics that are not usable numbers are ignored",
      )
    }
    self.joints.push({
      name: if last {
        name
      } else {
        self.names.take("\{j.name}_dof\{k + 1}")
      },
      parent: from,
      child: to,
      origin: if k == 0 {
        origin
      } else {
        Mat::identity()
      },
      step: s.step,
      axis: s.axis,
      limit,
      source: Some((j.id, s.value)),
      now: values.get(s.value).unwrap_or(0.0),
      ball: j.kind is Ball,
      dynamics,
    })
    from = to
  }
}

///|
/// The other placements of what is inside a component placed several times, each held where it is
/// on its parent's link.
fn Tree::copies(
  self : Tree,
  places : Array[(Array[UInt64], @build.Placement)],
  jointed : Set[UInt64],
) -> Unit {
  let copies : Map[Array[UInt64], (Int32, Mat)] = Map([])
  for place in places {
    let (path, at) = place
    guard path is [.. above, id] &&
      self.occurrences.get(id) is Some(o) &&
      self.path(id) != path else {
      continue
    }
    let above = above.to_owned()
    let parent = match above.last() {
      None => Some((0, Mat::identity()))
      Some(p) if self.path(p) == above => self.placed.get(p)
      Some(_) => copies.get(above)
    }
    let at = mat_of(at)
    guard parent is Some((parent, frame)) &&
      frame.inverse() is Some(back) &&
      self.link(o, path, at, at) is Some(link) else {
      self.warn(
        "a further placement of `\{o.name}` has no usable place: left out",
      )
      continue
    }
    self.fixed(parent, link, back.times(at))
    copies[path] = (link, at)
    if jointed.contains(id) {
      self.notes.push(JointedCopy(self.links[link].name))
    }
  }
}

///|
/// Whether a link only holds others together that have a mass.
fn Tree::groups_mass(self : Tree, link : Int32, depth : Int32) -> Bool {
  depth < 64 &&
  self.joints.any(j => {
    j.parent == link &&
    j.step is Fixed &&
    (match self.links[j.child].inertial {
      Some(i) => i.mass > TOKEN_MASS
      None => self.groups_mass(j.child, depth + 1)
    })
  })
}

///|
/// Warn of weights a simulator takes that are unlikely to be meant.
fn Tree::doubt(self : Tree) -> Unit {
  for k, l in self.links {
    guard !l.path.is_empty() && l.inertial is Some(i) else { continue }
    if i.mass == TOKEN_MASS {
      if self.joints.any(j => j.child == k && !(j.step is Fixed)) &&
        !self.groups_mass(k, 0) {
        self.warn(
          "`\{l.name}` moves but has no mass: give it a closed body or a mass override",
        )
      }
    } else if !possible(i.inertia) {
      self.warn(
        "the inertia of `\{l.name}` is not physically possible: check its mass override",
      )
    }
  }
}

///|
/// An empty link for each origin that is a frame to export, held on its part's.
fn Tree::frames(self : Tree, assembly : @joints.Assembly) -> Unit raise Refused {
  let origins = assembly.origins() catch { e => raise Refused(e.message()) }
  for o in origins {
    if !o.export_frame {
      continue
    }
    let id = o.origin.occurrence
    let frame = Some(self.setting.origin_frame(o.origin)) catch { _ => None }
    guard frame is Some(frame) &&
      self.placed.get(id) is Some((parent, at)) &&
      at.inverse() is Some(back) else {
      self.warn("frame `\{o.name}` is skipped: its origin doesn't resolve")
      continue
    }
    let origin = back.times(self.world(id).times(frame))
    self.fixed(parent, self.bare(o.name, None), origin)
  }
}

///|
/// The design as a robot: the base with the design's own bodies and the grounded parts on it, a
/// link for every placement, and a joint for each step of the joints. `stem` begins the names of
/// the files; `chord` is how far the meshes may stand off curved faces (mm), for all bodies
/// alike; `look` gives a body's colour and opacity, from 0 to 1.
pub fn robot_of(
  model : @build.Model,
  stem : String,
  chord? : Double,
  look~ : (@build.Shown) -> (Double, Double, Double, Double)? = _ => None,
) -> Robot raise Refused {
  if chord is Some(c) && !(c >= 0.001 && c <= 1000.0) {
    raise Refused("`chord` must be 0.001 to 1000 mm")
  }
  let setting = model.joint_setting() catch { e => raise Refused(e.message()) }
  let assembly = setting.placed_joints(
    model.joints() catch {
      e => raise Refused(e.message())
    },
  )
  let places = model.standings()
  if places.length() > MOST_PLACEMENTS {
    raise Refused("the design has more than \{MOST_PLACEMENTS} placements")
  }
  let away = Set::from_iter(setting.inactive.iter())
  let in_order = setting.parts.filter(o => !away.contains(o.id))
  let occurrences : Map[UInt64, @joints.Part] = Map([])
  let first_of : Map[UInt64, UInt64] = Map([])
  let counts : Map[UInt64, Int32] = Map([])
  let paths : Map[UInt64, Array[UInt64]] = Map([])
  for o in in_order {
    occurrences[o.id] = o
    paths[o.id] = setting.path_of(o.id)
    if !first_of.contains(o.component) {
      first_of[o.component] = o.id
    }
    counts[o.component] = counts.get(o.component).unwrap_or(0) + 1
  }
  let names = Names::new()
  let base = names.take("base_link")
  let notes : Array[Note] = []
  let making : Making = {
    model,
    stem,
    spec: match chord {
      Some(c) => Tolerance(@mesh.MeshTolerance::chord(c))
      None => Export(Standard)
    },
    look,
    names,
    meshes: [],
    notes,
  }
  let parts = making.parts(first_of.keys().to_array())
  let own = parts.get(0)
  let tree : Tree = {
    setting,
    parts,
    names,
    links: [
      {
        name: base,
        path: [],
        mesh_at: Mat::identity(),
        visual: own.bind(p => p.visual),
        collision: own.map_or([], p => p.collision),
        color: own.bind(p => p.color),
        inertial: own.bind(p => together(p.weights, Mat::identity())),
      },
    ],
    joints: [],
    notes,
    worlds: setting.worlds(),
    paths,
    occurrences,
    first_of,
    counts,
    placed: Map([(0UL, (0, Mat::identity()))]),
    joint_names: Map([]),
    values: Map::from_iter(assembly.joint_values().iter()),
  }
  // The joints with both parts placed and both origins found; a rigid group holds its parts as
  // rigid joints would.
  let usable : Array[Usable] = []
  for j in [..assembly.joints, ..setting.rigid_group_joints(assembly)] {
    if j.suppressed {
      continue
    }
    if !j.a.inside.is_empty() || !j.b.inside.is_empty() {
      tree.warn(
        "joint `\{j.name}` is skipped: it is on a part inside a subassembly that is one link here",
      )
      continue
    }
    let frame = try {
      let a = setting.origin_frame(j.a)
      ignore(setting.origin_frame(j.b))
      Some(a.times(shift(vec3(j.offset_x, j.offset_y, 0.0))))
    } catch {
      _ => None
    }
    let (a, b) = (j.a.occurrence, j.b.occurrence)
    let there = (id : UInt64) => id == 0 || occurrences.contains(id)
    if frame is Some(frame) && there(a) && there(b) && a != b {
      usable.push({ joint: j, frame, })
    } else {
      tree.warn(
        "joint `\{j.name}` is skipped: its origins don't resolve or it joins an occurrence to itself",
      )
    }
  }
  let on : Map[UInt64, Array[Int32]] = Map([])
  for k, u in usable {
    // Before any link's, so that a joint keeps the name it has.
    tree.joint_names[u.joint.id] = names.take(u.joint.name)
    for id in [u.joint.a.occurrence, u.joint.b.occurrence] {
      match on.get(id) {
        Some(list) => list.push(k)
        None => on[id] = [k]
      }
    }
  }
  let jointed = Set::from_iter(on.keys())
  // What is grounded stays where it is, in the order of the ids, as the joints' solver goes.
  let queue = [0UL]
  let grounded = in_order.filter(o => o.grounded).map(o => o.id)
  grounded.sort()
  for id in grounded {
    if tree.fix(id, true) is Some(_) {
      queue.push(id)
    }
  }
  let taken : Set[Int32] = Set([])
  let left_out : Set[UInt64] = Set([])
  let open = (id : UInt64) => {
    !tree.placed.contains(id) && !left_out.contains(id)
  }
  let ready = (id : UInt64) => {
    occurrences.get(id) is Some(o) && tree.parent_of(o) is Some(_)
  }
  while true {
    tree.spread(queue, usable, on, taken)
    // Then parts that nothing holds: the A side of their first joint, as the solver holds them;
    // those no joint reaches, parents first; and what is left, on the base.
    let next = match
      usable
      .iter()
      .find_first(u => {
        open(u.joint.a.occurrence) &&
        open(u.joint.b.occurrence) &&
        ready(u.joint.a.occurrence)
      }) {
      Some(u) => Some((u.joint.a.occurrence, false))
      None =>
        match in_order.iter().find_first(o => open(o.id) && ready(o.id)) {
          Some(o) => Some((o.id, false))
          None =>
            in_order.iter().find_first(o => open(o.id)).map(o => (o.id, true))
        }
    }
    guard next is Some((id, to_base)) else { break }
    let o = occurrences[id]
    guard tree.fix(id, to_base) is Some(link) else {
      tree.warn("`\{o.name}` has a degenerate placement: left out")
      left_out.insert(id)
      continue
    }
    queue.push(id)
    let name = tree.links[link].name
    if jointed.contains(id) {
      tree.warn("`\{name}` is not grounded: fixed where it is")
    } else if to_base || o.parent == 0 {
      tree.warn("`\{name}` has no joint: fixed where it is")
    }
  }
  tree.copies(places, jointed)
  tree.frames(assembly)
  tree.doubt()
  {
    links: tree.links,
    joints: tree.joints,
    meshes: making.meshes,
    grounded: in_order.any(o => o.grounded),
    assembly,
    notes,
  }
}

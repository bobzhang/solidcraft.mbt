// The design's joints: what `joints/` asks of the model, and the origins that picks on its parts
// are kept as (`origin_on_part` and `settle` of `crates/engine/src/cmd/joints.rs`).

///|
/// Which way an origin's x points, as it is picked, in the coordinates of the world.
pub(all) enum PickedX {
  Towards(@values.Vec3)
  /// The face there.
  FaceAt(@values.Vec3)
}

///|
/// A pick on a part, in the coordinates of the world.
pub(all) enum PartPick {
  /// A face: a flat one's middle, or the round end of a round one nearer the point.
  OnFace(@values.Vec3, x~ : PickedX?)
  /// A round end, by a point on its wall or rim, or its centre. With `z`, the end facing that way.
  OnCircle(@values.Vec3, z~ : @values.Vec3?, x~ : PickedX?)
  /// An edge's middle, or its end nearest `corner`, on the flat face holding `on`.
  OnEdge(
    @values.Vec3,
    on~ : @values.Vec3?,
    corner~ : @values.Vec3?,
    z~ : @values.Vec3?,
  )
  /// Midway between two flat faces.
  Between(@values.Vec3, @values.Vec3)
  /// A point of a sketch: the sketch's id and the point's.
  OnSketchPoint(UInt64, String, x~ : PickedX?)
  /// A construction plane or axis, by the id of its feature: at the plane's own origin or the
  /// axis' own point, or at the point of it nearest `at`.
  OnConstruction(UInt64, at~ : @values.Vec3?, x~ : PickedX?)
}

///|
/// What the design has that joints can't be worked out with yet.
fn Model::no_joints_with(self : Model) -> String? {
  let document = self.run.document
  if self.copies_components() {
    if document.has_captures() {
      return Some(
        "joints in a design with a pattern of components and captured positions",
      )
    }
    if self.run.unplaced.iter().any(u => !self.run.held_back.contains(u.0)) {
      return Some(
        "joints in a design with a pattern of components that can't be placed",
      )
    }
  }
  None
}

///|
/// The design around its joints, at the marker. It is of the design as it is now: ask again after
/// a change.
pub fn Model::joint_setting(
  self : Model,
) -> @joints.Setting raise @joints.JointError {
  if self.no_joints_with() is Some(why) {
    raise NotCovered(why)
  }
  let mut scene : @limits.Scene? = None
  {
    ..self.seats().setting(),
    contact: (assembly, place) => {
      let scene = match scene {
        Some(scene) => scene
        None => {
          let made = self.limits_scene() catch { e => raise e.for_joint() }
          scene = Some(made)
          made
        }
      }
      scene.first_contact(scene.contact_sets(assembly), place)
    },
  }
}

///|
/// The parts of contact sets that go into each other where they are now, by name. None while contact
/// is off.
pub fn Model::contacts(
  self : Model,
) -> Array[(String, String)] raise @joints.JointError {
  let scene = self.limits_scene() catch { e => raise e.for_joint() }
  guard scene.assembly.rest.get("contact_enabled") is Some(True) else {
    return []
  }
  scene.contacts(scene.contact_sets(scene.assembly))
}

///|
fn Model::seats(self : Model) -> Seats {
  Seats::new(self.run, self.own_bodies().to_owned(), self.marker)
}

///|
fn Seats::setting(self : Seats) -> @joints.Setting raise @joints.JointError {
  let document = self.run.document
  let (trees, poses) = document.linked()
  let grounded : Set[UInt64] = Set([])
  for item in list_in(document.root, "occurrences") {
    if item is Object({ "grounded": True, "id": id, .. }) &&
      whole(Some(id)) is Some(id) {
      grounded.insert(id)
    }
  }
  let parts = document.occurrences.map(o => {
    guard @joints.Mat::from_columns(o.transform.columns) is Some(transform) else {
      raise @joints.JointError::Invalid("occurrence transform")
    }
    @joints.Part::{
      id: o.id,
      name: o.name,
      component: o.component,
      parent: o.parent,
      grounded: grounded.contains(o.id),
      transform,
    }
  })
  let unplaced = self.run.inactive_at(self.marker)
  let inactive = unplaced.to_array()
  inactive.sort()
  let names : Map[UInt64, String] = Map([])
  for item in list_in(document.root, "components") {
    if item is Object({ "id": id, "name": String(name), .. }) &&
      whole(Some(id)) is Some(id) {
      names[id] = name
    }
  }
  // The same place on every copy of a component, and wherever its parts are.
  let kept : Map[String, Result[@joints.Mat, @joints.JointError]] = Map([])
  let find = (setting : @joints.Setting, o : @joints.Origin) => {
    self.frame(setting, o) catch {
      e => raise e.for_joint()
    }
  }
  {
    parts,
    copies: self.run.copies_with_seeds(self.marker, without=unplaced),
    images: document.image_sources(unplaced),
    inactive,
    trees,
    poses,
    eval: (e, kind) => document.val(e, kind) catch { e => raise e.for_joint() },
    parameter: name => document.parameter(name),
    contact: (_, _) => raise NotCovered("contact here"),
    frame: (setting, o) => {
      if o.snap.is_datum() ||
        o.snap is BetweenFaces(snap=Some(Plane(..) | Axis(..)), ..) {
        return find(setting, o)
      }
      let component = setting.component_of(o.part())
      let key = "\{component} \{o.snap.to_json().stringify()}"
      let found = match kept.get(key) {
        Some(found) => found
        None => {
          let found = Ok(find(setting, o)) catch { e => Err(e) }
          kept[key] = found
          found
        }
      }
      found.unwrap_or_error()
    },
    radius: o => {
      guard o.snap is CircleCenter(pick~, face~, end~, ..) else {
        raise @joints.JointError::Invalid("pick a round face")
      }
      let component = match
        document.occurrences.iter().find_first(p => p.id == o.part()) {
        Some(p) => p.component
        None if o.part() == 0 => 0
        None => raise @joints.JointError::Unknown("occurrence \{o.part()}")
      }
      self.round_end(component, pick, face, end).radius catch {
        e => raise e.for_joint()
      }
    },
    names,
    sketch_owner: id => {
      ignore(self.cam_sketch(id)) catch {
        e => raise e.for_joint()
      }
      match document.feature(id) {
        Some(f) => f.component
        None => 0
      }
    },
    outline: (component, profile, frame) => {
      self.cam_outline(component, profile, frame) catch {
        e => raise e.for_joint()
      }
    },
    bounds: component => {
      let mut box = @geom.Aabb3::from_iter(Iter::empty())
      try {
        for b in self.bodies(component) {
          let own = exact_box(self.finder.table(b).brep)
          box = box.union({ min: own.lo, max: own.hi, })
        }
      } catch {
        e => raise e.for_joint()
      }
      box
    },
    size: component => {
      let mut size = 0.0
      for b in 0..<self.run.bodies.length() {
        if self.run.bodies[b].component == component {
          size = fmax(size, self.finder.table(b).span()) catch { _ => size }
        }
      }
      size
    },
    round_end: (component, centre) => {
      match
        (self.ends_at(component, centre, None) catch {
          e => raise e.for_joint()
        }) {
        [(face, end), ..] =>
          Some(CircleCenter(pick=centre, face=Some(face), end~, x=None))
        [] => None
      }
    },
  }
}

///|
/// Names the end a round origin takes, so that it keeps it (`pin_end`).
fn Seats::pinned(
  self : Seats,
  component : UInt64,
  snap : @joints.Snap,
) -> @joints.Snap raise Failure {
  guard snap is CircleCenter(pick~, face=Some(face), end=None, x~) else {
    return snap
  }
  let patch = self.named(component, pick, face).patch
  guard patch.wall() is Some(wall) else { return snap }
  let at = wall.end_near(pick, patch.table.size).0
  let end = patch.across_rim(wall, at).map(f => patch.table.faces[f].name)
  CircleCenter(pick~, face=Some(face), end~, x~)
}

///|
/// The origin a pick on an occurrence is kept as.
pub fn Model::joint_origin(
  self : Model,
  setting : @joints.Setting,
  occurrence : UInt64,
  pick : PartPick,
  either_way~ : Bool = false,
) -> @joints.Origin raise @joints.JointError {
  let component = setting.component_of(occurrence)
  guard setting.world(occurrence).inverse() is Some(inverse) else {
    raise Invalid("occurrence transform")
  }
  let seats = self.seats()
  seats.picked(setting, occurrence, component, inverse, pick, either_way) catch {
    e => raise e.for_joint()
  }
}

///|
fn Model::origin_on_copy(
  self : Model,
  setting : @joints.Setting,
  path : Array[UInt64],
  pick : PartPick,
  either_way~ : Bool = false,
) -> @joints.Origin raise @joints.JointError {
  setting.on_copy(path, (part, carry) => {
    self.joint_origin(setting, part, pick.carried(carry), either_way~)
  })
}

///|
fn PartPick::carried(self : PartPick, m : @joints.Mat) -> PartPick {
  let point = (p : @values.Vec3?) => p.map(p => m.point(p))
  let vector = (d : @values.Vec3?) => d.map(d => m.vector(d))
  let turned = (x : PickedX?) => {
    x.map(x => {
      match x {
        Towards(d) => PickedX::Towards(m.vector(d))
        FaceAt(p) => FaceAt(m.point(p))
      }
    })
  }
  match self {
    OnFace(p, x~) => OnFace(m.point(p), x=turned(x))
    OnCircle(p, z~, x~) => OnCircle(m.point(p), z=vector(z), x=turned(x))
    OnEdge(p, on~, corner~, z~) =>
      OnEdge(m.point(p), on=point(on), corner=point(corner), z=vector(z))
    Between(a, b) => Between(m.point(a), m.point(b))
    OnSketchPoint(sketch, name, x~) => OnSketchPoint(sketch, name, x=turned(x))
    OnConstruction(id, at~, x~) => OnConstruction(id, at=point(at), x=turned(x))
  }
}

///|
fn Seats::picked(
  self : Seats,
  setting : @joints.Setting,
  occurrence : UInt64,
  component : UInt64,
  inverse : @joints.Mat,
  pick : PartPick,
  either_way : Bool,
) -> @joints.Origin raise Failure {
  let settle = (snap : @joints.Snap) => {
    let snap = self.pinned(component, snap)
    setting.pick(occurrence, OnPart(snap)) catch {
      e => raise from_joint(e)
    }
  }
  let direction = (v : @values.Vec3, wrong : String) => {
    if !@values.is_finite(v.len()) || v.len() <= 1.0e-9 {
      raise Failure::Invalid(wrong)
    }
    inverse.vector(v)
  }
  let turned = (x : PickedX?) => {
    match x {
      None => None
      Some(Towards(d)) =>
        Some(
          @joints.XRef::Direction(
            direction(
              d, "`x` is a direction [x, y, z], a face's name, or {face: [x, y, z]}",
            ),
          ),
        )
      Some(FaceAt(p)) => {
        let p = inverse.point(p)
        guard self.face_at(component, p, false) is Some(q) else {
          raise Failure::Invalid("`x`: no named face there")
        }
        Some(Face(q.name(), pick=Some(p)))
      }
    }
  }
  match pick {
    OnFace(point, x~) => {
      let pick = inverse.point(point)
      let face = self.face_at(component, pick, false)
      let x = turned(x)
      let name = face.map(q => q.name())
      settle(
        if face is Some(q) &&
          q.surface() is Some(Round(_, _, _) | Pointed(_, _, _)) {
          CircleCenter(pick~, face=name, end=None, x~)
        } else {
          FaceCenter(pick~, face=name, x~)
        },
      )
    }
    OnCircle(point, z~, x~) => {
      let pick = inverse.point(point)
      let z = z.map(z => direction(z, "`z` is a direction [x, y, z]"))
      let x = turned(x)
      self.circle(
        setting, occurrence, component, pick, z, x, either_way, settle,
      )
    }
    OnEdge(point, on~, corner~, z~) => {
      let pick = inverse.point(point)
      let on = on.map(p => inverse.point(p))
      let corner = corner.map(p => inverse.point(p))
      guard z is Some(z) else {
        let snap = self.edge_snap(component, pick, on, corner)
        // Refused where its frame can't be found.
        let o = @joints.Origin::new(occurrence, snap)
        ignore(self.frame(setting, o))
        return o
      }
      let z = direction(z, "`z` is a direction [x, y, z]")
      let at = corner.unwrap_or(pick)
      let plain = @joints.Origin::new(
        occurrence,
        Point(point=at, z=Some(z), x=None),
      )
      let snap = self.edge_snap(component, pick, on, corner) catch {
        NotCovered(why) => raise NotCovered(why)
        _ => return plain
      }
      let o = @joints.Origin::new(
        occurrence,
        self.edge_axis(component, snap, z),
      )
      if self.shows(setting, o, at, z) {
        o
      } else {
        plain
      }
    }
    Between(a, b) => {
      let (la, lb) = (inverse.point(a), inverse.point(b))
      let a = self.wall_pick(component, la)
      let b = self.wall_pick(component, lb)
      let inner = match self.round_axis(component, a, b) {
        Some(snap) => Some(snap)
        None => self.prism_ends(component, a, b)
      }
      let o = @joints.Origin::new(occurrence, BetweenFaces(a~, b~, snap=inner))
      settle(o.snap)
    }
    OnSketchPoint(sketch, point, x~) =>
      settle(SketchPoint(sketch~, point~, x=turned(x)))
    OnConstruction(id, at~, x~) => {
      let by_id : Json = {
        "type": "construction",
        "feature": Json::number(id.to_double()),
      }
      let pick = at.map(p => inverse.point(p))
      let x = turned(x)
      guard self.made(id) is Some(made) else {
        raise Failure::Unknown("construction \{id}")
      }
      settle(
        match made.geometry {
          Flat(_) => @joints.Snap::Plane(plane=by_id, pick~, x~)
          Axis(_, _) => Axis(axis=by_id, pick~, x~)
          Spot(_) =>
            raise Failure::NotCovered("a joint on a construction point")
        },
      )
    }
  }
}

///|
/// Whether an origin is, now, at `at` with z along `z` (`same_frame`).
fn Seats::shows(
  self : Seats,
  setting : @joints.Setting,
  o : @joints.Origin,
  at : @values.Vec3,
  z : @values.Vec3,
) -> Bool raise Failure {
  let m = setting.origin_frame(o) catch {
    NotCovered(why) => raise NotCovered(why)
    _ => return false
  }
  ignore(self)
  (m.axis(3) - at).len() <= 1.0e-6 * fmax(at.len(), 100.0) &&
  z.normalized() is Some(z) &&
  m.axis(2).dot(z) > 1.0 - 1.0e-9
}

///|
/// A pick of a round end: by its centre, its rim or its wall.
fn Seats::circle(
  self : Seats,
  setting : @joints.Setting,
  occurrence : UInt64,
  component : UInt64,
  pick : @values.Vec3,
  z : @values.Vec3?,
  x : @joints.XRef?,
  either_way : Bool,
  settle : (@joints.Snap) -> @joints.Origin raise Failure,
) -> @joints.Origin raise Failure {
  let face = self.face_at(component, pick, true)
  let round = face is Some(q) &&
    q.surface() is Some(Round(_, _, _) | Pointed(_, _, _))
  let ends = (at : @values.Vec3, axis : @values.Vec3?) => {
    self
    .ends_at(component, at, axis)
    .map(end => {
      @joints.Snap::CircleCenter(pick=at, face=Some(end.0), end=end.1, x~)
    })
  }
  let own = match (if round { [] } else { ends(pick, z) }) {
    [first, ..] => first
    [] => CircleCenter(pick~, face=face.map(q => q.name()), end=None, x~)
  }
  let settled = (snap : @joints.Snap) => {
    Some(settle(snap)) catch {
      NotCovered(why) => raise Failure::NotCovered(why)
      _ => None
    }
  }
  guard z is Some(z) else {
    let why = try {
      return settle(own)
    } catch {
      NotCovered(why) => raise NotCovered(why)
      e => e
    }
    for snap in ends(pick, None) {
      if settled(snap) is Some(o) {
        return o
      }
    }
    if either_way {
      self.no_rim_alone(component, pick)
    }
    // `circle_centre` looks for an unnamed one there; every face has a name here.
    raise why
  }
  // A pick on the rim or the wall stands for the centre of that end.
  let mut at = pick
  if round &&
    own is CircleCenter(face~, end~, ..) &&
    self.ends_at(component, pick, Some(z)).is_empty() {
    at = self.round_end(component, pick, face, end).centre catch {
        NotCovered(why) => raise NotCovered(why)
        _ => pick
      }
  }
  let point = @joints.Origin::new(
    occurrence,
    Point(point=at, z=Some(z), x=None),
  )
  // The turn the point gives, kept.
  let turn = match (setting.origin_frame(point) catch { _ => return point }) {
    m => @joints.XRef::Direction(m.axis(0))
  }
  let tries = [own]
  for snap in ends(at, Some(z)) {
    if snap is CircleCenter(pick~, face~, end~, ..) {
      // The original takes these with the point's turn, whatever `x` was given.
      tries.push(CircleCenter(pick~, face~, end~, x=None))
    }
  }
  let found = []
  for snap in tries {
    let snap = match snap {
      CircleCenter(pick~, face~, end~, x=None) =>
        @joints.Snap::CircleCenter(pick~, face~, end~, x=Some(turn))
      snap => snap
    }
    if settled(snap) is Some(o) {
      if self.shows(setting, o, at, z) {
        return o
      }
      found.push(o)
    }
  }
  if either_way {
    for o in found {
      if self.shows(setting, o, at, -z) {
        return o
      }
    }
    self.no_rim_alone(component, at)
  }
  point
}

///|
/// Refuses a centre where a rim runs round that no round wall is found at: the original takes
/// the axis of the edge itself (`round_edge_axis_at`).
fn Seats::no_rim_alone(
  self : Seats,
  component : UInt64,
  centre : @values.Vec3,
) -> Unit raise Failure {
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    for i in 0..<table.brep.edges.length() {
      if table.circle(i) is Some((at, _)) &&
        (at - centre).len() <= fmax(table.size * 1.0e-3, 1.0e-3) {
        raise NotCovered("a constraint on a rim without a round wall")
      }
    }
  }
}

///|
/// The face of a part a between-faces origin is picked on (`between_face_pick`).
fn Seats::wall_pick(
  self : Seats,
  component : UInt64,
  p : @values.Vec3,
) -> @joints.FacePick raise Failure {
  let mut best : (Double, Patch)? = None
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    let far = face_distances(table.brep, p)
    for q in self.patches(b) {
      let d = q.distance(far)
      if d <= on_reach(table.size) && !(best is Some((other, _)) && other <= d) {
        best = Some((d, q))
      }
    }
  }
  guard best is Some((_, q)) && q.name() != "" else {
    let at = [p.x, p.y, p.z].map(v => thousandths(v)).join(", ")
    raise Invalid(
      "no face of this part at [\{at}]; center takes two faces of one part",
    )
  }
  { pick: p, face: q.name(), }
}

///|
/// The axis two flat ends of one round part share, as the end of its widest wall
/// (`between_round_axis`).
fn Seats::round_axis(
  self : Seats,
  component : UInt64,
  a : @joints.FacePick,
  b : @joints.FacePick,
) -> @joints.Snap? raise Failure {
  let (a, b) = walls_in_order(a, b)
  let (fa, fb) = (self.wall(component, a), self.wall(component, b))
  guard fa.body == fb.body &&
    !fa.same(fb) &&
    fa.plane() is Some((_, na)) &&
    fb.plane() is Some((_, nb)) else {
    return None
  }
  let table = fa.table
  let mut widest : (Double, Int32)? = None
  let walls = []
  for wall in [fa, fb] {
    for pair in wall.beside() {
      let (at, axis, radius) = match
        analytic_of(table.brep.faces[pair.0].surface) {
        Some(Round(at, axis, radius)) => (at, axis, radius)
        Some(Pointed(at, axis, _)) => (at, axis, 0.0)
        _ => return None
      }
      if wall.same(fa) && !(widest is Some((other, _)) && radius <= other) {
        widest = Some((radius, pair.0))
      }
      walls.push((at, axis))
    }
  }
  guard widest is Some((_, f)) && walls is [(at, axis), ..] else { return None }
  // All about one axis: the round faces on it, the flat ones square to it.
  let near = fmax(table.size * 1.0e-6, 1.0e-6)
  for wall in walls {
    let d = wall.0 - at
    if wall.1.cross(axis).len() * table.size > near ||
      (d - axis.scale(d.dot(axis))).len() > near {
      return None
    }
  }
  if na.cross(axis).len() * table.size > near ||
    nb.cross(axis).len() * table.size > near {
    return None
  }
  Some(
    CircleCenter(
      pick=a.pick,
      face=Some(table.faces[f].name),
      end=Some(a.face),
      x=None,
    ),
  )
}

///|
/// The middle of the first of two flat ends of one extruded profile (`between_prism_ends`).
fn Seats::prism_ends(
  self : Seats,
  component : UInt64,
  a : @joints.FacePick,
  b : @joints.FacePick,
) -> @joints.Snap? raise Failure {
  let (a, b) = walls_in_order(a, b)
  let (fa, fb) = (self.wall(component, a), self.wall(component, b))
  if fa.body != fb.body || fa.same(fb) {
    return None
  }
  let table = fa.table
  let sides = (q : Patch) => {
    guard table.brep.faces[q.faces[0]].loops is [_] else { return None }
    let out = []
    for pair in q.beside() {
      let i = self.patch(q.body, pair.0).faces[0]
      if !out.contains(i) {
        out.push(i)
      }
    }
    out.sort()
    Some(out)
  }
  guard sides(fa) is Some(sa) &&
    sides(fb) is Some(sb) &&
    !sa.is_empty() &&
    sa == sb &&
    !sa.contains(fa.faces[0]) &&
    !sa.contains(fb.faces[0]) &&
    fa.plane() is Some((pa, na)) &&
    fb.plane() is Some((pb, nb)) else {
    return None
  }
  // Facing apart with material between them, and square to one line within half a degree.
  if na.dot(nb) >= 0.0 ||
    na.cross(nb).len() > @det.sin(@values.TAU / 720.0) ||
    (pb - pa).dot(na) >= 0.0 {
    return None
  }
  Some(FaceCenter(pick=a.pick, face=Some(a.face), x=None))
}

///|
/// A side of a joint as it is picked: on a part's geometry, or at a frame, a point, a plane or an
/// axis.
pub(all) enum JointPick {
  Geometry(UInt64, PartPick)
  /// On the part that a path of occurrences places, from the root down.
  OnCopy(Array[UInt64], PartPick)
  Elsewhere(UInt64, @joints.Pick)
}

///|
/// The origin a pick is kept as: what a new joint is given as a side.
pub fn Model::joint_side(
  self : Model,
  pick : JointPick,
) -> @joints.Origin raise @joints.JointError {
  let setting = self.joint_setting()
  match pick {
    Geometry(occurrence, pick) => self.joint_origin(setting, occurrence, pick)
    OnCopy(path, pick) => self.origin_on_copy(setting, path, pick)
    Elsewhere(occurrence, pick) => setting.pick(occurrence, pick)
  }
}

///|
/// The design's joints.
pub fn Model::joints(self : Model) -> @joints.Assembly raise @joints.JointError {
  @joints.Assembly::read(self.run.document.root.get("assembly"))
}

///|
/// The first id the design doesn't use.
fn Document::next_id(self : Document) -> UInt64 {
  let mut next = whole(self.root.get("next_id")).unwrap_or(1)
  let past = (id : UInt64?) => if id is Some(id) && id >= next { next = id + 1 }
  for f in self.features {
    past(Some(f.id))
  }
  let assembly = object_in(self.root.get("assembly"))
  for
    list in [
      list_in(self.root, "components"),
      list_in(self.root, "occurrences"),
      list_in(assembly, "joints"),
      list_in(assembly, "rigid_groups"),
    ] {
    for item in list {
      if item is Object(o) {
        past(whole(o.get("id")))
      }
    }
  }
  next
}

///|
/// Makes a change of joints and writes it into the design, or leaves the design as it was. `act`
/// gives what it did, the parts it placed, whether they need no other solve, and what it deleted.
/// Without `shifts`, as for a drive, captured positions stay as they are; otherwise where the parts
/// stood before them moves along, so that they end where the joints put them.
pub fn[T] Model::change_joints(
  self : Model,
  shifts~ : Bool = true,
  act : (@joints.Setting, @joints.Assembly, UInt64) -> (
    T,
    @joints.Placed,
    Bool,
    Array[UInt64],
  ) raise @joints.JointError,
) -> T raise @joints.JointError {
  self.or_restored(() => self.changed_joints(shifts, act))
}

///|
/// What `act` gives, or the design as it was before when it fails.
fn[T] Model::or_restored(
  self : Model,
  act : () -> T raise @joints.JointError,
) -> T raise @joints.JointError {
  let words = (e : @design.DesignError) => {
    @joints.JointError::Invalid(e.to_string())
  }
  let kept = self.design.copy() catch { e => raise words(e) }
  let (run, results) = (self.run, self.results)
  let done : Result[T, @joints.JointError] = Ok(act()) catch { e => Err(e) }
  match done {
    Ok(out) => out
    Err(e) => {
      self.design.restore(kept) catch {
        e => raise words(e)
      }
      self.run = run
      self.results = results
      raise e
    }
  }
}

///|
/// The change itself; the design may be left halfway when it fails.
fn[T] Model::changed_joints(
  self : Model,
  shifts : Bool,
  act : (@joints.Setting, @joints.Assembly, UInt64) -> (
    T,
    @joints.Placed,
    Bool,
    Array[UInt64],
  ) raise @joints.JointError,
) -> T raise @joints.JointError {
  let words = (e : @design.DesignError) => {
    @joints.JointError::Invalid(e.to_string())
  }
  // First, so that the ids are those the parts were picked by.
  self.design.write_missing_occurrences() catch {
    e => raise words(e)
  }
  let held = self.run.document.has_captures()
  if held {
    self.captures_apply()
  }
  let before = self.run.document.occurrences.copy()
  let setting = self.joint_setting()
  let old = self.joints()
  let (out, placed, settled, deleted) = act(
    setting,
    old,
    self.run.document.next_id(),
  )
  let moved : Map[UInt64, @joints.Mat] = Map([])
  for t in placed.written.transforms {
    moved[t.0] = t.1
  }
  let bases = if held && shifts { moved_bases(before, moved) } else { [] }
  let mut assembly = placed.written.assembly
  let copies = self.copies_components()
  // SolidCraft solves once more when the design has changed.
  if !settled && !copies {
    let again = setting.moved(placed.written).resolve(assembly, count=false)
    for t in again.written.transforms {
      moved[t.0] = t.1
    }
    assembly = again.written.assembly
  }
  // One joint fewer of several that keep the places from being known: the parts stay for now.
  let on = (a : @joints.Assembly) => {
    Set::from_iter(a.joints.iter().filter(j => !j.suppressed).map(j => j.id))
  }
  let stays = held &&
    self.run.wanders is Some(_) &&
    on(assembly).length() < on(old).length() &&
    on(assembly).is_subset(on(old)) &&
    self.run.document.wanderer(
      setting,
      assembly,
      setting.solve(assembly, count=false).fixed,
    )
    is Some(_)
  if stays {
    moved.clear()
  }
  self.design.write_joints(
    assembly.to_json(),
    moved.to_array().map(t => (t.0, t.1.columns())),
    deleted~,
    captured=held,
    bases=if stays { [] } else { bases },
  ) catch {
    e => raise words(e)
  }
  self.update() catch {
    e => raise words(e)
  }
  if held && !stays {
    self.stands_as_written(before, moved)
  }
  if !shifts {
    for i, j in old.joints {
      if !self.undriven.contains(j.id) &&
        assembly.joints.get(i) is Some(now) &&
        now.id == j.id &&
        now.values != j.values {
        self.undriven[j.id] = (j.values, j.exprs.values)
      }
    }
  }
  let mut jointed : Set[UInt64] = Set([])
  if !self.joints().joints.is_empty() {
    if copies {
      jointed = Set::from_iter(
        self.solve_with_copies().solution.jointed_copies.iter(),
      )
    }
    self.follow_mirrors(Some(jointed)) catch {
      e => raise words(e)
    }
  }
  out
}

///|
/// Refuses a change of joints where a position is captured past the marker, or where the parts
/// can't be placed by those captured.
fn Model::captures_apply(self : Model) -> Unit raise @joints.JointError {
  let document = self.run.document
  let past = document.features[Int32::min(
    self.marker,
    document.features.length(),
  ):].any(f => f.kind == "capture_position")
  if past {
    raise @joints.NotCovered(
      "a change of joints where a position is captured later in the timeline",
    )
  }
  // A change may end what keeps the places from being known; it is refused after if it doesn't.
  if !self.parts_known() && self.run.wanders is None {
    raise @joints.NotCovered(
      "a change of joints in a design whose captured positions can't be worked out",
    )
  }
}

///|
/// Where the parts that move stood before the captured moves, so that these put them where the
/// joints do (`adjust_base_for_direct_move`).
fn moved_bases(
  before : Array[Occurrence],
  moved : Map[UInt64, @joints.Mat],
) -> Array[(UInt64, Array[Array[Double]])] {
  before.filter_map(o => {
    guard o.base is Some(base) && moved.get(o.id) is Some(to) else {
      return None
    }
    let next : Placement = { columns: to.columns(), }
    let shifted = match o.transform.inverse() {
      Some(back) => base.times(back.times(next))
      None => next
    }
    Some((o.id, (if shifted.is_placement() { shifted } else { next }).columns))
  })
}

///|
/// Refuses the change just written when a part is elsewhere than the joints put it, or would be when
/// the design is opened again with no joint to say so.
fn Model::stands_as_written(
  self : Model,
  before : Array[Occurrence],
  moved : Map[UInt64, @joints.Mat],
) -> Unit raise @joints.JointError {
  if self.wanderer() is Some(name) {
    raise @joints.NotCovered(
      "joints between \{name} and a part inside it whose position is captured, with which SolidCraft moves \{name} again each time the design is opened: delete or suppress one of these joints first",
    )
  }
  self.captures_apply()
  let refused = (name : String) => {
    @joints.JointError::NotCovered(
      "a change of joints after which the captured positions put \{name} elsewhere: capture its position first",
    )
  }
  let now = self.run.document.occurrences
  for o in before {
    let to : Placement = match moved.get(o.id) {
      Some(to) => { columns: to.columns(), }
      None => o.transform
    }
    guard now.iter().find_first(n => n.id == o.id) is Some(n) &&
      !to.moved_to(n.transform) else {
      raise refused(o.name)
    }
  }
  guard self.reopened() is Some(at) else { return }
  let away = now.filter(o => {
    at.get(o.id) is Some(at) && o.transform.moved_to(at)
  })
  if away.is_empty() {
    return
  }
  // The parts that hang on such a joint, with those joined to them.
  let loose = self.uncaptured_joints()
  let joints = self.joints().joints.filter(j => !j.suppressed)
  let told = Set([])
  for j in joints {
    if loose.contains(j.id) {
      told.insert(j.a.occurrence)
      told.insert(j.b.occurrence)
    }
  }
  let mut count = 0
  while told.length() > count {
    count = told.length()
    for j in joints {
      if told.contains(j.a.occurrence) || told.contains(j.b.occurrence) {
        told.insert(j.a.occurrence)
        told.insert(j.b.occurrence)
      }
    }
  }
  for o in away {
    if !told.contains(o.id) {
      raise refused(o.name)
    }
  }
}

///|
fn Document::parameter(
  self : Document,
  name : String,
) -> @expr.Value raise @expr.ExprError {
  guard self.values.get(name) is Some(value) else {
    raise ExprError("unknown parameter `\{name}`")
  }
  value
}

///|
/// What the names in expressions stand for in `design`.
pub fn parameters_of(
  design : @design.Design,
) -> ((String) -> @expr.Value raise @expr.ExprError) raise @design.DesignError {
  let document = Document::read(design)
  name => document.parameter(name)
}

///|
/// Makes a joint and moves the parts it joins (`joint.create`).
pub fn Model::create_joint(
  self : Model,
  joint : @joints.NewJoint,
) -> @joints.Edited raise @joints.JointError {
  self.change_joints((setting, assembly, id) => {
    let made = setting.create(assembly, id, joint)
    (made, made.placed, false, [])
  })
}

///|
/// Makes a joint that leaves both parts where they are (`joint.as_built`).
pub fn Model::create_joint_as_built(
  self : Model,
  kind : @joints.Kind,
  a : UInt64,
  b : UInt64,
  at? : @joints.Origin,
  name? : String,
  limits~ : Array[(String, String)?] = [],
) -> @joints.Edited raise @joints.JointError {
  self.change_joints((setting, assembly, id) => {
    let made = setting.as_built(assembly, id, kind, a, b, at?, name?, limits~)
    (made, made.placed, false, [])
  })
}

///|
/// Changes a joint (`joint.edit`).
pub fn Model::edit_joint(
  self : Model,
  id : UInt64,
  change : @joints.Change,
) -> @joints.Edited raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let made = setting.edit(assembly, id, change)
    (made, made.placed, false, [])
  })
}

///|
/// Moves the parts along a joint, as far as its limits and the other joints let it
/// (`joint.drive`).
pub fn Model::drive_joint(
  self : Model,
  id : UInt64,
  to : @joints.Drive,
) -> @joints.Moved raise @joints.JointError {
  self.change_joints(shifts=false, (setting, assembly, _) => {
    let run = setting.drive_to(assembly, id, to)
    (run, run.placed, true, [])
  })
}

///|
/// Sets or, with `None`, takes away the limits of one value of a joint (`joint.limits`).
pub fn Model::limit_joint(
  self : Model,
  id : UInt64,
  index : Int32,
  limits : (String, String)?,
) -> @joints.Edited raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let made = setting.set_limits(assembly, id, index, limits)
    (made, made.placed, false, [])
  })
}

///|
/// Deletes joints with what couples them (`joint.delete`). The parts stay where they are.
pub fn Model::delete_joints(
  self : Model,
  ids : Array[UInt64],
) -> @joints.Placed raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let placed = setting.delete(assembly, ids)
    (placed, placed, false, ids)
  })
}

///|
/// Holds parts together as they stand (`joint.rigid_group`).
pub fn Model::group_rigidly(
  self : Model,
  occurrences : Array[UInt64],
) -> @joints.Grouped raise @joints.JointError {
  self.change_joints((setting, assembly, id) => {
    let made = setting.rigid_group(assembly, id, occurrences)
    (made, made.placed, made.settled, [])
  })
}

///|
/// The origin a pick is kept as for a constraint: a round end keeps its wall though `z` points
/// the other way.
pub fn Model::constraint_side(
  self : Model,
  pick : JointPick,
) -> @joints.Origin raise @joints.JointError {
  match pick {
    Geometry(occurrence, pick) =>
      self.joint_origin(self.joint_setting(), occurrence, pick, either_way=true)
    OnCopy(path, pick) =>
      self.origin_on_copy(self.joint_setting(), path, pick, either_way=true)
    Elsewhere(_, _) => self.joint_side(pick)
  }
}

///|
/// Makes an assembly constraint (`assembly.constraint.create`).
pub fn Model::constrain(
  self : Model,
  constraint : @joints.NewConstraint,
) -> @joints.Edited raise @joints.JointError {
  self.change_joints((setting, assembly, id) => {
    let made = setting.constrain(assembly, id, constraint)
    (made, made.placed, false, [])
  })
}

///|
/// Changes an assembly constraint (`assembly.constraint.edit`).
pub fn Model::edit_constraint(
  self : Model,
  id : UInt64,
  change : @joints.ConstraintChange,
) -> @joints.Edited raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let made = setting.edit_constraint(assembly, id, change)
    (made, made.placed, false, [])
  })
}

///|
/// The size of the round face at a point on it, for a coupling, which then follows the face.
pub fn Model::round_size(
  self : Model,
  occurrence : UInt64,
  point : @values.Vec3,
) -> @joints.Size raise @joints.JointError {
  let side = self.joint_side(
    Geometry(occurrence, OnCircle(point, z=None, x=None)),
  )
  if side.snap is CircleCenter(..) {
    Circle(side)
  } else {
    raise Invalid("give a point on the round face, not its centre")
  }
}

///|
/// Makes one value of a joint follow one of another, or puts that in place of motion link
/// `replace` (`joint.motion_link`): `ratio` times it plus `offset`, in degrees and mm.
pub fn Model::link_joints(
  self : Model,
  a : (UInt64, Int32),
  b : (UInt64, Int32),
  ratio : Double,
  offset? : String,
  replace? : Int32,
) -> @joints.Linked raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let made = setting.link(assembly, a, b, ratio, offset?, replace?)
    (made, made.placed, false, [])
  })
}

///|
/// Couples two joints as gears, a rack and its pinion, or a screw (`joint.gear`,
/// `joint.rack_pinion`, `joint.screw`). For a screw of one joint `b` is `a`.
pub fn Model::couple_joints(
  self : Model,
  a : UInt64,
  b : UInt64,
  coupling : @joints.NewCoupling,
  reverse~ : Bool = false,
  replace? : Int32,
) -> @joints.Linked raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let made = setting.couple(assembly, a, b, coupling, reverse~, replace?)
    (made, made.placed, false, [])
  })
}

///|
/// Takes motion link `index` away (`joint.delete` with `link`).
pub fn Model::delete_link(
  self : Model,
  index : Int32,
) -> @joints.Placed raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let placed = setting.resolve(setting.without_link(assembly, index))
    (placed, placed, true, [])
  })
}

///|
/// Solves the joints again, as SolidCraft does after every change of the design but not when it
/// opens one. A design without joints is left as it is.
pub fn Model::solve_joints(
  self : Model,
) -> @joints.Placed? raise @joints.JointError {
  if !self.has_joints() {
    return None
  }
  let solved : Result[@joints.Placed?, @joints.JointError] = Ok(
    self.solved_joints(),
  ) catch {
    e => Err(e)
  }
  let jointed : Set[UInt64]? = match solved {
    Ok(Some(placed)) =>
      Some(Set::from_iter(placed.solution.jointed_copies.iter()))
    _ => None
  }
  self.follow_mirrors(jointed) catch {
    e => raise Invalid(e.to_string())
  }
  solved.unwrap_or_error()
}

///|
fn Model::has_joints(self : Model) -> Bool {
  !list_in(object_in(self.run.document.root.get("assembly")), "joints").is_empty()
}

///|
fn Model::solved_joints(
  self : Model,
) -> @joints.Placed? raise @joints.JointError {
  // Captured positions have them solved on the way (`stand`).
  if self.run.document.has_captures() && !self.run.astray {
    return None
  }
  if self.copies_components() {
    return Some(self.or_restored(() => self.solve_with_copies(rounds=2)))
  }
  Some(
    self.change_joints((setting, assembly, _) => {
      let placed = setting.resolve(assembly)
      (placed, placed, true, [])
    }),
  )
}

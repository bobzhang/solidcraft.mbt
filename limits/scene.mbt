// The bodies of a design where its joints put them, and what they do to each other
// (`ContactGeometry` of `crates/engine/src/cmd/contact_sweep.rs`).

///|
/// A body of a component, as the search needs it.
pub(all) struct Solid {
  name : String
  component : UInt64
  /// Where the body stands in its component.
  offset : @joints.Mat
  /// Its mesh, to a chord of a thousandth of its size.
  points : Array[@values.Vec3]
  triangles : Array[(Int32, Int32, Int32)]
  /// How far the mesh may be off its faces: 0 when they are all flat.
  chord : Double
  size : Double
  tolerance : Double
  /// Its box, as tight as it is.
  box : @geom.Aabb3
  /// The axis it is a whole solid of revolution about: a point of it, and its direction.
  axis : (@values.Vec3, @values.Vec3)?
}

///|
/// A design to search.
pub(all) struct Scene {
  setting : @joints.Setting
  assembly : @joints.Assembly
  solids : Array[Solid]
  /// The volume two solids (by index) share, each placed by its frame.
  shared : (Int32, @joints.Mat, Int32, @joints.Mat) -> Double raise @joints.JointError
  /// How far two solids that aren't in each other are apart, and how far off that may be: 0 where it
  /// is exact.
  apart : (Int32, @joints.Mat, Int32, @joints.Mat) -> (Double, Double) raise @joints.JointError
  /// How deep two solids are in each other, to an eighth of the length given first, where that is
  /// more than the second; else that. And whether they are surely no deeper.
  deep : (Int32, @joints.Mat, Int32, @joints.Mat, Double, Double) -> (
    Double,
    Bool,
  ) raise @joints.JointError
  /// A solid's outlines as a flat part, none for another.
  outlines : (Int32) -> Array[@flats.Outline]
  /// What a solid is called where a path of occurrences places it.
  called : (Int32, Array[UInt64]) -> String
}

///|
/// What is checked against what: an occurrence with all under it, or a body of the root.
#derive(Eq, Compare, Hash)
priv enum Key {
  Occurrence(UInt64)
  RootBody(String)
}

///|
priv struct Member {
  key : Key
  name : String
}

///|
priv struct Pair {
  a : Int32
  b : Int32
  ma : Member
  mb : Member
}

///|
fn Pair::key(self : Pair) -> (Key, Key) {
  let (a, b) = (self.ma.key, self.mb.key)
  if a <= b {
    (a, b)
  } else {
    (b, a)
  }
}

///|
/// A solid through one path of occurrences.
priv struct Placed {
  solid : Int32
  path : Array[UInt64]
  mut kept : (@joints.Mat, PlacedMesh)?
}

///|
priv struct Geometry {
  scene : Scene
  bodies : Array[Placed]
  pairs : Array[Pair]
  /// The farthest a part may go between two samples: a quarter of the thinnest body.
  step : Double
  work : Work
}

///|
/// The design with its joints' values at one moment.
priv struct Pose {
  setting : @joints.Setting
  assembly : @joints.Assembly
}

///|
const MOST_PLACEMENTS = 4096

///|
const MOST_BODIES = 256

///|
const MOST_TRIANGLES = 50000

///|
/// Vertices, and four for each triangle.
const MOST_MESH = 200000

///|
fn too_much(why : String) -> @joints.JointError {
  Invalid(why)
}

///|
/// The bodies under `among`, paired where they are under different ones; with `against`, only one
/// of `among` with one of `against`. 0 stands for the root's own bodies.
fn Geometry::of(
  scene : Scene,
  among : Array[UInt64],
  against : Array[UInt64]?,
  advice : String,
) -> Geometry raise @joints.JointError {
  let members = Set::from_iter([..among, ..against.unwrap_or([])].iter())
  let parts = scene.setting.parts.filter(p => {
    !scene.setting.inactive.contains(p.id)
  })
  // The components on the way down to the members.
  let toward : Set[UInt64] = Set([])
  let up = parts.filter(p => members.contains(p.id)).map(p => p.parent)
  while up.pop() is Some(c) {
    if !toward.contains(c) {
      toward.insert(c)
      for p in parts {
        if p.component == c {
          up.push(p.parent)
        }
      }
    }
  }
  let bodies : Array[Placed] = []
  let stack : Array[(UInt64, Array[UInt64])] = [(0, [])]
  let mut placements = 0
  while stack.pop() is Some((component, path)) {
    placements += 1
    if placements > MOST_PLACEMENTS || path.length() > 64 {
      raise too_much(
        "assembly exceeds contact sweep placement budget (\{advice})",
      )
    }
    let kept = path.any(id => members.contains(id))
    for p in parts {
      if p.parent == component &&
        (kept || members.contains(p.id) || toward.contains(p.component)) {
        stack.push((p.component, [..path, p.id]))
      }
    }
    if kept || (component == 0 && path.is_empty() && members.contains(0)) {
      for i, solid in scene.solids {
        if solid.component == component {
          bodies.push({ solid: i, path, kept: None, })
        }
      }
    }
  }
  if bodies.length() > MOST_BODIES {
    raise too_much(
      "too many bodies for a contact sweep: \{bodies.length()}, at most \{MOST_BODIES} (\{advice})",
    )
  }
  let mut step = @double.infinity
  let seen : Set[Int32] = Set([])
  for b in bodies {
    if !seen.contains(b.solid) {
      seen.insert(b.solid)
      step = fmin(step, scene.solids[b.solid].thickness() * 0.25)
    }
  }
  let name = (id : UInt64) => {
    match parts.iter().find_first(p => p.id == id) {
      Some(p) => p.name
      None => ""
    }
  }
  let tagged = bodies.map(b => {
    match b.path.rev_iter().find_first(id => members.contains(id)) {
      Some(id) => { key: Occurrence(id), name: name(id), }
      None => {
        let name = scene.solids[b.solid].name
        Member::{ key: RootBody(name), name, }
      }
    }
  })
  let in_list = (m : Member, list : Array[UInt64]) => {
    match m.key {
      Occurrence(id) => list.contains(id)
      RootBody(_) => list.contains(0)
    }
  }
  let pairs : Array[Pair] = []
  for a in 0..<bodies.length() {
    for b in (a + 1)..<bodies.length() {
      let (ma, mb) = (tagged[a], tagged[b])
      let wanted = match against {
        None => true
        Some(other) =>
          (in_list(ma, among) && in_list(mb, other)) ||
          (in_list(mb, among) && in_list(ma, other))
      }
      if ma.key != mb.key && wanted {
        pairs.push({ a, b, ma, mb, })
      }
    }
  }
  { scene, bodies, pairs, step, work: { spent: 0.0, }, }
}

///|
/// Whether a side of a declared pair (`{"body": name}` or `{"occurrence": id}`) means the body
/// called `name` that `path` places.
fn side_means(side : Json?, name : String, path : Array[UInt64]) -> Bool {
  match side {
    Some(Object({ "body": String(body), .. })) => body == name
    Some(Object({ "occurrence": Number(id, ..), .. })) =>
      path.any(o => o.to_double() == id)
    _ => false
  }
}

///|
/// Without the pairs of bodies the design says are meant to meet (`assembly.intended_contacts`),
/// and those with their reasons (`set_aside_intended`).
fn Geometry::set_aside(
  self : Geometry,
) -> (Geometry, Array[(String, String, String)]) {
  guard self.scene.assembly.rest.get("intended_contacts")
    is Some(Array([_, ..] as contacts)) else {
    return (self, [])
  }
  let names = self.bodies.map(b => (self.scene.called)(b.solid, b.path))
  let intended = []
  let pairs = self.pairs.filter(pair => {
    let means = (side : Json?, body : Int32) => {
      side_means(side, names[body], self.bodies[body].path)
    }
    for contact in contacts {
      guard contact is Object(c) else { continue }
      let (x, y) = (c.get("a"), c.get("b"))
      if (means(x, pair.a) && means(y, pair.b)) ||
        (means(y, pair.a) && means(x, pair.b)) {
        let reason = match c.get("reason") {
          Some(String(text)) => text
          _ => ""
        }
        intended.push((names[pair.a], names[pair.b], reason))
        return false
      }
    }
    true
  })
  ({ ..self, pairs, }, intended)
}

///|
/// How thin a body is across its facets.
fn Solid::thickness(self : Solid) -> Double raise @joints.JointError {
  let (triangles, points) = (self.triangles.length(), self.points.length())
  if triangles > MOST_TRIANGLES || points + triangles * 4 > MOST_MESH {
    raise too_much(
      "body `\{self.name}` is too finely meshed for a contact sweep: it has \{triangles} triangles (at most \{MOST_TRIANGLES}) and \{points} vertices",
    )
  }
  let extent = @geom.Aabb3::from_iter(self.points.iter()).size()
  let mut thickness = fmin(fmin(extent.x, extent.y), extent.z)
  for d in self.normals() {
    let mut low = @double.infinity
    let mut high = @double.neg_infinity
    for p in self.points {
      let at = p.dot(d)
      low = fmin(low, at)
      high = fmax(high, at)
    }
    thickness = fmin(thickness, high - low)
  }
  if !@values.is_finite(thickness) || thickness <= 1.0e-9 {
    raise too_much("body is too thin for a bounded contact sweep")
  }
  thickness
}

///|
fn Geometry::solid(self : Geometry, body : Int32) -> Solid {
  self.scene.solids[self.bodies[body].solid]
}

///|
/// Where a body stands in the world.
fn Geometry::frame(self : Geometry, body : Int32, pose : Pose) -> @joints.Mat {
  let path = self.bodies[body].path
  if !pose.setting.poses.is_empty() &&
    pose.setting.path_world(path) is Some(frame) {
    return frame.times(self.solid(body).offset)
  }
  let mut frame = @joints.Mat::identity()
  for id in path {
    if pose.setting.parts.iter().find_first(p => p.id == id) is Some(p) {
      frame = frame.times(p.transform)
    }
  }
  frame.times(self.solid(body).offset)
}

///|
fn Geometry::frames(self : Geometry, pose : Pose) -> Array[@joints.Mat] {
  Array::makei(self.bodies.length(), i => self.frame(i, pose))
}

///|
fn carried(box : @geom.Aabb3, frame : @joints.Mat) -> @geom.Aabb3 {
  box.image_bounds(p => frame.point(p))
}

///|
/// A box that holds a body's mesh.
fn Solid::reach(self : Solid, frame : @joints.Mat) -> @geom.Aabb3 {
  carried(self.box, frame).inflated(
    2.0 * self.tolerance + self.chord + 0.25 * 1.0e-4 * fmax(self.size, 1.0),
  )
}

///|
fn Geometry::mesh(
  self : Geometry,
  body : Int32,
  frame : @joints.Mat,
) -> PlacedMesh {
  let placed = self.bodies[body]
  if placed.kept is Some((at, mesh)) && at == frame {
    return mesh
  }
  let solid = self.solid(body)
  let points = solid.points.map(p => frame.point(p))
  let mesh : PlacedMesh = {
    triangles: solid.triangles.map(t => Triangle::{
      a: points[t.0],
      b: points[t.1],
      c: points[t.2],
    }),
    bounds: @geom.Aabb3::from_iter(points.iter()),
    tree: None,
  }
  placed.kept = Some((frame, mesh))
  mesh
}

///|
/// How near two members come.
priv struct Gap {
  pair : Pair
  mm : Double
  at : (@values.Vec3, @values.Vec3)
}

///|
/// The members within `cutoff` of each other, nearest first.
fn Geometry::gaps(
  self : Geometry,
  pairs : Array[Pair],
  frames : Array[@joints.Mat],
  cutoff : Double,
) -> Array[Gap] {
  let nearest : Map[(Key, Key), Gap] = Map([])
  let boxes = Array::makei(frames.length(), i => self.solid(i).reach(frames[i]))
  for pair in pairs {
    let key = pair.key()
    let limit = match nearest.get(key) {
      Some(g) => fmin(g.mm, cutoff)
      None => cutoff
    }
    if boxes[pair.a].distance_to_box(boxes[pair.b]) > limit {
      continue
    }
    let a = self.mesh(pair.a, frames[pair.a])
    let b = self.mesh(pair.b, frames[pair.b])
    if a.bounds.distance_to_box(b.bounds) > limit {
      continue
    }
    if mesh_gap(a, b, limit, self.work) is Some((mm, pa, pb)) {
      nearest[key] = { pair, mm, at: (pa, pb), }
    }
  }
  let found = nearest.to_array()
  found.sort_by((x, y) => {
    let by = x.1.mm.compare(y.1.mm)
    if by != 0 {
      by
    } else {
      x.0.compare(y.0)
    }
  })
  found.map(x => x.1)
}

///|
/// The volume the bodies of a pair share: 0 where one of the boxes round them shows that they go
/// no deeper than `touch` into each other. The meshes of bodies that are flat all over give it,
/// unless it is so little that rounding could be all of it. Then, and for other bodies, the solids
/// do, and an answer the meshes speak against isn't taken.
fn Geometry::shared(
  self : Geometry,
  pair : Pair,
  frames : Array[@joints.Mat],
  touch : Double,
) -> Double raise @joints.JointError {
  let (fa, fb) = (frames[pair.a], frames[pair.b])
  let (a, b) = (self.solid(pair.a), self.solid(pair.b))
  guard fa.inverse() is Some(from_a) && fb.inverse() is Some(from_b) else {
    raise Invalid("occurrence transform")
  }
  if !carried(a.box, fa).may_penetrate(carried(b.box, fb), touch) ||
    !a.box.may_penetrate(carried(b.box, from_a.times(fb)), touch) ||
    !b.box.may_penetrate(carried(a.box, from_b.times(fa)), touch) {
    return 0.0
  }
  let (ma, mb) = (self.mesh(pair.a, fa), self.mesh(pair.b, fb))
  let (volume, off) = shared_volume(ma, mb)
  let flat = self.pair_chord(pair) == 0.0
  if flat && volume > off {
    return volume
  }
  let exact = (self.scene.shared)(
    self.bodies[pair.a].solid,
    fa,
    self.bodies[pair.b].solid,
    fb,
  ) catch {
    // So little of flat bodies is no more than faces that lie in each other.
    NotCovered(_) if flat => 0.0
    e => raise e
  }
  let stray = off + a.chord * ma.area() + b.chord * mb.area()
  if (exact - volume).abs() > stray {
    if flat {
      return 0.0
    }
    raise NotCovered("the volume of two solids is not that of their meshes")
  }
  exact
}

///|
/// How deep the bodies of a pair are in each other, where that is more than `over`; else `over`.
/// And whether they are surely no deeper.
fn Geometry::deep(
  self : Geometry,
  pair : Pair,
  frames : Array[@joints.Mat],
  touch : Double,
  over : Double,
) -> (Double, Bool) raise @joints.JointError {
  (self.scene.deep)(
    self.bodies[pair.a].solid,
    frames[pair.a],
    self.bodies[pair.b].solid,
    frames[pair.b],
    touch,
    over,
  )
}

///|
/// Whether one body of the pair stands otherwise to the other.
fn moved(
  pair : Pair,
  from : Array[@joints.Mat],
  to : Array[@joints.Mat],
) -> Bool {
  let relative = (f : Array[@joints.Mat]) => {
    f[pair.a].inverse().map(inverse => inverse.times(f[pair.b]).columns())
  }
  guard relative(from) is Some(p) && relative(to) is Some(q) else {
    return true
  }
  for c in 0..<4 {
    for r in 0..<4 {
      if (p[c][r] - q[c][r]).abs() > 1.0e-9 {
        return true
      }
    }
  }
  false
}

///|
/// Whether one body of the pair has only turned about its own axis of revolution, seen from the
/// other: a shaft in its bearing.
fn Geometry::turned_in_place(
  self : Geometry,
  pair : Pair,
  from : Array[@joints.Mat],
  to : Array[@joints.Mat],
  tolerance : Double,
) -> Bool {
  for one in [(pair.a, pair.b), (pair.b, pair.a)] {
    let (me, other) = one
    let solid = self.solid(me)
    guard solid.axis is Some((on, along)) else { continue }
    guard from[other].inverse() is Some(x) && to[other].inverse() is Some(y) else {
      continue
    }
    let (x, y) = (x.times(from[me]), y.times(to[me]))
    let reach = fmax(solid.size, 1.0)
    let up = along.cross(@values.vec3(0.0, 1.0, 0.0))
    let across = if up.len() > 1.0e-6 {
      up
    } else {
      along.cross(@values.vec3(0.0, 0.0, 1.0))
    }
    guard across.normalized() is Some(across) else { continue }
    let (p, q) = (on, on + along.scale(reach))
    let off = on + across.scale(reach)
    let apart = (a : @values.Vec3, b : @values.Vec3) => (a - b).len()
    let still = (v : @values.Vec3) => apart(x.point(v), y.point(v)) <= tolerance
    let kept = (v : @values.Vec3) => {
      let was = apart(x.point(off), x.point(v))
      let now = apart(y.point(off), y.point(v))
      (was - now).abs() <= tolerance
    }
    if still(p) && still(q) && kept(p) && kept(q) {
      return true
    }
  }
  false
}

///|
/// The farthest a point of the bodies goes, by their meshes' boxes.
fn Geometry::travel(
  self : Geometry,
  only : Pair?,
  from : Array[@joints.Mat],
  to : Array[@joints.Mat],
) -> Double {
  let mut most = 0.0
  for i in 0..<self.bodies.length() {
    if only is Some(pair) && i != pair.a && i != pair.b {
      continue
    }
    let box = @geom.Aabb3::from_iter(self.solid(i).points.iter())
    ignore(
      box.image_bounds(p => {
        most = fmax(most, (from[i].point(p) - to[i].point(p)).len())
        p
      }),
    )
  }
  most
}

///|
/// The box round all the bodies' meshes.
fn Geometry::bounds(
  self : Geometry,
  frames : Array[@joints.Mat],
) -> @geom.Aabb3 {
  let mut out = @geom.Aabb3::from_iter(Iter::empty())
  for i, frame in frames {
    out = out.add_all(self.solid(i).points.iter().map(p => frame.point(p)))
  }
  out
}

///|
/// The size of the smaller body of a pair, at least 1 mm.
fn Geometry::pair_size(self : Geometry, pair : Pair) -> Double {
  fmax(fmin(self.solid(pair.a).size, self.solid(pair.b).size), 1.0)
}

///|
fn Geometry::pair_chord(self : Geometry, pair : Pair) -> Double {
  fmax(self.solid(pair.a).chord, self.solid(pair.b).chord)
}

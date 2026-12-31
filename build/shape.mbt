// The bodies' records, and what makes and changes them: the one place this package calls
// the extruder, the primitives and the booleans. The roles of the faces are ported from
// `ProfileRoles::of`, `box_tool`, `cylinder_tool` and `sphere_tool` of
// `crates/doc/src/lineage.rs`, the checks of a box from `crates/kernel-solidcore/src/build.rs`.

///|
/// A body's record with its faces' names. One that is not changed is the same object with
/// the same revision, however often the design is worked out again.
pub struct Shape {
  /// `None`: it is a mesh, or this package can't make it and the body says why (`not_final`).
  brep : @brep.Brep?
  /// Its triangles, where it is a mesh. It has no names for them.
  mesh : Mesh?
  /// The names of `brep`'s faces, in their order.
  faces : Array[FaceName]
  /// Different for every record made.
  revision : Int32
  /// The record it was moved from without changing it, and how far: moved again, it goes
  /// from there in one step.
  priv still : (@brep.Brep, Placement)?
  /// The placements it was asked in, and the record there.
  priv placed : Array[(Placement, Shape)]
  /// What the step that made it warns of, or empty.
  priv said : String
  /// The boolean that made it took nothing away and added nothing.
  priv same : Bool
  /// What the boolean that made it took each face from.
  priv origins : Array[Array[(Int32, Int32)]]
  /// The sheet it is, where it is sheet metal (`sheet_steps.mbt`).
  priv metal : Metal?
  /// The faces that constant-radius rounds made, where they were the last to change it
  /// (`Body::rounds` of crates/kernel-solidcore/src/body.rs).
  priv rounds : Array[Int32]
  /// What its faces were before the step that made it.
  priv trace : Trace?
}

///|
/// The faces a step started from: a body's and its tools', and which of them each face of the
/// body is of now. Pieces of a face are told apart by what is around them after the whole step,
/// not after each tool.
priv struct Trace {
  step : UInt64
  sources : Array[Array[FaceName]]
  paths : Array[Array[(Int32, Int32)]]
}

///|
/// The trace after a boolean of step `f` with one more tool, whose faces come from `origins`.
fn Shape::traced(
  self : Shape,
  f : UInt64,
  tool : Array[FaceName],
  origins : Array[Array[(Int32, Int32)]],
) -> Trace {
  self.start(f).and_tool([tool], tool.mapi((i, _) => [(0, i)]), origins)
}

///|
/// The same with a tool that may be several united into one.
fn Shape::traced_with(
  self : Shape,
  f : UInt64,
  tool : Operand,
  origins : Array[Array[(Int32, Int32)]],
) -> Trace {
  let own = tool.start(f)
  self.start(f).and_tool(own.sources, own.paths, origins)
}

///|
/// The body as step `f` has it so far.
fn Shape::start(self : Shape, f : UInt64) -> Trace {
  match self.trace {
    Some(was) if was.step == f => was
    _ =>
      {
        step: f,
        sources: [self.faces],
        paths: self.faces.mapi((i, _) => [(0, i)]),
      }
  }
}

///|
fn Operand::start(self : Operand, f : UInt64) -> Trace {
  match self.trace {
    Some(was) if was.step == f => was
    _ =>
      {
        step: f,
        sources: [self.names],
        paths: self.names.mapi((i, _) => [(0, i)]),
      }
  }
}

///|
/// The trace after a boolean with a tool whose faces are `paths` of `sources`.
fn Trace::and_tool(
  self : Trace,
  sources : Array[Array[FaceName]],
  paths : Array[Array[(Int32, Int32)]],
  origins : Array[Array[(Int32, Int32)]],
) -> Trace {
  let place = self.sources.length()
  let paths = origins.map(from => {
    let all = []
    for o in from {
      let before = if o.0 == 0 {
        self.paths.get(o.1).unwrap_or([])
      } else {
        paths.get(o.1).unwrap_or([]).map(p => (place + p.0, p.1))
      }
      for path in before {
        if !all.contains(path) {
          all.push(path)
        }
      }
    }
    all
  })
  { step: self.step, sources: [..self.sources, ..sources], paths, }
}

///|
/// The last revision given.
let revisions : Ref[Int32] = Ref(0)

///|
/// The shape of a body this package can't make.
let nothing : Shape = {
  brep: None,
  mesh: None,
  faces: [],
  revision: 0,
  still: None,
  placed: [],
  said: "",
  same: false,
  origins: [],
  metal: None,
  rounds: [],
  trace: None,
}

///|
/// Which faces are of a body's own material, `own` telling so of the first operand's.
fn Shape::own(self : Shape, own : Array[Bool]) -> Array[Bool] {
  self.origins.map(list => {
    list.any(one => one.0 == 0 && own.get(one.1) == Some(true))
  })
}

///|
fn Shape::new(
  brep : @brep.Brep?,
  faces : Array[FaceName],
  mesh? : Mesh,
  still? : (@brep.Brep, Placement),
  said~ : String = "",
  same~ : Bool = false,
  origins~ : Array[Array[(Int32, Int32)]] = [],
  metal? : Metal,
  rounds~ : Array[Int32] = [],
  trace? : Trace,
) -> Shape {
  revisions.val += 1
  {
    brep,
    mesh,
    faces,
    revision: revisions.val,
    still,
    placed: [],
    said,
    same,
    origins,
    metal,
    rounds,
    trace,
  }
}

///|
/// The shape where `by` puts it.
fn Shape::at(self : Shape, by : Placement) -> Shape raise Failure {
  if by.is_identity() {
    return self
  }
  for entry in self.placed {
    if entry.0 == by {
      return entry.1
    }
  }
  if self.brep is None && self.mesh is None {
    return self
  }
  let made = self.carried(by, self.faces)
  if self.placed.length() >= MAX_PLACED {
    self.placed.clear()
  }
  self.placed.push((by, made))
  made
}

///|
/// The shape moved, with these names. Nothing stays nothing.
fn Shape::carried(
  self : Shape,
  by : Placement,
  names : Array[FaceName],
) -> Shape raise Failure {
  guard self.brep is Some(brep) else {
    return match self.mesh {
      Some(mesh) => Shape::new(None, [], mesh=mesh.moved(by))
      None => nothing
    }
  }
  let (base, all) = match self.still {
    Some((base, before)) => (base, before.then(by))
    None => (brep, by)
  }
  if by.map_kind() is Some(Rigid) && all.map_kind() is Some(Rigid) {
    Shape::new(Some(moved_brep(base, all)), names, still=(base, all))
  } else {
    Shape::new(Some(moved_brep(brep, by)), names)
  }
}

///|
/// Placements of one shape that are kept.
const MAX_PLACED : Int32 = 1024

///|
/// The prism a body was extruded as, while nothing else changed it.
pub struct Prism {
  plane : @values.Plane
  region : @values.Region2
  lo : Double
  hi : Double
}

///|
/// What a feature builds, before it becomes a body or changes one.
priv struct Tool {
  brep : @brep.Brep
  roles : Array[Array[String]]
  prism : Prism?
}

///|
/// The prism over `region`, its sides named by the curves of `ss` they lie on.
fn extruded(
  ss : Solved,
  region : @values.Region2,
  interval : Interval,
  thin? : ThinWall,
) -> Tool raise Failure {
  // Pieces of one free-form curve make one wall.
  let one_curve = (a : @values.Seg2, b : @values.Seg2) => {
    (
      ss.curves.find_free_form(a) is Some(x) &&
      ss.curves.find_free_form(b) is Some(y) &&
      x == y
    ) ||
    // So do a thin wall's offsets of one curve on one side.
    (
      thin is Some(thin) &&
      thin.offset_of(a) is Some(x) &&
      thin.offset_of(b) is Some(y) &&
      x == y
    )
  }
  let (joined, pieces) = whole_arcs(region, join=interval.lean is None)
  let made = try {
    match interval.lean {
      None =>
        Some(
          @extrude.extrude_region(
            ss.plane,
            joined,
            interval.lo,
            interval.hi,
            one_curve~,
          ),
        )
      Some(lean) =>
        @extrude.extrude_tapered(
          ss.plane.offset(lean.from),
          joined,
          interval.lo - lean.from,
          interval.hi - lean.from,
          lean.slope,
          corners=lean.corners,
          one_curve~,
        )
    }
  } catch {
    e => raise extrude_failure(e)
  }
  guard made is Some(made) else {
    if interval.lean is Some(lean) &&
      parted_taper(ss, region, joined, interval, lean, thin) is Some(tool) {
      return tool
    }
    raise NotCovered(
      "a tapered extrude whose sides run out or aren't all planes and cones",
    )
  }
  let loops = [region.outer, ..region.holes]
  let roles = made.origins.map(origin => {
    match origin {
      StartCap if interval.caps.0 == "" => []
      EndCap if interval.caps.1 == "" => []
      StartCap => [interval.caps.0, ..interval.cap_synonyms.0]
      EndCap => [interval.caps.1, ..interval.cap_synonyms.1]
      Side(loop_~, segments~) => {
        let drawn = []
        for s in segments {
          guard pieces.get(loop_) is Some(row) && row.get(s) is Some(under) else {
            return []
          }
          drawn.append(under)
        }
        drawn.sort()
        side_roles(ss, loops, loop_, drawn, thin?)
      }
    }
  })
  {
    brep: made.brep,
    roles,
    prism: if interval.lean is None {
      Some({ plane: ss.plane, region, lo: interval.lo, hi: interval.hi, })
    } else {
      None
    },
  }
}

///|
/// What the wall of a profile's segments is called: after the curves they were drawn as.
fn side_roles(
  ss : Solved,
  loops : Array[@values.Loop2],
  loop_ : Int32,
  segments : Array[Int32],
  thin? : ThinWall,
) -> Array[String] {
  let roles = []
  for s in segments {
    guard loops.get(loop_) is Some(l) && l.segs.get(s) is Some(seg) else {
      return []
    }
    let mut drawn = ss.curves.find_all_along(seg)
    if drawn.is_empty() && ss.curves.find_free_form(seg) is Some(id) {
      drawn = [id]
    }
    let own = match thin {
      Some(thin) if drawn.is_empty() => thin.roles(ss.curves, seg)
      _ => drawn.map(id => "side:\{id}")
    }
    // One piece on no curve leaves the face unknown.
    if own.is_empty() {
      return []
    }
    for role in own {
      if !roles.contains(role) {
        roles.push(role)
      }
    }
  }
  roles
}

///|
fn extrude_failure(e : @extrude.ExtrudeError) -> Failure {
  match e {
    Invalid(why) => Kernel(why)
    Failed(why) =>
      match why.strip_prefix("not supported yet: ") {
        Some(what) => NotCovered("a \{what}")
        None => Invalid("the operation failed: \{why}")
      }
  }
}

///|
/// The box between two corners (`box_solid`).
fn box_tool(a : @values.Vec3, b : @values.Vec3) -> Tool raise Failure {
  let made = @primitives.make_box(a, b - a) catch {
    e => raise primitive_failure(e)
  }
  { brep: made.brep, roles: made.origins.map(named_role), prism: None, }
}

///|
fn made_solid(made : @primitives.Solid) -> Tool {
  { brep: made.brep, roles: made.origins.map(named_role), prism: None, }
}

///|
fn named_role(origin : @primitives.FaceOrigin) -> Array[String] {
  match origin {
    Named(role) => [role]
    _ => []
  }
}

///|
fn primitive_failure(e : @primitives.PrimitiveError) -> Failure {
  match e {
    Invalid(why) => Kernel(why)
    Failed(what) | Unsupported(what) => NotCovered(what)
  }
}

///|
/// The other solids given by numbers.
priv enum Primitive {
  Cylinder(@values.Vec3, @values.Vec3, Double, Double)
  Cone(@values.Vec3, @values.Vec3, Double, Double, Double)
  Sphere(@values.Vec3, Double)
  Torus(@values.Vec3, Double, Double)
}

///|
fn primitive_tool(primitive : Primitive) -> Tool raise Failure {
  match primitive {
    Cylinder(base, axis, radius, height) =>
      made_solid(@primitives.make_cylinder(base, axis, radius, height)) catch {
        e => raise primitive_failure(e)
      }
    Cone(base, axis, radius, top, height) =>
      made_solid(@primitives.make_cone(base, axis, radius, top, height)) catch {
        e => raise primitive_failure(e)
      }
    Sphere(center, radius) => {
      let made = @primitives.make_sphere(center, radius) catch {
        e => raise primitive_failure(e)
      }
      // The second role is that of older numbered picks (`sphere_tool`).
      let roles = made.origins.map(_ => ["side", "sphere"])
      { brep: made.brep, roles, prism: None, }
    }
    Torus(center, major, minor) => {
      let made = @primitives.make_torus(center, major, minor) catch {
        e => raise primitive_failure(e)
      }
      // Its face has no role: it is numbered in the body it ends up in (`unnamed`).
      { brep: made.brep, roles: made.origins.map(_ => []), prism: None, }
    }
  }
}

///|
priv enum BooleanKind {
  Join
  Cut
  Intersect
}

///|
/// A boolean's record, with the faces of the two operands each of its faces came from;
/// `None` when nothing is left.
fn boolean_brep(
  target : @brep.Brep,
  tool : @brep.Brep,
  kind : BooleanKind,
) -> (@brep.Brep, Array[Array[(Int32, Int32)]])? raise Failure {
  let (made, origins, _) = boolean_said(target, tool, kind)
  made.map(made => (made, origins))
}

///|
/// `boolean_brep`, with what the result warns of, or empty: that may tell why nothing is left.
fn boolean_said(
  target : @brep.Brep,
  tool : @brep.Brep,
  kind : BooleanKind,
) -> (@brep.Brep?, Array[Array[(Int32, Int32)]], String) raise Failure {
  let (op, doing) = match kind {
    Join => (@boolean.Op::Union, "joining")
    Cut => (@boolean.Op::Difference, "cutting")
    Intersect => (@boolean.Op::Intersection, "intersecting")
  }
  // Whatever stops the engine here, SolidCraft's own may get past.
  let made = @boolean.boolean(target, tool, op) catch {
    BadOperand(why) | NotCovered(why) | Ambiguous(why) | Failed(why) =>
      raise Failure::NotCovered("\{doing} bodies like these (\{why})")
  }
  (made.body, made.origins.map(o => o.faces), made.note.unwrap_or(""))
}

///|
/// Points along a loop, in its turn.
fn loop_points(
  brep : @brep.Brep,
  uses : Array[@brep.OrientedEdge],
) -> Array[@values.Vec3] {
  let out = []
  for u in uses {
    guard brep.edges.get(u.edge) is Some(edge) else { continue }
    let steps = if edge.curve is Line(..) { 1 } else { 32 }
    let (t0, t1) = edge.interval
    for k in 0..<steps {
      let s = k.to_double() / steps.to_double()
      let s = if u.forward { s } else { 1.0 - s }
      out.push(curve_point(edge, t0 + (t1 - t0) * s))
    }
  }
  out
}

///|
/// The record with each flat face in separate parts told apart: a face for each outline with
/// the openings in it, the first in its place and the others after all. `from` tells which
/// face each is of.
fn split_islands(brep : @brep.Brep) -> (@brep.Brep, Array[Int32]) raise Failure {
  let from = Array::makei(brep.faces.length(), i => i)
  let faces = brep.faces.copy()
  // Where each loop of a face now is.
  let moved : Map[(Int32, Int32), (Int32, Int32, Int32)] = Map([])
  let turned : Array[Bool] = []
  for i, face in brep.faces {
    guard face.loops.length() > 1 &&
      flat_side(face.surface) is Some((origin, normal)) &&
      normal.normalized() is Some(n) &&
      plane_from_normal(origin, n) is Some(plane) else {
      continue
    }
    let outlines = []
    for l in face.loops {
      guard l is Edges(edges~) else { break }
      outlines.push(
        loop_points(brep, edges).map(p => {
          let d = p - plane.origin
          @values.vec2(d.dot(plane.x), d.dot(plane.y))
        }),
      )
    }
    guard outlines.length() == face.loops.length() else { continue }
    let areas = outlines.map(points => {
      let mut sum = 0.0
      for k, p in points {
        let q = points[(k + 1) % points.length()]
        sum += p.x * q.y - p.y * q.x
      }
      0.5 * sum
    })
    // Loops around an even number of others are outlines, the rest openings in the least
    // outline around them. An outline that runs against the face's own is of a part that looks
    // the other way.
    let around = outlines.mapi((k, points) => {
      let out = []
      for o, other in outlines {
        if o != k && points.get(0) is Some(p) && inside_outline(other, p) {
          out.push(o)
        }
      }
      out
    })
    let outers = []
    for k, a in around {
      if a.length() % 2 == 0 {
        outers.push(k)
      }
    }
    if outers.length() < 2 {
      continue
    }
    let groups = outers.map(k => [k])
    let mut whole = true
    for k, a in around {
      if a.length() % 2 == 0 {
        continue
      }
      let mut own : Int32? = None
      for g, o in outers {
        if a.contains(o) && around[o].length() + 1 == a.length() {
          own = Some(g)
        }
      }
      match own {
        Some(g) if (areas[k] > 0.0) != (areas[outers[g]] > 0.0) =>
          groups[g].push(k)
        _ => whole = false
      }
    }
    if !whole {
      continue
    }
    let first = areas[outers[0]] > 0.0
    for g, loops in groups {
      let at = if g == 0 { i } else { faces.length() }
      let turn = (areas[outers[g]] > 0.0) != first
      let part = {
        ..face,
        loops: loops.map(k => {
          match face.loops[k] {
            Edges(edges~) if turn =>
              @brep.Loop::Edges(
                edges=edges
                  .rev()
                  .map(e => ({ ..e, forward: !e.forward, } : @brep.OrientedEdge)),
              )
            l => l
          }
        }),
      }
      if g == 0 {
        faces[i] = part
      } else {
        faces.push(part)
        from.push(i)
        turned.push(turn)
      }
      for to, k in loops {
        let n = if face.loops[k] is Edges(edges~) { edges.length() } else { 0 }
        moved[(i, k)] = (at, to, if turn { n } else { -1 })
      }
    }
  }
  if from.length() == brep.faces.length() {
    return (brep, from)
  }
  let edges = brep.edges.map(e => {
    ..e,
    uses: e.uses.map(u => {
      match moved.get((u.face, u.loop_)) {
        Some((face, loop_, n)) =>
          if n < 0 {
            { ..u, face, loop_, }
          } else {
            { face, loop_, position: n - 1 - u.position, upper: !u.upper, }
          }
        None => u
      }
    }),
  })
  let shells = brep.shells.map(s => {
    match s {
      Faces(faces=uses, wires~) => {
        let all = uses.copy()
        for k in brep.faces.length()..<from.length() {
          if uses.search_by(u => u.face == from[k]) is Some(at) {
            let forward = uses[at].forward != turned[k - brep.faces.length()]
            all.push({ face: k, forward, })
          }
        }
        @brep.Shell::Faces(faces=all, wires~)
      }
      s => s
    }
  })
  // the new faces come last, so the walk meets the edges in another order
  (canonical({ ..brep, faces, edges, shells, }), from)
}

///|
fn inside_outline(points : Array[@values.Vec2], p : @values.Vec2) -> Bool {
  let mut inside = false
  for k, a in points {
    let b = points[(k + 1) % points.length()]
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) {
      inside = !inside
    }
  }
  inside
}

///|
/// The record with faces that hang together only by name told apart: a shell of faces in
/// groups that share no edge is one shell, and one piece of the body, for each.
fn loose_shells(brep : @brep.Brep, doing : String) -> @brep.Brep raise Failure {
  let n = brep.faces.length()
  let of = Array::makei(n, i => i)
  fn root(i : Int32) -> Int32 {
    let mut i = i
    while of[i] != i {
      of[i] = of[of[i]]
      i = of[i]
    }
    i
  }

  for edge in brep.edges {
    let used = used_faces(edge).filter(f => f >= 0 && f < n)
    if used is [first, .. rest] {
      for f in rest {
        of[root(f)] = root(first)
      }
    }
  }
  guard brep.regions is [open, inside, .. voids] &&
    inside.shells is [0, .. others] &&
    brep.shells is [Faces(faces~, wires=[]), .. more] else {
    return brep
  }
  let groups : Array[(Int32, Array[@brep.OrientedFace])] = []
  for face in faces {
    guard face.face >= 0 && face.face < n else { return brep }
    let r = root(face.face)
    match groups.search_by(g => g.0 == r) {
      Some(k) => groups[k].1.push(face)
      None => groups.push((r, [face]))
    }
  }
  if groups.length() < 2 {
    return brep
  }
  let cannot = Failure::NotCovered("\{doing} that leaves a body in pieces")
  if !others.is_empty() || !voids.is_empty() || !more.is_empty() {
    raise cannot
  }
  let shells = groups.map(g => @brep.Shell::Faces(faces=g.1, wires=[]))
  let ids = Array::makei(shells.length(), i => i)
  let made = {
    ..brep,
    shells,
    regions: [
      { ..open, shells: ids, },
      ..ids.map(i => ({ shells: [i], void_: false, } : @brep.Region)),
    ],
  }
  // Each has material inside it, and none is a hollow in another.
  for i in ids {
    let piece = @boolean.part(made, [i + 1]) catch { _ => raise cannot }
    // the boolean's measure knows no ring whose tube is wider than its middle; dress/ does
    let volume = match volume_of(piece.brep) {
      Some(v) => v
      None => @dress.measure(piece.brep).0 catch { _ => raise cannot }
    }
    guard volume > 0.0 else { raise cannot }
  }
  made
}

///|
/// Whether a boolean left the material as it was: no face comes from the tool alone, and either,
/// after a cut, every face of the one shell comes from the body only, none of its faces gone, or the volume is
/// the same to rounding (`cut_left_bodies_unchanged`).
fn nothing_changed(
  before : @brep.Brep,
  after : @brep.Brep,
  origins : Array[Array[(Int32, Int32)]],
  kind : BooleanKind,
) -> Bool {
  if origins.any(from => !from.is_empty() && from.all(o => o.0 != 0)) {
    return false
  }
  if kind is Cut &&
    before.shells.length() == 1 &&
    after.shells.length() == 1 &&
    origins.length() == after.faces.length() &&
    after.faces.length() >= before.faces.length() &&
    origins.all(from => !from.is_empty() && from.all(o => o.0 == 0)) {
    return true
  }
  match (volume_of(before), volume_of(after)) {
    (Some(a), Some(b)) => (a - b).abs() <= 1.0e-12 * fmax(a.abs(), b.abs())
    _ => false
  }
}

///|
/// Pairs of faces that share an edge.
fn adjacent_faces(brep : @brep.Brep) -> Array[(Int32, Int32)] {
  let out = []
  for edge in brep.edges {
    if edge.uses is [a, b] {
      out.push((a.face, b.face))
    }
  }
  out
}

///|
/// The middle of each face, weighted by its area, or of its edges' ends where that can't be
/// told. The original takes it of the triangles of its mesh, which come to the same but in the
/// last digits; both only number pieces that nothing else tells apart.
fn face_middles(brep : @brep.Brep) -> Array[@values.Vec3] {
  let sums = Array::make(brep.faces.length(), (@values.vec3_zero, 0))
  for edge in brep.edges {
    for one in edge.uses {
      guard sums.get(one.face) is Some((sum, n)) else { continue }
      let mut sum = sum
      let mut n = n
      for v in [edge.vertices.0, edge.vertices.1] {
        if brep.vertices.get(v) is Some(vertex) {
          sum = sum + vertex.point
          n += 1
        }
      }
      sums[one.face] = (sum, n)
    }
  }
  sums.mapi((i, s) => {
    @tess.face_centre(brep, i).1 catch {
      _ => if s.1 == 0 { s.0 } else { s.0.scale(1.0 / s.1.to_double()) }
    }
  })
}

///|
/// A box along the axes.
priv struct Box {
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
fn Box::apart(self : Box, other : Box) -> Bool {
  self.hi.x < other.lo.x ||
  other.hi.x < self.lo.x ||
  self.hi.y < other.lo.y ||
  other.hi.y < self.lo.y ||
  self.hi.z < other.lo.z ||
  other.hi.z < self.lo.z
}

///|
fn Box::grown(self : Box, by : Double) -> Box {
  let d = @values.vec3(by, by, by)
  { lo: self.lo - d, hi: self.hi + d, }
}

///|
fn Box::size(self : Box) -> Double {
  (self.hi - self.lo).len()
}

///|
/// A box that holds the body: exact for flat faces and straight edges, and never too small.
/// A surface this can't bound gives a box without end.
fn outer_box(brep : @brep.Brep) -> Box {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = @values.vec3(-inf, -inf, -inf)
  let add = (p : @values.Vec3, d : @values.Vec3) => {
    lo = @values.vec3(
      fmin(lo.x, p.x - d.x),
      fmin(lo.y, p.y - d.y),
      fmin(lo.z, p.z - d.z),
    )
    hi = @values.vec3(
      fmax(hi.x, p.x + d.x),
      fmax(hi.y, p.y + d.y),
      fmax(hi.z, p.z + d.z),
    )
  }
  let zero = @values.vec3_zero
  let endless : Box = {
    lo: @values.vec3(-inf, -inf, -inf),
    hi: @values.vec3(inf, inf, inf),
  }
  let round = (f : @brep.Frame, a : Double, b : Double) => {
    let y = f.y_axis
    let far = (x : Double, y : Double) => (x * x * a * a + y * y * b * b).sqrt()
    @values.vec3(
      far(f.x_axis.x, y.x),
      far(f.x_axis.y, y.y),
      far(f.x_axis.z, y.z),
    )
  }
  // The poles of a spline of positive weights hold it.
  let hull = (poles : Array[@geom.HPoint]) => {
    for h in poles {
      if !(h.w > 0.0) {
        return false
      }
      add(@values.vec3(h.x / h.w, h.y / h.w, h.z / h.w), zero)
    }
    true
  }
  let mut slack = 0.0
  for v in brep.vertices {
    add(v.point, zero)
    slack = fmax(slack, v.tolerance)
  }
  for e in brep.edges {
    match e.curve {
      Line(..) => ()
      Circle(frame~, radius~) => add(frame.origin, round(frame, radius, radius))
      Ellipse(frame~, radii~) =>
        add(frame.origin, round(frame, radii.0, radii.1))
      Polyline(points~) | Spline(points~, ..) =>
        for p in points {
          add(p, zero)
        }
      RationalSpline(homogeneous~, ..) =>
        if !hull(homogeneous) {
          return endless
        }
      _ => return endless
    }
  }
  for f in brep.faces {
    match f.surface {
      // Inside the hull of their edges.
      Plane(..) | PlaneThrough(..) | Cylinder(..) | Cone(..) => ()
      Sphere(frame~, radius~) =>
        add(frame.origin, @values.vec3(radius, radius, radius))
      BallPatch(center~, radius~) =>
        add(center, @values.vec3(radius, radius, radius))
      Torus(frame~, major_radius~, minor_radius~, ..) => {
        let far = major_radius.abs() + minor_radius.abs()
        add(frame.origin, @values.vec3(far, far, far))
      }
      Spline(points~, ..) =>
        for row in points {
          for p in row {
            add(p, zero)
          }
        }
      RationalSpline(homogeneous~, ..) =>
        for row in homogeneous {
          if !hull(row) {
            return endless
          }
        }
      _ => return endless
    }
  }
  { lo, hi, }.grown(2.0 * slack + 1.0e-6)
}

///|
/// The box of a body as its faces are measured: the turning points of a free face are found by
/// steps, not by its form.
fn measured_box(brep : @brep.Brep) -> Box raise Failure {
  let m = @tess.measure(brep) catch {
    e => raise NotCovered("the size of a body (\{e.message()})")
  }
  { lo: m.min, hi: m.max, }
}

///|
/// `outer_box`, never without end.
fn finite_box(brep : @brep.Brep) -> Box raise Failure {
  let box = outer_box(brep)
  if box.lo.is_finite() && box.hi.is_finite() {
    return box
  }
  let box = measured_box(brep)
  box.grown(1.0e-9 * (1.0 + box.size()))
}

///|
fn from_segment(p : @values.Vec3, a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = b - a
  let l = d.dot(d)
  if !(l > 0.0) {
    return (p - a).len()
  }
  let t = fmax(0.0, fmin(1.0, (p - a).dot(d) / l))
  (a + d.scale(t) - p).len()
}

// Where joints sit on a design's geometry: the frames of their origins, and the origins that
// picks on faces, round edges, edges and sketches are kept as. Ported from `resolve_snap` of
// `crates/doc/src/joints.rs`, `joints_edge.rs`, `x_axis` and the `between_*` functions of
// `joints_face.rs`, and `origin_on_part` of `crates/engine/src/cmd/joints.rs`.

///|
/// The words of a failure for `joints/`.
fn Failure::for_joint(self : Failure) -> @joints.JointError {
  match self {
    Expression(why) => Expression(why)
    Invalid(why) | Kernel(why) => Invalid(why)
    Unknown(why) => Unknown(why)
    NotCovered(why) => NotCovered(why)
  }
}

///|
/// The words of a joint's failure here.
fn from_joint(error : @joints.JointError) -> Failure {
  match error {
    Expression(why) => Expression(why)
    Invalid(why) => Invalid(why)
    Unknown(why) => Unknown(why)
    NotCovered(why) => NotCovered(why)
  }
}

///|
fn degenerate_origin(snap : @joints.Snap) -> Failure {
  Invalid(
    if snap.strict_alignment() {
      "secondary alignment: the direction is parallel to the primary axis or the frame is degenerate"
    } else {
      "joint origin: degenerate frame"
    },
  )
}

///|
/// The construction made by a feature that is not rolled back.
fn Seats::made(self : Seats, id : UInt64) -> Construct? raise Failure {
  guard self.run.document.index.get(id) is Some(at) &&
    at < self.marker &&
    self.run.document.feature(id) is Some(f) &&
    !f.suppressed else {
    return None
  }
  let made = self.run.constructs.get(id)
  if made is None {
    raise NotCovered("a joint on `\{f.name}`, which isn't built yet,")
  }
  made
}

///|
/// A sketch as its own component has it.
fn Seats::sketch(
  self : Seats,
  id : UInt64,
  component : UInt64,
  occurrence : UInt64,
) -> Solved raise Failure {
  guard self.run.document.feature(id) is Some(f) else {
    raise Unknown("sketch \{id} is gone")
  }
  if f.component != component {
    raise Unknown(
      "sketch `\{f.name}` is not on this component (occurrence \{occurrence})",
    )
  }
  let there = !f.suppressed &&
    self.run.document.index.get(id) is Some(at) &&
    at < self.marker
  if self.run.stale.get(id) is Some(why) {
    raise NotCovered("a joint on \{f.name}, which is as it was saved: \{why},")
  }
  match self.run.sketches.get(id) {
    Some(Ok(ss)) if there => ss
    Some(Err(NotCovered(what))) if there => raise NotCovered(what)
    _ => raise Unknown("sketch `\{f.name}` has no solved geometry")
  }
}

///|
/// The one face with exactly this name, for an alignment (`alignment_face`).
fn Seats::alignment_face(
  self : Seats,
  component : UInt64,
  name : String,
) -> Patch raise Failure {
  let mut found = None
  for b in self.bodies(component) {
    for q in self.patches(b) {
      let i = q.faces[0]
      if q.table.level(i, name) is Some(level) && level.exactly() {
        if !q.table.faces[i].verified {
          raise Invalid("alignment needs an exact persistent face identity")
        }
        if found is Some(_) {
          raise Invalid("alignment face identity is ambiguous")
        }
        found = Some(q)
      }
    }
  }
  guard found is Some(q) else {
    raise Invalid("alignment face no longer exists on the origin's component")
  }
  q
}

///|
/// The direction of a typed alignment (`alignment_direction`).
fn Seats::alignment(
  self : Seats,
  component : UInt64,
  reference : Map[String, Json],
) -> @values.Vec3 raise Failure {
  let owned = (id : UInt64) => {
    guard self.run.document.feature(id) is Some(f) else {
      raise Failure::Invalid("alignment feature no longer exists")
    }
    if f.component != component {
      raise Failure::Invalid(
        "alignment reference is not on the origin's component",
      )
    }
  }
  let text = (key : String) => text_in(reference, key).unwrap_or("")
  let id = (key : String) => whole(reference.get(key)).unwrap_or(0)
  match text("type") {
    "origin_axis" =>
      match text("axis") {
        "X" => @values.vec3_x
        "Y" => @values.vec3_y
        "Z" => @values.vec3_z
        _ => raise Invalid("unknown alignment axis")
      }
    "origin_plane" =>
      match text("plane") {
        "XY" => @values.vec3_z
        "XZ" => -@values.vec3_y
        "YZ" => @values.vec3_x
        _ => raise Invalid("unknown alignment plane")
      }
    "construction" => {
      owned(id("feature"))
      match self.made(id("feature")) {
        Some({ geometry: Axis(line, true), .. }) => line.dir
        Some({ geometry: Axis(_, false), .. }) =>
          raise NotCovered("telling which way a construction axis points")
        Some(_) => raise Invalid("alignment construction has the wrong kind")
        None => raise Invalid("alignment construction is not evaluated")
      }
    }
    "construction_plane" => {
      owned(id("feature"))
      match self.made(id("feature")) {
        Some({ geometry: Flat(at), .. }) if !at.stored => at.plane.normal()
        Some({ geometry: Flat(_), .. }) =>
          raise NotCovered("a joint turned by a plane on a face")
        Some(_) => raise Invalid("alignment construction has the wrong kind")
        None => raise Invalid("alignment construction is not evaluated")
      }
    }
    "sketch_line" => {
      owned(id("sketch"))
      let ss = self.sketch(id("sketch"), component, 0)
      match ss.curve(text("curve")) {
        Some({ kind: Line(a~, b~), .. }) => {
          guard ss.sketch.point(a) is Some(a) && ss.sketch.point(b) is Some(b) else {
            raise Invalid("alignment endpoint is missing")
          }
          ss.plane.to_world(b) - ss.plane.to_world(a)
        }
        Some(_) => raise Invalid("alignment sketch curve must remain a line")
        None => raise Invalid("alignment line no longer exists")
      }
    }
    _ => raise NotCovered("a joint turned by an edge or a round face")
  }
}

///|
/// The direction an origin's `x` gives at `o` (`x_axis`).
fn Seats::x_axis(
  self : Seats,
  component : UInt64,
  x : @joints.XRef?,
  o : @values.Vec3,
) -> @values.Vec3? raise Failure {
  match x {
    None => None
    Some(Direction(d)) => Some(d)
    Some(Reference(reference, reverse~)) => {
      let d = self.alignment(component, reference)
      Some(if reverse { -d } else { d })
    }
    Some(PlanarFace(name, reverse~)) => {
      guard self.alignment_face(component, name).plane() is Some((_, n)) else {
        raise Invalid("alignment reference must remain planar")
      }
      Some(if reverse { -n } else { n })
    }
    Some(Face(name, pick~)) => {
      let seat = self.named(component, pick.unwrap_or(o), name)
      if seat.middle() is Some((_, n)) {
        return Some(n)
      }
      match seat.patch.surface() {
        Some(Round(at, axis, _)) => {
          let v = at - o
          Some(v - axis.scale(v.dot(axis)))
        }
        _ => raise NotCovered("a joint turned towards a face that isn't flat")
      }
    }
  }
}

///|
/// The two faces of a between-faces origin in the order its frame is made from.
fn walls_in_order(
  a : @joints.FacePick,
  b : @joints.FacePick,
) -> (@joints.FacePick, @joints.FacePick) {
  let mut by = by_scalars(a.face, b.face)
  for pair in [(a.pick.x, b.pick.x), (a.pick.y, b.pick.y), (a.pick.z, b.pick.z)] {
    if by == 0 {
      by = pair.0.compare(pair.1)
    }
  }
  if by > 0 {
    (b, a)
  } else {
    (a, b)
  }
}

///|
/// The order of two names by their characters.
fn by_scalars(a : String, b : String) -> Int32 {
  let (x, y) = (a.to_array(), b.to_array())
  for i in 0..<(if x.length() < y.length() { x.length() } else { y.length() }) {
    if x[i] != y[i] {
      return x[i].compare(y[i])
    }
  }
  x.length().compare(y.length())
}

///|
/// A face of a between-faces origin, strictly on its component (`between_face`).
fn Seats::wall(
  self : Seats,
  component : UInt64,
  p : @joints.FacePick,
) -> Patch raise Failure {
  let found = []
  let mut doubt = false
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    // Up to version 21 another face may have had this name: the pick tells.
    if table.changed_places(p.face, p.pick) is Some(i) {
      return self.patch(b, i)
    }
    doubt = doubt ||
      (
        table.faces.any(face => face.was(p.face)) &&
        !table.on_named(p.face, p.pick)
      )
    for q in self.patches(b) {
      if q.table.level(q.faces[0], p.face) is Some(level) && level.exactly() {
        found.push(q)
      }
    }
  }
  if doubt {
    raise NotCovered("finding the face `\{elided(p.face)}` again")
  }
  guard found is [first, .. rest] else {
    if self.finder.unsure(p.face) {
      raise NotCovered("finding the face `\{elided(p.face)}` again")
    }
    raise gone_face(p.face)
  }
  if rest.is_empty() {
    return first
  }
  let mut best = (
    first.distance(face_distances(first.table.brep, p.pick)),
    first,
  )
  for q in rest {
    let d = q.distance(face_distances(q.table.brep, p.pick))
    if d < best.0 {
      best = (d, q)
    }
  }
  best.1
}

///|
fn Patch::wall_plane(
  self : Patch,
  name : String,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  guard self.plane() is Some(plane) else {
    raise Invalid(
      "joint origin: face `\{name}` is not planar; center takes two planar faces",
    )
  }
  plane
}

///|
/// `at` moved onto the plane midway between two parallel ones (`midway`).
fn midway(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
  at : @values.Vec3,
) -> @values.Vec3? {
  guard @geom.directed_unit(b.1) is Some(axis) &&
    @geom.directed_unit(a.1) is Some(n) &&
    n.cross(axis).len() <= 1.0e-9 else {
    return None
  }
  let first = (a.0 - at).dot(axis)
  let second = (b.0 - at).dot(axis)
  Some(at + b.1.scale((first + second) * 0.5))
}

///|
/// The frame of an origin that needs the model, in the coordinates of its part
/// (`resolve_snap`).
fn Seats::frame(
  self : Seats,
  setting : @joints.Setting,
  o : @joints.Origin,
) -> @joints.Mat raise Failure {
  let comp = setting.component_of(o.part()) catch { e => raise from_joint(e) }
  let snap = o.snap
  let strict = snap.strict_alignment()
  let made = match snap {
    FaceCenter(pick~, face~, x~) => {
      let (c, n) = match face {
        None => self.nearest_plane(comp, pick)
        Some(name) => {
          let seat = self.named(comp, pick, name)
          match seat.middle() {
            Some(cn) => cn
            None =>
              match seat.patch.wall() {
                Some(wall) => {
                  let end = wall.at_end(
                    wall.end_near(pick, seat.patch.table.size),
                  )
                  (end.centre, end.z)
                }
                None => {
                  if seat.patch.surface() is Some(Round(_, _, _)) {
                    raise NotCovered(
                      "a joint at the slanted end of a round face",
                    )
                  }
                  raise Invalid(
                    "joint origin: face `\{name}` is not planar or round",
                  )
                }
              }
          }
        }
      }
      @joints.frame(c, n, self.x_axis(comp, x, c), strict_x=strict)
    }
    CircleCenter(pick~, face~, end~, x~) => {
      let r = self.round_end(comp, pick, face, end)
      @joints.frame(
        r.centre,
        r.z,
        self.x_axis(comp, x, r.centre),
        strict_x=strict,
      )
    }
    Edge(..) => Some(self.edge_frame(comp, snap))
    Plane(plane~, pick~, x~) => {
      let (kind, fields) = reference(Some(plane))
      if kind == "construction" {
        let id = whole(fields.get("feature")).unwrap_or(0)
        guard self.run.document.feature(id) is Some(f) && f.component == comp else {
          raise Unknown(
            "construction plane is not on this component (occurrence \{o.part()})",
          )
        }
        let at = self.run.plane(self.finder.f, Some(plane), 0)
        // Made, it is taken as it came out, whatever has been rolled back since.
        if at.stored || self.made(id) is None {
          raise NotCovered("a joint on `\{f.name}`")
        }
        let at = at.plane
        guard at.normal().normalized() is Some(n) else {
          raise degenerate_origin(snap)
        }
        let origin = match pick {
          Some(p) => p - n.scale((p - at.origin).dot(n))
          None => at.origin
        }
        let x = match x {
          Some(_) => self.x_axis(comp, x, origin)
          None => Some(at.x)
        }
        @joints.frame(origin, n, x, strict_x=strict)
      } else if x is Some(Direction(_)) || x is None {
        raise NotCovered("a joint on a plane like this")
      } else {
        // Where the plane is without the turn, then turned.
        let plain = setting.on_part({ ..o, snap: Plane(plane~, pick~, x=None), }) catch {
          e => raise from_joint(e)
        }
        let at = plain.axis(3)
        @joints.frame(
          at,
          plain.axis(2),
          self.x_axis(comp, x, at),
          strict_x=strict,
        )
      }
    }
    Axis(axis~, pick~, x~) => {
      let (origin, dir) = match axis {
        { "type": "construction", "feature": id, .. } => {
          let id = whole(Some(id)).unwrap_or(0)
          let label = self.run.label(id)
          guard self.made(id) is Some(made) else {
            raise Unknown("construction axis `\{label}`")
          }
          guard made.geometry is Axis(line, sure) else {
            raise Invalid("construction `\{label}` is not an axis")
          }
          if made.component != comp {
            raise Unknown("construction axis `\{label}` in this component")
          }
          if !sure && !self.run.along_a_cylinder(id) {
            raise NotCovered("telling which way a construction axis points")
          }
          (line.origin, line.dir)
        }
        { "type": "geo", .. } =>
          raise NotCovered("a joint on the axis of an edge or a face")
        String(name) => raise Unknown("axis `\{name}`")
        _ => {
          if x is Some(Direction(_)) || x is None {
            raise NotCovered("a joint on an axis like this")
          }
          let plain = setting.on_part({ ..o, snap: Axis(axis~, pick~, x=None), }) catch {
            e => raise from_joint(e)
          }
          (plain.axis(3), plain.axis(2))
        }
      }
      guard dir.normalized() is Some(z) else { raise degenerate_origin(snap) }
      let origin = match pick {
        Some(p) => origin + z.scale((p - origin).dot(z))
        None => origin
      }
      @joints.frame(origin, z, self.x_axis(comp, x, origin), strict_x=strict)
    }
    SketchPoint(sketch~, point~, x~) => {
      let ss = self.sketch(sketch, comp, o.part())
      guard ss.sketch.resolve_point(point) is Some(i) &&
        ss.sketch.point(i) is Some(p) else {
        raise Unknown("sketch `\{ss.name}` has no point `\{point}`")
      }
      let origin = ss.plane.to_world(p)
      guard ss.plane.normal().normalized() is Some(z) else {
        raise degenerate_origin(snap)
      }
      let x = match x {
        Some(_) => self.x_axis(comp, x, origin)
        None => Some(ss.plane.x)
      }
      @joints.frame(origin, z, x, strict_x=strict)
    }
    BetweenFaces(a~, b~, snap=inner) => {
      let (a, b) = walls_in_order(a, b)
      let (fa, fb) = (self.wall(comp, a), self.wall(comp, b))
      if fa.same(fb) {
        raise Invalid("center takes two different faces")
      }
      let pa = fa.wall_plane(a.face)
      let pb = fb.wall_plane(b.face)
      let (at, x, strict) = match inner {
        None => ((a.pick + b.pick).scale(0.5), None, false)
        Some(BetweenFaces(..)) =>
          raise Invalid(
            "between-faces snap cannot nest another between-faces reference",
          )
        Some(inner) => {
          let m = setting.on_part({ ..o, snap: inner, }) catch {
            NotCovered(_) => self.frame(setting, { ..o, snap: inner, })
            e => raise from_joint(e)
          }
          (m.axis(3), Some(m.axis(0)), inner.strict_alignment())
        }
      }
      guard midway(pa, pb, at) is Some(mid) else {
        raise Invalid(
          "center takes two parallel faces; for faces that meet at an angle, construct.plane.midplane makes the bisector",
        )
      }
      @joints.frame(mid, pb.1, x, strict_x=strict)
    }
    _ => raise NotCovered("a joint origin like this")
  }
  guard made is Some(m) else { raise degenerate_origin(snap) }
  m
}

///|
/// An edge along which points are taken at the middle of, or `None` where it goes all round:
/// here such an edge is two halves.
fn EdgeTable::polyline(
  self : EdgeTable,
  edge : Int32,
) -> Array[@values.Vec3] raise Failure {
  let curve = self.brep.edges[edge]
  if curve.parameters() is Line(..) {
    let (a, b) = curve.interval
    return [curve_point(curve, a), curve_point(curve, b)]
  }
  if self.halved(edge) {
    raise NotCovered("a joint in the middle of a round edge")
  }
  @tess.edge_curve_points(
    self.brep,
    edge,
    @tess.Spec::Display(Normal).tolerance(self.size),
    self.size,
  ) catch {
    e => raise NotCovered("following an edge (\{e.message()})")
  }
}

///|
/// Whether an edge is one half of a circle, or goes all round.
fn EdgeTable::halved(self : EdgeTable, edge : Int32) -> Bool {
  let ends = self.ends(edge)
  guard ends is [p, q] else { return true }
  if (p - q).len() <= 1.0e-9 * fmax(self.size, 1.0) {
    return true
  }
  for i in 0..<self.names.length() {
    if i != edge && self.names[i] == self.names[edge] {
      if self.ends(i) is [r, s] &&
        (
          ((r - p).len() < 1.0e-9 && (s - q).len() < 1.0e-9) ||
          ((r - q).len() < 1.0e-9 && (s - p).len() < 1.0e-9)
        ) {
        return true
      }
    }
  }
  false
}

///|
/// A body's size as SolidCraft measures it: the diagonal of the box of its vertices and of three
/// points along each edge (`span_of`). The halves of a whole circle count as the one edge they
/// are there, with the points at its quarters.
fn EdgeTable::span(self : EdgeTable) -> Double {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  let add = (p : @values.Vec3) => {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  for v in self.brep.vertices {
    add(v.point)
  }
  for i, edge in self.brep.edges {
    let (t0, t1) = edge.interval
    let half = !(edge.curve is Line(..)) &&
      self.halved(i) &&
      gap(curve_point(edge, t0), curve_point(edge, t1)) > 1.0e-9
    for k in (if half { [2.0] } else { [1.0, 2.0, 3.0] }) {
      add(curve_point(edge, t0 + (t1 - t0) * k / 4.0))
    }
  }
  let d = (hi - lo).len()
  if @values.is_finite(d) {
    d
  } else {
    0.0
  }
}

///|
/// Whether a construction axis is that of the wall a cylinder or a cone made, whose sense is
/// SolidCraft's: measured on 234 joints in 0.70.0. The sense of others isn't known here.
fn Run::along_a_cylinder(self : Run, axis : UInt64) -> Bool {
  guard self.document.feature(axis)
    is Some(
      {
        fields: {
          "def": {
            "type": "through_face",
            "face": { "type": "face", "name": String(name), .. },
            ..
          },
          ..
        },
        ..
      },
    ) else {
    return false
  }
  guard name.strip_prefix("F") is Some(rest) &&
    rest.strip_suffix(":side") is Some(id) &&
    all_digits(id) else {
    return false
  }
  let id = @string.parse_uint64(id.to_owned()) catch { _ => return false }
  self.document.feature(id) is Some({ kind: "cylinder" | "cone", .. })
}

///|
fn gap(p : @values.Vec3, q : @values.Vec3) -> Double {
  (p - q).len()
}

///|
/// The middle of a polyline and the way it runs there (`middle`).
fn middle_of(e : ArrayView[@values.Vec3]) -> (@values.Vec3, @values.Vec3)? {
  let mut total = 0.0
  for i in 1..<e.length() {
    total += gap(e[i - 1], e[i])
  }
  let mut run = 0.0
  for i in 1..<e.length() {
    let (p, q) = (e[i - 1], e[i])
    let l = gap(p, q)
    if l > 0.0 && run + l >= total / 2.0 {
      let t = (total / 2.0 - run) / l
      return Some((p + (q - p).scale(t), (q - p).scale(1.0 / l)))
    }
    run += l
  }
  None
}

///|
/// The way an edge leaves its end at `p` (`leaving`).
fn leaving_end(
  e : ArrayView[@values.Vec3],
  p : @values.Vec3,
  tol : Double,
) -> @values.Vec3? {
  let (first, last) = (e[0], e[e.length() - 1])
  if gap(first, p) <= tol {
    for q in e {
      if gap(q, first) > tol * 0.5 {
        return (q - first).normalized()
      }
    }
  } else if gap(last, p) <= tol {
    for i in 0..<e.length() {
      let q = e[e.length() - 1 - i]
      if gap(q, last) > tol * 0.5 {
        return (q - last).normalized()
      }
    }
  }
  None
}

///|
/// The corner where two edges meet: an end of the first (`meeting`).
fn meeting(
  e : ArrayView[@values.Vec3],
  f : ArrayView[@values.Vec3],
  tol : Double,
) -> @values.Vec3? {
  let mut best : (Double, @values.Vec3)? = None
  for a in [e[0], e[e.length() - 1]] {
    for b in [f[0], f[f.length() - 1]] {
      let d = gap(a, b)
      if d <= tol && !(best is Some((other, _)) && other <= d) {
        best = Some((d, a))
      }
    }
  }
  best.map(x => x.1)
}

///|
/// The edge of a body nearest a point, and how far it is.
fn EdgeTable::nearest_edge(
  self : EdgeTable,
  p : @values.Vec3,
) -> (Double, Int32)? {
  let mut best : (Double, Int32)? = None
  for i in 0..<self.brep.edges.length() {
    // Between the halves of a face there is no edge in the original.
    if self.sides[i] is [a, b] && a != b && self.joins_halves(a, b) {
      continue
    }
    let d = self.distance(i, p)
    if !(best is Some((other, _)) && other <= d) {
      best = Some((d, i))
    }
  }
  best
}

///|
/// The edge of a body nearest a point, within reach of it.
fn EdgeTable::edge_at(self : EdgeTable, p : @values.Vec3) -> Int32? {
  match self.nearest_edge(p) {
    Some((d, i)) if d <= self.reach() => Some(i)
    _ => None
  }
}

///|
/// Whether two faces are halves of one: of the same name, on the same round surface.
fn EdgeTable::joins_halves(self : EdgeTable, a : Int32, b : Int32) -> Bool {
  self.faces[a].name == self.faces[b].name &&
  !(analytic_of(self.brep.faces[a].surface) is Some(Flat(_, _)))
}

///|
/// The flat face beside an edge that an origin on it sits on: the one named, else the larger
/// (`face_of`). Its place, the way it faces and the middle of its area.
fn Seats::face_beside(
  self : Seats,
  body : Int32,
  edge : Int32,
  name : String?,
  pick : @values.Vec3,
) -> (Int32, @values.Vec3, @values.Vec3) raise Failure {
  let table = self.finder.table(body)
  let beside = table.sides[edge]
  let flat = (i : Int32) => {
    let q : Patch = { body, table, faces: [i], }
    guard q.plane() is Some((_, n)) else { return None }
    let (area, c) = @tess.face_centre(table.brep, i) catch {
      e => raise Failure::NotCovered("measuring a face (\{e.message()})")
    }
    Some((i, n, c, area))
  }
  let mut chosen = None
  match name {
    Some(name) => {
      let i = match self.finder.among([body], name, pick) {
        At(_, i) => i
        _ => {
          if self.finder.unsure(name) {
            raise NotCovered("finding the face `\{elided(name)}` again")
          }
          raise gone_face(name)
        }
      }
      if !beside.contains(i) {
        raise Invalid(
          "joint origin: the face `\{name}` no longer meets its edge (edit the joint to pick again)",
        )
      }
      chosen = flat(i)
    }
    None =>
      for i in beside {
        guard flat(i) is Some(own) else { continue }
        if chosen is Some((_, _, _, area)) {
          // Of equal ones SolidCraft takes the last its kernel lists, which isn't known here.
          if (area - own.3).abs() <= 1.0e-9 * area {
            raise NotCovered(
              "a joint on an edge between two faces of one size, neither of them named",
            )
          }
          if area > own.3 {
            continue
          }
        }
        chosen = Some(own)
      }
  }
  guard chosen is Some((i, n, c, _)) else {
    raise Invalid("joint origin: no planar face beside that edge")
  }
  (i, n, c)
}

///|
/// The edge a name finds on one body, or the one at the pick (`edge_index`).
fn Seats::edge_index(
  self : Seats,
  body : Int32,
  name : String?,
  pick : @values.Vec3,
) -> Int32? raise Failure {
  let table = self.finder.table(body)
  guard name is Some(name) else { return table.edge_at(pick) }
  // A joint has no notes to say that it goes by the pick.
  let (found, said) = overhearing(() => {
    table.of_former_band(name, pick, table.locate_named(name, pick))
  })
  match found {
    One(_) if !said.is_empty() =>
      raise NotCovered("finding the edge `\{elided(name)}` again")
    One(hit) => Some(hit.edge)
    Unsure => raise NotCovered("finding the edge `\{elided(name)}` again")
    _ => None
  }
}

///|
/// The frame of an origin on an edge (`edge_frame`).
fn Seats::edge_frame(
  self : Seats,
  component : UInt64,
  snap : @joints.Snap,
) -> @joints.Mat raise Failure {
  guard snap is Edge(pick~, edge~, face~, corner~, axis~) else {
    raise Invalid("not an edge origin")
  }
  let bad = Failure::Invalid("joint origin: degenerate frame")
  let gone = (name : String) => {
    Failure::Invalid(
      "joint origin: the edge `\{name}` no longer exists (edit the joint to pick again)",
    )
  }
  let mut found = None
  for b in self.bodies(component) {
    if self.edge_index(b, edge, pick) is Some(i) {
      found = Some((b, i))
      break
    }
  }
  guard found is Some((b, i)) else {
    raise match edge {
      Some(name) => gone(name)
      None => Invalid("joint origin: no edge there")
    }
  }
  let table = self.finder.table(b)
  let (_, z, centroid) = self.face_beside(b, i, face, pick)
  let e = table.polyline(i)
  let flat = (v : @values.Vec3) => (v - z.scale(v.dot(z))).normalized()
  let own = match corner {
    None => {
      guard middle_of(e) is Some((mid, along)) else { raise bad }
      let to = centroid - mid
      let y = flat(to - along.scale(to.dot(along))).unwrap_or(z.cross(along))
      @joints.frame(mid, z, Some(y.cross(z)))
    }
    Some(other) => {
      guard self.edge_index(b, corner, pick) is Some(j) && j != i else {
        raise gone(other)
      }
      let f = table.polyline(j)
      let tol = table.reach()
      guard meeting(e, f, tol) is Some(at) else {
        raise Invalid(
          "joint origin: its edges no longer meet at a corner (`\{other}`)",
        )
      }
      let away = (g : Array[@values.Vec3]) => {
        match leaving_end(g, at, tol) {
          Some(v) => flat(v)
          None => None
        }
      }
      guard away(e) is Some(de) && away(f) is Some(df) else { raise bad }
      @joints.frame(
        at,
        z,
        Some(if z.dot(de.cross(df)) >= 0.0 { de } else { df }),
      )
    }
  }
  guard own is Some(own) else { raise bad }
  let z = match axis {
    None => return own
    Some(Fixed(want)) => want
    Some(Along(want)) => {
      guard (e[e.length() - 1] - e[0]).normalized() is Some(run) else {
        raise bad
      }
      if run.dot(want) < 0.0 {
        -run
      } else {
        run
      }
    }
  }
  guard @joints.frame(own.axis(3), z, None) is Some(m) else { raise bad }
  m
}

///|
/// The origin an edge picked at `pick` is kept as: on the flat face holding `on`, else the larger
/// one beside it, at the middle of the edge or at the end nearest `corner` (`edge_snap`).
fn Seats::edge_snap(
  self : Seats,
  component : UInt64,
  pick : @values.Vec3,
  on : @values.Vec3?,
  corner : @values.Vec3?,
) -> @joints.Snap raise Failure {
  let mut found = None
  for b in self.bodies(component) {
    if self.finder.table(b).edge_at(pick) is Some(i) {
      found = Some((b, i))
      break
    }
  }
  guard found is Some((b, i)) else {
    raise Invalid("joint origin: no edge there")
  }
  let table = self.finder.table(b)
  let face = match on {
    Some(p) => {
      let far = face_distances(table.brep, p)
      let mut near = None
      for k, d in far {
        if d <= on_reach(table.size) &&
          !(near is Some((other, _)) && other <= d) {
          near = Some((d, k))
        }
      }
      guard near is Some((_, k)) else {
        raise Invalid("joint origin: `on` is not on a face of that body")
      }
      if !table.sides[i].contains(k) {
        raise Invalid("joint origin: `on` picks a face the edge doesn't bound")
      }
      k
    }
    None => self.face_beside(b, i, None, pick).0
  }
  let other = match corner {
    None => None
    Some(c) => {
      let e = table.polyline(i)
      let end = if gap(e[0], c) <= gap(e[e.length() - 1], c) {
        e[0]
      } else {
        e[e.length() - 1]
      }
      let mut other = None
      for j in 0..<table.sides.length() {
        if j != i &&
          table.sides[j].contains(face) &&
          table.ends(j).any(p => gap(p, end) <= table.reach()) {
          other = Some(j)
          break
        }
      }
      guard other is Some(j) else {
        raise Invalid(
          "joint origin: no other edge of the face meets that end (a round edge has no corner)",
        )
      }
      if table.names[j] == "" {
        raise Invalid("joint origin: the corner's other edge has no name")
      }
      Some(table.names[j])
    }
  }
  let kept = (name : String) => if name == "" { None } else { Some(name) }
  Edge(
    pick~,
    edge=kept(table.names[i]),
    face=kept(table.faces[face].name),
    corner=other,
    axis=None,
  )
}

///|
/// An edge's origin with a z of its own: along the edge where it runs that way (`edge_axis`).
fn Seats::edge_axis(
  self : Seats,
  component : UInt64,
  snap : @joints.Snap,
  z : @values.Vec3,
) -> @joints.Snap raise Failure {
  guard snap is Edge(pick~, edge~, face~, corner~, ..) else { return snap }
  let along = @joints.Snap::Edge(
    pick~,
    edge~,
    face~,
    corner~,
    axis=Some(Along(z)),
  )
  let runs = try {
    let m = self.edge_frame(component, along)
    z.normalized() is Some(z) && m.axis(2).dot(z) > 1.0 - 1.0e-9
  } catch {
    NotCovered(why) => raise NotCovered(why)
    _ => false
  }
  if runs {
    along
  } else {
    Edge(pick~, edge~, face~, corner~, axis=Some(Fixed(z)))
  }
}

// A wall pulled out of a side of a hole in a refined Form, apart from the finest cage: it stands on
// the edge of the patch. Ported from `crates/feature-forms/src/hierarchy/trim_attachment.rs`,
// `ribbon.rs` and `trim_wall.rs`.

///|
/// A side of a leaf next to a deleted one.
#derive(Eq)
pub(all) struct TrimSide {
  /// The way round that the leaf has it.
  edge : (Int32, Int32)
  /// The face that it is a side of.
  owner : Int32
  /// The face of the base that it is on.
  root : Int32
  /// Its ends on the patch of that, 0 to 1.
  uv : ((Double, Double), (Double, Double))
}

///|
#derive(Eq)
pub(all) struct TrimWall {
  side : TrimSide
  /// From its foot to its rim.
  delta : @values.Vec3
}

///|
const MAX_TRIM_SIDES : Int32 = 256

///|
/// Which face has each of the edges, and the way round.
fn Layout::sides_of(
  self : Layout,
  keys : Map[Int64, Unit],
) -> Map[Int64, (Int32, (Int32, Int32))] raise FormError {
  let out : Map[Int64, (Int32, (Int32, Int32))] = Map([])
  for owner, face in self.faces {
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      let k = key(a, b)
      if keys.contains(k) {
        if out.contains(k) {
          refuse("select a boundary of the visible Form")
        }
        out[k] = (owner, (a, b))
      }
    }
  }
  out
}

///|
/// Where sides of holes in the shown faces are on the patches of the base. A side of the base's own
/// openings is none: it takes an ordinary wall.
pub fn Hierarchy::trim_sides(
  self : Hierarchy,
  selected : Array[(Int32, Int32)],
) -> Array[TrimSide] raise FormError {
  if selected.is_empty() || selected.length() > MAX_TRIM_SIDES {
    refuse("select 1..256 distinct trim edges")
  }
  if !self.extrusions.is_empty() {
    refuse("trim attachment requires the original fitted root charts")
  }
  if self.has_local_sharpness() {
    refuse("trim attachment requires a source without local crease overrides")
  }
  let keys : Map[Int64, Unit] = Map([])
  for e in selected {
    keys[key(e.0, e.1)] = ()
  }
  if keys.length() != selected.length() {
    refuse("select distinct trim edges")
  }
  let raw = self.raw_layout()
  let shown = if self.dissolved_edges.is_empty() { raw } else { self.layout() }
  let visible = shown.sides_of(keys)
  let source = raw.sides_of(keys)
  // Of each piece of the edges the cells beside it: deleted ones and shown ones.
  let uses : Map[Int64, (Int32, Int32)] = Map([])
  for k, _ in keys {
    let (a, b) = ends(k)
    guard shown.path(a, b) is Some(path) && path.length() >= 2 else {
      refuse("missing trim edge path")
    }
    for i in 1..<path.length() {
      uses[key(path[i - 1], path[i])] = (0, 0)
    }
  }
  let cage = self.evaluate()
  if cage.faces.length() != raw.owners.length() {
    refuse("trim ownership disagrees with the evaluator")
  }
  for cell, face in cage.faces {
    for i, a in face {
      let k = key(a, face[(i + 1) % face.length()])
      if uses.get(k) is Some((hidden, seen)) {
        uses[k] = if raw.owners[cell] >= 0 {
          (hidden, seen + 1)
        } else {
          (hidden + 1, seen)
        }
      }
    }
  }
  if uses.values().any(n => n != (1, 1)) {
    refuse(
      "trim attachment needs one visible cell and one hidden stencil cell per segment",
    )
  }
  let places : Map[Int64, (Double, Double)] = Map([])
  let scale = GRID.to_double()
  for k, vertex in self.locations().at {
    let (root, u, v) = from_grid_key(k)
    places[(root.to_int64() << 32) | vertex.to_int64()] = (
      u.to_double() / scale,
      v.to_double() / scale,
    )
  }
  selected.map(e => {
    let k = key(e.0, e.1)
    guard source.get(k) is Some((leaf, _)) else {
      refuse("missing active trim leaf")
    }
    guard visible.get(k) is Some((owner, edge)) else {
      refuse("missing visible trim owner")
    }
    let root = self.leaves[leaf].root
    let place = (vertex : Int32) => {
      match places.get((root.to_int64() << 32) | vertex.to_int64()) {
        Some(p) => p
        None => refuse("missing trim boundary parameter")
      }
    }
    { edge, owner, root, uv: (place(edge.0), place(edge.1)), }
  })
}

///|
/// The wall's own surface: the piece of the patch's line, the other way round, drawn along `delta`.
pub fn TrimWall::patch(
  self : TrimWall,
  skin : @nurbs.NurbsSurface,
) -> @nurbs.NurbsSurface raise FormError {
  check_wall_move(self.delta)
  let (a, b) = self.side.uv
  let (from, to, at, dir, degree) = if a.0 != b.0 && a.1 == b.1 {
    (a.0, b.0, a.1, @nurbs.Dir::S, skin.degree().0)
  } else if a.0 == b.0 && a.1 != b.1 {
    (a.1, b.1, a.0, @nurbs.Dir::T, skin.degree().1)
  } else {
    refuse("trim extrusion requires an isoparametric segment")
  }
  let (lo, hi) = @cmp.minmax(from, to)
  let (knots, seam) = skin.iso_curve_segment(dir, at, (lo, hi)) catch {
    e => refuse(e.to_string())
  }
  let mut run = 0
  for i in (degree + 1)..<seam.length() {
    run = if i > degree + 1 && knots[i] == knots[i - 1] { run + 1 } else { 1 }
    if run >= degree {
      refuse("trim extrusion requires a smooth seam spline")
    }
  }
  if from < to {
    seam.rev_in_place()
    knots.rev_in_place()
    for i, k in knots {
      knots[i] = hi - (k - lo)
    }
  }
  let d = self.delta
  check_transverse(seam, d)
  let points = [
    ..seam,
    ..seam.map(p => {
      ..p,
      x: p.x + d.x * p.w,
      y: p.y + d.y * p.w,
      z: p.z + d.z * p.w,
    }),
  ]
  if !points.all(p => {
      p.w > 0.0 && bounded(@values.vec3(p.x / p.w, p.y / p.w, p.z / p.w))
    }) {
    refuse("a trim wall must remain within 100000 mm")
  }
  @nurbs.NurbsSurface::from_homogeneous(
    (degree, 1),
    (knots, [0.0, 0.0, 1.0, 1.0]),
    points,
  ) catch {
    e => refuse(e.to_string())
  }
}

///|
/// Refuses a wall whose seam doesn't run steadily across the direction it is drawn in: it would fold.
fn check_transverse(
  seam : Array[@geom.HPoint],
  delta : @values.Vec3,
) -> Unit raise FormError {
  let refuse = (why : String) => refuse("form cage: invalid input: \{why}")
  let along = delta.scale(1.0 / delta.length())
  let points = seam.map(p => @values.vec3(p.x / p.w, p.y / p.w, p.z / p.w))
  let chord = points[points.length() - 1] - points[0]
  let across = chord - along.scale(chord.dot(along))
  let length = across.length()
  if !(length.is_finite() && length > 1.0e-9) {
    refuse("trim extrusion runs along the seam")
  }
  for i in 1..<points.length() {
    if !((points[i] - points[i - 1]).dot(across) / length > 1.0e-12) {
      refuse("trim extrusion needs a regular transverse seam")
    }
  }
}

///|
fn check_wall_move(delta : @values.Vec3) -> Unit raise FormError {
  if !bounded(delta) || delta.length() < 1.0e-9 {
    refuse("a trim wall needs a finite nonzero direction within 100000 mm")
  }
}

///|
pub fn Hierarchy::has_trim_wall(self : Hierarchy) -> Bool {
  self.trim_wall is Some(_)
}

///|
/// Refused when the wall doesn't stand where it is saved.
pub fn Hierarchy::validated_trim_wall(
  self : Hierarchy,
) -> TrimWall? raise FormError {
  guard self.trim_wall is Some(wall) else { return None }
  check_wall_move(wall.delta)
  if self.trim_sides([wall.side.edge]) != [wall.side] {
    refuse("saved trim wall does not match its active chart boundary")
  }
  Some(wall)
}

///|
fn Hierarchy::check_no_trim_wall(self : Hierarchy) -> Unit raise FormError {
  if self.has_trim_wall() {
    refuse("remove the derived trim wall before changing its source topology")
  }
}

///|
/// Walls on free edges as `extrude_edges` makes them, or one on a side of a hole. With the edges that
/// moved.
pub fn Hierarchy::extend_edges(
  self : Hierarchy,
  edges : Array[(Int32, Int32)],
  delta : @values.Vec3,
) -> (Hierarchy, Array[(Int32, Int32)]) raise FormError {
  if self.has_quad_cap() {
    refuse("edge extrusion on a capped hierarchy is not supported yet")
  }
  self.check_no_trim_wall()
  self.extrude_edges(edges, delta) catch {
    ordinary => {
      guard edges.length() == 1 else { raise ordinary }
      let sides = self.trim_sides(edges) catch { _ => raise ordinary }
      check_wall_move(delta)
      let first = self.evaluate().points.length()
      (
        { ..self, trim_wall: Some({ side: sides[0], delta, }), },
        [(first, first + 1)],
      )
    }
  }
}

///|
/// The wall's rim moved.
pub fn Hierarchy::move_trim_rim(
  self : Hierarchy,
  by : @values.Vec3,
) -> Hierarchy raise FormError {
  guard self.trim_wall is Some(wall) else {
    refuse("missing derived trim wall")
  }
  let delta = wall.delta + by
  check_wall_move(delta)
  { ..self, trim_wall: Some({ ..wall, delta, }), }
}

///|
/// The surface and the faces with the wall: its rim has two points of its own after those of the cage,
/// and it is the last face.
fn TrimWall::shown(
  self : TrimWall,
  surface : SurfacePreview,
  logical : Cage,
) -> (SurfacePreview, Cage) raise FormError {
  let (a, b) = self.side.edge
  guard surface.boundaries.iter().find_first(s => s.0 == ends(key(a, b)))
    is Some((edge, path)) else {
    refuse("missing trim preview path")
  }
  if path.length() < 2 || surface.vertices.length() != logical.points.length() {
    refuse("trim preview control slots disagree with the active skin")
  }
  // From `b` to `a`, as the wall goes round.
  let foot = if edge.0 == a { path.rev() } else { path.copy() }
  let rim = foot.map(p => p + self.delta)
  let last = foot.length() - 1
  let first : Int32 = logical.points.length()
  let mesh = surface.mesh
  let positions = mesh.positions.copy()
  let normals = mesh.normals.copy()
  let triangles = mesh.triangles.copy()
  let tri_face = mesh.tri_face.copy()
  let owner = logical.faces.length().reinterpret_as_uint()
  for i, p in foot {
    let along = foot[@cmp.minimum(i + 1, last)] - foot[@cmp.maximum(i - 1, 0)]
    let normal = unit(along.cross(self.delta)).unwrap_or(@values.vec3(0, 0, 1))
    let at = positions.length().reinterpret_as_uint()
    positions.push(p)
    positions.push(rim[i])
    normals.push(normal)
    normals.push(normal)
    if i > 0 {
      triangles.push((at - 2, at, at + 1))
      triangles.push((at - 2, at + 1, at - 1))
      tri_face.push(owner)
      tri_face.push(owner)
    }
  }
  let (c, d) = (first, first + 1)
  (
    {
      mesh: { ..mesh, positions, normals, triangles, tri_face, },
      vertices: [..surface.vertices, rim[last], rim[0]],
      boundaries: [
        ..surface.boundaries,
        ((c, d), rim.rev()),
        ((a, c), [foot[last], rim[last]]),
        ((b, d), [foot[0], rim[0]]),
      ],
    },
    Cage::new(
      [
        ..logical.points,
        logical.point(a) + self.delta,
        logical.point(b) + self.delta,
      ],
      [..logical.faces, [b, a, c, d]],
    ),
  )
}

///|
fn TrimWall::to_json(self : TrimWall) -> Json {
  let { edge, owner, root, uv, } = self.side
  let place = (p : (Double, Double)) => {
    Json::array([Json::number(p.0), Json::number(p.1)])
  }
  let side = Map([
    ("edge", indices_json([edge.0, edge.1])),
    ("owner", whole_json(owner)),
    ("root", whole_json(root)),
    ("uv", Json::array([place(uv.0), place(uv.1)])),
  ])
  Json::object(
    Map([("attachment", Json::object(side)), ("delta", point_json(self.delta))]),
  )
}

///|
fn TrimWall::of_json(json : Json) -> TrimWall raise FormError {
  let what = "trim wall"
  let o = fields(Some(json), what, ["attachment", "delta"])
  let side = fields(o.get("attachment"), what, ["edge", "owner", "root", "uv"])
  guard side.get("edge") is Some([a, b]) &&
    side.get("uv")
    is Some(
      [[Number(u0, ..), Number(v0, ..)], [Number(u1, ..), Number(v1, ..)]],
    ) &&
    o.get("delta") is Some(delta) else {
    unreadable(what)
  }
  {
    side: {
      edge: (whole(a, what), whole(b, what)),
      owner: whole_of(side.get("owner"), what),
      root: whole_of(side.get("root"), what),
      uv: ((u0, v0), (u1, v1)),
    },
    delta: vector_of(delta, what),
  }
}

// A free side of a face of a refined Form collapsed to its middle: the face becomes a triangle on the
// same surface. Ported from `crates/feature-forms/src/hierarchy/topology.rs`.

///|
/// Where a side is collapsed.
#derive(Eq)
pub(all) struct Collapse {
  /// The points that the side ran between, in order. They can't be picked any more.
  endpoints : (Int32, Int32)
  face : Int32
  /// The face of the base that it is on.
  root : Int32
  /// The face across the side that stays.
  neighbor : Int32
  /// The point in the middle of the side.
  point : Int32
  /// The triangle, from that point on.
  boundary : Array[Int32]
  /// Where its corners are on the face of the base, 0 to 1.
  parameters : Array[(Double, Double)]
}

///|
/// The two edges that the triangle has got.
fn Collapse::diagonals(self : Collapse) -> Array[(Int32, Int32)] {
  [
    @cmp.minmax(self.point, self.boundary[1]),
    @cmp.minmax(self.point, self.boundary[2]),
  ]
}

///|
pub fn Hierarchy::has_collapse(self : Hierarchy) -> Bool {
  self.collapse is Some(_)
}

///|
/// Whether the point was an end of a side that is collapsed.
fn Hierarchy::is_retired(self : Hierarchy, id : Int32) -> Bool {
  self.collapse is Some(c) && (c.endpoints.0 == id || c.endpoints.1 == id)
}

///|
fn Hierarchy::can_have_collapse(self : Hierarchy) -> Bool {
  self.depth > 0 &&
  !self.has_trim_wall() &&
  self.extrusions.is_empty() &&
  !self.has_quad_cap() &&
  self.detached_leaves.is_empty() &&
  self.dissolved_edges.is_empty()
}

///|
/// Collapse the free side between two points to its middle.
pub fn Hierarchy::collapse_side(
  self : Hierarchy,
  a : Int32,
  b : Int32,
) -> Hierarchy raise FormError {
  if self.has_collapse() || !self.can_have_collapse() {
    refuse("refined Collapse needs independent original leaf charts")
  }
  let site = self.collapse_between(self.skin_layout(), @cmp.minmax(a, b))
  let (_, _, counts) = self.tags_at(self.depth)
  guard counts.search_by(count => site.point < count) is Some(level) else {
    refuse("missing collapsed control level")
  }
  let controls = Map::from_iter(self.controls.iter())
  if !controls.contains(site.point) {
    controls[site.point] = level
  }
  { ..self, controls: controls_of(controls), collapse: Some(site), }
}

///|
/// Refused when it is no longer what the points say.
fn Hierarchy::check_collapse(
  self : Hierarchy,
  layout : Layout,
) -> Unit raise FormError {
  guard self.collapse is Some(site) else { return }
  if !self.can_have_collapse() || site.endpoints.0 >= site.endpoints.1 {
    refuse("invalid retained boundary Collapse source")
  }
  if self.collapse_between(layout, site.endpoints) != site ||
    self.control(site.point) is None {
    refuse("the retained Collapse changed its exact source ownership")
  }
}

///|
fn Hierarchy::collapse_between(
  self : Hierarchy,
  layout : Layout,
  ends : (Int32, Int32),
) -> Collapse raise FormError {
  let (a, b) = ends
  if a == b {
    refuse("select two distinct points on one complete free side")
  }
  let owners = []
  for id, face in layout.faces {
    if face.contains(a) || face.contains(b) {
      owners.push(id)
    }
  }
  guard owners is [owner] &&
    layout.faces[owner].contains(a) &&
    layout.faces[owner].contains(b) else {
    refuse("both Collapse endpoints must belong only to the same free leaf")
  }
  let corners = layout.faces[owner]
  if corners.length() != 4 {
    refuse("refined Collapse needs one quad with four complete logical sides")
  }
  let mut side = -1
  for i, corner in corners {
    if key(corner, corners[(i + 1) % 4]) == key(a, b) {
      side = i
      break
    }
  }
  if side < 0 {
    refuse("select adjacent points on the same free side")
  }
  let next = (side + 2) % 4
  let last = (side + 3) % 4
  let opposite = key(corners[next], corners[last])
  let beside = []
  for id, face in layout.faces {
    if id != owner {
      for i, x in face {
        if key(x, face[(i + 1) % face.length()]) == opposite {
          beside.push(id)
          break
        }
      }
    }
  }
  guard beside is [neighbor] else {
    refuse(
      "refined Collapse needs one unchanged neighbor across the opposite edge",
    )
  }
  guard layout.path(a, b) is Some(path) &&
    path.length() >= 3 &&
    path.length() % 2 == 1 else {
    refuse("the free Collapse side needs an existing midpoint station")
  }
  let point = path[path.length() / 2]
  if layout.faces.any(face => face.contains(point)) {
    refuse("the Collapse midpoint is already owned by visible material")
  }
  let leaf = self.leaves[owner]
  if !leaf.active {
    refuse("missing active Collapse chart")
  }
  let uv = leaf.corners()
  let scale = GRID.to_double()
  let place = (i : Int32) => {
    (uv[i].0.to_double() / scale, uv[i].1.to_double() / scale)
  }
  let (p, q) = (uv[side], uv[(side + 1) % 4])
  {
    endpoints: ends,
    face: owner,
    root: leaf.root,
    neighbor,
    point,
    boundary: [point, corners[next], corners[last]],
    parameters: [
      (
        (p.0 + q.0).to_double() / (2.0 * scale),
        (p.1 + q.1).to_double() / (2.0 * scale),
      ),
      place(next),
      place(last),
    ],
  }
}

///|
fn Collapse::to_json(self : Collapse) -> Json {
  let site = Map([
    ("face", whole_json(self.face)),
    ("root", whole_json(self.root)),
    ("retained_neighbor", whole_json(self.neighbor)),
    ("point", whole_json(self.point)),
    ("boundary", indices_json(self.boundary)),
    (
      "parameters",
      Json::array(
        self.parameters.map(p => {
          Json::array([Json::number(p.0), Json::number(p.1)])
        }),
      ),
    ),
  ])
  Json::object(
    Map([
      ("endpoints", indices_json([self.endpoints.0, self.endpoints.1])),
      ("site", Json::object(site)),
    ]),
  )
}

///|
fn Collapse::of_json(json : Json) -> Collapse raise FormError {
  let what = "collapsed side"
  let o = fields(Some(json), what, ["endpoints", "site"])
  let site = fields(o.get("site"), what, [
    "face", "root", "retained_neighbor", "point", "boundary", "parameters",
  ])
  guard o.get("endpoints") is Some([a, b]) &&
    site.get("boundary") is Some([p, q, r]) &&
    site.get("parameters") is Some([_, _, _]) else {
    unreadable(what)
  }
  {
    endpoints: (whole(a, what), whole(b, what)),
    face: whole_of(site.get("face"), what),
    root: whole_of(site.get("root"), what),
    neighbor: whole_of(site.get("retained_neighbor"), what),
    point: whole_of(site.get("point"), what),
    boundary: [whole(p, what), whole(q, what), whole(r, what)],
    parameters: list(site.get("parameters"), what, 3).map(p => {
      match p {
        [Number(u, ..), Number(v, ..)] => (u, v)
        _ => unreadable(what)
      }
    }),
  }
}

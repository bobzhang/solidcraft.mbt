// Placing a part as its mirror image (`crates/engine/src/cmd/component_mirror.rs`): what the
// design is to keep of it. The components package writes it down.

///|
/// A part's mirror image, before it is placed.
pub struct PartImage {
  /// The part's own axis it is turned over along: 0 for X, 1 for Y, 2 for Z.
  axis : Int32
  /// The plane through the middle of the part square to that axis, in the part's own frame: its
  /// origin and its two directions.
  middle : @values.Plane
  /// The reflection in it.
  own : Array[Array[Double]]
  /// Where the image goes within the parent of what it mirrors.
  place : Array[Array[Double]]
  /// The bodies of the part itself, without those of components in it.
  bodies : Array[String]
  /// The part is symmetric about that axis, but SolidCraft may say that it isn't: it compares a
  /// body joined with its own image, or one with a torus, only coarsely.
  doubtful : Bool
}

///|
/// Refuses parts that have no one place to mirror.
pub fn Model::check_mirrored(
  self : Model,
  sources : Array[UInt64],
) -> Unit raise @joints.JointError {
  let document = self.run.document
  let inactive = self.run.inactive_at(self.marker)
  let placements = document.placements(inactive)
  for source in sources {
    guard document.occurrences.iter().find_first(o => o.id == source) is Some(o) else {
      raise @joints.JointError::Invalid(
        "no component or occurrence `\{source}`",
      )
    }
    if inactive.contains(source) {
      raise @joints.JointError::Invalid(
        "`\{o.name}` is not placed now: its pattern is suppressed or rolled back, or the active configuration suppresses it",
      )
    }
    let mut placed = 0
    for _, places in placements {
      placed += places.iter().filter(p => p.0.last() == Some(source)).count()
    }
    if placed > 1 {
      raise @joints.JointError::Invalid(
        "\{o.name} is inside a component placed more than once: mirror that component instead",
      )
    }
  }
}

///|
/// The image of `source` in `plane`, a saved plane in the frame of the component `frame`. The part
/// itself is placed again, turned over along the axis it is symmetric about or, with `along`, along
/// that one; with `opposite` it is a part of the opposite hand, which any axis fits.
pub fn Model::part_image(
  self : Model,
  source : UInt64,
  plane : Json,
  frame : UInt64,
  opposite~ : Bool = false,
  along? : Int32,
) -> PartImage raise @joints.JointError {
  try {
    let document = self.run.document
    let seats = self.seats()
    let inactive = self.run.inactive_at(self.marker)
    guard document.occurrences.iter().find_first(o => o.id == source) is Some(o) else {
      raise Failure::Invalid("no component or occurrence `\{source}`")
    }
    if document.has_captures() {
      raise Failure::NotCovered(
        "mirroring a part of a design with captured positions",
      )
    }
    guard (seats.setting().worlds() catch { _ => Map([]) }).get(source)
      is Some(world) else {
      raise Failure::Invalid("occurrence transform")
    }
    let world : Placement = { columns: world.columns(), }
    guard document
      .component_transform(frame)
      .plane(self.run.mirror_plane(inactive, frame_of(frame), Some(plane), 0))
      is Some(across) else {
      raise Failure::Invalid("the mirror plane is degenerate")
    }
    let part = Numbering::new(document).components
      .get(o.component)
      .unwrap_or("")
    let box = match seats.shown_box(o.component, inactive) {
      Some(box) => box
      None => raise Failure::Invalid("\{o.name} has nothing to mirror")
    }
    let axes = [@values.vec3_x, @values.vec3_y, @values.vec3_z]
    let middle = (axis : Int32) => {
      guard plane_from_normal((box.lo + box.hi).scale(0.5), axes[axis])
        is Some(middle) else {
        raise Failure::Invalid("\{o.name} has nothing to mirror")
      }
      middle
    }
    // The part's own axes, the one most square to the mirror plane first.
    let n = across.normal()
    let off = axes.map(a => n.dot(world.vector(a)).abs())
    let order = [0, 1, 2]
    order.sort_by((a, b) => off[b].compare(off[a]))
    let axis = match along {
      Some(axis) => axis
      None if opposite => order[0]
      None => {
        let found = order
          .iter()
          .find_first(axis => {
            seats.is_symmetric(o.component, inactive, middle(axis)) catch {
              NotCovered(why) =>
                raise Failure::NotCovered(
                  "telling whether \{part} is symmetric (\{why}): say which of its own axes to turn it over along, X, Y or Z",
                )
              e => raise e
            }
          })
        match found {
          Some(axis) => axis
          None =>
            raise Failure::Invalid(
              "\{part} is not symmetric about its own X, Y or Z mid-plane, so another placement of it cannot show its mirror image: choose Opposite Hand (as: opposite_hand) for a new opposite-hand part, or give symmetry: X, Y or Z to place it anyway",
            )
        }
      }
    }
    let bodies = self.run.bodies
      .iter()
      .filter(b => b.component == o.component)
      .map(b => b.name)
      .to_array()
    if opposite {
      if document.occurrences.any(p => p.parent == o.component) {
        raise Failure::Invalid(
          "\{part} holds other components: mirror those, or place it as an instance (as: instance)",
        )
      }
      if bodies.is_empty() {
        raise Failure::Invalid("\{part} has no bodies to mirror")
      }
    }
    let middle = middle(axis)
    let own = Placement::reflection(middle)
    guard document.component_transform(o.parent).inverse() is Some(back) else {
      raise Failure::Invalid("the mirrored occurrence's parent is singular")
    }
    let place = back.times(
      Placement::reflection(across).times(world).times(own),
    )
    if !place.is_placement() {
      raise Failure::Invalid("the mirrored placement is not a rigid move")
    }
    let doubtful = !opposite &&
      along is None &&
      seats.has_doubtful_symmetry(o.component, inactive)
    {
      axis,
      middle,
      own: own.columns,
      place: place.columns,
      bodies,
      doubtful,
    }
  } catch {
    e => raise e.for_joint()
  }
}

///|
/// Whether SolidCraft may refuse to call what a component shows symmetric.
fn Seats::has_doubtful_symmetry(
  self : Seats,
  component : UInt64,
  inactive : Set[UInt64],
) -> Bool raise Failure {
  let document = self.run.document
  let shown = Set([])
  for part in self.shown_parts(component, inactive) {
    let body = self.run.bodies[part.0]
    shown.insert(body.component)
    if body.shape.brep is Some(brep) &&
      brep.faces.iter().any(f => f.surface is Torus(_)) {
      return true
    }
  }
  document.features
  .iter()
  .any(f => {
    f.kind == "mirror" && is_on(f.fields, "combine") && shown.contains(f.component)
  })
}

///|
/// Whether what a component shows is its own mirror image in `plane` (`symmetric_about`): its
/// bodies joined, less their image, leave nothing. A reflection keeps volume, so one difference
/// is enough.
fn Seats::is_symmetric(
  self : Seats,
  component : UInt64,
  inactive : Set[UInt64],
  plane : @values.Plane,
) -> Bool raise Failure {
  let parts = []
  for part in self.shown_parts(component, inactive) {
    let (i, at) = part
    let body = self.run.bodies[i]
    if body.is_surface() {
      raise NotCovered("`\{body.name}` is a surface")
    }
    guard body.shape.at(at).brep is Some(brep) else { return false }
    parts.push(brep)
  }
  guard parts is [first, .. others] else { return false }
  let mut whole = first
  for part in others {
    guard boolean_brep(whole, part, Join) is Some((joined, _)) else {
      return false
    }
    whole = joined
  }
  // One whose centre of mass lies off the plane isn't, whatever its shape.
  let measure = Some(@tess.measure(whole)) catch { _ => None }
  if measure is Some(measure) {
    let box = exact_box(whole)
    if (measure.centre - plane.origin).dot(plane.normal()).abs() >
      1.0e-4 * (box.hi - box.lo).len() {
      return false
    }
  }
  let image = moved_brep(whole, Placement::reflection(plane))
  boolean_brep(whole, image, Cut) is None
}

///|
/// A flat face of a body where it is shown, as the plane of a mirror saves it, in the frame of the
/// component `frame` placed through `path`: it follows the face, but one on another component's
/// face keeps the place that component has now beside `frame` (`capture_face_anchor`).
pub fn Model::plane_of_face(
  self : Model,
  body : Shown,
  face : Int32,
  frame~ : UInt64 = 0,
  path~ : Array[UInt64] = [],
) -> Json raise @joints.JointError {
  try {
    let lost = Failure::NotCovered(
      "mirroring in this face, which can't be found again after a change",
    )
    guard body.brep is Some(brep) && brep.faces.get(face) is Some(picked) else {
      raise Failure::Unknown("that face")
    }
    guard flat_side(picked.surface) is Some((at, m)) &&
      looks_out(brep, picked) is Some(out) else {
      raise Failure::Invalid("Pick a flat face.")
    }
    guard body.faces.get(face) is Some(named) && named.verified else {
      raise lost
    }
    guard maker_of(named.name) is Some(maker) else { raise lost }
    let document = self.run.document
    let inactive = self.run.inactive_at(self.marker)
    let author = document.path_frame(inactive, frame, path)
    guard author.inverse() is Some(to_frame) &&
      body.place.inverse() is Some(to_body) else {
      raise lost
    }
    let own = to_body.point(at)
    let at = to_frame.point(at)
    let n = to_frame.vector(if out { m } else { -m })
    guard plane_from_normal(at, n) is Some(plane) else { raise lost }
    let vector = (v : @values.Vec3) => {
      Json::array([v.x, v.y, v.z].map(v => Json::number(v + 0.0)))
    }
    let ids = (path : Array[UInt64]) => {
      Json::array(path.map(id => Json::number(id.to_double())))
    }
    let anchor : Map[String, Json] = {
      "target": {
        "body": Json::string(body.name),
        "origin_feature": Json::number(maker.to_double()),
        "name": Json::string(named.name),
        "point": vector(own),
        "certificate": { "kind": "lineage" },
      },
      "component": Json::number(body.component.to_double()),
      "path": ids(body.path),
      "author_path": ids(path),
      "coordinates": [0, 0],
      "x_axis": [1, 0],
    }
    if frame != 0 && frame != body.component {
      let beside = to_frame.times(
        document.path_frame(inactive, body.component, body.path),
      )
      anchor["placement"] = Json::array(
        beside.columns.map(c => Json::array(c.map(v => Json::number(v)))),
      )
    }
    let saved : Json = {
      "type": "face",
      "plane": {
        "origin": vector(plane.origin),
        "x_dir": vector(plane.x),
        "y_dir": vector(plane.y),
      },
      "at": vector(at),
      "name": Json::string(named.name),
      "anchor": Json::object(anchor),
    }
    // It must be found again as it is now.
    let now = self.run.mirror_plane(inactive, frame_of(frame), Some(saved), 0)
    if (now.normal() - n).len() > 1.0e-9 ||
      (now.origin - at).dot(n).abs() > 1.0e-7 {
      raise lost
    }
    saved
  } catch {
    e => raise e.for_joint()
  }
}

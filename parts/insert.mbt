// Putting a standard part into a design. Ported from `insert` of
// crates/engine/src/cmd/parts.rs, and `rigid` of crates/engine/src/cmd/component_matrix.rs.

///|
/// The most holes one part is seated in, and the most places it is put at, in one step.
const MAX_HOLES = 1000

///|
/// The key of a component's metadata with a standard part's own properties.
const PART_PROPERTIES = "com.solidcraft.part"

///|
/// What was given under `key`: nothing where it was left out or is null.
fn given(asked : Map[String, Json], key : String) -> Json? {
  match asked.get(key) {
    None | Some(Null) => None
    value => value
  }
}

///|
fn joined(list : ReadOnlyArray[String]) -> String {
  let out = StringBuilder()
  for i, item in list {
    if i > 0 {
      out.write_string(", ")
    }
    out.write_string(item)
  }
  out.to_string()
}

///|
/// The one of `list` that was given, however it is spaced or cased.
fn one_of(
  asked : Map[String, Json],
  key : String,
  list : ReadOnlyArray[String],
) -> String? raise @timeline.Refused {
  let text = match given(asked, key) {
    None => return None
    Some(String(text)) => text
    Some(_) => refuse("`\{key}` must be one of \{joined(list)}")
  }
  let plain = (t : String) => {
    let out = StringBuilder()
    for c in t {
      if !c.is_whitespace() {
        out.write_char(c)
      }
    }
    out.to_string().to_lower()
  }
  match list.iter().find_first(c => plain(c) == plain(text)) {
    Some(c) => Some(c)
    None =>
      refuse("`\{key}` must be one of \{joined(list)}, not `\{brief(text)}`")
  }
}

///|
fn brief(text : String) -> String {
  let out = StringBuilder()
  for i, c in text {
    if i >= 40 {
      out.write_char('…')
      break
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
/// A list or an object of three finite numbers.
fn vec3(value : Json) -> @values.Vec3? {
  let (x, y, z) = match value {
    [Number(x, ..), Number(y, ..), Number(z, ..)] => (x, y, z)
    { "x": Number(x, ..), "y": Number(y, ..), "z": Number(z, ..), .. } =>
      (x, y, z)
    _ => return None
  }
  if @values.is_finite(x) && @values.is_finite(y) && @values.is_finite(z) {
    Some(@values.vec3(x, y, z))
  } else {
    None
  }
}

///|
/// The pose of a part with its origin at `p` and its +z along `z`.
fn pose_at(
  p : @values.Vec3,
  z : @values.Vec3,
  x : @values.Vec3?,
) -> Array[Array[Double]] raise @geom.ZFrameRefused {
  let (x, y, z) = @geom.z_frame(z, x)
  [
    [x.x, x.y, x.z, 0],
    [y.x, y.y, y.z, 0],
    [z.x, z.y, z.z, 0],
    [p.x, p.y, p.z, 1],
  ]
}

///|
/// A matrix given row by row, 12 or 16 numbers, flat or as rows, as the columns of a rigid move.
fn rigid(value : Json) -> Array[Array[Double]] raise @timeline.Refused {
  let wrong = "matrix must be 12 numbers (3x4, row by row) or 16 (4x4), flat or as rows"
  let numbers = []
  guard value is Array(items) else { refuse(wrong) }
  let rows = !items.is_empty() && items.iter().all(r => r is Array(_))
  for item in items {
    let cells = match item {
      Array(cells) if rows => {
        if cells.length() != 4 {
          refuse(wrong)
        }
        cells
      }
      cell => [cell]
    }
    for cell in cells {
      guard cell is Number(n, ..) else { refuse(wrong) }
      numbers.push(n)
    }
  }
  if !(numbers.length() is (12 | 16)) {
    refuse(wrong)
  }
  if !numbers.iter().all(n => @values.is_finite(n)) {
    refuse("matrix must contain finite numbers")
  }
  let at = (r : Int32, c : Int32) => numbers.get(r * 4 + c).unwrap_or(0.0)
  if numbers.length() == 16 &&
    [at(3, 0), at(3, 1), at(3, 2), at(3, 3) - 1.0].any(v => v.abs() > 1.0e-9) {
    if [at(0, 3), at(1, 3), at(2, 3), at(3, 3) - 1.0]
      .iter()
      .all(v => v.abs() <= 1.0e-9) {
      refuse(
        "matrix is column-major (its translation is in the fourth row): a matrix here is row-major, its translation in the last entry of each of the first three rows",
      )
    }
    refuse(
      "matrix is not affine: its fourth row must be 0, 0, 0, 1 (a projective transform is not a placement)",
    )
  }
  if (0).until(3).any(r => at(r, 3).abs() > 1.0e9) {
    refuse("matrix translation exceeds supported numeric range")
  }
  let mut off = 0.0
  for i in 0..<3 {
    for j in 0..<3 {
      let mut dot = 0.0
      for k in 0..<3 {
        dot += at(k, i) * at(k, j)
      }
      off = most(off, (dot - (if i == j { 1.0 } else { 0.0 })).abs())
    }
  }
  let det = at(0, 0) * (at(1, 1) * at(2, 2) - at(1, 2) * at(2, 1)) -
    at(0, 1) * (at(1, 0) * at(2, 2) - at(1, 2) * at(2, 0)) +
    at(0, 2) * (at(1, 0) * at(2, 1) - at(1, 1) * at(2, 0))
  if det < 0.0 {
    refuse(
      "matrix mirrors (its determinant is negative): a placement only turns and moves",
    )
  }
  if !(off <= 1.0e-9) {
    refuse("matrix is not rigid: it scales or shears")
  }
  let columns = Array::makei(4, c => {
    Array::makei(4, r => {
      if r < 3 {
        at(r, c)
      } else if c == 3 {
        1.0
      } else {
        0.0
      }
    })
  })
  match @joints.Mat::from_columns(columns) {
    Some(m) => m.exact().unwrap_or(m).columns()
    None => refuse(wrong)
  }
}

///|
/// The poses in `placements`, in the frame the part is put in. `flip` turns each part over.
fn poses(
  asked : Map[String, Json],
  flip : Bool,
) -> Array[Array[Array[Double]]]? raise @timeline.Refused {
  let forms = "{point, direction?, x_axis?} or {matrix}"
  let items = match given(asked, "placements") {
    None => return None
    Some(Array(items)) => items
    Some(_) => refuse("`placements` must be a list of \{forms}")
  }
  for key in ["at", "picks", "point", "direction"] {
    if given(asked, key) is Some(_) {
      let why = if key == "direction" {
        " (each placement takes its own direction)"
      } else {
        ""
      }
      refuse("pass `placements` or `\{key}`, not both\{why}")
    }
  }
  if items.is_empty() {
    refuse("`placements` is empty: give at least one pose")
  }
  if items.length() > MAX_HOLES {
    refuse(
      "`placements` takes at most \{MAX_HOLES} poses, not \{items.length()}",
    )
  }
  let out = []
  for i, item in items {
    let at : (String) -> @timeline.Refused = why => {
      Refused("placements[\{i}]: \{why}")
    }
    guard item is Object(item) else { raise at("must be \{forms}") }
    for key, _ in item {
      if !(key is ("point" | "direction" | "x_axis" | "matrix")) {
        raise at("unknown key `\{key}` (point, direction, x_axis, matrix)")
      }
    }
    let m = if given(item, "matrix") is Some(matrix) {
      for key in ["point", "direction", "x_axis"] {
        if given(item, key) is Some(_) {
          raise at("give either `matrix` or `\{key}`, not both")
        }
      }
      rigid(matrix) catch {
        Refused(why) => raise at(why)
      }
    } else {
      guard given(item, "point") is Some(p) && vec3(p) is Some(p) else {
        raise at("needs a `point` [x, y, z] or a `matrix`")
      }
      let vector = (key : String) => {
        match given(item, key) {
          None => None
          Some(v) => {
            guard vec3(v) is Some(v) else {
              raise at("`\{key}` must be a finite [x, y, z]")
            }
            Some(v)
          }
        }
      }
      let z = vector("direction").unwrap_or(@values.vec3_z)
      let x = vector("x_axis")
      pose_at(p, z, x) catch {
        NoZ => raise at("`direction` must be a finite, non-zero [x, y, z]")
        NoX => raise at("`x_axis` must be a finite, non-zero [x, y, z]")
        XAlongZ =>
          raise at("`x_axis` lies along `direction`: give one across it")
      }
    }
    if flip {
      for c in 1..<3 {
        for r in 0..<3 {
          m[c][r] = -m[c][r]
        }
      }
    }
    if !placement(m) {
      raise at("the pose must be within 1e9 mm")
    }
    out.push(m)
  }
  Some(out)
}

///|
fn placement(columns : Array[Array[Double]]) -> Bool {
  @joints.Mat::from_columns(columns) is Some(m) && m.is_placement()
}

///|
/// The points in `at`: one, or a list of them.
fn points_at(
  asked : Map[String, Json],
) -> Array[@values.Vec3] raise @timeline.Refused {
  let one = (v : Json) => {
    guard vec3(v) is Some(p) else {
      refuse("`at` must be [x,y,z] or a list of them")
    }
    p
  }
  match given(asked, "at") {
    None | Some([]) => []
    Some(Array([Array(_), ..] as list)) => {
      if list.length() > MAX_HOLES {
        refuse("`at` takes at most \{MAX_HOLES} holes")
      }
      list.map(one)
    }
    Some(v) => [one(v)]
  }
}

///|
/// The faces and edges in `picks`: `{type: "face" | "edge", body, index, point}`.
fn picks_in(asked : Map[String, Json]) -> Array[Picked] raise @timeline.Refused {
  let list = match given(asked, "picks") {
    None => return []
    Some(Array(list)) => list
    Some(_) => refuse("`picks` must be a list of face or edge picks")
  }
  if list.is_empty() || list.length() > MAX_HOLES {
    refuse("`picks` takes 1 to \{MAX_HOLES} face or edge picks")
  }
  list.mapi((i, item) => {
    guard item
      is {
        "body": String(body),
        "type": String("face" | "edge" as kind),
        "index": Number(index, ..),
        "point": point,
        ..
      } &&
      vec3(point) is Some(point) &&
      index >= 0.0 &&
      index < 2.0e9 &&
      index == index.floor() else {
      refuse("pick \{i + 1} must be {type: face or edge, body, index, point}")
    }
    { body, edge: kind == "edge", index: index.to_int(), point, }
  })
}

///|
/// Where one copy of the part is seated.
priv struct Seat {
  mut wall : HoleWall
  solid : Solid
  /// The outward normal of the flat face it is on, where it is in no hole.
  flat : @values.Vec3?
}

///|
/// Each hole once, in the order they were picked in; an open end before a blind floor.
fn add_seat(seats : Array[Seat], seat : Seat) -> Unit {
  for prior in seats {
    if prior.solid.path == seat.solid.path && prior.wall.same_hole(seat.wall) {
      if !prior.wall.open && seat.wall.open {
        prior.wall = seat.wall
      }
      return
    }
  }
  seats.push(seat)
}

///|
fn body_called(
  solids : Array[Solid],
  title : String,
) -> Solid raise @timeline.Refused {
  match solids.iter().find_first(s => s.title == title) {
    Some(solid) => solid
    None => refuse("no body `\{title}`")
  }
}

///|
/// The outward normal of the flat face at `p` on the part that `path` places, as `outward_normal`
/// finds it: of the nearest one, where `p` lies in its plane. None where it doesn't, and on a part
/// without flat faces.
fn outward_at(
  model : @build.Model,
  solids : Array[Solid],
  path : Array[UInt64],
  p : @values.Vec3,
) -> @values.Vec3? raise @timeline.Refused {
  try {
    let setting = model.joint_setting()
    guard setting.path_world(path) is Some(world) &&
      world.inverse() is Some(back) else {
      raise @joints.JointError::Invalid("occurrence transform")
    }
    let pick = back.point(p)
    let frame = setting.on_part(
      @joints.Origin::new(
        path.last().unwrap_or(0),
        FaceCenter(pick~, face=None, x=None),
      ),
    )
    let normal = frame.axis(2)
    if (pick - frame.axis(3)).dot(normal).abs() > 1.0e-6 {
      return None
    }
    world.vector(normal).normalized()
  } catch {
    Invalid(_) if !solids.any(s => s.path == path && s.has_flat_face()) => None
    e =>
      raise Refused(
        "the way out of the flat face at `at` can't be found: \{e.message()}",
      )
  }
}

///|
/// The places the holes and faces that were picked seat the part at.
fn seats_for(
  model : @build.Model,
  asked : Map[String, Json],
  solids : Array[Solid],
  countersunk : Bool,
) -> Array[Seat] raise @timeline.Refused {
  let seats = []
  for i, pick in picks_in(asked) {
    let solid = body_called(solids, pick.body)
    guard solid.seat_of(pick) is Some((wall, flat)) else {
      refuse("pick \{i + 1} must be on a cylindrical face, rim, or flat face")
    }
    add_seat(seats, { wall, solid, flat, })
  }
  for p in points_at(asked) {
    let sunk = if countersunk { countersink_at(solids, p) } else { None }
    let found = if sunk is None { hole_at(solids, p) } else { sunk }
    match found {
      Some((wall, solid)) => add_seat(seats, { wall, solid, flat: None, })
      None => {
        guard body_near(solids, p) is Some(solid) else {
          refuse("no body at `at` (pick a hole's rim or wall)")
        }
        add_seat(seats, {
          wall: HoleWall::flat(p),
          solid,
          flat: outward_at(model, solids, solid.path, p),
        })
      }
    }
  }
  seats
}

///|
/// Where on its axis a countersunk screw is seated in a hole of `radius`: at the foot of its
/// cone, moved so that the cone lies on the countersink's.
fn countersunk_seat(shape : Shape, radius : Double) -> Double {
  match shape {
    Screw(d~, head=Countersunk(k~, ..), ..) =>
      -k - (if radius > 0.0 { d / 2.0 - radius } else { 0.0 })
    _ => 0.0
  }
}

///|
/// What was put in.
pub struct Inserted {
  component : UInt64
  /// Its first place.
  occurrence : UInt64
  /// All of them, where it was seated in holes or put at several places.
  occurrences : Array[UInt64]
  joints : Array[UInt64]
  /// The way the head of each points.
  directions : Array[@values.Vec3]
  family : String
  size : String
  name : String
  /// Whether its thread was cut; `None` for a part without a metric thread.
  cut_thread : Bool?
  hardness_class : String?
  property_class : String?
  grade : String?
  /// The length that was found for it.
  length : Double?
  warnings : Array[String]
}

///|
/// Put a standard part into the design as a component of its own, seated with a rigid joint in
/// each hole that was picked, or put at a point or at several places, or at the origin.
///
/// `asked` is what SolidCraft's `parts.insert` takes: `family`, `size` (left out: the one for the
/// first hole), `length` (mm) or `auto_length` with `min_engagement_d`, `washer_thickness_mm` and
/// `through_bolt`, `thread` ("cosmetic" or "modeled"), `name`, `material`, `grade`,
/// `hardness_class`, `property_class`, `flip`, `parent`, and `at`, `picks`, `placements`, or
/// `point` with `direction`.
pub fn insert(
  model : @build.Model,
  active : @components.Active,
  asked : Map[String, Json],
) -> Inserted raise @timeline.Refused {
  guard given(asked, "family") is Some(String(family)) else {
    refuse("`family` is required (parts.library)")
  }
  let family = canonical_family(family)
  let picked = given(asked, "at") is Some(_) || given(asked, "picks") is Some(_)
  let solids = if picked { solids(model) } else { [] }
  let size = match given(asked, "size") {
    Some(String(size)) => canonical_size(family, size)
    None => first_size(model, family, asked, solids)
    Some(_) => refuse("`size` must be text")
  }
  let length = match given(asked, "length") {
    None => None
    Some(Number(l, ..)) if l > 0.0 && l <= 2000.0 => Some(l)
    Some(_) => refuse("`length` must be 0…2000 mm")
  }
  let shape = shape(family, size, length)
  let hardness = one_of(asked, "hardness_class", hardness_classes)
  if hardness is Some(_) && !has_hardness(family) {
    refuse(
      "`hardness_class` is for the ISO plain washers (washer, washer_narrow)",
    )
  }
  let class = one_of(asked, "property_class", property_classes)
  if class is Some(_) {
    if is_inch(family) {
      refuse(
        "`property_class` is an ISO 898-1 class, for a metric screw or bolt: inch parts have none here (SAE and ASTM grades are not supported)",
      )
    }
    if !(shape is Screw(..)) {
      refuse("`property_class` is for a screw or a bolt")
    }
  }
  if given(asked, "grade") is Some(_) && materials(family).is_empty() {
    refuse(
      "`grade` is for a part made of one material at a time: a \{family} is bought as a unit",
    )
  }
  let grade = one_of(asked, "grade", materials(family))
  let modeled = thread_asked(asked, family, false)
  check_turns(family, shape, modeled)
  let rules = length_rules(asked)
  let flip = given(asked, "flip") is Some(True)
  if given(asked, "at") is Some(_) && given(asked, "picks") is Some(_) {
    refuse("pass `picks` or `at`, not both")
  }
  let poses = poses(asked, flip)
  let parent = match given(asked, "parent") {
    None => None
    Some(key) => Some(component_called(model, "parent", key))
  }
  let one_pose = match given(asked, "point") {
    Some(p) if !picked && poses is None => {
      let wrong = "`point` must be within 1e9 mm and `direction` finite"
      guard vec3(p) is Some(p) else { refuse(wrong) }
      let z = match given(asked, "direction") {
        None => @values.vec3_z
        Some(d) => vec3(d).bind(d => d.normalized()).unwrap_or(@values.vec3_z)
      }
      let m = pose_at(p, if flip { z.scale(-1.0) } else { z }, None) catch {
        _ => refuse(wrong)
      }
      if !placement(m) {
        refuse(wrong)
      }
      Some(m)
    }
    _ => None
  }
  let seats = seats_for(
    model,
    asked,
    solids,
    shape is Screw(head=Countersunk(..), ..),
  )
  let mut shape = shape
  let mut found = None
  let notes = []
  if rules is Some(rules) {
    if length is Some(_) {
      notes.push("auto_length is ignored: `length` is given")
    } else {
      let (length, said) = length_for(
        model,
        rules,
        family,
        size,
        shape,
        seats.map(s => s.wall),
      )
      notes.append(said)
      if length is Some(l) {
        try {
          let longer = sized(family, size, Some(l))
          check_turns(family, longer, modeled)
          shape = longer
          found = Some(l)
        } catch {
          _ =>
            notes.push(
              "auto_length: a \{l} mm \{family} cannot be made: the length is the default",
            )
        }
      }
    }
  }
  let shape = shape
  let known = @inspect.Materials::of(model) catch { e => raise failed(e) }
  let material = match given(asked, "material") {
    None => "Steel"
    Some(String(name)) =>
      match known.spelled(name) {
        Some(name) => name
        None => refuse("unknown material `\{name}` (see material.list)")
      }
    Some(_) => refuse("`material` must be text")
  }
  let name = match given(asked, "name") {
    Some(String(name)) => name
    _ => {
      let name = part_name(family, size, shape)
      match grade {
        Some(grade) => "\{name} \{grade}"
        None => name
      }
    }
  }
  @timeline.changing(model, () => {
    let (component, occurrence) = @components.create(
      model,
      active,
      name~,
      parent?,
      grounded=false,
    )
    if build_part(model, component, family, shape, modeled) is Some(why) {
      notes.push(why)
    }
    let name = finish(model, component, {
      family,
      size,
      shape,
      modeled,
      material,
      hardness,
      class,
      grade,
    })
    let occurrences = [occurrence]
    let joints = []
    let more = most(
      seats.length().to_double(),
      poses.map_or(0, p => p.length()).to_double(),
    ).to_int()
    for _ in 1..<more {
      occurrences.push(@components.copy_occurrence(model, active, occurrence))
    }
    let way = @values.vec3(0, 0, if flip { 1.0 } else { -1.0 })
    for i, seat in seats {
      let host = seat.host(model) catch { e => refuse(e.message()) }
      let foot = @values.vec3(0, 0, countersunk_seat(shape, seat.wall.radius))
      let part = foot_of(model, occurrences[i], foot, way) catch {
        e => refuse(e.message())
      }
      let number = if i == 0 { "" } else { " \{i + 1}" }
      let made = model.create_joint({
        ..@joints.NewJoint::new(Rigid, host, part),
        name: Some("\{name} seat\{number}"),
      }) catch {
        e => refuse(e.message())
      }
      joints.push(made.joint)
    }
    let placed = match poses {
      Some(poses) => poses.mapi((i, m) => (occurrences[i], m))
      None => one_pose.map_or([], m => [(occurrence, m)])
    }
    if !placed.is_empty() {
      place(model, placed)
    }
    let setting = model.joint_setting() catch { e => refuse(e.message()) }
    let directions = occurrences.map(o => {
      let z = setting.world(o).vector(@values.vec3_z)
      let z = z.normalized().unwrap_or(z)
      let tidy = (v : Double) => if v.abs() < 1.0e-12 { 0.0 } else { v }
      @values.vec3(tidy(z.x), tidy(z.y), tidy(z.z))
    })
    {
      component,
      occurrence,
      occurrences,
      joints,
      directions,
      family,
      size,
      name,
      cut_thread: if threaded(family) {
        Some(modeled)
      } else {
        None
      },
      hardness_class: hardness,
      property_class: class,
      grade,
      length: found,
      warnings: [..notes, ..soft_washers(model, setting, component)],
    }
  })
}

///|
/// The side of the joint that is on the hole or the face.
fn Seat::host(
  self : Seat,
  model : @build.Model,
) -> @joints.Origin raise @joints.JointError {
  let path = self.solid.path
  let p = self.wall.at
  match self.flat {
    // On a flat face: at the picked point, with the face's outward normal.
    Some(n) => {
      let setting = model.joint_setting()
      let pick : @joints.Pick = AtPoint(point=p, z=Some(n), x=None)
      if path.is_empty() {
        setting.pick(0, pick)
      } else {
        setting.pick_on(path, pick)
      }
    }
    None if path.is_empty() =>
      model.joint_side(Geometry(0, OnCircle(p, z=None, x=None)))
    None => model.joint_side(OnCopy(path, OnCircle(p, z=None, x=None)))
  }
}

///|
/// The side of the joint that is on the part: the point `foot` of it, facing `way`.
fn foot_of(
  model : @build.Model,
  occurrence : UInt64,
  foot : @values.Vec3,
  way : @values.Vec3,
) -> @joints.Origin raise @joints.JointError {
  let setting = model.joint_setting()
  let world = setting.world(occurrence)
  setting.pick(
    occurrence,
    AtPoint(point=world.point(foot), z=Some(world.vector(way)), x=None),
  )
}

///|
fn sized(
  family : String,
  size : String,
  length : Double?,
) -> Shape raise @timeline.Refused {
  shape(family, size, length)
}

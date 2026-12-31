// Where screws go in the holes that were picked. Ported from `resolve_seats` of
// crates/engine/src/cmd/parts.rs.

///|
/// A hole that was picked, at the end a screw goes in.
pub struct BoreSeat {
  /// The first pick that is in it.
  pick : Int32
  /// The body's own name, the placement it is seen in and the way to it from the design.
  body : String
  occurrence : UInt64
  path : Array[UInt64]
  /// The names of its wall and of the face at its end.
  circle : String
  end : String
  /// The same as one side of a joint.
  origin : @joints.Origin
  point : @values.Vec3
  /// Out of the hole.
  normal : @values.Vec3
  x_dir : @values.Vec3
  /// How much higher than on the end a countersunk screw sits: below zero in a wider hole.
  shank_offset : Double
}

///|
/// The holes under the faces and edges in `picks`, each once. `asked` is what SolidCraft's
/// `parts.seats` takes: `picks`, walls of holes, countersinks or their rims, and
/// `countersunk_shank_diameter`, for screws with a countersunk head.
pub fn seats(
  model : @build.Model,
  asked : Map[String, Json],
) -> Array[BoreSeat] raise @timeline.Refused {
  let picks = match asked.get("picks") {
    Some(Array(list)) if !list.is_empty() && list.length() <= MAX_HOLES =>
      picks_in(asked)
    _ => refuse("`picks` takes 1 to \{MAX_HOLES} bore wall or rim picks")
  }
  let shank = match given(asked, "countersunk_shank_diameter") {
    None => None
    Some(Number(d, ..)) if d > 0.0 && @values.is_finite(d) => Some(d)
    Some(_) => refuse("`countersunk_shank_diameter` must be positive")
  }
  let bodies = solids(model)
  let found : Array[(Int32, Solid, HoleWall)] = []
  for i, pick in picks {
    let solid = body_called(bodies, pick.body)
    guard solid.picked_wall(pick, inner=true) is Some((wall, _)) else {
      refuse("pick \{i + 1} must be on a bore wall or its rim")
    }
    match
      found.search_by(f => f.1.title == solid.title && f.2.same_hole(wall)) {
      Some(at) =>
        if !found[at].2.open && wall.open {
          found[at] = (found[at].0, solid, wall)
        }
      None => found.push((i, solid, wall))
    }
  }
  let setting = model.joint_setting() catch { e => refuse(e.message()) }
  found.map(f => {
    let (pick, solid, wall) = f
    let path = solid.path
    let on : @build.PartPick = OnCircle(wall.at, z=None, x=None)
    let origin = model.joint_side(
      if path.is_empty() {
        Geometry(0, on)
      } else {
        OnCopy(path, on)
      },
    ) catch {
      e => refuse(e.message())
    }
    guard origin.snap is CircleCenter(face~, end~, ..) else {
      refuse("the bore needs a named cylindrical wall")
    }
    guard face is Some(circle) && circle != "" else {
      refuse("the bore needs a named cylindrical wall")
    }
    guard end is Some(end) && end != "" else {
      refuse("the bore needs a named end face")
    }
    guard setting.path_world(path) is Some(world) else {
      refuse("invalid bore placement")
    }
    let frame = setting.on_part(origin) catch { e => refuse(e.message()) }
    let title = solid.title
    let body = match model.bodies().iter().find_first(b => b.title == title) {
      Some(b) => b.name
      None => refuse("the picked placement is missing")
    }
    {
      pick,
      body,
      occurrence: path.last().unwrap_or(0),
      path: path.copy(),
      circle,
      end,
      origin,
      point: world.point(frame.point(@values.vec3(0, 0, 0))),
      normal: world.vector(frame.vector(@values.vec3_z)),
      x_dir: world.vector(frame.vector(@values.vec3(1, 0, 0))),
      shank_offset: match shank {
        Some(d) if wall.radius > 0.0 => d / 2.0 - wall.radius
        _ => 0.0
      },
    }
  })
}

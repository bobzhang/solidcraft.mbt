// Ported from crates/engine/src/cmd/socket_reach.rs (`inspect.socket_reach`): whether a socket
// gets to a fastener. Its space is a cylinder about the axis of a round edge, such as the rim of
// a hole or of a bolt's head, from the plane of the edge along the side that has no material.

///|
/// Bodies that share less than this with the socket, in mm³, only touch it.
const BARELY : Double = 0.01

///|
/// The most bodies one check takes.
const MOST_IN_REACH : Int32 = 20000

///|
/// The widest and longest socket, in mm.
const MOST_SOCKET : Double = 1.0e6

///|
/// A body in the way of the socket.
pub struct InTheWay {
  body : String
  volume : Double
  /// How far along the axis it begins, from the plane of the edge.
  from : Double
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
pub struct SocketReach {
  /// The middle of the edge, and the way the socket's space runs.
  origin : @values.Vec3
  direction : @values.Vec3
  /// The place on the edge where its free side was looked for.
  at : @values.Vec3
  diameter : Double
  length : Double
  /// Whether nothing is in the way for sure.
  clear : Bool
  /// The largest first.
  blocked : Array[InTheWay]
  /// The bodies near the socket that couldn't be checked, and why.
  unchecked : Array[(String, String)]
}

///|
/// Whether a socket of this outside diameter gets to the round edge number `edge` of `body`,
/// over this length; from the edge's other side with `flip`. The bodies in `ignore`, such as the
/// fastener, may be in its way.
pub fn socket_reach(
  model : @build.Model,
  body~ : String,
  edge~ : Int32,
  diameter~ : Double,
  length~ : Double,
  flip~ : Bool = false,
  ignore~ : Array[String] = [],
) -> SocketReach raise Refused {
  for size in [("diameter", diameter), ("length", length)] {
    if !(size.1 > 0.0 && size.1 <= MOST_SOCKET) {
      raise Refused("The \{size.0} must be above 0 and at most 1000000 mm.")
    }
  }
  let shown = model.bodies()
  if shown.length() > MOST_IN_REACH {
    raise Refused("At most \{MOST_IN_REACH} bodies are checked.")
  }
  let named = (name : String) => {
    guard shown.iter().find_first(b => b.title == name) is Some(b) else {
      raise Refused("There is no body \{name}.")
    }
    b
  }
  for name in ignore {
    let _ = named(name)
  }
  guard named(body).brep is Some(of) else {
    raise Refused("The shape of \{body} isn't known here.")
  }
  guard of.edges.get(edge) is Some(rim) else {
    raise Refused("\{body} has no edge \{edge}.")
  }
  let round = @between.measure(of, Edge(edge)) catch {
    MeasureError(why) => raise Refused(why)
  }
  guard round
    is { radius: Some(_), centre: Some(origin), direction: Some(axis), .. } &&
    @geom.directed_unit(axis) is Some(axis) &&
    EdgeKit::of(rim) is Some(kit) &&
    kit.seeds.get(kit.seeds.length() / 2) is Some((_, at)) else {
    raise Refused("Pick a round edge: a straight one has no middle.")
  }
  let axis = @geom.canonical_axis_direction(axis)
  let across = at - origin
  let across = across - axis.scale(across.dot(axis))
  guard across.normalized() is Some(out) && across.len() >= 1.0e-6 else {
    raise Refused("Pick a round edge: this one has no radius.")
  }
  // The material on a side is looked for a little off the edge, in and out of its circle: a
  // hole's rim has it outside, the head of a bolt inside.
  let step = {
    let step = 0.05 * across.len()
    if step < 0.01 {
      0.01
    } else if step > 0.5 {
      0.5
    } else {
      step
    }
  }
  let looked = (side : Double, step : Double) => {
    let places = [1.0, -1.0].map(x => {
      at + out.scale(x * step) + axis.scale(side * step)
    })
    let mut untold : String? = None
    for b in shown {
      guard b.brep is Some(brep) && !b.sheet else { continue }
      if b.bounds() is Some((lo, hi)) &&
        !places
        .iter()
        .any(p => {
          p.x >= lo.x - step &&
          p.y >= lo.y - step &&
          p.z >= lo.z - step &&
          p.x <= hi.x + step &&
          p.y <= hi.y + step &&
          p.z <= hi.z + step
        }) {
        continue
      }
      match filled(brep, places) {
        Some(true) => return Ok(true)
        Some(false) => ()
        None => untold = Some(b.title)
      }
    }
    match untold {
      Some(title) => Err(title)
      None => Ok(false)
    }
  }
  let material = (side : Double) => {
    let first = looked(side, step)
    // A place may lie on another wall: nearer to the edge it doesn't.
    let found = match first {
      Err(_) =>
        [0.7, 0.4]
        .iter()
        .map(k => looked(side, k * step))
        .find_first(r => r is Ok(_))
        .unwrap_or(first)
      _ => first
    }
    match found {
      Ok(there) => there
      Err(title) =>
        raise Refused(
          "Which side of the edge is free can't be told: \{title} can't be looked into there.",
        )
    }
  }
  let direction = if (material(1.0) && !material(-1.0)) != flip {
    -axis
  } else {
    axis
  }
  let made = @primitives.make_cylinder(
    origin,
    direction,
    0.5 * diameter,
    length,
  ) catch {
    e => raise Refused("The socket's space: \{e}")
  }
  let space = Part::of("", [], made.brep, sheet=false, perforated=false) catch {
    MeasureError(why) => raise Refused("The socket's space: \{why}")
  }
  let blocked = []
  let unchecked = []
  for b in shown {
    if ignore.contains(b.title) {
      continue
    }
    guard b.brep is Some(brep) else {
      let near = match b.bounds() {
        Some((lo, hi)) => boxes_meet(space, lo, hi)
        None => true
      }
      if near {
        unchecked.push((b.title, "its shape isn't known here"))
      }
      continue
    }
    let part = Part::of(
      b.title,
      b.path,
      brep,
      sheet=b.sheet,
      perforated=b.holes is Some(_),
    ) catch {
      MeasureError(why) => {
        unchecked.push((b.title, why))
        continue
      }
    }
    if box_gap(part, space) > 0.0 || !may_overlap(part, space) {
      continue
    }
    if part.sheet {
      if part.nearest(space, part.solid().slack(space.solid()))
        is Some((d, _, _, true)) &&
        d > 1.0e-6 {
        continue
      }
      unchecked.push((b.title, OPEN))
      continue
    }
    match shared(part, space) {
      Err(why) => unchecked.push((b.title, why))
      Ok(None) => ()
      Ok(Some(both)) => {
        if both.volume <= BARELY {
          continue
        }
        // The corner of its box that comes first along the axis.
        let first = (d : Double, lo : Double, hi : Double) => {
          d * (if d > 0.0 { lo } else { hi })
        }
        let from = first(direction.x, both.lo.x, both.hi.x) +
          first(direction.y, both.lo.y, both.hi.y) +
          first(direction.z, both.lo.z, both.hi.z) -
          origin.dot(direction)
        blocked.push({
          body: b.title,
          volume: both.volume,
          from: if from > length {
            length
          } else {
            from.fmax(0.0)
          },
          lo: both.lo,
          hi: both.hi,
        })
      }
    }
  }
  blocked.sort_by((a, b) => b.volume.compare(a.volume))
  {
    origin,
    direction,
    at,
    diameter,
    length,
    clear: blocked.is_empty() && unchecked.is_empty(),
    blocked,
    unchecked,
  }
}

///|
fn boxes_meet(space : Part, lo : @values.Vec3, hi : @values.Vec3) -> Bool {
  lo.x <= space.hi.x &&
  lo.y <= space.hi.y &&
  lo.z <= space.hi.z &&
  hi.x >= space.lo.x &&
  hi.y >= space.lo.y &&
  hi.z >= space.lo.z
}

///|
/// Whether one of the places is in the body's material; None where that can't be told.
fn filled(brep : @brep.Brep, places : Array[@values.Vec3]) -> Bool? {
  try @boolean.contains(brep, places) catch {
    _ => {
      let skin = Skin::of(brep) catch { _ => return None }
      let mut told = true
      for p in places {
        match skin.has(p) {
          Some(true) => return Some(true)
          Some(false) => ()
          None => told = false
        }
      }
      if told {
        Some(false)
      } else {
        None
      }
    }
  } noraise {
    inside => Some(inside.iter().any(x => x))
  }
}

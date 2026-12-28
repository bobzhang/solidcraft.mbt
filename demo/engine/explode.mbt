// Exploded views: how far each part is moved out so that all can be seen. The design keeps the
// ways; its parts stay where they are. Ported from crates/engine/src/cmd/motion.rs (`explode.*`).

///|
const FURTHEST_OUT : Double = 1.0e7

///|
/// The views as the file has them: `[{"id", "name", "moves": [[occurrence, [x, y, z]]]}]`, or
/// `{"error"}`.
#export_name("exploded_views")
pub fn exploded_views() -> String {
  guard session.val is Some(s) else { return "[]" }
  Json::array(list_of(fields_of(s.model.setting("assembly")).get("exploded"))).stringify()
}

///|
/// The way each part goes by itself: away from the middle of all, `scale` times as far as it is
/// from there. The parts are the outermost occurrences that are not one round everything.
fn ways_out(
  s : Session,
  scale : Double,
) -> Array[(UInt64, @values.Vec3)] raise Unfit {
  let bodies = s.shown.filter_map(b => {
    if b.path.is_empty() {
      return None
    }
    match b.bounds() {
      Some(box) => Some((b.path, box))
      None => None
    }
  })
  let few = "It takes two parts, each in a component of its own. “Components from bodies” makes them."
  guard bodies.get(0) is Some((first, _)) else { raise Unfit(few) }
  let mut depth = 0
  while depth < first.length() &&
        bodies.iter().all(b => b.0.get(depth) == Some(first[depth])) {
    depth += 1
  }
  let boxes : Map[UInt64, (@values.Vec3, @values.Vec3)] = Map([])
  for body in bodies {
    guard body.0.get(depth) is Some(id) else { continue }
    let (lo, hi) = body.1
    boxes[id] = match boxes.get(id) {
      None => (lo, hi)
      Some((a, b)) =>
        (
          @values.vec3(least(a.x, lo.x), least(a.y, lo.y), least(a.z, lo.z)),
          @values.vec3(
            -least(-b.x, -hi.x),
            -least(-b.y, -hi.y),
            -least(-b.z, -hi.z),
          ),
        )
    }
  }
  if boxes.length() < 2 {
    raise Unfit(few)
  }
  // In the order of the file, which the sum's last digits depend on.
  let centres = list_of(s.model.setting("occurrences")).filter_map(o => {
    guard o is Object({ "id": Number(id, ..), .. }) &&
      boxes.get(id.to_uint64()) is Some((lo, hi)) else {
      return None
    }
    Some((id.to_uint64(), (lo + hi).scale(0.5)))
  })
  let mut middle = @values.vec3(0.0, 0.0, 0.0)
  for c in centres {
    middle = middle + c.1
  }
  middle = middle.scale(1.0 / centres.length().to_double())
  centres.map(c => (c.0, (c.1 - middle).scale(scale)))
}

///|
fn least(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn how_far(asked : Map[String, Json]) -> Double raise Unfit {
  match asked.get("scale") {
    None | Some(Null) => 1.0
    Some(Number(x, ..)) if x.abs() <= 100.0 => x
    _ => raise Unfit("How far is a number up to 100.")
  }
}

///|
/// How far each body shown is moved, in their order, as `[x, y, z]`: by the view with the id
/// `view`, or, where none is named, by the one `explode` would make with this `scale` or `moves`.
#export_name("exploded_at")
pub fn exploded_at(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let moves = match asked.get("view") {
      Some(Number(id, ..)) => view_moves(s, id)
      _ => moves_asked(s, asked)
    }
    let ways = Map([])
    for m in moves {
      if m.1.len() < FURTHEST_OUT {
        ways[m.0] = m.1
      }
    }
    let shifts = shifts_of(s, ways)
    Json::array(
      s.shown.map(b => {
        let mut far = @values.vec3(0.0, 0.0, 0.0)
        for n in 1..<=b.path.length() {
          if shifts.get(path_key(b.path[:n])) is Some(shift) {
            far = far + shift
          }
        }
        point(far)
      }),
    )
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// The moves of a view to make: those given one by one, `"moves": [{"body", "way": [x, y, z]}]`,
/// each for the part the body is of, or all parts apart by `scale`.
fn moves_asked(
  s : Session,
  asked : Map[String, Json],
) -> Array[(UInt64, @values.Vec3)] raise Unfit {
  guard asked.get("moves") is Some(Array(list)) else {
    return ways_out(s, how_far(asked))
  }
  let out = []
  let taken : Set[UInt64] = Set([])
  for m in list {
    guard m
      is Object(
        {
          "body": Number(i, ..),
          "way": [Number(x, ..), Number(y, ..), Number(z, ..)],
          ..
        },
      ) &&
      s.shown.get(i.to_int()) is Some(b) else {
      raise Unfit("Each part needs three lengths.")
    }
    guard b.path.last() is Some(part) else {
      raise Unfit(
        "\{b.title} is in no component: only parts can be moved apart.",
      )
    }
    let way = @values.vec3(x, y, z)
    if !(way.len() < FURTHEST_OUT) {
      raise Unfit("That is too far.")
    }
    if taken.contains(part) {
      raise Unfit("\{b.title} is of a part that has its way already.")
    }
    taken.insert(part)
    out.push((part, way))
  }
  out
}

///|
fn path_key(path : ArrayView[UInt64]) -> String {
  path.iter().map(id => id.to_string()).join("/")
}

///|
fn view_moves(
  s : Session,
  id : Double,
) -> Array[(UInt64, @values.Vec3)] raise Unfit {
  for item in list_of(fields_of(s.model.setting("assembly")).get("exploded")) {
    guard item is Object({ "id": Number(at, ..), "moves": Array(moves), .. }) &&
      at == id else {
      continue
    }
    return moves.filter_map(m => {
      match m {
        [Number(o, ..), [Number(x, ..), Number(y, ..), Number(z, ..)]] =>
          Some((o.to_uint64(), @values.vec3(x, y, z)))
        _ => None
      }
    })
  }
  raise Unfit("The exploded view is not there any more.")
}

///|
/// What the ways of the occurrences come to at every place they stand at. A way is said in the
/// design's axes at the first place of the component round it; at others it is turned as that is.
fn shifts_of(
  s : Session,
  ways : Map[UInt64, @values.Vec3],
) -> Map[String, @values.Vec3] {
  let standings = s.model.standings()
  let frames = Map([])
  for standing in standings {
    frames[path_key(standing.0[:])] = standing.1
  }
  let firsts = Map([])
  let out = Map([])
  for standing in standings {
    let path = standing.0
    guard path.last() is Some(id) && ways.get(id) is Some(way) else { continue }
    let above = path_key(path[:path.length() - 1])
    guard frames.get(above) is Some(frame) else {
      out[path_key(path[:])] = way
      continue
    }
    let first = match firsts.get(id) {
      Some(first) => first
      None => {
        firsts[id] = frame
        frame
      }
    }
    let along = (k : Int32) => {
      let c = first.columns[k]
      way.x * c[0] + way.y * c[1] + way.z * c[2]
    }
    let inside = @values.vec3(along(0), along(1), along(2))
    out[path_key(path[:])] = frame.vector(inside)
  }
  out
}

///|
/// Keep an exploded view, `{"do": "create", "name", "scale" or "moves"}`, or take one away,
/// `{"do": "delete", "id"}`.
#export_name("explode")
pub fn explode(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let root = s.model.design.root()
    let assembly = fields_of(root.get("assembly")).copy()
    let views = list_of(assembly.get("exploded")).copy()
    match what {
      "create" => {
        let mut name = view_name(asked, "name")
        if name == "" {
          let taken : Set[String] = Set([])
          for v in views {
            if v is Object(v) {
              taken.insert(typed(v, "name"))
            }
          }
          let mut n = 1
          while taken.contains("Exploded View\{n}") {
            n += 1
          }
          name = "Exploded View\{n}"
        }
        if views.length() >= 10000 {
          raise Unfit("The design has too many exploded views.")
        }
        s.shown = s.model.bodies()
        let moves = moves_asked(s, asked)
        if moves.is_empty() {
          raise Unfit("No part is moved yet.")
        }
        guard root.get("next_id") is Some(Number(id, ..)) else {
          raise Unfit("The design has no number for a new view.")
        }
        root["next_id"] = Json::number(id + 1.0)
        views.push({
          "id": Json::number(id),
          "name": Json::string(name),
          "moves": Json::array(
            moves.map(m => {
              Json::array([Json::number(m.0.to_double()), point(m.1)])
            }),
          ),
        })
      }
      "delete" => {
        guard views.search_by(v => {
            v is Object({ "id": Number(id, ..), .. }) &&
            asked.get("id") is Some(Number(wanted, ..)) &&
            id == wanted
          })
          is Some(i) else {
          raise Unfit("The exploded view is not there any more.")
        }
        views.remove(i) |> ignore
      }
      _ => raise Unfit("Nothing was asked.")
    }
    if views.is_empty() {
      assembly.remove("exploded")
    } else {
      assembly["exploded"] = Json::array(views)
    }
    keep_table(root, "assembly", assembly)
    s.model.design.take_root(root)
  })
}

// Holes sized for a screw: to go through, to take its head, or tapped for it. The sizes are
// `clearance_table` of `crates/engine/src/cmd/features.rs`, `SHCS`, `BHCS` and `CSK` of
// `cmd/parts.rs`, and ISO 2306's drills for coarse metric threads.

///|
/// ISO 273: the screw's size and the holes it goes through closely, normally and loosely.
let clear_holes : Array[(Double, Double, Double, Double)] = [
  (1.6, 1.7, 1.8, 2.0),
  (2.0, 2.2, 2.4, 2.6),
  (2.5, 2.7, 2.9, 3.1),
  (3.0, 3.2, 3.4, 3.6),
  (3.5, 3.7, 3.9, 4.2),
  (4.0, 4.3, 4.5, 4.8),
  (4.5, 4.8, 5.0, 5.3),
  (5.0, 5.3, 5.5, 5.8),
  (6.0, 6.4, 6.6, 7.0),
  (8.0, 8.4, 9.0, 10.0),
  (10.0, 10.5, 11.0, 12.0),
  (12.0, 13.0, 13.5, 14.5),
  (14.0, 15.0, 15.5, 16.5),
  (16.0, 17.0, 17.5, 18.5),
  (18.0, 19.0, 20.0, 21.0),
  (20.0, 21.0, 22.0, 24.0),
  (22.0, 23.0, 24.0, 26.0),
  (24.0, 25.0, 26.0, 28.0),
  (27.0, 28.0, 30.0, 32.0),
  (30.0, 31.0, 33.0, 35.0),
  (33.0, 34.0, 36.0, 38.0),
  (36.0, 37.0, 39.0, 42.0),
  (39.0, 40.0, 42.0, 45.0),
  (42.0, 43.0, 45.0, 48.0),
  (45.0, 46.0, 48.0, 52.0),
  (48.0, 50.0, 52.0, 56.0),
  (52.0, 54.0, 56.0, 62.0),
  (56.0, 58.0, 62.0, 66.0),
  (60.0, 62.0, 66.0, 70.0),
  (64.0, 66.0, 70.0, 74.0),
]

///|
/// ISO 4762, socket heads: size, diameter and height of the head.
let socket_heads : Array[(Double, Double, Double)] = [
  (2.0, 3.8, 2.0),
  (2.5, 4.5, 2.5),
  (3.0, 5.5, 3.0),
  (4.0, 7.0, 4.0),
  (5.0, 8.5, 5.0),
  (6.0, 10.0, 6.0),
  (8.0, 13.0, 8.0),
  (10.0, 16.0, 10.0),
  (12.0, 18.0, 12.0),
  (14.0, 21.0, 14.0),
  (16.0, 24.0, 16.0),
  (20.0, 30.0, 20.0),
  (24.0, 36.0, 24.0),
  (30.0, 45.0, 30.0),
]

///|
/// ISO 7380-1, button heads.
let button_heads : Array[(Double, Double, Double)] = [
  (2.0, 3.5, 1.3),
  (2.5, 4.5, 1.5),
  (3.0, 5.7, 1.65),
  (4.0, 7.6, 2.2),
  (5.0, 9.5, 2.75),
  (6.0, 10.5, 3.3),
  (8.0, 14.0, 4.4),
  (10.0, 17.5, 5.5),
  (12.0, 21.0, 6.6),
  (16.0, 28.0, 8.8),
]

///|
/// ISO 10642, countersunk heads: size and diameter.
let sunk_heads : Array[(Double, Double, Double)] = [
  (2.0, 4.7, 0.0),
  (2.5, 5.88, 0.0),
  (3.0, 6.72, 0.0),
  (4.0, 8.96, 0.0),
  (5.0, 11.2, 0.0),
  (6.0, 13.44, 0.0),
  (8.0, 17.92, 0.0),
  (10.0, 22.4, 0.0),
  (12.0, 26.88, 0.0),
  (14.0, 30.8, 0.0),
  (16.0, 33.6, 0.0),
  (20.0, 40.32, 0.0),
]

///|
/// ISO 2306: the drill for a coarse thread.
let tap_drills : Array[(Double, Double)] = [
  (1.6, 1.25),
  (2.0, 1.6),
  (2.5, 2.05),
  (3.0, 2.5),
  (3.5, 2.9),
  (4.0, 3.3),
  (5.0, 4.2),
  (6.0, 5.0),
  (8.0, 6.8),
  (10.0, 8.5),
  (12.0, 10.2),
  (14.0, 12.0),
  (16.0, 14.0),
  (18.0, 15.5),
  (20.0, 17.5),
  (22.0, 19.5),
  (24.0, 21.0),
  (27.0, 24.0),
  (30.0, 26.5),
  (33.0, 29.5),
  (36.0, 32.0),
  (39.0, 35.0),
  (42.0, 37.5),
  (45.0, 40.5),
  (48.0, 43.0),
]

///|
/// The room left round a head and below it, in mm.
const HEAD_ROOM : Double = 0.5

///|
fn in_mm(value : Double) -> Json {
  Json::string("\{(value * 1.0e6).round() / 1.0e6 + 0.0} mm")
}

///|
/// What a hole made for a screw has: the tool's own fields filled in from the tables (`given`),
/// and the fields that say what it is for (`noted`).
priv struct ForScrew {
  given : Map[String, Json]
  noted : Map[String, Json]
}

///|
fn for_screw(given : Map[String, Json]) -> ForScrew raise Unfit {
  let given = given.copy()
  let noted : Map[String, Json] = Map([])
  let size = typed(given, "screw")
  match typed(given, "made_for") {
    "screw" => {
      guard clear_holes.iter().find_first(r => "M\{r.0}" == size) is Some(row) else {
        raise Unfit("Choose the size of the screw.")
      }
      let (fit, diameter) = match typed(given, "fit") {
        "close" => ("close", row.1)
        "loose" => ("loose", row.3)
        _ => ("normal", row.2)
      }
      given["diameter"] = in_mm(diameter)
      let clearance : Map[String, Json] = {
        "size": Json::string(size),
        "fit": Json::string(fit),
      }
      let head = typed(given, "head")
      let heads = match head {
        "ISO 4762" => Some(socket_heads)
        "ISO 7380-1" => Some(button_heads)
        "ISO 10642" => Some(sunk_heads)
        _ => None
      }
      if heads is Some(heads) {
        guard heads.iter().find_first(r => r.0 == row.0) is Some((_, dk, k)) else {
          raise Unfit("\{head} has no screw of size \{size}.")
        }
        let across = in_mm(dk + 2.0 * HEAD_ROOM)
        if head == "ISO 10642" {
          given["shape"] = "countersink"
          given["cs_diameter"] = across
          given["cs_angle"] = "90 deg"
        } else {
          given["shape"] = "counterbore"
          given["cb_diameter"] = across
          given["cb_depth"] = in_mm(k + HEAD_ROOM)
        }
        clearance["head"] = Json::string(head)
      }
      noted["clearance"] = Json::object(clearance)
    }
    "thread" => {
      guard tap_drills.iter().find_first(r => "M\{r.0}" == size) is Some(row) else {
        raise Unfit("Choose the size of the thread.")
      }
      given["diameter"] = in_mm(row.1)
      noted["thread"] = Json::string(size)
      if typed(given, "thread_depth") is text && text != "" {
        noted["thread_depth"] = Json::string(text)
      }
    }
    _ => ()
  }
  { given, noted, }
}

///|
/// Say in the tool's fields what a saved hole was made for, where its sizes are still those of
/// the tables; any other hole has a size of its own.
fn screw_again(fields : Map[String, Json], values : Map[String, Json]) -> Unit {
  values["made_for"] = "own"
  let tried = values.copy()
  match (fields.get("clearance"), fields.get("thread")) {
    (Some(Object(from)), None) => {
      tried["made_for"] = "screw"
      tried["screw"] = Json::string(typed(from, "size"))
      tried["fit"] = Json::string(typed(from, "fit"))
      tried["head"] = Json::string(typed(from, "head"))
    }
    (_, Some(String(thread))) => {
      tried["made_for"] = "thread"
      tried["screw"] = Json::string(thread)
      tried["thread_depth"] = Json::string(text_of(fields.get("thread_depth")))
    }
    _ => return
  }
  let made = for_screw(tried) catch { _ => return }
  let shape = object_of(fields.get("hole"))
  let same = (name : String, kept : Json?) => {
    made.given.get(name).unwrap_or(Json::null()) == kept.unwrap_or(Json::null())
  }
  let fits = same("diameter", fields.get("diameter")) &&
    (
      typed(tried, "head") == "" ||
      (
        same("shape", shape.get("type")) &&
        shape
        .iter()
        .all(part => {
          part.0 == "type" ||
          part.1 is (Null | False) ||
          same(part.0, Some(part.1))
        })
      )
    )
  if fits {
    for name in ["made_for", "screw", "fit", "head", "thread_depth"] {
      if tried.get(name) is Some(value) {
        values[name] = value
      }
    }
  }
}

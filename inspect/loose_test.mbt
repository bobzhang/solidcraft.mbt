// Ported from crates/engine/tests/unit/cmd/free_occurrences_tests.rs, with blocks for its nuts.

///|
/// A joint of the placements `a` and `b` at one place.
fn joint(id : Int32, kind : String, a : Int32, b : Int32) -> String {
  let snap = "\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[0,0,1],\"x\":[1,0,0]}"
  let values = if kind == "rigid" { "" } else { "0" }
  let limits = if kind == "rigid" { "" } else { "null" }
  "{\"id\":\{id},\"name\":\"J\{id}\",\"kind\":\"\{kind}\",\"a\":{\"occurrence\":\{a},\{snap}},\"b\":{\"occurrence\":\{b},\{snap}},\"values\":[\{values}],\"limits\":[\{limits}],\"flip\":true,\"offset\":0,\"offset_xy\":[0,0],\"angle\":0}"
}

///|
/// A grounded base (11), a bracket fixed to it (12), a loose part (13), a nut lying on the base
/// (14) and one that turns on it (15).
fn nutted(
  parts~ : Array[(Int32, Int32, String)] = [],
  occurrences~ : Array[String] = [],
  features~ : Array[String] = [],
  joints~ : Array[String] = [],
  mirrors~ : String = "",
  standard~ : String = "",
) -> @build.Model raise {
  let free = ",\"grounded\":false"
  assembled(
    [(1, 0, ""), (2, 0, ""), (3, 0, ""), (4, 0, ""), (5, 0, ""), ..parts],
    [
      placed(11, 1, 0, "0,0,0", ",\"grounded\":true"),
      placed(12, 2, 0, "0,0,0", free),
      placed(13, 3, 0, "0,0,0", free),
      placed(14, 4, 0, "0,0,0", free),
      placed(15, 5, 0, "0,0,0", free),
      ..occurrences,
    ],
    [
      boxed(31, "0,0,0", "100,100,10", 1),
      boxed(32, "20,20,10", "10,10,10", 2),
      boxed(33, "130,20,0", "10,10,10", 3),
      boxed(34, "50,50,9.5", "8,8,6", 4),
      boxed(35, "80,80,9.5", "8,8,6", 5),
      ..features,
    ],
    more=",\"assembly\":{\"joints\":[\{[joint(21, "rigid", 11, 12), joint(22, "revolute", 11, 15), ..joints].join(",")}]\{mirrors}},\"parts\":{\"4\":{\"family\":\"hex_nut\",\"size\":\"M8\"},\"5\":{\"family\":\"hex_nut\",\"size\":\"M8\"}\{standard}}",
  )
}

///|
/// Each in a line.
fn loose_lines(found : @inspect.LooseParts) -> Array[String] {
  let out = found.loose.map(l => {
    let near = match l.beside {
      None => "alone"
      Some(b) if b.touching => "touches \{b.name}"
      Some(b) => "\{b.distance} from \{b.name}"
    }
    let kind = if l.unseated {
      ", an unseated fastener"
    } else if l.fastener {
      ", a fastener"
    } else {
      ""
    }
    "\{l.name}: \{l.freedom} free, \{l.joints} joints, \{near}\{kind}"
  })
  for l in found.led {
    let how = if l.mirrored { "mirrors" } else { "copies" }
    out.push("\{l.name} \{how} \{l.by_name}")
  }
  out
}

///|
test "free parts and unseated fasteners are listed" {
  debug_inspect(
    loose_lines(@inspect.loose_parts(nutted())),
    content=(
      #|[
      #|  "O13: 6 free, 0 joints, 30 from O11",
      #|  "O14: 6 free, 0 joints, touches O11, an unseated fastener",
      #|  "O15: 1 free, 1 joints, touches O11, a fastener",
      #|]
    ),
  )
}

///|
test "a joint to a washer it touches seats a fastener, and a bearing is none" {
  let model = nutted(
    parts=[(6, 0, ""), (7, 0, ""), (8, 0, "")],
    occurrences=[
      placed(16, 6, 0, "0,0,0", ""),
      placed(17, 7, 0, "0,0,0", ""),
      placed(18, 8, 0, "0,0,0", ""),
    ],
    features=[
      boxed(36, "10,70,9.5", "20,20,1", 6),
      boxed(37, "16,76,9.5", "8,8,6", 7),
      boxed(38, "150,80,0", "8,8,6", 8),
    ],
    joints=[joint(23, "revolute", 16, 17)],
    standard=",\"7\":{\"family\":\"hex_nut\",\"size\":\"M8\"},\"8\":{\"family\":\"bearing\",\"size\":\"608\"}",
  )
  debug_inspect(
    loose_lines(@inspect.loose_parts(model, only=[17, 18])),
    content=(
      #|[
      #|  "O17: 1 free, 1 joints, touches O11, a fastener",
      #|  "O18: 6 free, 0 joints, 50 from O11",
      #|]
    ),
  )
}

///|
test "only those asked for" {
  let model = nutted()
  debug_inspect(
    @inspect.loose_parts(model, only=[13, 12]).loose.map(l => l.occurrence),
    content="[13]",
  )
  let missing = Some(@inspect.loose_parts(model, only=[99])) catch { _ => None }
  assert_true(missing is None)
  let none = @inspect.loose_parts(assembled([], [], []))
  assert_true(none.loose.is_empty() && none.led.is_empty())
}

///|
test "mirror images and copies in a pattern move with another" {
  let image = "\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"},\"frame\":0,\"local\":[[-1,0,0,0],[0,1,0,0],[0,0,1,0],[270,0,0,1]]"
  let mirrored = nutted(
    occurrences=[placed(16, 3, 0, "-270,0,0", ",\"grounded\":false")],
    mirrors=",\"mirrors\":[{\"occurrence\":16,\"source\":13,\{image}}]",
  )
  debug_inspect(
    loose_lines(@inspect.loose_parts(mirrored))[2:].to_owned(),
    content=(
      #|["O15: 1 free, 1 joints, touches O11, a fastener", "O16 mirrors O13"]
    ),
  )
  let row = nutted(
    occurrences=[
      placed(16, 3, 0, "0,20,0", ",\"grounded\":false"),
      placed(17, 3, 0, "0,40,0", ",\"grounded\":false"),
    ],
    features=[
      "{\"id\":40,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"3\",\"spacing1\":\"20\"},\"components\":[3],\"occurrences\":[16,17],\"blend_copies_together\":true}",
    ],
  )
  debug_inspect(
    loose_lines(@inspect.loose_parts(row))[3:].to_owned(),
    content=(
      #|["O16 copies O13", "O17 copies O13"]
    ),
  )
}

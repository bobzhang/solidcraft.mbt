// Holes at the points of a sketch, and the copies a pattern leaves out.

///|
/// The points of a sketch a hole goes to when none are named: those of their own and the
/// middles of circles (`sketch_hole_points`).
fn hole_sites(sk : @sketch.Sketch) -> Array[String] {
  let taken : Set[Int32] = Set([])
  let round = sk.curves.filter_map(c => {
    match c.kind {
      Circle(c~, ..) | Ellipse(c~, ..) => Some(c)
      _ => None
    }
  })
  for curve in sk.curves {
    match curve.kind {
      Circle(..) => ()
      Ellipse(m~, ..) => taken.insert(m)
      Arc(c~, a~, b~) => {
        taken.insert(a)
        taken.insert(b)
        if !round.contains(c) {
          taken.insert(c)
        }
      }
      kind =>
        for p in kind.point_ids() {
          taken.insert(p)
        }
    }
  }
  let lines = sk.curves.filter_map(c => {
    match c.kind {
      Line(a~, b~) => Some((c, a, b))
      _ => None
    }
  })
  // The middle of a rectangle's helper diagonal belongs to the rectangle.
  for rule in sk.constraints {
    if rule.kind is Midpoint(p~, l~) &&
      sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) {
      let far = (v : Int32) => {
        let ends = []
        for line in lines {
          let (_, p, q) = line
          if (p == a && q == b) || (p == b && q == a) {
            continue
          }
          if p == v {
            ends.push(q)
          } else if q == v {
            ends.push(p)
          }
        }
        ends.sort()
        ends
      }
      let corners = far(a)
      if corners is [c, d] &&
        far(b) == corners &&
        ![a, b].contains(c) &&
        ![a, b].contains(d) &&
        lines
        .iter()
        .all(line => {
          line.0.construction ||
          ![a, b, c, d].iter().any(v => line.1 == v || line.2 == v)
        }) {
        taken.insert(p)
      }
    }
  }
  for centre in pattern_centres(sk) {
    let regular = (p : Int32) => {
      sk.curves
      .iter()
      .any(c => {
        !c.construction &&
        c.link is None &&
        (match c.kind {
          Circle(c~, ..) | Ellipse(c~, ..) => c == p
          _ => false
        })
      })
    }
    let helper = (p : Int32) => {
      sk.curves
      .iter()
      .any(c => {
        c.construction &&
        (match c.kind {
          Circle(c~, ..) | Ellipse(c~, ..) => c == p
          _ => false
        })
      })
    }
    let is_free = (p : Int32) => !regular(p) && !is_copied_point(sk, p)
    if is_free(centre) {
      taken.insert(centre)
    }
    if sk.points.get(centre) is Some(at) {
      for i, p in sk.points {
        let i = i.to_int()
        if (p.pos - at.pos).len() <= 1.0e-6 &&
          (p.link is Some(_) || helper(i)) &&
          is_free(i) {
          taken.insert(i)
        }
      }
    }
  }
  let sites = []
  for i, p in sk.points {
    if p.id != "origin" && !p.construction && !taken.contains(i.to_int()) {
      sites.push(p.id)
    }
  }
  sites
}

///|
/// The points the round patterns of a sketch turn about.
fn pattern_centres(sk : @sketch.Sketch) -> Array[Int32] {
  let centres = []
  for one in sk.patterns {
    if one.kind is Circular(round) &&
      sk.resolve_point(round.center) is Some(i) &&
      !centres.contains(i) {
      centres.push(i)
    }
  }
  for rule in sk.constraints {
    if rule.kind is PatternPoint(center=Some(i), ..) && !centres.contains(i) {
      centres.push(i)
    }
  }
  centres
}

///|
/// Whether a pattern of the sketch copies this point for its own sake.
fn is_copied_point(sk : @sketch.Sketch, p : Int32) -> Bool {
  sk.patterns
  .iter()
  .any(one => {
    let seeds = one.entities.filter_map(id => {
      if sk.curves.iter().any(c => c.id == id) {
        None
      } else {
        sk.resolve_point(id)
      }
    })
    seeds.contains(p) ||
    one.instances
    .iter()
    .any(copy => {
      copy.points
      .iter()
      .any(pair => {
        sk.resolve_point(pair.1) == Some(p) &&
        sk.resolve_point(pair.0) is Some(seed) &&
        seeds.contains(seed)
      })
    })
  }) ||
  sk.constraints
  .iter()
  .any(rule => {
    rule.kind is PatternPoint(p=from, q~, ..) &&
    (from == p || q == p) &&
    !sk.curves.iter().any(c => c.kind.point_ids().contains(from))
  })
}

///|
/// Places a hole at the points of a sketch, square to it.
fn hole_at_points(
  s : Session,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let saved = sketch_in(s, typed(given, "path_sketch"))
  guard s.model.features().iter().find_first(f => f.id == saved.id)
    is Some({ outcome: Sketch(plane~, ..), .. }) &&
    s.model.sketch_now(saved.id) is Some(sk) else {
    raise Unfit("The sketch is not built.")
  }
  let ids = match given.get("sites") {
    Some(Array([_, ..] as ids)) if typed(given, "which") != "all" =>
      ids.map(id => text_of(Some(id)))
    _ => hole_sites(sk)
  }
  let first = match ids {
    [] =>
      raise Unfit(
        "The sketch has no points or middles of circles to drill at. Add a point where each hole goes.",
      )
    [id, ..] =>
      match sk.resolve_point(id) {
        Some(i) => sk.points[i].pos
        None => raise Unfit("A point of the sketch is not there any more.")
      }
  }
  let points : Map[String, Json] = {
    "sketch": Json::number(saved.id.to_double()),
    "ids": Json::array(ids.map(id => Json::string(id))),
  }
  if typed(given, "way") == "other" {
    points["flip"] = true
  }
  let n = plane.normal()
  fields["points"] = Json::object(points)
  fields["position"] = point(@geom.PlaneGeom::to_world(plane, first))
  fields["direction"] = point({ x: -n.x, y: -n.y, z: -n.z, })
  // On a body's face the holes are for that body, and for none further along.
  let saved = s.model.design.feature_fields(saved.id) catch { _ => return }
  if saved
    is {
      "plane": {
        "type": "face",
        "anchor": { "target": { "body": String(body), .. }, .. },
        ..
      },
      ..
    } &&
    s.shown.any(b => b.name == body && b.component == s.active.component) {
    fields["participants"] = [Json::string(body)]
  }
}

///|
/// The copies left out, given by their numbers from 2 on (the original is 1), as a pattern
/// saves them; `across` is how many there are in a row.
fn left_out(text : String, across : Int32) -> Array[Json] raise Unfit {
  let out = []
  for word in text.replace_all(old=",", new=" ").split(" ") {
    if word.is_empty() {
      continue
    }
    let n = @string.parse_int(word) catch {
      _ =>
        raise Unfit(
          "Give the copies to leave out by their numbers, such as 3, 5.",
        )
    }
    if n < 2 {
      raise Unfit("The original stays: the first copy is number 2.")
    }
    let slot = Json::array([
      0,
      Json::number(((n - 1) / across).to_double()),
      Json::number(((n - 1) % across).to_double()),
    ])
    out.push(Json::array([slot]))
  }
  out
}

///|
/// The names of the bodies a pattern makes, each in its copy's place: one left out has an empty
/// name there. Without copies left out they are as they come. None at all when it isn't sure
/// which copy they are of.
fn in_slots(
  made : Array[String],
  values : Map[String, Json],
  picks : Map[String, Json],
) -> Array[String] raise Unfit {
  let out = left_out(typed(values, "without"), 1)
  if out.is_empty() {
    return made
  }
  let sources = list_of(picks.get("bodies")).length()
  guard typed(values, "what") != "steps" &&
    sources > 0 &&
    made.length() % sources == 0 else {
    return []
  }
  let gaps = []
  for one in out {
    if one is Array([Array([_, Number(n, ..), _])]) &&
      !gaps.contains(n.to_int() - 1) {
      gaps.push(n.to_int() - 1)
    }
  }
  gaps.sort()
  let mut each = made.length() / sources
  for gap in gaps {
    if gap <= each {
      each += 1
    }
  }
  let names = []
  let mut next = 0
  for _ in 0..<sources {
    for k in 0..<each {
      if gaps.contains(k) {
        names.push("")
      } else {
        names.push(made[next])
        next += 1
      }
    }
  }
  names
}

///|
/// The construction axis with this id, as a number for the file, and where it lies.
fn construction_named(
  s : Session,
  id : StringView,
) -> (Json, @values.Vec3, @values.Vec3) raise Unfit {
  for one in s.model.constructions() {
    if one.0.to_string() == id.to_owned() && one.1 is Axis(at, along) {
      return (Json::number(one.0.to_double()), at, along)
    }
  }
  raise Unfit("The design has no such axis.")
}

///|
/// One of the design's axes by its name.
fn world_axis(name : String) -> Json {
  match name {
    "X" => [1, 0, 0]
    "Y" => [0, 1, 0]
    _ => [0, 0, 1]
  }
}

///|
/// Copies round an axis, and how many inputs they have.
fn round_pattern(
  s : Session,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Int32 raise Unfit {
  let axis = typed(given, "axis")
  let pattern : Map[String, Json] = {
    "type": "circular",
    "axis": world_axis(axis),
    "origin": [0, 0, 0],
    "count": Json::string(typed(given, "count")),
    "angle": Json::string(typed(given, "angle")),
  }
  if axis.strip_prefix("c:") is Some(id) {
    let (id, at, along) = construction_named(s, id)
    pattern["axis_feature"] = id
    pattern["origin"] = point(at)
    pattern["axis"] = point(along)
  }
  spread(given, pattern, "side", "alignment", "reversed")
  let left = left_out(typed(given, "without"), 1)
  if !left.is_empty() {
    pattern["skip"] = Json::array(left)
  }
  fields["pattern"] = Json::object(pattern)
  2
}

///|
/// The side of the original the copies go to.
fn spread(
  given : Map[String, Json],
  pattern : Map[String, Json],
  side : String,
  alignment : String,
  reversed : String,
) -> Unit {
  match typed(given, side) {
    "both" => pattern[alignment] = "center"
    "other" => pattern[reversed] = true
    _ => ()
  }
}

///|
/// How many copies a row has and how far apart they are, in millimetres, where the tool says
/// one of the two (`pattern_row`).
fn row_of(
  s : Session,
  by : String,
  count : String,
  spacing : String,
  extent : String,
  centred : Bool,
) -> (Int32, Double) raise Unfit {
  let value = (text : String, kind : @expr.Kind) => {
    value_as(s, text, kind) catch {
      e => raise Unfit(reason(e))
    }
  }
  let many = () => {
    let n = value(count, Unitless)
    if !(n >= 1.0 && n < 100000.0 && n == n.round()) {
      raise Unfit("The number of copies must be a whole number from 1.")
    }
    n.to_int()
  }
  match by {
    "whole" => {
      let n = many()
      let long = value(extent, Length)
      (n, if n > 1 { long / (n - 1).to_double() } else { 0.0 })
    }
    "fill" => {
      let step = value(spacing, Length)
      let long = value(extent, Length)
      if !(step > 0.0 && long > 0.0) {
        raise Unfit("The distance and the length must be greater than zero.")
      }
      let reach = if centred { long / 2.0 } else { long }
      let tol = 1.0e-9 * (if long > 1.0 { long } else { 1.0 })
      let fit = ((reach + tol) / step).floor()
      if fit < 1.0 || fit > 100000.0 {
        raise Unfit("No copy fits in that length.")
      }
      (fit.to_int() * (if centred { 2 } else { 1 }) + 1, step)
    }
    _ => (many(), 0.0)
  }
}

///|
/// Copies in rows, and how many inputs they have.
fn row_pattern(
  s : Session,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Int32 raise Unfit {
  let pattern : Map[String, Json] = { "type": "rectangular" }
  let mut inputs = 0
  // What sets a row: its keys in the tool end in "2" for the second.
  let row = (n : String, last : String) => {
    pattern["dir\{n}"] = world_axis(typed(given, "axis\{last}"))
    let words = (key : String) => typed(given, "\{key}\{last}")
    let put = (key : String, text : String) => {
      inputs += 1
      pattern["\{key}\{n}"] = Json::string(text)
    }
    let by = words("by")
    let (many, step) = row_of(
      s,
      by,
      words("count"),
      words("spacing"),
      words("extent"),
      words("side") == "both",
    )
    // What follows from the rest is kept too, as SolidCraft does.
    match by {
      "whole" => {
        pattern["distance\{n}"] = "count_extent"
        put("count", words("count"))
        put("spacing", "\{step} mm")
        put("extent", words("extent"))
      }
      "fill" => {
        pattern["distance\{n}"] = "spacing_extent"
        put("count", "\{many}")
        put("spacing", words("spacing"))
        put("extent", words("extent"))
      }
      "gaps" => {
        let gaps = words("gaps")
          .split(",")
          .map(gap => gap.trim().to_owned())
          .filter(gap => gap != "")
          .to_array()
        guard gaps is [first, ..] else {
          raise Unfit(
            "Give the gaps one after the other, such as 10 mm, 20 mm.",
          )
        }
        let first = value_as(s, first, Length) catch {
          e => raise Unfit(reason(e))
        }
        pattern["distance\{n}"] = "count_list"
        put("count", words("count"))
        put("spacing", "\{first} mm")
        pattern["spacing_list\{n}"] = Json::array(
          gaps.map(g => Json::string(g)),
        )
        inputs += gaps.length()
      }
      _ => {
        put("count", words("count"))
        put("spacing", words("spacing"))
      }
    }
    spread(
      given,
      pattern,
      "side\{last}",
      if n == "1" {
        "alignment"
      } else {
        "alignment2"
      },
      if n == "1" {
        "reversed"
      } else {
        "reversed2"
      },
    )
    many
  }
  ignore(row("1", ""))
  let across = if typed(given, "by2") == "fill" ||
    !(typed(given, "count2") is ("" | "1")) {
    if typed(given, "axis2") == typed(given, "axis") {
      raise Unfit("The two directions must differ.")
    }
    row("2", "2")
  } else {
    1
  }
  let left = left_out(typed(given, "without"), across)
  if !left.is_empty() {
    pattern["skip"] = Json::array(left)
  }
  fields["pattern"] = Json::object(pattern)
  inputs
}

///|
/// The numbers of the copies a pattern leaves out, as the tool takes them.
fn copies_said(skip : Json?, across : Int32) -> String raise Unfit {
  let numbers = []
  for one in list_of(skip) {
    match one {
      Array([Array([Number(0, ..), Number(i, ..), Number(j, ..)])]) =>
        numbers.push(i.to_int() * across + j.to_int() + 1)
      _ =>
        raise Unfit("Copies of copies are left out, which the tool can't yet.")
    }
  }
  numbers.map(n => n.to_string()).join(", ")
}

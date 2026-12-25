///|
fn columns_in(json : Json) -> Mat {
  guard json is Array(columns) else { abort("columns") }
  let read = columns.mapi((k, c) => {
    guard c is Array(rows) else { abort("rows") }
    [
      ..rows.map(v => if v is Number(x, ..) { x } else { abort("number") }),
      if k == 3 {
        1.0
      } else {
        0.0
      },
    ]
  })
  Mat::from_columns(read).unwrap()
}

///|
fn id_of(json : Json?) -> UInt64 raise {
  whole_in(json.unwrap_or(Json::number(0)), "id")
}

///|
/// Parts without geometry, and no parameters.
fn parts_only(parts : Array[Part]) -> Setting {
  {
    parts,
    copies: Map([]),
    images: Map([]),
    inactive: [],
    trees: [],
    poses: [],
    eval: (e, kind) => {
      @expr.eval_with(e, name => raise ExprError("unknown parameter `\{name}`")).to_kind(
        kind,
      ) catch {
        ExprError(why) => raise Expression(why)
      }
    },
    parameter: name => raise ExprError("unknown parameter `\{name}`"),
    frame: (_, _) => raise NotCovered("no model"),
    radius: _ => raise NotCovered("no model"),
    size: _ => 0.0,
    contact: (_, _) => raise NotCovered("no model"),
    names: Map([]),
    sketch_owner: _ => raise NotCovered("no model"),
    outline: (_, _, _) => raise NotCovered("no model"),
    bounds: _ => raise NotCovered("no model"),
    round_end: (_, _) => None,
  }
}

///|
fn parts_in(json : Json?) -> Array[Part] raise {
  guard json is Some(Array(items)) else { return [] }
  items.map(item => {
    guard item is Object(o) else { abort("occurrence") }
    Part::{
      id: id_of(o.get("id")),
      name: text_in(o["name"], "name"),
      component: id_of(o.get("component")),
      parent: id_of(o.get("parent")),
      grounded: o.contains("grounded"),
      transform: columns_in(o["transform"]),
    }
  })
}

///|
fn entry(json : Json) -> String {
  match json {
    Number(x, ..) => x.to_string()
    String(s) => s
    _ => abort("a number")
  }
}

///|
fn entries(json : Json?) -> Array[String]? {
  match json {
    Some(Array(items)) => Some(items.map(entry))
    _ => None
  }
}

///|
fn direction(o : Map[String, Json], name : String) -> @values.Vec3? raise {
  match o.get(name) {
    Some(v) => Some(vector_in(v, name))
    None => None
  }
}

///|
fn Setting::side_in(self : Setting, json : Json) -> Origin raise {
  guard json is Object(o) else { abort("side") }
  let pick : Pick = match o {
    { "frame": Object(f), .. } =>
      AtFrame(
        origin=direction(f, "origin").unwrap(),
        z=direction(f, "z").unwrap(),
        x=direction(f, "x"),
      )
    { "plane": String(name), .. } => OnPlane(name~, pick=None, x=None)
    { "axis": String(name), .. } => OnAxis(name~, pick=None, x=None)
    _ =>
      AtPoint(
        point=direction(o, "point").unwrap(),
        z=direction(o, "z"),
        x=direction(o, "x"),
      )
  }
  self.pick(id_of(o.get("occurrence")), pick)
}

///|
test "assemblies as SolidCraft solves, drives and joins them" {
  for line in app_made {
    let all = @json.parse(line)
    guard all
      is {
        "what": String(what),
        "was": Object(was),
        "x": Object(x),
        "now": { "places": Object(places), "values": Object(values), .. },
        ..
      } else {
      abort("test data")
    }
    let setting = parts_only(parts_in(was.get("occurrences")))
    let assembly = Assembly::read(was.get("assembly"))
    let optional = (name : String) => x.get(name).map(entry)
    let (placed, settled, stopped) = if what.has_prefix("solve") {
      (setting.resolve(assembly), false, None)
    } else if what.has_prefix("drive") {
      let to = entries(x.get("values")).unwrap_or([
        optional("value").unwrap_or("0"),
      ])
      let run = setting.drive_to(assembly, id_of(x.get("joint")), Values(to))
      (run.placed, true, run.stopped_by_loop.map(s => s.1))
    } else {
      let kind = Kind::parse(entry(x["type"])).unwrap()
      let made = setting.create(assembly, 1000, {
        ..NewJoint::new(kind, setting.side_in(x["a"]), setting.side_in(x["b"])),
        name: optional("name"),
        values: entries(x.get("values")),
        flip: x.contains("flip"),
        offset: optional("offset"),
        offset_x: optional("offset_x"),
        angle: optional("angle"),
      })
      (made.placed, false, None)
    }
    // The app solves once more after a command that hasn't just placed the parts.
    let first = setting.moved(placed.written)
    let written = if settled {
      placed.written
    } else {
      first.resolve(placed.written.assembly, count=false).written
    }
    let now = if settled { first } else { first.moved(written) }
    for p in now.parts {
      let want = columns_in(places["\{p.id}"])
      for c in 0..<4 {
        for r in 0..<3 {
          if !((p.transform.at(c, r) - want.at(c, r)).abs() < 1.0e-9) {
            fail(
              "\{what}: \{p.name} is at \{p.transform.columns().map(c => c.map(v => v.to_string()).join(" ")).join(", ")}",
            )
          }
        }
      }
    }
    for j in written.assembly.joints {
      let want = values
        .get("\{j.id}")
        .unwrap_or(values[values.keys().last().unwrap()])
      guard want is Array(want) else { abort("values") }
      assert_eq(j.values.length(), want.length())
      for i, v in j.values {
        if !((v - number_in(want[i], "value")).abs() < 1.0e-9) {
          fail(
            "\{what}: \{j.name} has \{j.values.map(v => v.to_string()).join(" ")}",
          )
        }
      }
    }
    if all is { "stopped": Number(at, ..), .. } {
      assert_eq(stopped, Some(at))
    }
    let said = placed.solution.loops.map(l => l.message)
    match all {
      { "conflicts": Array(want), .. } => assert_eq(said, want.map(entry))
      _ => assert_true(said.is_empty())
    }
  }
}

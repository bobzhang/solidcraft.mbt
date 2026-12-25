// Copy, cut and paste in the page's sketcher. What was copied is a text the page keeps: the
// sketch it came from, the ids picked and what gave its sizes, so it can go into any sketch.

///|
/// What copying the picked curves and points takes: `{"curves": [], "points": []}` gives the
/// text for `paste`, or `{"why"}`.
#export_name("sketch_copy")
pub fn sketch_copy(text : String) -> String {
  try {
    guard sketching.val is Some(k) && session.val is Some(s) else {
      raise Unfit("No sketch is open.")
    }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let sk = k.sketch
    let ids = picked_ids(sk, asked)
    let taken = @sketchedit.copied(sk, ids)
    let sizes = sizes_of(s, sk, k.typed).map((_, pair) => {
      Json::array([Json::string(pair.0), Json::string(pair.1)])
    })
    sizes.retain((id, _) => taken.constraints.contains(id))
    let out : Json = {
      "sketch": sk.to_json(),
      "ids": Json::array(ids.map(id => Json::string(id))),
      "sizes": Json::object(sizes),
      "curves": whole(taken.curves),
      "points": whole(taken.points),
      "constraints": whole(taken.constraints.length()),
    }
    out.stringify()
  } catch {
    e => {
      let out : Json = { "why": Json::string(reason(e)) }
      out.stringify()
    }
  }
}

///|
/// What gives each driving dimension of the sketch its size, by the id of its constraint: as
/// typed or as its parameter has it, and the same without any parameter in it.
fn sizes_of(
  s : Session,
  sk : @sketch.Sketch,
  typed : Map[String, String],
) -> Map[String, (String, String)] raise {
  let parameters = Map([])
  for p in s.model.design.parameters() {
    parameters[p.name] = (p.expression, p.unit)
  }
  let sizes = Map([])
  for c in sk.constraints {
    guard c.kind.value() is Some(value) && !c.driven else { continue }
    let angle = c.kind.is_angle()
    let usual = if angle { "deg" } else { s.units() }
    let found = match typed.get(typed_key(c)) {
      Some(text) => Some((text, usual))
      None => c.param.bind(name => parameters.get(name))
    }
    guard found is Some((text, unit)) else { continue }
    let text = @expr.without_formula_marker(text)
    let unit = if @expr.unit_info(unit) is Some(_) { unit } else { usual }
    sizes[c.id] = if @expr.references(text).is_empty() {
      let text = if unit != usual && @expr.is_bare_number(text) {
        "\{text} \{unit}"
      } else {
        text
      }
      (text, text)
    } else {
      let size = if angle {
        @expr.Value::angle(value)
      } else {
        @expr.Value::length(value)
      }
      (text, "\{@expr.value_in_unit(size, unit)} \{unit}")
    }
  }
  sizes
}

///|
fn picked_ids(
  sk : @sketch.Sketch,
  asked : Map[String, Json],
) -> Array[String] raise Unfit {
  let ids = [
    ..indexes(asked.get("curves"), sk.curves.length()).map(c => sk.curves[c].id),
    ..indexes(asked.get("points"), sk.points.length()).map(p => sk.points[p].id),
  ]
  if ids.is_empty() {
    raise Unfit("Click the curves first.")
  }
  ids
}

///|
/// Put in what `sketch_copy` gave as `clip`: with its middle at `at`, or `steps` steps from the
/// original in the same sketch, or at the same place in another. `kin` says which it is:
/// "sketch", "design" or "other" for another design, whose parameters mean nothing here.
fn paste_clip(
  k : Sketching,
  s : Session,
  asked : Map[String, Json],
) -> @sketch.SolveReport raise {
  guard asked.get("clip")
    is Some(
      Object({ "sketch": saved, "ids": Array(ids), "sizes": Object(sizes), .. }),
    ) else {
    raise Unfit("Nothing was copied yet.")
  }
  let from = @sketch.Sketch::from_json(saved)
  let ids = ids.filter_map(id => if id is String(id) { Some(id) } else { None })
  let kin : @sketchedit.Kin = match asked.get("kin") {
    Some(String("sketch")) => SameSketch
    Some(String("other")) => OtherDesign
    _ => SameDesign
  }
  let taken = @sketchedit.copied(from, ids)
  let by = match (asked.get("at"), asked.get("steps")) {
    (Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })), _) =>
      @values.vec2(x, y) - taken.center
    (_, Some(Number(steps, ..))) => {
      let d = @sketchedit.paste_step(taken.extent) * steps
      @values.vec2(d, -d)
    }
    _ => @values.vec2(0.0, 0.0)
  }
  if !(size(by) < 1.0e7) {
    raise Unfit("That is not a place on the sketch.")
  }
  let texts = Map([])
  for id, pair in sizes {
    if pair is Array([String(known), String(plain)]) {
      texts[id] = if kin is OtherDesign { plain } else { known }
    }
  }
  brought(k, s, from, texts, sk => @sketchedit.paste(sk, from, ids, by, kin~))
}

///|
/// Give the sketch what the sketch `id` of the design holds, instead of its own.
fn replaced(
  k : Sketching,
  s : Session,
  id : String,
) -> @sketch.SolveReport raise {
  guard s.model.design.sketches.search_by(o => o.id.to_string() == id)
    is Some(index) &&
    Some(index) != k.index else {
    raise Unfit("Pick another sketch.")
  }
  let from = sketch_now(s, index)
  if !from.wires.is_empty() {
    raise Unfit("This port can't take curves in space from a sketch yet.")
  }
  let texts = sizes_of(s, from, Map([])).map((_, pair) => pair.0)
  k.typed.clear()
  brought(k, s, from, texts, sk => @sketchedit.replace_contents(sk, from))
}

///|
/// Let `bring` add to the sketch what it takes from `from`, whose sizes come from `texts`.
fn brought(
  k : Sketching,
  s : Session,
  from : @sketch.Sketch,
  texts : Map[String, String],
  bring : (@sketch.Sketch) -> @sketchedit.Pasted raise @sketchedit.Refused,
) -> @sketch.SolveReport raise {
  let values = Map([])
  for c in from.constraints {
    if texts.get(c.id) is Some(text) {
      values[c.id] = typed_value(s, text, c.kind.is_angle())
    }
  }
  let (made, report) = @sketchedit.edit(k.sketch, sk => {
    let made = bring(sk)
    for pair in made.constraints {
      if values.get(pair.0) is Some(value) &&
        sk.constraints.iter().find_first(c => c.id == pair.1) is Some(c) {
        c.set_value(value)
      }
    }
    made
  })
  for pair in made.constraints {
    if texts.get(pair.0) is Some(text) {
      k.typed[pair.1] = text
    }
  }
  report
}

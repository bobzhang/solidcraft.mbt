// What of a sketch is seen while it is edited, and its outlines of bodies frozen, followed again or
// hidden: `sketch.options`, `sketch.freeze_link`, `sketch.resume_link` and `sketch.link_visibility`
// of `crates/engine/src/cmd`, with `sketch_curves_visible` and `SketchPointVisibility` of `view.rs`.

///|
/// Which curves, and which points, are neither drawn nor picked.
fn unseen(sk : @sketch.Sketch) -> (Array[Bool], Array[Bool]) {
  let hidden = Set::from_iter(
    link_flags(sk).iter().filter(l => l.1.hidden).map(l => l.0),
  )
  let cut = sk.cut_sources()
  let curves = sk.curves.mapi((i, c) => {
    if c.spline_control_polygon_of is Some(_) && sk.view.hide_control_polygons {
      true
    } else if c.link is Some(id) && !sk.is_text_curve(i) {
      (c.construction && cut[i]) ||
      sk.view.hide_projected ||
      hidden.contains(id)
    } else {
      c.construction && sk.view.hide_construction
    }
  })
  let on = Array::make(sk.points.length(), false)
  let off = Array::make(sk.points.length(), false)
  for i, c in sk.curves {
    for p in c.kind.point_ids() {
      if p >= 0 && p < on.length() {
        if curves[i] {
          off[p] = true
        } else {
          on[p] = true
        }
      }
    }
  }
  let points = sk.points.mapi((i, p) => {
    if i == 0 {
      false
    } else {
      sk.view.hide_points ||
      (off[i] && !on[i]) ||
      (p.link is Some(id) && (hidden.contains(id) || sk.view.hide_projected))
    }
  })
  (curves, points)
}

///|
priv struct LinkFlags {
  frozen : Bool
  hidden : Bool
}

///|
/// Whether each link is frozen or hidden, by its id.
fn link_flags(sk : @sketch.Sketch) -> Map[String, LinkFlags] {
  let out : Map[String, LinkFlags] = Map([])
  if sk.links.is_empty() {
    return out
  }
  if sk.to_json() is Object({ "links": Array(links), .. }) {
    for link in links {
      if link is Object({ "id": String(id), .. } as link) {
        let frozen = link.get("frozen") is Some(True)
        let hidden = link.get("hidden") is Some(True)
        if frozen || hidden {
          out[id] = { frozen, hidden, }
        }
      }
    }
  }
  out
}

///|
/// The links that are frozen, hidden or cuts through a body, `{id: {"frozen", "hidden", "cuts"}}`, for the
/// page.
fn links_shown(sk : @sketch.Sketch) -> Json {
  let out : Map[String, Json] = Map([])
  for id, flags in link_flags(sk) {
    out[id] = Json::object({
      "frozen": Json::boolean(flags.frozen),
      "hidden": Json::boolean(flags.hidden),
      "cuts": Json::boolean(sk.link(id) is Some({ kind: Intersect, .. })),
    })
  }
  for c in sk.curves {
    if c.link is Some(id) &&
      !out.contains(id) &&
      sk.link(id) is Some({ kind: Intersect, .. }) {
      out[id] = { "frozen": false, "hidden": false, "cuts": true }
    }
  }
  Json::object(out)
}

///|
/// What is left out of the view of the sketch, by the names files have for it.
fn view_shown(sk : @sketch.Sketch) -> Json {
  let v = sk.view
  Json::object({
    "hide_profile": Json::boolean(v.hide_profile),
    "hide_points": Json::boolean(v.hide_points),
    "hide_dimensions": Json::boolean(v.hide_dimensions),
    "hide_constraints": Json::boolean(v.hide_constraints),
    "hide_projected": Json::boolean(v.hide_projected),
    "hide_construction": Json::boolean(v.hide_construction),
    "hide_control_polygons": Json::boolean(v.hide_control_polygons),
    "no_snap": Json::boolean(v.no_snap),
    "slice": Json::boolean(v.slice),
  })
}

///|
/// `view` turns one thing of the sketch's view, `"name"` as files have it, `"on"` or not; `link` sets
/// what of `"frozen"` and `"hidden"` is given for the links of `"curves"`, or of `"links"` by their ids, or
/// with `"again"` puts their lines where the bodies are now, frozen ones too, which stay frozen.
/// False when it is neither.
fn seen_so(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> Bool raise {
  match what {
    "view" => {
      let on = asked.get("on") is Some(True)
      let v = k.sketch.view
      match typed(asked, "name") {
        "hide_profile" => v.hide_profile = on
        "hide_points" => v.hide_points = on
        "hide_dimensions" => v.hide_dimensions = on
        "hide_constraints" => v.hide_constraints = on
        "hide_projected" => v.hide_projected = on
        "hide_construction" => v.hide_construction = on
        "hide_control_polygons" => v.hide_control_polygons = on
        "no_snap" => v.no_snap = on
        "slice" => v.slice = on
        _ => raise Unfit("A sketch has nothing like that to show.")
      }
    }
    "link" => {
      let ids = []
      for id in list_of(asked.get("links")) {
        if id is String(id) && k.sketch.link(id) is Some(_) {
          ids.push(id)
        }
      }
      for c in indexes(asked.get("curves"), k.sketch.curves.length()) {
        if k.sketch.curves[c].link is Some(id) && !ids.contains(id) {
          ids.push(id)
        }
      }
      if ids.is_empty() {
        raise Unfit("Pick a line that follows a body.")
      }
      if asked.get("frozen") is Some(_) &&
        ids.any(id => k.sketch.link(id) is Some({ kind: Text, .. })) {
        raise Unfit("Letters follow nothing.")
      }
      if asked.get("again") is Some(True) {
        guard k.index is Some(index) else {
          raise Unfit("These lines are where the bodies are.")
        }
        let frozen = ids.filter(id => {
          link_flags(k.sketch).get(id) is Some({ frozen: true, .. })
        })
        k.sketch = with_flags(k.sketch, frozen, { "frozen": false })
        follow_again(k, index)
        k.sketch = with_flags(k.sketch, frozen, { "frozen": true })
        return true
      }
      let resumed = asked.get("frozen") is Some(False)
      k.sketch = with_flags(k.sketch, ids, asked)
      if resumed && k.index is Some(index) {
        follow_again(k, index)
      }
    }
    "annotate" => annotate(k, asked)
    _ => return false
  }
  true
}

///|
/// What is written with the dimension `"id"`: its `"tolerance"`, `"plus_minus"` with `"upper"` and
/// `"lower"` measured from its value, `"limits"` with the two sizes themselves, `"fit"` with a code such
/// as `H7`, or `"none"`; its `"role"`, `"normal"`, `"auxiliary"` or `"exact"`; and for how many features
/// it stands, `"count"`. With `"reset"` its text goes back to its first place.
fn annotate(k : Sketching, asked : Map[String, Json]) -> Unit raise {
  guard session.val is Some(s) else { raise Unfit("No design is open.") }
  let id = typed(asked, "id")
  guard k.sketch.constraints.iter().find_first(c => c.id == id) is Some(c) &&
    c.kind.value() is Some(_) else {
    raise Unfit("The dimension is not there any more.")
  }
  if asked.get("reset") is Some(True) {
    c.text = None
    return
  }
  let angle = c.kind.is_angle()
  let size = (name : String) => {
    let text = typed(asked, name).trim().to_owned()
    if text == "" {
      raise Unfit("Type both sizes of the tolerance.")
    }
    typed_value(s, text, angle)
  }
  let tolerance : @sketch.DimensionTolerance? = match
    typed(asked, "tolerance") {
    "" | "none" => None
    "plus_minus" => Some(PlusMinus(plus=size("upper"), minus=-size("lower")))
    "limits" => Some(Limits(upper=size("upper"), lower=size("lower")))
    "fit" => Some(Fit(typed(asked, "fit").trim().to_owned()))
    _ => raise Unfit("There is no such tolerance.")
  }
  let role : @sketch.DimensionRole = match typed(asked, "role") {
    "auxiliary" => Auxiliary
    "exact" => Exact
    _ => Normal
  }
  let count = match typed(asked, "count").trim() {
    "" | "1" => None
    text => {
      let n = @string.parse_uint(text) catch {
        _ => raise Unfit("How many it stands for is a whole number.")
      }
      Some(n)
    }
  }
  match tolerance {
    Some(PlusMinus(plus~, minus~)) if plus <= -minus =>
      raise Unfit(
        "What is allowed above must be more than what is allowed below.",
      )
    Some(Fit(fit)) if !angle && !@sketch.valid_fit(fit) =>
      raise Unfit(
        "A fit is a letter and a grade from 1 to 18, such as H7 for a hole or g6 for a shaft.",
      )
    _ => ()
  }
  @sketch.check_annotation(role, tolerance, count, angle) catch {
    e => raise Unfit(sentence(reason(e)))
  }
  c.tolerance = tolerance
  c.role = role
  c.count = count
}

///|
/// A dimension's label with what is written beside its value.
fn noted_label(k : Sketching, c : @sketch.Constraint) -> String {
  let value = label(k, c)
  let unit = match session.val {
    Some(s) => unit_size(s)
    None => 1.0
  }
  let angle = c.kind.is_angle()
  let shown = (v : Double) => {
    if angle {
      v * 180.0 / @math.PI
    } else {
      v / unit
    }
  }
  let count = match c.count {
    Some(n) => "\{n}× "
    None => ""
  }
  let tolerance = match c.tolerance {
    Some(t) => t.suffix(shown)
    None => ""
  }
  let text = count + value + tolerance
  if c.role is Auxiliary && !c.driven {
    "(\{text})"
  } else {
    text
  }
}

///|
/// What was set with `annotate`, for its fields.
fn annotated(k : Sketching, c : @sketch.Constraint) -> Json {
  let unit = match session.val {
    Some(s) => unit_size(s)
    None => 1.0
  }
  let shown = (v : Double) => {
    let v = if c.kind.is_angle() { v * 180.0 / @math.PI } else { v / unit }
    let v = (v * 1.0e6).round() / 1.0e6
    Json::string(if v == 0.0 { "0" } else { v.to_string() })
  }
  ignore(k)
  let out : Map[String, Json] = {
    "tolerance": "none",
    "role": Json::string(
      match c.role {
        Normal => "normal"
        Auxiliary => "auxiliary"
        Exact => "exact"
      },
    ),
    "count": Json::string(c.count.map_or("", n => n.to_string())),
    "moved": Json::boolean(c.text is Some(_)),
  }
  match c.tolerance {
    Some(PlusMinus(plus~, minus~)) => {
      out["tolerance"] = "plus_minus"
      out["upper"] = shown(plus)
      out["lower"] = shown(-minus)
    }
    Some(Limits(upper~, lower~)) => {
      out["tolerance"] = "limits"
      out["upper"] = shown(upper)
      out["lower"] = shown(lower)
    }
    Some(Fit(fit)) => {
      out["tolerance"] = "fit"
      out["fit"] = Json::string(fit)
    }
    None => ()
  }
  Json::object(out)
}

///|
fn with_flags(
  sk : @sketch.Sketch,
  ids : Array[String],
  asked : Map[String, Json],
) -> @sketch.Sketch raise {
  guard sk.to_json() is Object(whole) else {
    raise Unfit("The sketch can't be read.")
  }
  whole["links"] = Json::array(
    list_of(whole.get("links")).map(link => {
      guard link is Object({ "id": String(id), .. } as link) && ids.contains(id) else {
        return link
      }
      let link = link.copy()
      for name in ["frozen", "hidden"] {
        match asked.get(name) {
          Some(True) => link[name] = Json::boolean(true)
          Some(False) => link.remove(name)
          _ => ()
        }
      }
      Json::object(link)
    }),
  )
  @sketch.Sketch::from_json(Json::object(whole))
}

///|
/// What the lines of the open sketch follow: `[{"id", "kind", "of", "name", "curves", "points", "frozen",
/// "hidden", "gone"}]`, with `of` what files call the source, `name` its body or sketch, and `gone` when
/// that body isn't there before the sketch any more.
#export_name("sketch_follows")
pub fn sketch_follows() -> String {
  guard session.val is Some(s) &&
    sketching.val is Some(k) &&
    k.sketch.to_json() is Object({ "links": Array(links), .. }) else {
    return "[]"
  }
  let steps = s.model.features()
  let next = match k.index {
    Some(i) => {
      let id = s.model.design.sketches[i].id
      steps.search_by(f => f.id == id).unwrap_or(0)
    }
    None => steps.length()
  }
  let bodies : Set[String] = Set([])
  if next > 0 {
    for b in steps[next - 1].after {
      bodies.insert(b.name)
    }
  }
  let out : Array[Json] = []
  for link in links {
    guard link
      is Object({ "id": String(id), "source": Object(source), .. } as link) &&
      !(link.get("kind") is Some(String("text"))) else {
      continue
    }
    let name = match source {
      { "body": String(body), .. } => body
      { "sketch": Number(n, ..), .. } | { "feature": Number(n, ..), .. } =>
        match steps.iter().find_first(f => f.id == n.to_uint64()) {
          Some(f) => f.name
          None => ""
        }
      { "name": String(name), .. } => name
      _ => ""
    }
    let places = (n : Int32, on : (Int32) -> Bool) => {
      Json::array(Array::makei(n, i => i).filter(on).map(whole))
    }
    let flag = (name : String) => Json::boolean(link.get(name) is Some(True))
    out.push({
      "id": Json::string(id),
      "kind": link.get("kind").unwrap_or("project"),
      "of": source.get("type").unwrap_or(""),
      "name": Json::string(name),
      "curves": places(k.sketch.curves.length(), i => {
        k.sketch.curves[i].link is Some(own) && own == id
      }),
      "points": places(k.sketch.points.length(), i => {
        k.sketch.points[i].link is Some(own) && own == id
      }),
      "frozen": flag("frozen"),
      "hidden": flag("hidden"),
      "gone": Json::boolean(
        link.get("lost") is Some(True) ||
        (
          source.get("body") is Some(_) &&
          !(link.get("placement") is Some(_)) &&
          !bodies.contains(name)
        ),
      ),
    })
  }
  Json::array(out).stringify()
}

///|
/// Put the outlines of the open sketch, step `index` of the design's sketches, where the bodies have
/// them now.
fn follow_again(k : Sketching, index : Int32) -> Unit raise {
  guard session.val is Some(s) else { raise Unfit("No design is open.") }
  untry()
  let before = s.model.design.copy()
  let marker = s.model.marker()
  let id = s.model.design.sketches[index].id
  let found : Result[@sketch.Sketch, String] = try {
    write_shared(s, index, k)
    s.model.update()
    let step = s.model.features().iter().find_first(f => f.id == id)
    match (step, s.model.sketch_now(id)) {
      (Some({ outcome: Sketch(..), notes, .. }), Some(sketch)) if !notes.any(note => {
          note.contains("as it was saved")
        }) => Ok(sketch.copy())
      (Some({ outcome: Failed(why), .. }), _) => Err(sentence(why))
      _ => Err("This port can't find again what these lines followed.")
    }
  } catch {
    e => Err(reason(e))
  }
  s.model.design.restore(before)
  s.model.update()
  s.model.set_marker(marker)
  let now = match found {
    Ok(now) => now
    Err(why) => raise Unfit(why)
  }
  let sk = k.sketch
  guard now.points.length() == sk.points.length() &&
    now.curves.length() == sk.curves.length() else {
    raise Unfit(
      "What these lines followed has other edges now; this port can't take that over yet.",
    )
  }
  for i, p in now.points {
    sk.points[i].pos = p.pos
  }
  for i, c in now.curves {
    sk.curves[i].kind = c.kind
  }
}

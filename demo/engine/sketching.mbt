// The page's sketcher: a sketch being drawn, solved after every change by the ported
// solver, then put in the design. What a tool draws and which constraints it adds are as
// SolidCraft's sketch tools do it; the page says where the pointer is.

///|
priv struct Sketching {
  mut sketch : @sketch.Sketch
  /// The sketch of the design this is, by its index there; `None` for a new one.
  index : Int32?
  /// The component it is in; the plane is in that one's frame.
  component : UInt64
  plane : @values.Plane
  /// The plane as files have it, for a new sketch.
  plane_json : Json
  /// What was typed for dimensions, by their constraint.
  mut typed : Map[String, String]
  undo : Array[(@sketch.Sketch, Map[String, String])]
  redo : Array[(@sketch.Sketch, Map[String, String])]
  mut report : @sketch.SolveReport
  /// Where every point was when a drag began.
  mut dragged : @sketch.Sketch?
}

///|
let sketching : Ref[Sketching?] = Ref(None)

///|
/// Begin a sketch: `{"plane": "XY"}`, `{"face": {body, face, point}}` for a flat face, or
/// `{"sketch": id}` to change one of the design. With an `offset`, the new sketch lies that
/// far from the plane or face.
#export_name("sketch_begin")
pub fn sketch_begin(text : String) -> String {
  guard session.val is Some(s) else { return "No design is open." }
  try {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("No plane was given.")
    }
    let (index, plane, plane_json) = match asked {
      { "sketch": String(id), .. } => {
        guard s.model.design.sketches
          .iter()
          .find_first(k => k.id.to_string() == id)
          is Some(found) &&
          s.model.design.sketches.search_by(k => k.id == found.id)
          is Some(index) else {
          raise Unfit("The design has no such sketch.")
        }
        guard s.model.features().iter().find_first(f => f.id == found.id)
          is Some({ outcome: Sketch(plane~, stored~), notes, .. }) &&
          // On a face it is where the build put it, unless that says it stayed behind.
          !((stored || !s.model.design.sketch(index).sketch.links.is_empty()) &&
          notes.any(note => note.contains("as it was saved"))) else {
          raise Unfit(
            "This sketch lies on something this port does not follow yet, so it can't be changed here.",
          )
        }
        (Some(index), plane, Json::null())
      }
      _ => {
        let (plane, kept) = plane_asked(s, asked)
        (None, plane, kept)
      }
    }
    let (plane, plane_json) = match asked.get("offset") {
      Some(String(offset)) if index is None && !no_length(s, offset) => {
        let beside = beside(s, plane_json, offset)
        (plane_of(s, beside), beside)
      }
      _ => (plane, plane_json)
    }
    let sketch = match index {
      Some(i) => sketch_now(s, i)
      None => @sketch.Sketch::new()
    }
    let report = sketch.solve()
    sketching.val = Some({
      sketch,
      component: match index {
        Some(i) => s.model.design.sketches[i].component
        None => s.active.component
      },
      index,
      plane,
      plane_json,
      typed: Map([]),
      undo: [],
      redo: [],
      report,
      dragged: None,
    })
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// A sketch of the design with its values, and its outlines where the bodies have them now.
fn sketch_now(s : Session, index : Int32) -> @sketch.Sketch raise {
  let solved = s.model.design.solved(index)
  if solved.links.is_empty() {
    return solved
  }
  match s.model.sketch_now(s.model.design.sketches[index].id) {
    Some(sketch) => sketch.copy()
    None => solved
  }
}

///|
/// Where a new sketch on `plane`, as files have it, would lie.
fn plane_of(s : Session, plane : Json) -> @values.Plane raise {
  untry()
  let before = s.model.design.copy()
  let found : Result[@values.Plane, String] = try {
    let id = s.model.design.add_sketch(plane, among=new_in_active(s))
    s.model.update()
    match
      s.model.features().iter().find_first(f => f.id == id).map(f => f.outcome) {
      Some(Sketch(plane~, ..)) => Ok(plane)
      Some(Failed(why)) => Err(why)
      _ => Err("The sketch can't lie there.")
    }
  } catch {
    e => Err(reason(e))
  }
  s.model.design.restore(before)
  s.model.update()
  s.model.set_marker(s.model.features().length())
  match found {
    Ok(plane) => plane
    Err(why) => raise Unfit(why)
  }
}

///|
/// Do what a tool asks: `{"do": "line", …}`. "" when it is done; otherwise the sketch is as
/// it was and this says why.
#export_name("sketch_do")
pub fn sketch_do(text : String) -> String {
  guard sketching.val is Some(k) else { return "No sketch is open." }
  let kept = (k.sketch.copy(), k.typed.copy())
  told.val = ""
  try {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let report = act(k, what, asked)
    keep_groups(kept.0, k.sketch, what, asked)
    let report = match (what, k.sketch.constraints.last()) {
      ("dimension", Some(c)) if report.ok() && report.redundant.contains(c.id) => {
        // The rest gives this size already: it shows it and drives nothing.
        c.driven = true
        k.typed.remove(c.id)
        settled(k.sketch)
      }
      _ => report
    }
    if !report.ok() {
      raise Unfit(failure(k, report))
    }
    if !(what is ("link" | "relink")) && !links_held(kept.0, k.sketch) {
      raise Unfit(
        "These lines follow a body or are letters, so they go or stay together. Break the link to change them.",
      )
    }
    k.report = report
    k.undo.push(kept)
    if k.undo.length() > MOST_UNDO {
      k.undo.remove(0) |> ignore
    }
    k.redo.clear()
    ""
  } catch {
    e => {
      k.sketch = kept.0
      k.typed = kept.1
      k.report = k.sketch.solve()
      reason(e)
    }
  }
}

///|
fn failure(k : Sketching, report : @sketch.SolveReport) -> String {
  if !report.folded.is_empty() || report.oversized is Some(_) {
    return sentence(report.failure(id => id))
  }
  let names = []
  for c in k.sketch.constraints {
    if report.failing.contains(c.id) {
      let name = label(k, c)
      if !names.contains(name) {
        names.push(name)
      }
    }
  }
  if names.is_empty() {
    "The sketch can't be solved like this."
  } else {
    "These can't hold together: \{names.join(", ")}."
  }
}

///|
/// An index the page gave, among `count`.
fn index_in(value : Json?, count : Int32) -> Int32 raise Unfit {
  guard value is Some(Number(n, ..)) &&
    n >= 0 &&
    n < count.to_double() &&
    n == n.floor() else {
    raise Unfit("What was picked is not there any more.")
  }
  n.to_int()
}

///|
fn indexes(value : Json?, count : Int32) -> Array[Int32] raise Unfit {
  guard value is Some(Array(all)) else { return [] }
  let out = []
  for one in all {
    let i = index_in(Some(one), count)
    if !out.contains(i) {
      out.push(i)
    }
  }
  out
}

///|
/// A place the pointer was, `{"x", "y"}`, on a point (`"p"`) or on a curve (`"c"`), as the
/// index of a point there. With `fresh` a point it was on is only made coincident later.
fn place(k : Sketching, value : Json?) -> Int32 raise {
  guard value
    is Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. } as at)) &&
    x.abs() < 1.0e6 &&
    y.abs() < 1.0e6 else {
    raise Unfit("That is not a place on the sketch.")
  }
  if at.get("p") is Some(p) {
    return index_in(Some(p), k.sketch.points.length())
  }
  let p = k.sketch.add_point(@values.vec2(x, y))
  if at.get("c") is Some(c) {
    let c = index_in(Some(c), k.sketch.curves.length())
    k.sketch.add_constraint(PointOnCurve(p~, c~)) |> ignore
  }
  p
}

///|
fn dot2(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn size(a : @values.Vec2) -> Double {
  @math.hypot(a.x, a.y)
}

///|
fn where_is(k : Sketching, p : Int32) -> @values.Vec2 {
  k.sketch.points[p].pos
}

///|
/// A value typed for a dimension, worked out with the design's parameters: millimetres or
/// radians.
fn typed_value(s : Session, text : String, angle : Bool) -> Double raise {
  value_as(s, text, if angle { Angle } else { Length })
}

///|
/// A typed value worked out with the design's parameters.
fn value_as(s : Session, text : String, kind : @expr.Kind) -> Double raise {
  let table = Map([])
  for p in s.model.design.parameters() {
    if p.value is Some(value) {
      table[p.name] = (value, p.unit)
    }
  }
  // A bare number is in the design's unit.
  let defaults = { ..@expr.Defaults::default(), len: unit_size(s), }
  let value = @expr.eval_with(text, defaults~, name => {
    guard table.get(name) is Some((value, unit)) else {
      raise @expr.ExprError("unknown parameter `\{name}`")
    }
    match unit {
      "" => @expr.Value::num(value)
      "deg" | "rad" => @expr.Value::angle(value)
      _ => @expr.Value::length(value)
    }
  }).to_kind(kind, defaults~)
  if value.is_nan() || value.is_inf() {
    raise Unfit("That is not a size.")
  }
  value
}

///|
/// Do it to the sketch and solve that.
fn act(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> @sketch.SolveReport raise {
  let sk = k.sketch
  let (first, first_point) = (sk.curves.length(), sk.points.length())
  let had = sk.constraints.map(c => c.id)
  match what {
    "line" => {
      guard asked.get("points") is Some(Array(points)) && points.length() >= 2 else {
        raise Unfit("A line needs two points.")
      }
      let mut before = place(k, Some(points[0]))
      for i in 1..<points.length() {
        let next = place(k, Some(points[i]))
        if next == before ||
          size(where_is(k, before) - where_is(k, next)) < 1.0e-6 {
          raise Unfit("The line has no length.")
        }
        let l = sk.add_line_pts(before, next)
        if points[i] is Object({ "level": String(level), .. }) {
          sk.add_constraint(
            if level == "h" {
              Horizontal(l~)
            } else {
              Vertical(l~)
            },
          )
          |> ignore
        }
        before = next
      }
    }
    "rectangle" => {
      let middle = asked.get("from") is Some("middle")
      let first = place(k, asked.get("a"))
      let a = where_is(k, first)
      let second = place(k, asked.get("b"))
      let b = where_is(k, second)
      if (a.x - b.x).abs() < 1.0e-6 || (a.y - b.y).abs() < 1.0e-6 {
        raise Unfit("The rectangle has no size.")
      }
      let from = if middle {
        @values.vec2(2.0 * a.x - b.x, 2.0 * a.y - b.y)
      } else {
        a
      }
      let p1 = if middle { sk.add_point(from) } else { first }
      let p2 = sk.add_point(@values.vec2(b.x, from.y))
      let p4 = sk.add_point(@values.vec2(from.x, b.y))
      let lines = [
        sk.add_line_pts(p1, p2),
        sk.add_line_pts(p2, second),
        sk.add_line_pts(second, p4),
        sk.add_line_pts(p4, p1),
      ]
      for i, l in lines {
        sk.add_constraint(
          if i % 2 == 0 {
            Horizontal(l~)
          } else {
            Vertical(l~)
          },
        )
        |> ignore
      }
      if middle {
        let diagonal = sk.add_line_pts(p1, second)
        sk.curves[diagonal].construction = true
        // The other one crosses it there as it is.
        let other = sk.add_line_pts(p2, p4)
        sk.curves[other].construction = true
        sk.add_constraint(Midpoint(p=first, l=diagonal)) |> ignore
      }
    }
    "circle" => {
      let c = place(k, asked.get("c"))
      let centre = where_is(k, c)
      guard asked.get("rim")
        is Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. } as rim)) else {
        raise Unfit("The circle has no size.")
      }
      let radius = size(centre - @values.vec2(x, y))
      if radius < 1.0e-6 {
        raise Unfit("The circle has no size.")
      }
      let circle = sk.add_circle(centre, radius, c~)
      if rim.get("p") is Some(p) {
        let p = index_in(Some(p), sk.points.length())
        sk.add_constraint(PointOnCurve(p~, c=circle)) |> ignore
      }
    }
    "arc" => {
      let a = place(k, asked.get("a"))
      let b = place(k, asked.get("b"))
      let (pa, pb) = (where_is(k, a), where_is(k, b))
      guard asked.get("over")
        is Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) else {
        raise Unfit("The arc needs a third point.")
      }
      let over = @values.vec2(x, y)
      let (u, v) = (pb - pa, over - pa)
      let turn = 2.0 * (u.x * v.y - u.y * v.x)
      if turn.abs() < 1.0e-9 * (dot2(u, u) + dot2(v, v)) {
        raise Unfit("These three points are on a line.")
      }
      let centre = @values.vec2(
        pa.x + (v.y * dot2(u, u) - u.y * dot2(v, v)) / turn,
        pa.y + (u.x * dot2(v, v) - v.x * dot2(u, u)) / turn,
      )
      // An arc runs anticlockwise from `a` to `b`.
      let _ = if turn > 0.0 {
        sk.add_arc(centre, pb, pa, a=b, b=a)
      } else {
        sk.add_arc(centre, pa, pb, a~, b~)
      }
    }
    "spline" => {
      guard asked.get("points") is Some(Array(points)) &&
        points.length() is (2..<=200) else {
        raise Unfit("A spline needs two points or more.")
      }
      let through = []
      for p in points {
        let next = place(k, Some(p))
        if through.last() is Some(before) &&
          size(where_is(k, before) - where_is(k, next)) < 1.0e-6 {
          raise Unfit("Two of the points are in one place.")
        }
        through.push(next)
      }
      if asked.get("closed") is Some(True) && through.last() != Some(through[0]) {
        // A last point just on the first is the first.
        if through.last() is Some(last) &&
          size(where_is(k, last) - where_is(k, through[0])) < 1.0e-6 {
          through.pop() |> ignore
        }
        through.push(through[0])
      }
      let periodic = through.length() > 3 && through.last() == Some(through[0])
      sk.add_curve(
        Spline(pts=through, control=false, degree=3, periodic~, nurbs=None, handles=[]),
      )
      |> ignore
    }
    "constrain" =>
      match typed(asked, "kind") {
        "nearest" => {
          let kind = nearest_constraint(
            sk,
            indexes(asked.get("curves"), sk.curves.length()),
            indexes(asked.get("points"), sk.points.length()),
          )
          sk.add_constraint(kind) |> ignore
        }
        "polygon" =>
          regular_polygon(sk, indexes(asked.get("curves"), sk.curves.length()))
        _ => constrain(k, asked)
      }
    "equation" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      from_formulas(k, s, asked)
    }
    "listed" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      spline_of_list(k, s, asked)
    }
    "constrain_all" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      let datum = match asked.get("from") {
        Some(Number(_, ..)) as from => index_in(from, sk.points.length())
        _ => 0
      }
      constrain_all(k, s, datum, !(asked.get("sizes") is Some(False)))
      return settled(k.sketch)
    }
    "dimension" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      let text = @values.vec2(number_of(asked, "x"), number_of(asked, "y"))
      let kind = dimension(k, asked, text)
      let id = sk.add_constraint(kind)
      if sk.constraints.iter().find_first(c => c.id == id) is Some(c) {
        c.text = match @dims.dim_frame_at(sk, c.kind, None) {
          Some(frame) => Some(@dims.encode_text(frame, text))
          None => None
        }
      }
      let typed = typed(asked, "value").trim().to_owned()
      if typed != "" {
        return give(k, s, id, typed)
      }
    }
    "value" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      return give(
        k,
        s,
        typed(asked, "id"),
        typed(asked, "value").trim().to_owned(),
      )
    }
    "construction" =>
      for c in indexes(asked.get("curves"), sk.curves.length()) {
        sk.curves[c].construction = !sk.curves[c].construction
      }
    "centreline" => {
      let lines = indexes(asked.get("curves"), sk.curves.length())
      if lines.is_empty() || lines.any(c => !(sk.curves[c].kind is Line(..))) {
        raise Unfit("Pick lines.")
      }
      let all = lines.all(c => sk.curves[c].centerline)
      for c in lines {
        sk.curves[c].centerline = !all
        if !all {
          sk.curves[c].construction = false
          sk.curves[c].infinite = false
        }
      }
    }
    "detach" => {
      let c = index_in(asked.get("c"), sk.curves.length())
      let p = index_in(asked.get("p"), sk.points.length())
      @sketchedit.detach_point(sk, c, p) |> ignore
    }
    "tie" => @sketchedit.tie_ends(sk) |> ignore
    "driven" => drives(k, typed(asked, "id"))
    "name" => name_measured(k, typed(asked, "id"), typed(asked, "name"))
    "diameter" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      across(k, s, typed(asked, "id"))
    }
    "delete" => {
      guard asked.get("constraints") is Some(Array(ids)) else {
        raise Unfit("Nothing was picked.")
      }
      let going = (c : @sketch.Constraint) => {
        ids.any(id => id == Json::string(c.id))
      }
      if sk.constraints.any(c => c.kind is OffsetDistance(..) && going(c)) {
        sk.refresh_offsets()
      }
      sk.constraints.retain(c => !going(c))
      let curves = with_text(
        sk,
        indexes(asked.get("curves"), sk.curves.length()),
      )
      let mut points = indexes(asked.get("points"), sk.points.length()).filter(p => {
        p != 0
      })
      // The points only the deleted curves had go with them.
      let of_curves = []
      for c in curves {
        for p in sk.curves[c].kind.point_ids() {
          if p != 0 && !of_curves.contains(p) {
            of_curves.push(p)
          }
        }
      }
      let left = sk.curves
        .mapi((i, c) => (i, c))
        .filter(e => !curves.contains(e.0))
      let lonely = of_curves.filter(p => !left.any(e => e.1.kind.uses(p)))
      points = [..points, ..lonely.filter(p => !points.contains(p))]
      let gone = sk.curves
        .mapi((i, c) => (i, c))
        .filter(e => curves.contains(e.0) || points.any(p => e.1.kind.uses(p)))
        .map(e => e.1.id)
      for offset in sk.offsets {
        if offset.topology is Some(t) &&
          offset.outputs.any(id => gone.contains(id)) &&
          t.roles.any(r => {
            !r.retired && r.kind is Arc && !gone.contains(r.output)
          }) {
          raise Unfit(
            "Delete the whole offset, or its size first: its curves belong together.",
          )
        }
      }
      sk.release_offsets_following(gone)
      // The points that go with the curves give the others new places.
      let ids = points.map(p => sk.points[p].id)
      sk.remove_curves(curves)
      let rest = []
      for i, p in sk.points {
        if ids.contains(p.id) {
          rest.push(i)
        }
      }
      sk.remove_points(rest)
    }
    "paste" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      return paste_clip(k, s, asked)
    }
    "replace" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      return replaced(k, s, typed(asked, "sketch"))
    }
    _ => {
      if grouped(k, what, asked) {
        return settled(sk)
      }
      if shifted(k, what, asked) is Some(report) {
        return report
      }
      if !shape(k, what, asked) &&
        !splined(k, what, asked) &&
        !linked(k, what, asked) &&
        !seen_so(k, what, asked) &&
        !guided(k, what, asked) {
        return change(k, what, asked)
      }
    }
  }
  if sk.curves.length() > first {
    untied(sk, first)
    if what
      is ("line"
      | "rectangle"
      | "circle"
      | "arc"
      | "arc_centre"
      | "circle_two"
      | "circle_three"
      | "rectangle_three"
      | "rectangle_edge"
      | "rectangle_rounded"
      | "polygon_edge"
      | "slot_middle") {
      @sketchedit.connect_new(sk, first_point) |> ignore
    }
    implied_gone(sk, had)
  }
  settled(sk)
}

///|
/// Let the dimension `id` only measure, or give the size again.
fn drives(k : Sketching, id : String) -> Unit raise {
  let sk = k.sketch
  guard sk.constraints.iter().find_first(c => c.id == id) is Some(c) &&
    c.kind.value() is Some(_) else {
    raise Unfit("The dimension is not there any more.")
  }
  if !c.driven {
    if sharing(sk, c).length() > 1 {
      raise Unfit("This size is shared with others: change it there.")
    }
    k.typed.remove(typed_key(c))
    c.param = None
    c.driven = true
    return
  }
  c.driven = false
  c.param = None
  if sk.copy().solve().redundant.contains(id) {
    raise Unfit("The rest gives this size already: it can only measure.")
  }
}

///|
/// Give a dimension that only measures a name, by which formulas can read it.
fn name_measured(k : Sketching, id : String, name : String) -> Unit raise {
  guard session.val is Some(s) &&
    k.sketch.constraints.iter().find_first(c => c.id == id) is Some(c) &&
    c.driven &&
    c.kind.value() is Some(_) else {
    raise Unfit("Only a size that measures can be given a name here.")
  }
  if c.driven_param is Some(old) {
    raise Unfit("It is called \{old} already: rename it in the Parameters.")
  }
  // Two sizes of this sketch, before the design has either name.
  if k.sketch.constraints.any(o => o.driven_param is Some(n) && n == name) ||
    s.model.design.parameters().any(p => p.name == name) {
    raise Unfit("There is a parameter \{name} already.")
  }
  // The design knows which names are free and allowed.
  s.model.design.copy().set_parameter(name, "1") |> ignore
  c.driven_param = Some(name)
}

///|
/// What gives a dimension its value now: as typed, or as its parameter has it.
fn expression_of(
  k : Sketching,
  s : Session,
  c : @sketch.Constraint,
) -> String raise {
  let text = match k.typed.get(typed_key(c)) {
    Some(text) => text
    None => {
      let mut found = ""
      for p in s.model.design.parameters() {
        if Some(p.name) == c.param {
          found = p.expression
        }
      }
      found
    }
  }
  @expr.without_formula_marker(text)
}

///|
/// Show the dimension `id` as a diameter instead of a radius, or the other way round. What it
/// measures keeps its size.
fn across(k : Sketching, s : Session, id : String) -> Unit raise {
  let sk = k.sketch
  guard sk.constraints.iter().find_first(c => c.id == id) is Some(c) else {
    raise Unfit("The dimension is not there any more.")
  }
  let (kind, value, wide) : (@sketch.ConstraintKind, Double, Bool) = match
    c.kind {
    Radius(c~, value~) => (Diameter(c~, value=2.0 * value), 2.0 * value, true)
    Diameter(c~, value~) => (Radius(c~, value=value / 2.0), value / 2.0, false)
    PointLineDistance(p~, l~, value~) if sk.curves[l].construction ||
      sk.curves[l].centerline =>
      (LinearDiameter(p~, l~, value=2.0 * value), 2.0 * value, true)
    LinearDiameter(p~, l~, value~) =>
      (PointLineDistance(p~, l~, value=value / 2.0), value / 2.0, false)
    _ =>
      raise Unfit(
        "Pick the size of a circle or an arc, or a distance from a construction line.",
      )
  }
  if c.driven {
    c.kind = kind
    return
  }
  let users = match c.param {
    Some(name) if !name.has_prefix(SHARED) =>
      s.model.design.parameter_users(name).length()
    _ => 0
  }
  if users > 1 || sharing(sk, c).length() > 1 {
    raise Unfit("Others use this size too, and would change with it.")
  }
  let key = typed_key(c)
  let now = expression_of(k, s, c)
  k.typed[key] = if @expr.references(now).is_empty() {
    let shown = (value / unit_size(s) * 1.0e9).round() / 1.0e9
    in_units(s, shown.to_string())
  } else if wide {
    "2 * (\{now})"
  } else {
    "(\{now}) / 2"
  }
  c.kind = kind
}

///|
fn number_of(asked : Map[String, Json], name : String) -> Double {
  match asked.get(name) {
    Some(Number(n, ..)) if !n.is_nan() && n.abs() < 1.0e6 => n
    _ => 0.0
  }
}

///|
/// Give the dimension `id` the value `typed` and go there in steps.
fn give(
  k : Sketching,
  s : Session,
  id : String,
  typed : String,
) -> @sketch.SolveReport raise {
  let sk = k.sketch
  guard sk.constraints.iter().find_first(c => c.id == id) is Some(c) &&
    c.kind.value() is Some(_) else {
    raise Unfit("The dimension is not there any more.")
  }
  let typed = if c.kind.is_angle() { typed } else { in_units(s, typed) }
  let value = typed_value(s, typed, c.kind.is_angle())
  let positive = !(c.kind
    is (DistanceX(..) | DistanceY(..) | PointLineDistance(..)))
  if positive && value <= 0.0 {
    raise Unfit("A size must be more than nothing.")
  }
  // The dimension is new or the sketch solved, so it holds as it stands.
  let before = sk.driving_values()
  for other in sharing(sk, c) {
    other.set_value(value)
    k.typed.remove(typed_key(other))
  }
  c.set_value(value)
  k.typed[typed_key(c)] = typed
  let report = @sketchedit.resolve(sk, before~)
  if report.ok() && !report.keeps_orientation() {
    raise Unfit("The sketch would turn over with that value.")
  }
  report
}

///|
/// The dimension the picks call for, with the value it has now.
fn dimension(
  k : Sketching,
  asked : Map[String, Json],
  text : @values.Vec2,
) -> @sketch.ConstraintKind raise {
  let sk = k.sketch
  let curves = indexes(asked.get("curves"), sk.curves.length())
  let points = indexes(asked.get("points"), sk.points.length())
  let line = (l : Int32) => {
    guard sk.curves[l].kind is Line(a~, b~) else { return None }
    Some((where_is(k, a), where_is(k, b)))
  }
  let from_line = (p : Int32, l : Int32) => {
    guard line(l) is Some((a, b)) else { return None }
    let d = b - a
    let v = where_is(k, p) - a
    Some((d.x * v.y - d.y * v.x).abs() / size(d))
  }
  match (curves, points) {
    ([c], []) =>
      match sk.curves[c].kind {
        Line(a~, b~) =>
          match between(k, a, b, text) {
            Distance(value~, ..) => Length(l=c, value~)
            kind => kind
          }
        Circle(r~, ..) => Diameter(c~, value=2.0 * r)
        Arc(c=centre, a~, ..) =>
          Radius(c~, value=size(where_is(k, centre) - where_is(k, a)))
        _ => raise Unfit("This curve has no dimension here yet.")
      }
    ([], [p, q]) => between(k, p, q, text)
    ([l], [p]) => {
      let l_at = l
      match (from_line(p, l), sk.curves[l].kind) {
        (Some(value), _) => PointLineDistance(p~, l=l_at, value~)
        (None, Circle(c~, ..) | Arc(c~, ..)) =>
          Distance(p~, q=c, value=size(where_is(k, p) - where_is(k, c)))
        _ => raise Unfit("These have no dimension between them here yet.")
      }
    }
    ([a, b], []) =>
      match (line(a), line(b), sk.curves[a].kind, sk.curves[b].kind) {
        (Some((a0, a1)), Some((b0, b1)), Line(a=first, ..), _) => {
          let (u, v) = (a1 - a0, b1 - b0)
          let cross = u.x * v.y - u.y * v.x
          let cos = dot2(u, v)
          if cross.abs() < 1.0e-6 * size(u) * size(v) {
            guard from_line(first, b) is Some(value) else {
              raise Unfit("These have no dimension between them.")
            }
            PointLineDistance(p=first, l=b, value~)
          } else {
            // The angle between the lines' own directions, or its supplement when the
            // corner they share looks the other way.
            let ends = [
              size(a0 - b0),
              size(a0 - b1),
              size(a1 - b0),
              size(a1 - b1),
            ]
            let apart = ends[1] < 1.0e-6 || ends[2] < 1.0e-6
            let flip = apart
            let cos = if flip { -cos } else { cos }
            Angle(a~, b~, value=@math.atan2(cross.abs(), cos), flip~)
          }
        }
        (Some(_), None, _, Circle(c~, ..) | Arc(c~, ..)) => {
          guard from_line(c, a) is Some(value) else {
            raise Unfit("These have no dimension between them.")
          }
          PointLineDistance(p=c, l=a, value~)
        }
        (None, Some(_), Circle(c~, ..) | Arc(c~, ..), _) => {
          guard from_line(c, b) is Some(value) else {
            raise Unfit("These have no dimension between them.")
          }
          PointLineDistance(p=c, l=b, value~)
        }
        (
          None,
          None,
          Circle(c=p, ..)
          | Arc(c=p, ..),
          Circle(c=q, ..)
          | Arc(c=q, ..),
        ) => Distance(p~, q~, value=size(where_is(k, p) - where_is(k, q)))
        _ => raise Unfit("These have no dimension between them here yet.")
      }
    _ =>
      raise Unfit(
        "Pick a curve, two points, two curves, or a point and a curve.",
      )
  }
}

///|
/// The dimension between two points with its text at `text`, as SolidCraft's tool takes it.
fn between(
  k : Sketching,
  p : Int32,
  q : Int32,
  text : @values.Vec2,
) -> @sketch.ConstraintKind {
  let (a, b) = (where_is(k, p), where_is(k, q))
  let d = b - a
  match @dims.linear_axis(a, b, text) {
    Horizontal => {
      let (p, q) = if d.x < 0.0 { (q, p) } else { (p, q) }
      DistanceX(p~, q~, value=d.x.abs())
    }
    Vertical => {
      let (p, q) = if d.y < 0.0 { (q, p) } else { (p, q) }
      DistanceY(p~, q~, value=d.y.abs())
    }
    Aligned => Distance(p~, q~, value=size(d))
  }
}

///|
/// Add the constraint the page named to what is picked.
fn constrain(k : Sketching, asked : Map[String, Json]) -> Unit raise {
  let sk = k.sketch
  let curves = indexes(asked.get("curves"), sk.curves.length())
  let points = indexes(asked.get("points"), sk.points.length())
  let is_line = (c : Int32) => sk.curves[c].kind is Line(..)
  let is_round = (c : Int32) => {
    sk.curves[c].kind is (Circle(..) | Arc(..) | Ellipse(..))
  }
  let kinds : Array[@sketch.ConstraintKind] = match
    (typed(asked, "kind"), curves, points) {
    ("horizontal", [_, ..], []) if curves.all(is_line) =>
      curves.map(l => Horizontal(l~))
    ("vertical", [_, ..], []) if curves.all(is_line) =>
      curves.map(l => Vertical(l~))
    ("horizontal", [], [p, q]) => [HorizontalPoints(p~, q~)]
    ("vertical", [], [p, q]) => [VerticalPoints(p~, q~)]
    ("coincident", [], [p, q]) => [Coincident(p~, q~)]
    ("coincident", [c], [p]) => [PointOnCurve(p~, c~)]
    ("parallel", [a, b], []) if is_line(a) && is_line(b) => [Parallel(a~, b~)]
    ("perpendicular", [a, b], []) if is_line(a) && is_line(b) =>
      [Perpendicular(a~, b~)]
    ("collinear", [a, b], []) if is_line(a) && is_line(b) => [Collinear(a~, b~)]
    ("tangent", [a, b], []) if is_round(a) || is_round(b) => [Tangent(a~, b~)]
    ("equal", [a, b], []) if is_line(a) == is_line(b) => [Equal(a~, b~)]
    ("concentric", [a, b], []) if is_round(a) && is_round(b) =>
      [Concentric(a~, b~)]
    ("midpoint", [l], [p]) if is_line(l) => [Midpoint(p~, l~)]
    ("symmetric", [l], [p, q]) if is_line(l) => [Symmetric(p~, q~, l~)]
    ("curvature", [a, b], []) => {
      guard sk.smooth_ends(a, b) is Some((p, q)) else {
        raise Unfit("Pick two curves that meet at their ends.")
      }
      // Ends that only lie on one another are held together first.
      let tied = p == q ||
        sk.constraints.any(c => {
          c.kind is Coincident(p=x, q=y) &&
          ((x == p && y == q) || (x == q && y == p))
        })
      if tied {
        [Smooth(a~, b~)]
      } else {
        [Coincident(p~, q~), Smooth(a~, b~)]
      }
    }
    ("fix", [], [_, ..]) => points.map(p => Fix(p~))
    (kind, _, _) =>
      raise Unfit(
        match kind {
          "horizontal" | "vertical" => "Pick lines, or two points."
          "coincident" => "Pick two points, or a point and a curve."
          "parallel" | "perpendicular" | "collinear" => "Pick two lines."
          "tangent" => "Pick two curves, one of them round."
          "equal" => "Pick two lines, or two circles or arcs."
          "concentric" => "Pick two circles or arcs."
          "curvature" => "Pick two curves that meet at their ends."
          "midpoint" => "Pick a point and a line."
          "symmetric" => "Pick two points and the line between them."
          _ => "Pick one or more points."
        },
      )
  }
  for kind in kinds {
    sk.add_constraint(kind) |> ignore
  }
}

///|
/// Take point `p` along with the pointer as far as the constraints let it. `phase` is 0
/// when the drag begins, 1 as it goes on, 2 when it ends and 3 when it is given up.
#export_name("sketch_drag")
pub fn sketch_drag(p : Int32, x : Double, y : Double, phase : Int32) -> Bool {
  guard sketching.val is Some(k) else { return false }
  if phase == 0 || k.dragged is None {
    k.dragged = Some(k.sketch.copy())
  }
  guard k.dragged is Some(start) &&
    p > 0 &&
    p < k.sketch.points.length() &&
    x.abs() < 1.0e6 &&
    y.abs() < 1.0e6 else {
    return false
  }
  if phase == 3 {
    k.sketch = start
    k.dragged = None
    k.report = k.sketch.solve()
    return true
  }
  let last = k.sketch.copy()
  k.sketch.points[p].pos = @values.vec2(x, y)
  let mut report = k.sketch.solve_with(
    hold={ points: [p], radii: [], },
    reference=start.points.map(q => q.pos),
    budget=@sketch.Budget::frame(),
  )
  if !report.ok() {
    // It can't be there: as near as the rest lets it.
    k.sketch = last.copy()
    k.sketch.points[p].pos = @values.vec2(x, y)
    report = k.sketch.solve_with(
      reference=start.points.map(q => q.pos),
      budget=@sketch.Budget::frame(),
    )
  }
  if report.ok() && has_offsets(k.sketch) {
    // The offsets go along.
    report = try {
      k.sketch.refresh_offsets()
      k.sketch.solve_with(
        reference=start.points.map(q => q.pos),
        budget=@sketch.Budget::frame(),
      )
    } catch {
      _ => report
    }
  }
  let moved = report.ok() && report.keeps_orientation()
  if moved {
    k.report = report
  } else {
    k.sketch = last
  }
  if phase == 2 {
    k.undo.push((start, k.typed.copy()))
    k.redo.clear()
    k.dragged = None
    k.report = k.sketch.solve()
  }
  moved
}

///|
/// Put the text of the dimension `id` at a place; `phase` as with `sketch_drag`.
#export_name("sketch_label")
pub fn sketch_label(id : String, x : Double, y : Double, phase : Int32) -> Unit {
  guard sketching.val is Some(k) else { return }
  if phase == 0 || k.dragged is None {
    k.dragged = Some(k.sketch.copy())
  }
  guard k.dragged is Some(start) else { return }
  if phase == 3 {
    k.sketch = start
    k.dragged = None
    return
  }
  if phase == 2 {
    k.undo.push((start, k.typed.copy()))
    k.redo.clear()
    k.dragged = None
  }
  guard x.abs() < 1.0e6 && y.abs() < 1.0e6 else { return }
  let at = @values.vec2(x, y)
  for c in k.sketch.constraints {
    if c.id == id && @dims.dim_frame_at(k.sketch, c.kind, None) is Some(frame) {
      c.text = Some(@dims.encode_text(frame, at))
    }
  }
}

///|
/// Undo the last change of the sketch (`back`) or do it again.
#export_name("sketch_step")
pub fn sketch_step(back : Bool) -> Unit {
  guard sketching.val is Some(k) else { return }
  let (from, to) = if back { (k.undo, k.redo) } else { (k.redo, k.undo) }
  guard from.pop() is Some((sketch, typed)) else { return }
  to.push((k.sketch, k.typed))
  k.sketch = sketch
  k.typed = typed
  k.report = k.sketch.solve()
}

///|
/// Close the sketch; with `keep`, put it in the design and build what follows it.
#export_name("sketch_end")
pub fn sketch_end(keep : Bool) -> String {
  guard sketching.val is Some(k) else { return "" }
  if keep {
    // The first point is the origin, which every sketch has.
    if k.sketch.curves.is_empty() && k.sketch.points.length() < 2 {
      return "There is nothing in the sketch yet."
    }
    // A group stays open only while its sketch is edited.
    k.sketch.close_open_groups()
    let error = changed(s => {
      let index = match k.index {
        Some(index) => index
        None => {
          s.model.design.add_sketch(k.plane_json, among=new_in_active(s))
          |> ignore
          s.model.design.sketches.length() - 1
        }
      }
      write_shared(s, index, k)
    })
    if error != "" {
      return error
    }
  }
  sketching.val = None
  ""
}

///|
/// What a constraint is called, with its value.
fn label(k : Sketching, c : @sketch.Constraint) -> String {
  let size = match c.kind.value() {
    Some(v) => {
      let shown = if c.kind.is_angle() {
        v * 180.0 / @math.PI
      } else if session.val is Some(s) {
        v / unit_size(s)
      } else {
        v
      }
      // An inch is large: its label has one place more.
      let places = if session.val is Some(s) &&
        unit_size(s) > 1.0 &&
        !c.kind.is_angle() {
        10000.0
      } else {
        1000.0
      }
      let shown = (shown * places).round() / places
      let number = if shown == shown.round() && shown.abs() < 1.0e9 {
        shown.to_int().to_string()
      } else {
        shown.to_string()
      }
      if c.kind.is_angle() {
        "\{number}°"
      } else {
        number
      }
    }
    None => ""
  }
  let typed = match (k.typed.get(typed_key(c)), c.param) {
    (Some(text), _) => if @expr.is_literal(text) { "" } else { text }
    (None, Some(name)) =>
      match session.val {
        Some(s) => {
          let mut out = ""
          for p in (s.model.design.parameters() catch { _ => [] }) {
            if p.name == name && !@expr.is_literal(p.expression) {
              out = p.expression
            }
          }
          out
        }
        None => ""
      }
    _ => ""
  }
  let named = match c.kind {
    Horizontal(..) | HorizontalPoints(..) => "horizontal"
    Vertical(..) | VerticalPoints(..) => "vertical"
    Coincident(..) => "coincident"
    PointOnCurve(..) => "point on curve"
    Parallel(..) => "parallel"
    Perpendicular(..) => "perpendicular"
    Collinear(..) => "collinear"
    Tangent(..) => "tangent"
    Equal(..) => "equal"
    Concentric(..) => "concentric"
    Midpoint(..) => "midpoint"
    Symmetric(..) => "symmetric"
    Fix(..) => "fixed"
    Smooth(..) => "curvature"
    PointAlong(..) => "share of the length"
    PatternPoint(..) | PatternRadius(..) => "pattern"
    Diameter(..) => "⌀"
    Radius(..) => "R"
    _ => if size == "" { "constraint" } else { "" }
  }
  match (size, typed) {
    ("", _) => named
    _ if c.driven => "(\{named}\{size})"
    (_, "") => named + size
    _ => "\{named}\{size} = \{typed}"
  }
}

///|
/// The sketch as it stands, as JSON for the page.
#export_name("sketch_state")
pub fn sketch_state() -> String {
  guard sketching.val is Some(k) else { return "null" }
  let out = drawing(k)
  out["new"] = Json::boolean(k.index is None)
  out["follows"] = Json::boolean(
    k.sketch.curves.any(c => {
      c.link is Some(id) && !(k.sketch.link(id) is Some({ kind: Text, .. }))
    }) ||
    k.sketch.points.any(p => {
      p.link is Some(id) && !(k.sketch.link(id) is Some({ kind: Text, .. }))
    }),
  )
  out["free"] = whole(k.report.shown_dof())
  out["note"] = Json::string(told.val)
  let ends = @sketchedit.loose_ends(k.sketch)
  out["open"] = Json::array(ends.open.map(whole))
  out["untied"] = Json::array(ends.untied.map(t => whole(t.point())))
  out["texts"] = Json::object(texts_of(k.sketch))
  out["formulas"] = formulas_shown(k.sketch)
  out["view"] = view_shown(k.sketch)
  out["links"] = links_shown(k.sketch)
  out["groups"] = groups_of(k.sketch)
  out["offsets"] = offsets_of(k.sketch)
  out["canUndo"] = Json::boolean(!k.undo.is_empty())
  out["canRedo"] = Json::boolean(!k.redo.is_empty())
  Json::object(out).stringify()
}

///|
/// A sketch of the design as it is solved there, by the id of its feature, for picking its
/// regions or lines: as `sketch_state` has it, or "null".
#export_name("sketch_shape")
pub fn sketch_shape(id : String) -> String {
  guard session.val is Some(s) &&
    s.model.design.sketches.search_by(k => k.id.to_string() == id)
    is Some(index) else {
    return "null"
  }
  let feature = s.model
    .features()
    .iter()
    .find_first(f => f.id.to_string() == id)
  guard feature is Some({ outcome: Sketch(plane~, ..), .. }) else {
    return "null"
  }
  let sketch = sketch_now(s, index) catch { _ => return "null" }
  Json::object(
    drawing({
      sketch,
      index: Some(index),
      plane,
      plane_json: Json::null(),
      component: s.model.design.sketches[index].component,
      typed: Map([]),
      undo: [],
      redo: [],
      report: sketch.solve(),
      dragged: None,
    }),
  ).stringify()
}

///|
/// How long a pixel is in the sketch: sizes are laid out for it.
let pixel : Ref[Double] = Ref(0.1)

///|
#export_name("sketch_scale")
pub fn sketch_scale(length : Double) -> Unit {
  if length > 0.0 && length < 1.0e6 {
    pixel.val = length
  }
}

///|
fn drawing(k : Sketching) -> Map[String, Json] {
  let sk = k.sketch
  let two = (v : @values.Vec2) => {
    Json::array([Json::number(v.x), Json::number(v.y)])
  }
  let done = (list : Array[Bool], i : Int32) => {
    Json::boolean(list.get(i).unwrap_or(false))
  }
  let (curves_gone, points_gone) = unseen(sk)
  let points = sk.points.mapi((i, p) => {
    Json::object({
      "at": two(p.pos),
      "fixed": Json::boolean(p.fixed),
      "done": done(k.report.point_determined, i),
      "gone": Json::boolean(points_gone[i]),
    })
  })
  let curves = sk.curves.mapi((i, c) => {
    let path = path_of(sk, i).map(two)
    Json::object({
      "id": Json::string(c.id),
      "kind": match c.kind {
        Line(..) => "line"
        Circle(..) => "circle"
        Arc(..) => "arc"
        Spline(..) => "spline"
        _ => "curve"
      },
      "points": Json::array(c.kind.point_ids().map(whole)),
      "path": Json::array(path),
      "construction": Json::boolean(c.construction || c.centerline),
      "centreline": Json::boolean(c.centerline),
      "endless": Json::boolean(c.infinite),
      "linked": match c.link {
        Some(id) => Json::string(id)
        None => null
      },
      "ends": match c.kind.ends() {
        Some((a, b)) if a != b => Json::array([whole(a), whole(b)])
        _ => null
      },
      "spline": Json::string(
        match c.kind {
          Spline(control=true, ..) =>
            if sk.curves.any(x => x.spline_control_polygon_of == Some(c.id)) {
              "hull"
            } else {
              "control"
            }
          Spline(handles=[], ..) => "through"
          Spline(..) => "handles"
          _ => ""
        },
      ),
      "done": done(k.report.curve_determined, i),
      "gone": Json::boolean(curves_gone[i]),
    })
  })
  let constraints = sk.constraints.map(c => {
    let (ps, cs) = c.kind.indices()
    let out : Map[String, Json] = {
      "id": Json::string(c.id),
      "label": Json::string(label(k, c)),
      "points": Json::array(ps.map(whole)),
      "curves": Json::array(cs.map(whole)),
    }
    if c.kind.value() is Some(_) {
      out["driven"] = Json::boolean(c.driven)
      out["value"] = Json::string(label(k, c))
      out["typed"] = Json::string(k.typed.get(typed_key(c)).unwrap_or(""))
      out["written"] = Json::string(noted_label(k, c))
      out["noted"] = annotated(k, c)
      if c.driven && c.driven_param is Some(name) {
        out["name"] = Json::string(name)
      }
    }
    let round = match c.kind {
      Radius(..) => "radius"
      PointLineDistance(l~, ..) if sk.curves[l].construction ||
        sk.curves[l].centerline => "radius"
      Diameter(..) | LinearDiameter(..) => "diameter"
      _ => ""
    }
    if round != "" {
      out["round"] = Json::string(round)
    }
    if c.kind.value() is Some(_) &&
      @dims.dim_frame_at(sk, c.kind, c.text) is Some(frame) {
      let px = pixel.val
      let half = @values.vec2(
        (noted_label(k, c).length().to_double() * 3.4 + 4.0) * px,
        9.0 * px,
      )
      let laid = @dims.dim_layout_reaching(
        frame,
        c.text,
        px,
        half,
        @dims.dim_reach(sk, c.kind),
      )
      out["draw"] = Json::object({
        "lines": Json::array(laid.lines.map(l => Json::array(l.map(two)))),
        "arrows": Json::array(
          laid.arrows.map(a => Json::array([two(a.0), two(a.1)])),
        ),
        "text": two(laid.text),
      })
    }
    Json::object(out)
  })
  let found = @regions.find_profiles(sk)
  let profiles = found.map(p => {
    // A region inside a hole of another is the hole's, one inside that is material again.
    let start = p.region.outer.segs
      .get(0)
      .map(seg => {
        let at = []
        along(seg, at)
        at[0]
      })
    let mut around = 0
    if start is Some(start) {
      for q in found {
        if q.area > p.area &&
          q.region.holes.any(hole => {
            let at = []
            for seg in hole.segs {
              along(seg, at)
            }
            within(start, at)
          }) {
          around += 1
        }
      }
    }
    Json::object({
      "drawn": Json::boolean(around % 2 == 0),
      "area": Json::number(p.area),
      "loops": Json::array(
        p.region
        .loops()
        .map(l => {
          let at = []
          for seg in l.segs {
            along(seg, at)
          }
          Json::array(at.map(two))
        }),
      ),
    })
  })
  let plane = in_design(k.component, k.plane)
  {
    "plane": Json::object({
      "origin": point(plane.origin),
      "x": point(plane.x),
      "y": point(plane.y),
    }),
    "points": Json::array(points),
    "curves": Json::array(curves),
    "constraints": Json::array(constraints),
    "profiles": Json::array(profiles),
  }
}

///|
/// Whether `p` is in the polygon `at` or on a corner of it.
fn within(p : @values.Vec2, at : Array[@values.Vec2]) -> Bool {
  let mut inside = false
  let n = at.length()
  for i in 0..<n {
    let (a, b) = (at[i], at[(i + 1) % n])
    if size(a - p) < 1.0e-6 {
      return true
    }
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
      inside = !inside
    }
  }
  inside
}

///|
/// Points along a segment, without its end.
fn along(seg : @values.Seg2, out : Array[@values.Vec2]) -> Unit {
  match seg {
    Line(a~, ..) => out.push(a)
    Arc(center~, radius~, start~, sweep~) => {
      let steps = Int32::max((sweep.abs() * 12.0).ceil().to_int(), 1)
      for i in 0..<steps {
        let t = start + sweep * i.to_double() / steps.to_double()
        out.push(
          @values.vec2(
            center.x + radius * @math.cos(t),
            center.y + radius * @math.sin(t),
          ),
        )
      }
    }
    Cubic(p0~, p1~, p2~, p3~) =>
      for i in 0..<24 {
        let t = i.to_double() / 24.0
        let s = 1.0 - t
        let (a, b, c, d) = (
          s * s * s,
          3.0 * s * s * t,
          3.0 * s * t * t,
          t * t * t,
        )
        out.push(
          @values.vec2(
            a * p0.x + b * p1.x + c * p2.x + d * p3.x,
            a * p0.y + b * p1.y + c * p2.y + d * p3.y,
          ),
        )
      }
    Conic(a~, apex~, b~, w~) =>
      for i in 0..<24 {
        let t = i.to_double() / 24.0
        let s = 1.0 - t
        let (p, q, r) = (s * s, 2.0 * s * t * w, t * t)
        let sum = p + q + r
        out.push(
          @values.vec2(
            (p * a.x + q * apex.x + r * b.x) / sum,
            (p * a.y + q * apex.y + r * b.y) / sum,
          ),
        )
      }
    Bezier(points) => if points.get(0) is Some(p) { out.push(p) }
  }
}

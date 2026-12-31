// The tools that change what is drawn in the page's sketcher (trim, extend, break, corners,
// offset, mirror) and the ones that draw a whole shape (polygon, slot, ellipse), on top of the
// ported commands in `sketchedit`. The page also asks here what a click would do, to show it.

///|
/// What the last change has to tell besides being done.
let told : Ref[String] = Ref("")

///|
/// The parameters of dimensions that are to share one are called this until they are saved.
const SHARED = "~"

///|
fn has_offsets(sk : @sketch.Sketch) -> Bool {
  !sk.offsets.is_empty() ||
  !sk.freeform_offsets.is_empty() ||
  !sk.freeform_chain_offsets.is_empty()
}

///|
/// Solve a changed sketch, its offsets following their curves.
fn settled(sk : @sketch.Sketch) -> @sketch.SolveReport raise {
  if !has_offsets(sk) {
    return sk.solve()
  }
  sk.detach_offset_points() |> ignore
  sk.refresh_offsets()
  @sketchedit.resolve(sk)
}

///|
/// Do what a tool of this file asks.
fn change(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> @sketch.SolveReport raise {
  let sk = k.sketch
  let curve = (name : String) => index_in(asked.get(name), sk.curves.length())
  let at = (name : String) => {
    guard asked.get(name)
      is Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) &&
      x.abs() < 1.0e6 &&
      y.abs() < 1.0e6 else {
      raise Unfit("That is not a place on the sketch.")
    }
    @values.vec2(x, y)
  }
  let given = (name : String, says : String) => {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let text = typed(asked, name).trim().to_owned()
    if text == "" {
      raise Unfit(says)
    }
    let text = in_units(s, text)
    let value = typed_value(s, text, false)
    if value <= 0.0 {
      raise Unfit("A size must be more than nothing.")
    }
    (value, text)
  }
  let name_of = (c : Int32) => sk.curves[c].id
  match what {
    "trim" => {
      let (c, p) = (curve("c"), at("at"))
      @sketchedit.edit(sk, sk => @sketchedit.trim(sk, c, p)).1
    }
    "trim_path" => {
      let path = path_given(asked)
      let (done, report) = @sketchedit.edit(sk, sk => {
        @sketchedit.trim_path(sk, path)
      })
      if !done.skipped.is_empty() {
        told.val = "Some of what the line crossed stays: \{done.skipped.map(sentence).join(" ")}"
      }
      report
    }
    "extend" => {
      let (c, p) = (curve("c"), at("at"))
      @sketchedit.edit(sk, strict=true, sk => @sketchedit.extend_curve(sk, c, p)).1
    }
    "break" => {
      let (c, p) = (curve("c"), at("at"))
      @sketchedit.edit(sk, sk => @sketchedit.break_around(sk, c, p)).1
    }
    "fillet" | "chamfer" => {
      let (corner, picked) = if asked.get("p") is Some(p) {
        let p = index_in(Some(p), sk.points.length())
        (@sketchedit.Corner::At(sk.points[p].id), None)
      } else {
        let (a, b) = (curve("a"), curve("b"))
        if a == b {
          raise Unfit("Pick two different curves.")
        }
        // On a circle, the side that was clicked stays.
        let picked = if sk.curves[a].kind is Circle(..) {
          at("at_a")
        } else {
          at("at_b")
        }
        (Between(name_of(a), name_of(b)), Some(picked))
      }
      let (size, text) = if what == "fillet" {
        given("radius", "Give a radius.")
      } else {
        given("distance", "Give a distance.")
      }
      let ((made, texts), report) = if what == "fillet" {
        let (made, report) = @sketchedit.edit(sk, sk => {
          @sketchedit.fillet(sk, [corner], size, at?=picked)
        })
        ((made, [text]), report)
      } else if typed(asked, "slant").trim() != "" {
        guard session.val is Some(s) else { raise Unfit("No design is open.") }
        let slanted = typed(asked, "slant").trim().to_owned()
        let slant = typed_value(s, slanted, true) * 180.0 / @math.PI
        let (made, report) = @sketchedit.edit(sk, sk => {
          @sketchedit.chamfer(sk, [corner], size, second=Angle(slant))
        })
        ((made, [text, slanted]), report)
      } else if typed(asked, "second").trim() is "" {
        let shared = new_shared(sk)
        let (made, report) = @sketchedit.edit(sk, sk => {
          @sketchedit.chamfer(
            sk,
            [corner],
            size,
            params=(Some(shared), Some(shared)),
          )
        })
        ((made, [text]), report)
      } else {
        let (second, other) = given("second", "Give a distance.")
        let (made, report) = @sketchedit.edit(sk, sk => {
          @sketchedit.chamfer(sk, [corner], size, second=Distance(second))
        })
        ((made, [text, other]), report)
      }
      for i, id in made.dimensions {
        if texts.get(i) is Some(text) &&
          k.sketch.constraints.iter().find_first(c => c.id == id) is Some(c) {
          k.typed[typed_key(c)] = text
        }
      }
      if made.warning() is Some(why) {
        told.val = sentence(why)
      }
      report
    }
    "offset" => {
      let curves = indexes(asked.get("curves"), sk.curves.length()).map(name_of)
      if curves.is_empty() {
        raise Unfit("Click the curves to offset.")
      }
      let (size, text) = given("distance", "Give a distance.")
      let chain = !(asked.get("chain") is Some(False))
      let both = asked.get("both") is Some(True)
      let side = if both { None } else { Some(at("side")) }
      let (sides, report) = @sketchedit.edit(sk, sk => {
        @sketchedit.offset(sk, curves, size, side?, chain~, symmetric=both)
      })
      let sizes = sides.filter_map(s => s.constraints.last())
      let shared = new_shared(sk)
      // One parameter for them all, which stays with what a trim makes of the offset.
      for c in sk.constraints {
        if sizes.contains(c.id) {
          c.param = Some(shared)
        }
      }
      k.typed[shared] = text
      report
    }
    "mirror" => {
      let curves = indexes(asked.get("curves"), sk.curves.length()).map(name_of)
      let line = name_of(curve("line"))
      if curves.is_empty() {
        raise Unfit("Click the curves to mirror first.")
      }
      @sketchedit.edit(sk, sk => @sketchedit.mirror(sk, curves, line)).1
    }
    "polygon" => {
      let (a, b) = (at("a"), at("b"))
      guard asked.get("sides") is Some(Number(sides, ..)) &&
        sides == sides.floor() &&
        sides >= 3.0 &&
        sides <= 200.0 else {
        raise Unfit("A polygon has 3 to 200 sides.")
      }
      let outside = asked.get("outside") is Some(True)
      let d = b - a
      if size(d) < 1.0e-6 {
        raise Unfit("The polygon has no size.")
      }
      @sketchedit.edit(sk, sk => {
        let first = sk.points.length()
        let made = @sketchedit.polygon(
          sk,
          a,
          size(d),
          @math.atan2(d.y, d.x),
          sides.to_int(),
          outside~,
        )
        if sk.curve_index(made.support_circle) is Some(c) &&
          sk.curves[c].kind is Circle(c~, ..) {
          held(sk, c, asked.get("a"))
        }
        if !outside {
          // The corner that was placed.
          for id in made.curves {
            if sk.curve_index(id) is Some(l) &&
              sk.curves[l].kind is Line(a=p, ..) &&
              size(sk.points[p].pos - b) < 1.0e-6 {
              held(sk, p, asked.get("b"))
            }
          }
        }
        @sketchedit.connect_new(sk, first) |> ignore
      }).1
    }
    "slot" => {
      let (a, b, over) = (at("a"), at("b"), at("over"))
      let whole = asked.get("whole") is Some(True)
      let d = b - a
      if size(d) < 1.0e-6 {
        raise Unfit("The slot has no length.")
      }
      let width = 2.0 *
        (d.x * (over.y - a.y) - d.y * (over.x - a.x)).abs() /
        size(d)
      if width < 1.0e-6 {
        raise Unfit("The slot has no width.")
      }
      @sketchedit.edit(sk, sk => {
        let first = sk.points.length()
        if whole {
          @sketchedit.slot_overall(sk, a, b, width) |> ignore
        } else {
          let made = @sketchedit.slot(sk, a, b, width)
          if sk.curve_index(made.centre_line) is Some(l) &&
            sk.curves[l].kind is Line(a=p, b=q) {
            held(sk, p, asked.get("a"))
            held(sk, q, asked.get("b"))
          }
        }
        @sketchedit.connect_new(sk, first) |> ignore
      }).1
    }
    "ellipse" => {
      let (c, m, over) = (at("a"), at("b"), at("over"))
      @sketchedit.edit(sk, sk => {
        let minor = @sketchedit.minor_radius_through(c, m, over)
        let id = @sketchedit.ellipse(sk, c, m, minor)
        if sk.curve_index(id) is Some(e) &&
          sk.curves[e].kind is Ellipse(c=p, m=q, ..) {
          held(sk, p, asked.get("a"))
          held(sk, q, asked.get("b"))
        }
      }).1
    }
    _ => raise Unfit("The sketcher can't do `\{what}`.")
  }
}

///|
/// A name for dimensions that will share a parameter.
fn new_shared(sk : @sketch.Sketch) -> String {
  let mut n = 1
  while sk.constraints.any(c => c.param == Some("\{SHARED}\{n}")) {
    n += 1
  }
  "\{SHARED}\{n}"
}

///|
/// Hold the new point `p` where the pointer was: on a point or a curve.
fn held(
  sk : @sketch.Sketch,
  p : Int32,
  at : Json?,
) -> Unit raise @sketchedit.Refused {
  guard at is Some(Object(at)) else { return }
  let kind : @sketch.ConstraintKind = match at {
    { "p": Number(q, ..), .. } => {
      let q = q.to_int()
      guard q >= 0 && q < sk.points.length() && q != p else { return }
      Coincident(p~, q~)
    }
    { "c": Number(c, ..), .. } => {
      let c = c.to_int()
      guard c >= 0 && c < sk.curves.length() else { return }
      PointOnCurve(p~, c~)
    }
    _ => return
  }
  ignore(sk.add_constraint(kind)) catch {
    e => raise @sketchedit.Refused(reason(e))
  }
}

///|
/// Under what name `Sketching::typed` has what was typed for a dimension: its own, or the one
/// of the parameter it will share.
fn typed_key(c : @sketch.Constraint) -> String {
  match c.param {
    Some(name) if name.has_prefix(SHARED) => name
    _ => c.id
  }
}

///|
/// The dimensions that have one parameter with `c`, and `c`.
fn sharing(
  sk : @sketch.Sketch,
  c : @sketch.Constraint,
) -> Array[@sketch.Constraint] {
  if c.param is None {
    return [c]
  }
  sk.constraints.filter(o => o.param == c.param && !o.driven)
}

///|
/// Put the sketch in the design. Of dimensions that are to share a parameter, the first is
/// given one, and the others take it then.
fn write_shared(s : Session, index : Int32, k : Sketching) -> Unit raise {
  let sk = k.sketch.copy()
  let typed = k.typed.copy()
  let leads : Map[String, String] = Map([])
  let follow = []
  for c in sk.constraints {
    guard c.param is Some(name) && name.has_prefix(SHARED) && !c.driven else {
      continue
    }
    c.param = None
    if leads.get(name) is Some(first) {
      c.driven = true
      follow.push((c.id, first))
    } else {
      leads[name] = c.id
      if typed.get(name) is Some(text) {
        typed[c.id] = text
      }
    }
  }
  let write = (sk, typed) => {
    if !s.model.design.write_sketch(index, sk, typed).left.is_empty() {
      raise Unfit("The sketch does not hold with these values.")
    }
  }
  write(sk, typed)
  if follow.is_empty() {
    return
  }
  let sk = s.model.design.solved(index).copy()
  for pair in follow {
    let (id, first) = pair
    if sk.constraints.iter().find_first(c => c.id == id) is Some(c) &&
      sk.constraints.iter().find_first(c => c.id == first) is Some(lead) &&
      lead.kind.value() is Some(value) {
      c.driven = false
      c.param = lead.param
      c.set_value(value)
    }
  }
  write(sk, Map([]))
}

///|
/// Curve `i` as the page draws it: points close together.
fn path_of(sk : @sketch.Sketch, i : Int32) -> Array[@values.Vec2] {
  guard @regions.shape_of(sk, i) is Some(shape) else { return sk.polyline(i) }
  let (from, to) = shape.range()
  let steps = if sk.curves[i].kind is Line(..) { 1 } else { 72 }
  Array::makei(steps + 1, j => {
    shape.point(from + (to - from) * j.to_double() / steps.to_double())
  })
}

///|
/// The places of a line drawn across the sketch, `"points": [{"x", "y"}…]`.
fn path_given(asked : Map[String, Json]) -> Array[@values.Vec2] raise {
  list_of(asked.get("points")).map(p => {
    guard p is Object(p) else {
      raise Unfit("That is not a place on the sketch.")
    }
    @values.vec2(number_of(p, "x"), number_of(p, "y"))
  })
}

///|
/// The curves of the open sketch that hang together with curve `c`, as a list.
#export_name("sketch_chain")
pub fn sketch_chain(c : Int32) -> String {
  guard sketching.val is Some(k) else { return "[]" }
  Json::array(@sketchedit.chain(k.sketch, c).map(whole)).stringify()
}

///|
/// What `sketch_do` with the same words would do, without doing it: the curves that would come
/// (`add`) and the pieces that would go (`gone`), or why it can't be (`why`).
#export_name("sketch_try")
pub fn sketch_try(text : String) -> String {
  guard sketching.val is Some(k) else { return "null" }
  let paths = (list : Array[Array[@values.Vec2]]) => {
    Json::array(
      list.map(path => {
        Json::array(
          path.map(p => Json::array([Json::number(p.x), Json::number(p.y)])),
        )
      }),
    )
  }
  let dots = []
  let answer = (add, gone, why : String) => {
    let out : Json = {
      "dots": paths([dots]),
      "add": paths(add),
      "gone": paths(gone),
      "why": Json::string(why),
    }
    out.stringify()
  }
  let kept = (k.sketch, k.typed, told.val)
  defer {
    k.sketch = kept.0
    k.typed = kept.1
    told.val = kept.2
  }
  try {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    if what == "trim_path" {
      let done = @sketchedit.trim_path(k.sketch.copy(), path_given(asked))
      return answer([], done.removed, "")
    }
    if what is ("trim" | "extend" | "break") {
      let c = index_in(asked.get("c"), k.sketch.curves.length())
      let p = match asked.get("at") {
        Some(Object(at)) => @values.vec2(number_of(at, "x"), number_of(at, "y"))
        _ => raise Unfit("That is not a place on the sketch.")
      }
      let piece = if what == "extend" {
        @sketchedit.extend_piece(k.sketch, c, p)
      } else {
        @sketchedit.trim_piece(k.sketch, c, p)
      }
      return match (piece, what) {
        (Some(piece), "trim") => answer([], [piece], "")
        (Some(piece), _) => answer([piece], [], "")
        (None, _) => answer([], [], "")
      }
    }
    let before : Map[String, Array[@values.Vec2]] = Map([])
    for i, c in k.sketch.curves {
      before[c.id] = path_of(k.sketch, i)
    }
    k.sketch = k.sketch.copy()
    k.typed = k.typed.copy()
    let points = k.sketch.points.map(p => p.id)
    let report = act(k, what, asked)
    if !report.ok() {
      raise Unfit(failure(k, report))
    }
    for p in k.sketch.points {
      if !points.contains(p.id) {
        dots.push(p.pos)
      }
    }
    let add = []
    for i, c in k.sketch.curves {
      let path = path_of(k.sketch, i)
      let same = before.get(c.id) is Some(was) &&
        was.length() == path.length() &&
        !path.mapi((j, p) => size(p - was[j]) > 1.0e-7).contains(true)
      if !same {
        add.push(path)
      }
    }
    answer(add, [], "")
  } catch {
    e => answer([], [], reason(e))
  }
}

// Moving, turning, copying, scaling and patterns of what is picked in the page's sketcher, on
// top of `sketchedit`: here the sizes are read and the parameters of dimensions follow.

///|
/// Do what a tool of this file asks, or none of it.
fn shifted(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> @sketch.SolveReport? raise {
  let sk = k.sketch
  if !(what is ("move" | "scale" | "rows" | "round")) {
    return None
  }
  guard session.val is Some(s) else { raise Unfit("No design is open.") }
  let ids = indexes(asked.get("curves"), sk.curves.length())
    .map(c => sk.curves[c].id)
    ..append(
      indexes(asked.get("points"), sk.points.length()).map(p => sk.points[p].id),
    )
  if ids.is_empty() {
    raise Unfit("Click the curves first.")
  }
  let centre = match asked.get("at") {
    Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) =>
      Some(@values.vec2(x, y))
    _ => None
  }
  let length = (name : String) => {
    let text = typed(asked, name).trim().to_owned()
    if text == "" {
      raise Unfit("Give a distance.")
    }
    let text = in_units(s, text)
    (typed_value(s, text, false), text)
  }
  let angle = (name : String) => {
    let text = typed(asked, name).trim().to_owned()
    if text == "" {
      raise Unfit("Give an angle.")
    }
    typed_value(s, text, true)
  }
  let count = (name : String) => {
    guard asked.get(name) is Some(Number(n, ..)) &&
      n == n.floor() &&
      n >= 1.0 &&
      n <= 500.0 else {
      raise Unfit("A pattern has 1 to 500 of each.")
    }
    n.to_int()
  }
  match what {
    "move" => {
      let by = match asked.get("by") {
        Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) =>
          @values.vec2(x, y)
        _ if asked.contains("dx") =>
          @values.vec2(length("dx").0, length("dy").0)
        _ => @values.vec2(0.0, 0.0)
      }
      let angle = if asked.contains("angle") { angle("angle") } else { 0.0 }
      let centre = centre.unwrap_or(@values.vec2(0.0, 0.0))
      if size(by) < 1.0e-9 && angle.abs() < 1.0e-12 {
        raise Unfit("That moves nothing.")
      }
      if asked.get("copy") is Some(True) {
        let edited = @sketchedit.edit(sk, sk => {
          @sketchedit.copy_entities(sk, ids, by, angle~, center=centre)
        })
        return Some(edited.1)
      }
      let (moved, report) = @sketchedit.edit(sk, sk => {
        @sketchedit.move_entities(sk, ids, by, angle~, center=centre)
      })
      for turn in moved.angles {
        let (id, value) = turn
        guard sk.constraints.iter().find_first(c => c.id == id) is Some(c) else {
          continue
        }
        let now = expression_of(k, s, c)
        k.typed[typed_key(c)] = if @expr.references(now).is_empty() {
          "\{rounded_to(value * 180.0 / @math.PI)} deg"
        } else {
          "(\{now}) + \{rounded_to(angle * 180.0 / @math.PI)} deg"
        }
      }
      if !moved.released.is_empty() {
        told.val = "Let go what held it to the rest: \{counted(moved.released.length())}."
      }
      Some(report)
    }
    "scale" => {
      let text = typed(asked, "factor").trim().to_owned()
      let factor = typed_number(s, text)
      if !(factor >= 1.0e-6 && factor <= 1.0e6) {
        raise Unfit("The factor must be more than nothing.")
      }
      let (scaled, report) = @sketchedit.edit(sk, sk => {
        @sketchedit.scale_entities(sk, ids, factor, base?=centre)
      })
      let texts = Map([])
      let names = Map([])
      for c in sk.constraints {
        guard scaled.dimensions.contains(c.id) && c.kind.value() is Some(value) else {
          continue
        }
        for other in sharing(sk, c) {
          other.set_value(value)
        }
        let now = expression_of(k, s, c)
        texts[typed_key(c)] = if @expr.references(now).is_empty() {
          "\{rounded_to(value)} mm"
        } else {
          "(\{now}) * \{factor}"
        }
        if c.param is Some(name) {
          names[name] = "(\{name} / \{factor})"
        }
      }
      for key, text in texts {
        // Another of these sizes named in it is that many times larger now.
        k.typed[key] = @expr.rename_references(text, name => names.get(name))
      }
      if !scaled.released.is_empty() {
        told.val = "Let go what held it to the rest: \{counted(scaled.released.length())}."
      }
      Some(report)
    }
    "rows" => {
      let (first, text) = length("spacing")
      let n2 = count("count2")
      let (second, text2) = if n2 > 1 {
        length("spacing2")
      } else {
        (first, text)
      }
      let along = match asked.get("line") {
        Some(l) => Some(sk.curves[index_in(Some(l), sk.curves.length())].id)
        None => None
      }
      let n = count("count")
      let (made, report) = @sketchedit.edit(sk, sk => {
        @sketchedit.rectangular_pattern(
          sk,
          ids,
          n,
          first,
          count2=n2,
          spacing2=second,
          along?,
        )
      })
      let sizes = [
        ..if n > 1 {
          [text]
        } else {
          []
        },
        ..if n2 > 1 {
          [text2]
        } else {
          []
        },
      ]
      for i, id in made.1 {
        k.typed[id] = sizes[i]
      }
      Some(report)
    }
    _ => {
      let n = count("count")
      let angle = angle("angle") * 180.0 / @math.PI
      let (at, had) = match asked.get("at") {
        Some(Object({ "p": p, .. })) =>
          (index_in(Some(p), sk.points.length()), true)
        _ => (0, false)
      }
      guard centre is Some(centre) else {
        raise Unfit("Click the middle of the pattern.")
      }
      Some(
        @sketchedit.edit(sk, sk => {
          let at = if had {
            at
          } else {
            sk.add_point(centre) catch {
              e => raise @sketchedit.Refused(reason(e))
            }
          }
          if !had {
            held(sk, at, asked.get("at"))
          }
          @sketchedit.circular_pattern(sk, ids, at, n, angle~)
        }).1,
      )
    }
  }
}

///|
fn counted(n : Int32) -> String {
  if n == 1 {
    "1 constraint"
  } else {
    "\{n} constraints"
  }
}

///|
/// Without the last digits, which only come of the working.
fn rounded_to(value : Double) -> Double {
  (value * 1.0e6).round() / 1.0e6
}

///|
/// A number without a unit, worked out with the parameters.
fn typed_number(s : Session, text : String) -> Double raise {
  if text == "" {
    raise Unfit("Give a factor.")
  }
  @expr.eval_with(text, name => read_parameter(s, name)).to_kind(Unitless)
}

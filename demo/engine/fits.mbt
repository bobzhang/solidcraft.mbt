// Whether a socket gets to a bolt, and how tolerances add up, for the page.

///|
/// `socket_reach`: `{"body", "edge", "diameter", "length", "flip", "ignore": [bodies]}`, the edge
/// by its number in `mesh`. `at` is the point of the edge that was used, `from` how far along the
/// axis a body in the way begins.
fn socket_reach(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  guard fields.get("body") is Some(String(body)) &&
    fields.get("edge") is Some(Number(edge, ..)) else {
    raise Unfit("`body` and `edge` must say which round edge")
  }
  let flip = match fields.get("flip") {
    None | Some(Null | False) => false
    Some(True) => true
    _ => raise Unfit("`flip` must be true or false")
  }
  let found = @inspect.socket_reach(
    model,
    body~,
    edge=edge.to_int(),
    diameter=number_or(fields, "diameter", 0.0),
    length=number_or(fields, "length", 0.0),
    flip~,
    ignore=titles(fields, "ignore").unwrap_or([]),
  )
  {
    "origin": point_json(found.origin),
    "direction": point_json(found.direction),
    "at": point_json(found.at),
    "clear": Json::boolean(found.clear),
    "blocked": Json::array(
      found.blocked.map(b => {
        "body": Json::string(b.body),
        "volume": Json::number(b.volume),
        "from": Json::number(b.from),
        "min": point_json(b.lo),
        "max": point_json(b.hi),
      }),
    ),
    "unchecked": Json::array(
      found.unchecked.map(u => {
        "body": Json::string(u.0),
        "why": Json::string(sentence(u.1)),
      }),
    ),
  }
}

///|
/// The length that `dimension` of `drawing` measures on the design as it is, whatever text it has
/// in its place; of a chain or a set, that of its `member`, counted from 0.
fn drawn_length(s : Session, source : Map[String, Json]) -> Double raise {
  let drawing = asked_drawing(s, source)
  let id = asked_id(source, "dimension")
  if !drawing.dimensions().contains(id) {
    raise Unfit("The dimension is not there any more.")
  }
  let back = rolled_to_end(s)
  defer back()
  if s.model
    .features()
    .iter()
    .find_first(f => f.outcome is (Failed(_) | NotCovered(_)))
    is Some(f) {
    raise Unfit("\{f.name} could not be built, so the drawing is not measured.")
  }
  let read = drawing.read_dimension(id, bodies_to_draw(s))
  if read.is_angle {
    raise Unfit("The dimension is an angle, not a length.")
  }
  match source.get("member") {
    None | Some(Null) =>
      if read.members.is_empty() {
        read.value
      } else {
        raise Unfit("The dimension is a set: say which `member` of it.")
      }
    Some(Number(at, ..)) if at >= 0.0 &&
      at == at.floor() &&
      at < read.members.length().to_double() => read.members[at.to_int()]
    _ => raise Unfit("The dimension has no such member.")
  }
}

///|
/// `drawn_lengths`: the dimensions of all drawings that `tolerance_stack` can take, for a list to
/// pick from: each its `drawing`, `drawing_name`, `dimension` and `value` in mm, or
/// `members`, or `error` when it can't be read now. Angles are left out.
fn drawn_lengths(s : Session) -> Json raise {
  let back = rolled_to_end(s)
  defer back()
  let bodies = bodies_to_draw(s)
  let out : Array[Json] = []
  for drawing in @drawing.drawings_of(s.model.design) {
    for id in drawing.dimensions() {
      let one : Map[String, Json] = {
        "drawing": id_text(drawing.id),
        "drawing_name": Json::string(drawing.name),
        "dimension": id_text(id),
      }
      try {
        let read = drawing.read_dimension(id, bodies)
        if read.is_angle {
          continue
        }
        if read.members.is_empty() {
          one["value"] = Json::number(read.value)
        } else {
          one["members"] = Json::array(read.members.map(x => Json::number(x)))
        }
      } catch {
        e => one["error"] = Json::string(reason(e))
      }
      out.push(Json::object(one))
    }
  }
  { "dimensions": Json::array(out) }
}

///|
/// `tolerance_stack`: `{"contributors": [{"name", "nominal", "parameter" or
/// "drawing_dimension": {"drawing", "dimension", "member"}, "tolerance" or "plus" and
/// "minus", "sign", "coating_thickness", "coating_tolerance", "coating_surfaces", "coating_effect":
/// "reduce_clearance" | "add_to_dimension", "distribution": "normal" | "uniform" | "triangular",
/// "sigma_level"}], "min_clearance", "rss_sigma", "trials", "seed"}`, lengths in mm.
fn tolerance_stack(s : Session, fields : Map[String, Json]) -> Json raise {
  guard fields.get("contributors") is Some(Array(list)) else {
    raise Unfit("`contributors` must be a list")
  }
  let sizes = []
  for i, item in list {
    guard item is Object(size) else {
      raise Unfit("a contributor must have fields")
    }
    let name = match size.get("name") {
      None | Some(Null) => "item_\{i + 1}"
      Some(String(name)) => name
      _ => raise Unfit("`name` must be a text")
    }
    let has = (key : String) => !(size.get(key) is (None | Some(Null)))
    let sources = ["nominal", "parameter", "drawing_dimension"].filter(has)
    if sources.length() != 1 {
      raise Unfit(
        "\{name}: give a size, a parameter or a dimension of a drawing, one of them",
      )
    }
    if has("tolerance") && (has("plus") || has("minus")) {
      raise Unfit("\{name}: give one tolerance, or how far over and under")
    }
    let number = (key : String, usual : Double) => number_or(size, key, usual)
    let nominal = match (size.get("parameter"), size.get("drawing_dimension")) {
      (Some(String(parameter)), _) =>
        s.model.design.length_parameter(parameter.trim().to_owned())
      (_, Some(Object(source))) =>
        drawn_length(s, source) catch {
          e => raise Unfit("\{name}: \{reason(e)}")
        }
      (None | Some(Null), None | Some(Null)) => number("nominal", 0.0)
      (None | Some(Null), _) =>
        raise Unfit("\{name}: `drawing_dimension` must have fields")
      _ => raise Unfit("\{name}: `parameter` must be a name")
    }
    let (plus, minus) = if has("tolerance") {
      let t = number("tolerance", 0.0)
      (t, -t)
    } else {
      (number("plus", 0.0), number("minus", 0.0))
    }
    let thickness = number("coating_thickness", 0.0)
    let surfaces = number(
      "coating_surfaces",
      if thickness > 0.0 {
        1.0
      } else {
        0.0
      },
    )
    if !(surfaces >= 0.0 && surfaces <= 16.0 && surfaces.floor() == surfaces) {
      raise Unfit("\{name}: a coat is on 0 to 16 surfaces")
    }
    let adds = match size.get("coating_effect") {
      None | Some(Null) | Some(String("reduce_clearance")) => false
      Some(String("add_to_dimension")) => true
      _ => raise Unfit("\{name}: there is no such effect of a coat")
    }
    let spread : @inspect.Spread = match size.get("distribution") {
      None | Some(Null) | Some(String("normal")) => Normal
      Some(String("uniform")) => Uniform
      Some(String("triangular")) => Triangular
      _ => raise Unfit("\{name}: there is no such distribution")
    }
    sizes.push(@inspect.StackedSize::{
      name,
      nominal,
      plus,
      minus,
      sign: number("sign", 1.0),
      coat: Some({
        thickness,
        tolerance: number("coating_tolerance", 0.0),
        surfaces: surfaces.to_int(),
        adds,
      }),
      spread,
      sigmas: number("sigma_level", 3.0),
    })
  }
  let whole = (key : String, usual : Double) => {
    let x = number_or(fields, key, usual)
    if !(x >= 0.0 && x <= 9007199254740991.0 && x.floor() == x) {
      raise Unfit("`\{key}` must be a whole number")
    }
    x
  }
  let trials = whole("trials", 10000.0)
  if trials > 500000.0 {
    raise Unfit("`trials` must be at most 500000")
  }
  let r = @inspect.tolerance_stack(
    sizes,
    least_gap=number_or(fields, "min_clearance", 0.0),
    sigmas=number_or(fields, "rss_sigma", 3.0),
    trials=trials.to_int(),
    seed=whole("seed", 42.0).to_uint64(),
  )
  let number = (x : Double) => Json::number(x)
  let (worst, limits, parts) = (r.worst(), r.limits(), r.drawn.parts)
  {
    "nominal": number(r.nominal),
    "nominal_uncoated": number(r.bare),
    "coating_shift_total": number(r.coats),
    "min_clearance": number(r.least_gap),
    "worst_case": {
      "min": number(worst.0),
      "max": number(worst.1),
      "half_band": number(r.half),
      "binds": Json::boolean(worst.0 < r.least_gap),
    },
    "rss": {
      "mean": number(r.mean),
      "std_dev": number(r.deviation),
      "sigma_multiplier": number(r.sigmas),
      "min": number(limits.0),
      "max": number(limits.1),
      "p_bind_analytical": number(r.binding),
      "binds": Json::boolean(limits.0 < r.least_gap),
    },
    "monte_carlo": {
      "trials": number(r.drawn.trials.to_double()),
      "seed": number(r.drawn.seed.to_double()),
      "mean": number(r.drawn.mean),
      "std_dev": number(r.drawn.deviation),
      "min": number(r.drawn.least),
      "max": number(r.drawn.most),
      "p01": number(parts.0),
      "p05": number(parts.1),
      "p50": number(parts.2),
      "p95": number(parts.3),
      "p99": number(parts.4),
      "bind_count": number(r.drawn.bound.to_double()),
      "p_bind": number(r.drawn.bound.to_double() / trials),
    },
    "contributors": Json::array(
      Array::makei(sizes.length(), i => {
        let (size, s) = (sizes[i], r.shares[i])
        {
          "name": Json::string(size.name),
          "nominal": number(size.nominal),
          "plus": number(size.plus),
          "minus": number(size.minus),
          "sign": number(size.sign),
          "effective_mean": number(s.mean),
          "worst_case_half_band": number(s.half),
          "coating_shift": number(s.coat),
          "std_dev": number(s.deviation),
          "variance_share_pct": number(100.0 * s.share),
        }
      }),
    ),
  }
}

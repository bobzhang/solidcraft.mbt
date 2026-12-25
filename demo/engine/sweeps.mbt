// The design at other values of its parameters, for the page.

///|
/// A value of a parameter as an expression: a number or a text.
fn value_text(value : Json) -> String raise Unfit {
  match value {
    Number(x, ..) => x.to_string()
    String(e) => e
    _ => raise Unfit("A value must be a number or an expression.")
  }
}

///|
fn tried_json(t : @inspect.Tried, more : Map[String, Json]) -> Json {
  let out : Map[String, Json] = Map([("ok", Json::boolean(t.is_ok()))])
  for key, value in more {
    out[key] = value
  }
  if t.refused is Some(why) {
    out["error"] = Json::string(sentence(why))
    return Json::object(out)
  }
  out["faults"] = Json::array(
    t.faults.map(f => {
      let (kind, more) : (String, Map[String, Json]) = match f.kind {
        Failed(why) => ("failed", { "why": Json::string(why) })
        Warned(why) => ("warned", { "why": Json::string(why) })
        JointLost(first~, why) =>
          (
            "joint_lost",
            {
              "why": Json::string(why),
              "origin": match first {
                Some(true) => "a"
                Some(false) => "b"
                None => Json::null()
              },
            },
          )
        JointFlipped(first~, turn) =>
          (
            "joint_flipped",
            {
              "origin": if first {
                "a"
              } else {
                "b"
              },
              "degrees": Json::number(turn),
            },
          )
        SketchFlipped(turn) =>
          ("sketch_flipped", { "degrees": Json::number(turn) })
        SketchFailed(why) => ("sketch_failed", { "why": Json::string(why) })
      }
      more["kind"] = Json::string(kind)
      more["id"] = Json::number(f.id.to_double())
      more["name"] = Json::string(f.name)
      Json::object(more)
    }),
  )
  out["unsure"] = Json::array(
    t.unsure.map(u => { "name": Json::string(u.0), "why": Json::string(u.1) }),
  )
  if t.sizes is Some(sizes) {
    out["sizes"] = sizes_json(sizes)
  }
  Json::object(out)
}

///|
fn sizes_json(s : @inspect.Sizes) -> Json {
  {
    "bodies": Json::number(s.bodies.to_double()),
    "sheets": Json::number(s.sheets.to_double()),
    "volume": Json::number(s.volume),
    "mass": Json::number(s.mass),
    "unmeasured": Json::array(
      s.unmeasured.map(u => {
        "name": Json::string(u.0),
        "why": Json::string(sentence(u.1)),
      }),
    ),
  }
}

///|
/// `parameter_sweep`: `{"parameter", "values": [number | expression]}`, or `from`, `to` and `steps` in
/// place of the values. For each value whether the design holds together there, what is wrong and
/// what can't be told.
fn parameter_sweep(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  guard fields.get("parameter") is Some(String(name)) else {
    raise Unfit("`parameter` must be a name")
  }
  let values = match fields.get("values") {
    Some(Array(values)) => values
    None | Some(Null) => {
      let steps = number_or(fields, "steps", 10.0)
      if steps.floor() != steps || steps.abs() > 1000.0 {
        raise Unfit("`steps` must be a whole number")
      }
      let nan = 0.0 / 0.0
      @inspect.even_values(
        number_or(fields, "from", nan),
        number_or(fields, "to", nan),
        steps=steps.to_int(),
      ).map(x => Json::number(x))
    }
    _ => raise Unfit("`values` must be a list")
  }
  let found = @inspect.parameter_sweep(
    model,
    name,
    values.map(v => value_text(v)),
  )
  {
    "parameter": Json::string(name),
    "results": Json::array(
      Array::makei(found.length(), i => {
        tried_json(found[i], { "value": values[i] })
      }),
    ),
  }
}

///|
/// `parameter_variants`: `{"variants": [{"name", "set": {parameter: number | expression}}]}`, with what
/// the bodies measure in each and, as `baseline`, in the design as it is.
fn parameter_variants(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  guard fields.get("variants") is Some(Array(list)) else {
    raise Unfit("`variants` must be a list")
  }
  let variants = []
  for item in list {
    guard item is Object(v) &&
      v.get("name") is Some(String(name)) &&
      v.get("set") is Some(Object(set)) &&
      v.length() == 2 else {
      raise Unfit("a variant must have a `name` and a `set`")
    }
    let changes = []
    for parameter, value in set {
      changes.push((parameter, value_text(value)))
    }
    variants.push((name, changes))
  }
  let (now, found) = @inspect.parameter_variants(model, variants)
  {
    "baseline": sizes_json(now),
    "results": Json::array(
      Array::makei(found.length(), i => {
        tried_json(found[i], { "name": Json::string(variants[i].0) })
      }),
    ),
  }
}

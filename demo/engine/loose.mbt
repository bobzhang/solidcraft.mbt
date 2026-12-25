///|
/// `occurrences`: ids or names of placed components, else all. The answer has the names the
/// original's has, with `unchecked` for its count.
fn free_occurrences(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  let only = match fields.get("occurrences") {
    None | Some(Null) => None
    Some(Array(list)) => {
      let setting = model.joint_setting()
      Some(
        list.map(item => {
          let found = match item {
            Number(id, ..) =>
              setting.parts.iter().find_first(p => p.id.to_double() == id)
            String(name) =>
              match setting.parts.iter().find_first(p => p.name == name) {
                Some(p) => Some(p)
                None =>
                  setting.parts
                  .iter()
                  .find_first(p => {
                    setting.names.get(p.component) is Some(own) && own == name
                  })
              }
            _ => None
          }
          guard found is Some(p) else {
            raise Unfit("there is no placed component \{item.stringify()}")
          }
          p.id
        }),
      )
    }
    _ => raise Unfit("`occurrences` must be a list of ids or names")
  }
  let found = @inspect.loose_parts(model, only?)
  let id = (x : UInt64) => Json::number(x.to_double())
  let loose = found.loose.map(l => {
    let item : Map[String, Json] = {
      "occurrence": id(l.occurrence),
      "name": Json::string(l.name),
      "dof": whole(l.freedom),
      "joints": whole(l.joints),
      "nearest_neighbor": match l.beside {
        None => Json::null()
        Some(b) =>
          {
            "occurrence": id(b.occurrence),
            "name": Json::string(b.name),
            "distance_mm": Json::number(b.distance),
            "touching": Json::boolean(b.touching),
          }
      },
      "is_fastener": Json::boolean(l.fastener),
      "unseated_fastener": Json::boolean(l.unseated),
    }
    Json::object(item)
  })
  let answer : Map[String, Json] = {
    "occurrences": Json::array(loose),
    "summary": {
      "free": whole(loose.length()),
      "unseated_fasteners": whole(
        found.loose.iter().filter(l => l.unseated).count(),
      ),
    },
    "unchecked": unchecked_json(found.unchecked),
  }
  if !found.led.is_empty() {
    answer["driven"] = Json::array(
      found.led.map(l => {
        "occurrence": id(l.occurrence),
        "name": Json::string(l.name),
        "follows": id(l.by),
        "follows_name": Json::string(l.by_name),
        "by": Json::string(if l.mirrored { "mirror" } else { "pattern" }),
      }),
    )
  }
  Json::object(answer)
}

///|
/// `max_orphan_count` (2) and `max_extension_mm` (5). The answer has the names the original's has.
fn fastener_rationalize(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  let found = @inspect.fasteners(
    model,
    rare=whole_or(fields, "max_orphan_count", 2),
    most=number_or(fields, "max_extension_mm", 5.0),
  )
  let placed = (k : @inspect.Kind) => {
    Json::array(k.occurrences.map(id => Json::number(id.to_double())))
  }
  let label = (k : @inspect.Kind) => {
    let modeled = if k.thread == "modeled" { " (modeled)" } else { "" }
    "\{k.family} \{size_with_length(k)}\{modeled}"
  }
  {
    "total_fasteners": whole(
      found.kinds.fold(init=0, (n, k) => n + k.occurrences.length()),
    ),
    "unique_skus": whole(found.kinds.length()),
    "skus": Json::array(
      found.kinds.map(k => {
        "family": Json::string(k.family),
        "size": Json::string(k.size),
        "length": Json::number(k.length),
        "thread": Json::string(k.thread),
        "count": whole(k.occurrences.length()),
        "occurrences": placed(k),
      }),
    ),
    "consolidation_candidates": Json::array(
      found.folds.map(f => {
        let count = "\{f.from.occurrences.length()} fastener(s) of a rare SKU, \{f.to.occurrences.length()} in the common one; "
        let reason = if f.unmeasured is Some(why) {
          "the hole stacks could not be measured (\{why}), so nothing was verified"
        } else if f.safe {
          "each sits in a hole that takes the \{f.longer} mm longer screw (blind floors, less two pitches in a tapped hole, and free space checked)"
        } else {
          "\{f.not_in_holes} not found in a hole stack, so only the free space along their axis was checked"
        }
        {
          "from_sku": Json::string(label(f.from)),
          "to_sku": Json::string(label(f.to)),
          "affected_occurrences": placed(f.from),
          "delta_length_mm": Json::number(f.longer),
          "reason": Json::string(count + reason),
          "safe_verified": Json::boolean(f.safe),
        }
      }),
    ),
    "potential_sku_reduction": whole(
      found.folds.iter().filter(f => f.safe).count(),
    ),
  }
}

///|
/// `M6x20`, or in inches to 1/64 for the parts that come in them, `1/2-13 UNC x 1-1/2`.
fn size_with_length(k : @inspect.Kind) -> String {
  let n = k.length / 25.4 * 64.0
  let parts = n.round()
  if !(k.family is ("hex_cap_screw_inch" | "washer_sae" | "washer_uss")) ||
    !(parts > 0.0 && parts <= 1.0e6) ||
    (n - parts).abs() > 1.0e-6 {
    return "\{k.size}x\{k.length}"
  }
  let parts = parts.to_int()
  let inches = parts / 64
  let mut num = parts % 64
  let mut den = 64
  while num > 0 && num % 2 == 0 {
    num /= 2
    den /= 2
  }
  let text = if num == 0 {
    "\{inches}"
  } else if inches == 0 {
    "\{num}/\{den}"
  } else {
    "\{inches}-\{num}/\{den}"
  }
  "\{k.size} x \{text}"
}

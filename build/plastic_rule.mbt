// The rules a design has for its plastic parts, ported from `crates/doc/src/plastic.rs`: what
// they give the features that leave a draft or a clearance to them.

///|
/// The rules every design has: name, thickness, the most and the least it may be, and whether
/// the rule is an inch one.
let plastic_library : Array[(String, String, String, String, Bool)] = [
  ("ABS (1.5mm)", "1.5 mm", "3.5 mm", "1.2 mm", false),
  ("Nylon (PA6) (2.5mm)", "2.5 mm", "3 mm", "0.8 mm", false),
  ("Polypropylene (PP) (3 mm)", "3 mm", "3.8 mm", "0.8 mm", false),
  ("ABS (0.1 in)", "0.1 in", "0.14 in", "0.05 in", true),
  ("Nylon (PA6) (0.1 in)", "0.1 in", "0.12 in", "0.03 in", true),
  ("Polypropylene (PP) (0.1 in)", "0.1 in", "0.15 in", "0.03 in", true),
]

///|
/// What features take from the rule of the body they go on.
priv struct PlasticValues {
  draft : Double
  clearance : Double
}

///|
/// The fields of the rule for a body: the one it was given, or else the active one; `None`
/// when there is none of that name.
fn Document::plastic_rule(
  self : Document,
  body : String,
) -> Map[String, String]? {
  guard self.root.get("plastic") is Some(Object(plastic)) else { return None }
  let given = match plastic.get("assigned") {
    Some(Object(assigned)) => assigned.get(body)
    _ => None
  }
  let name = match (given, plastic.get("active")) {
    (Some(String(name)), _) | (None, Some(String(name))) => name
    _ => return None
  }
  for rule in list_in(plastic, "rules") {
    if rule is Object(rule) && rule.get("name") is Some(String(n)) && n == name {
      let out = Map([])
      for key, value in rule {
        if value is String(text) {
          out[key] = text
        }
      }
      return Some(out)
    }
  }
  for rule in plastic_library {
    let (own, thickness, most, least, inch) = rule
    if own == name {
      let (clearance, knife_edge, reveal_height) = if inch {
        ("0.004 in", "0.04 in", "0.02 in")
      } else {
        ("0.1 mm", "1 mm", "0.5 mm")
      }
      return Some({
        "name": own,
        "thickness": thickness,
        "nominal_radius": "0.5 * Thickness",
        "clearance": clearance,
        "knife_edge": knife_edge,
        "reveal_height": reveal_height,
        "thickness_variation": "0.15 * Thickness",
        "draft": "2 deg",
        "max_thickness": most,
        "min_thickness": least,
        "min_draft": "0.5 deg",
      })
    }
  }
  None
}

///|
/// What the rule for a body comes to, `None` without one. Every field is worked out: one that
/// can't be fails the feature.
fn Document::plastic_values(
  self : Document,
  body : String,
) -> PlasticValues? raise Failure {
  guard self.plastic_rule(body) is Some(rule) else { return None }
  let text = (name : String) => {
    match rule.get(name) {
      Some(text) => text
      None =>
        raise Failure::Invalid(
          "damaged design: a plastic rule without its `\{name}`",
        )
    }
  }
  let units = rule.get("units").unwrap_or("")
  let t = self.rule_value(units, text("thickness"), Length, None)
  if !(t > 0.0 && t < 1.0e4) {
    raise Invalid("the plastic thickness must be positive")
  }
  let with_t = (name : String, kind : @expr.Kind) => {
    let e = text(name)
    let v = self.rule_value(units, e, kind, Some(t))
    if !@values.is_finite(v) || v < 0.0 {
      raise Failure::Invalid(
        "plastic rule `\{text("name")}`: `\{e}` must not be negative",
      )
    }
    v
  }
  ignore(with_t("nominal_radius", Length))
  let clearance = with_t("clearance", Length)
  for name in ["knife_edge", "reveal_height", "thickness_variation"] {
    ignore(with_t(name, Length))
  }
  let draft = with_t("draft", Angle)
  ignore(with_t("max_thickness", Length))
  ignore(with_t("min_thickness", Length))
  ignore(with_t("min_draft", Angle))
  Some({ draft, clearance, })
}

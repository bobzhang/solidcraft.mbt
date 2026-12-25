// The mass a component is given by hand (`component.physical_override`,
// crates/engine/src/cmd/component_properties.rs), as for a bought part modelled as a plain block.

///|
/// The largest mass one can have, in kg.
const MAX_MASS : Double = 1.0e9

///|
/// What the design has for the component: `mass` in kg, `com` in mm in its frame, `inertia` in
/// kg·m² about that, xx, yy, zz, xy, xz, yz.
pub fn physical_override(
  model : @build.Model,
  component : UInt64,
) -> Map[String, Json]? raise @timeline.Refused {
  match read(model).component(component).bind(c => c.get("physical_override")) {
    Some(Object(given)) => Some(given)
    _ => None
  }
}

///|
/// Give a component's own bodies a mass, or take it away again with `None`. `has_mass`: it has a
/// body with a volume, to work an inertia out from.
pub fn set_physical_override(
  model : @build.Model,
  component : UInt64,
  mass : Double?,
  com? : Array[Double],
  inertia? : Array[Double],
  has_mass~ : Bool,
) -> Unit raise @timeline.Refused {
  if component == 0 {
    refuse(
      "the root design is not a component: move its bodies into a component to give them a mass override",
    )
  }
  if com is Some(at) && at.length() != 3 {
    refuse("`com` must be [x, y, z]")
  }
  if inertia is Some(i) && i.length() != 6 {
    refuse("`inertia` must be [xx, yy, zz, xy, xz, yz]")
  }
  if mass is None && (com is Some(_) || inertia is Some(_)) {
    refuse("give `mass` with `com` or `inertia`")
  }
  if mass is Some(mass) {
    let usable = (values : Array[Double]?) => {
      values.map_or(true, v => v.iter().all(x => x.is_finite()))
    }
    if !(mass.is_finite() && mass > 0.0 && mass <= MAX_MASS) ||
      !usable(com) ||
      !usable(inertia) ||
      (inertia is Some(i) && !i[:3].iter().all(x => x > 0.0)) {
      refuse(
        "`mass` must be above 0 and at most 1000000000, and `com` and `inertia` usable numbers, with the inertia's first three above 0",
      )
    }
    if inertia is None && !has_mass {
      refuse(
        "this component has no closed body to work the inertia out from: give `inertia` too",
      )
    }
  }
  @timeline.changing(model, () => {
    let tree = read(model)
    tree.need_component(component)
    guard tree.component(component) is Some(c) else { return }
    match mass {
      None => c.remove("physical_override")
      Some(mass) => {
        let list = (values : Array[Double]) => {
          Json::array(values.map(x => Json::number(x)))
        }
        let given = { "mass": Json::number(mass) }
        if com is Some(at) {
          given["com"] = list(at)
        }
        if inertia is Some(i) {
          given["inertia"] = list(i)
        }
        c["physical_override"] = Json::object(given)
      }
    }
    model.design.take_root(tree.root)
    model.update()
  })
}

///|
/// Count bodies, by the names they have in the design, in the mass or leave them out of it
/// (`body.mass`): one there only to be seen weighs nothing.
pub fn count_in_mass(
  model : @build.Model,
  bodies : Array[String],
  counted : Bool,
) -> Unit raise @timeline.Refused {
  if bodies.is_empty() {
    refuse("`bodies` is empty")
  }
  let known = Set::from_iter(model.bodies().iter().map(b => b.name))
  if bodies.iter().find_first(b => !known.contains(b)) is Some(body) {
    refuse("no body `\{body}`")
  }
  @timeline.changing(model, () => {
    let tree = read(model)
    let left_out = Set::from_iter(
      list_of(tree.root, "massless_bodies")
      .iter()
      .filter_map(b => if b is String(name) { Some(name) } else { None }),
    )
    for body in bodies {
      if counted {
        left_out.remove(body)
      } else {
        left_out.insert(body)
      }
    }
    let left = left_out.to_array()
    left.sort_by((a, b) => a.lexical_compare(b))
    if left.is_empty() {
      tree.root.remove("massless_bodies")
    } else {
      tree.root["massless_bodies"] = Json::array(
        left.map(name => Json::string(name)),
      )
    }
    model.design.take_root(tree.root)
    model.update()
  })
}

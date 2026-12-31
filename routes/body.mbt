// Make a cable's body along a saved route (`route.body` of `crates/engine/src/cmd/routes.rs`).

///|
/// A cable's body that was made.
pub struct CableStep {
  /// The step in the timeline.
  feature : UInt64
  body : String
  /// What the build says of it: corners that are rounded less than asked for.
  notes : Array[String]
}

///|
/// Add a step that makes the body of a route's cable. It follows the route and the parts under it
/// from then on. `corner_radius`, in mm, rounds the corners that a route without lengths leaves
/// sharp, for the body only.
pub fn body(
  model : @build.Model,
  id : UInt64,
  corner_radius? : Double,
  name? : String,
) -> CableStep raise @timeline.Refused {
  let (_, route) = route_at(model.design, id)
  if route.ribbon is None && !(route.od is Some(d) && d > 0.0) {
    refuse("route `\{route.name}` has no outside diameter: give it one first")
  }
  let fields : Map[String, Json] = { "route": Json::number(id.to_double()) }
  if corner_radius is Some(r) {
    let r = size(r, "the corner radius")
    if route.lengths is Some(_) {
      refuse(
        "route `\{route.name}` holds its cable's lengths, so its body has the shape that these give: a corner radius rounds only a route without lengths",
      )
    }
    fields["corner_radius"] = Json::number(r)
  }
  let name = name.unwrap_or("").trim().to_owned()
  if name != "" {
    if model.own_bodies().iter().any(b => b.name == name) {
      refuse("there is a body `\{name}` already")
    }
    fields["body_names"] = [Json::string(name)]
    fields["requested_body_names"] = [Json::string(name)]
  }
  @timeline.changing(model, () => {
    let feature = model.design.add_feature({
      kind: "cable_body",
      title: "Cable",
      fields,
      inputs: 0,
      bodies: if name == "" {
        1
      } else {
        0
      },
    })
    model.update()
    model.set_marker(
      model.design.rolled_to().unwrap_or(model.features().length()),
    )
    guard model.features().iter().find_first(f => f.id == feature) is Some(f) else {
      refuse("the step was not added")
    }
    match f.outcome {
      Failed(why) => refuse(why)
      NotCovered(what) => refuse("\{what} can't be done here yet")
      _ => ()
    }
    guard model.own_bodies().iter().find_first(b => b.feature == feature)
      is Some(made) else {
      refuse("it made no body")
    }
    { feature, body: made.name, notes: f.notes.copy(), }
  })
}

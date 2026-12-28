///|
/// A Bounding Solid becomes the envelope of a component: made in it, around all that is placed
/// inside it. A component has one at most.
fn make_envelope(
  s : Session,
  component : UInt64,
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let design = s.model.design.root() catch { e => raise Unfit(e.to_string()) }
  let list = (name : String) => {
    match design.get(name) {
      Some(Array(items)) => items
      _ => []
    }
  }
  let there = list("components")
    .iter()
    .any(c => c is Object(c) && id_of(c.get("id")) == Some(component))
  guard there else { raise Unfit("Choose the component to put a box around.") }
  let has = list("features")
    .iter()
    .any(f => {
      f is Object({ "type": "bounding_solid", "contents": True, .. } as f) &&
      id_of(f.get("component")) == Some(component)
    })
  if has {
    raise Unfit("The component already has an envelope.")
  }
  fields["contents"] = true
  fields["component"] = Json::number(component.to_double())
}

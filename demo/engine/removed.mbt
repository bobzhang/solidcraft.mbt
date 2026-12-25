///|
/// The placements that `occurrences` and the innermost ones of the `bodies` picked name.
fn parts_asked(
  s : Session,
  asked : Map[String, Json],
) -> Array[UInt64] raise Unfit {
  let parts = places_in(asked.get("occurrences")).unwrap_or([])
  for body in bodies_asked(s, asked.get("bodies")) {
    guard body.1 is Some([.., part]) else {
      raise Unfit("\{body.0} is in no component.")
    }
    if !parts.contains(part) {
      parts.push(part)
    }
  }
  parts
}

///|
/// What was deleted, for the page to say.
fn deleted(gone : @components.Deleted) -> String {
  let numbers = (ids : Array[UInt64]) => {
    Json::array(ids.map(id => Json::number(id.to_double())))
  }
  Json::object({
    "occurrences": Json::array(
      gone.occurrences.map(o => {
        Json::object({
          "occurrence": Json::number(o.0.to_double()),
          "name": Json::string(o.1),
        })
      }),
    ),
    "joints": numbers(gone.joints),
    "origins": texts(gone.origins),
    "components": numbers(gone.components),
    "features": numbers(gone.features),
    "failing": Json::array(
      gone.failing.map(f => {
        Json::object({
          "name": Json::string(f.name),
          "why": Json::string(f.why),
        })
      }),
    ),
  }).stringify()
}

///|
/// Give a body a colour, each part from 0 to 255, and an opacity from 0 to 1; without a
/// colour it looks as its component does again. Single faces keep looks of their own.
/// As `appearance.assign` of SolidCraft writes it.
pub fn Design::set_body_look(
  self : Design,
  body : String,
  color : (Int32, Int32, Int32)?,
  opacity~ : Double = 1.0,
) -> Unit raise DesignError {
  self.settle()
  self.check_open(self.table())
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let looks = match root.get("appearances") {
    Some(Object(looks)) => looks.copy()
    _ => Map([])
  }
  let bodies = match looks.get("bodies") {
    Some(Object(bodies)) => bodies.copy()
    _ => Map([])
  }
  match color {
    Some((r, g, b)) => {
      for part in [r, g, b] {
        if part < 0 || part > 255 {
          raise Invalid("a colour's parts go from 0 to 255")
        }
      }
      if !(opacity >= 0.0 && opacity <= 1.0) {
        raise Invalid("`opacity` must be 0…1")
      }
      bodies[body] = {
        "name": "Custom",
        "color": [
          Json::number(r.to_double()),
          Json::number(g.to_double()),
          Json::number(b.to_double()),
        ],
        "opacity": Json::number(opacity),
      }
    }
    None => bodies.remove(body)
  }
  looks["bodies"] = Json::object(bodies)
  let edits = self.edits()
  let root_place = edits.places.root()
  match edits.places.field(root_place, "appearances") {
    Some(place) => edits.put(place, Json::object(looks))
    None => edits.add_fields(root_place, [("appearances", Json::object(looks))])
  }
  self.become(self.with_text(spliced(self.text, edits.changes)))
}

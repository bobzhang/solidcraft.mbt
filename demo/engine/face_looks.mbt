// Colours of single faces, as `appearance.assign` of SolidCraft keeps them.

///|
/// Give a face a colour, `{"body", "face", "point", "color": [r, g, b], "opacity"}` with the point
/// where it was clicked, or, without a colour, take its own away.
#export_name("paint_face")
pub fn paint_face(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    guard asked.get("body") is Some(Number(body, ..)) &&
      asked.get("face") is Some(Number(face, ..)) &&
      s.shown.get(body.to_int()) is Some(b) &&
      b.faces.get(face.to_int()) is Some(name) else {
      raise Unfit("Click a face first.")
    }
    let root = s.model.design.root()
    let table = fields_of(root.get("appearances")).copy()
    let faces = list_of(table.get("faces")).filter(f => {
      !(f is Object({ "body": String(of), "name": String(named), .. }) &&
      of == b.name &&
      (named == name.name || name.synonyms.contains(named)))
    })
    if asked.get("color")
      is Some([Number(r, ..), Number(g, ..), Number(blue, ..)]) {
      for part in [r, g, blue] {
        if !(part >= 0.0 && part <= 255.0 && part == part.floor()) {
          raise Unfit("A colour's parts go from 0 to 255.")
        }
      }
      let opacity = match asked.get("opacity") {
        Some(Number(x, ..)) if x >= 0.0 && x <= 1.0 => x
        None => 1.0
        _ => raise Unfit("The opacity goes from 0 to 1.")
      }
      guard asked.get("point")
        is Some([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
        raise Unfit("Click a face first.")
      }
      if faces.length() >= 100000 {
        raise Unfit("The design has too many coloured faces.")
      }
      // The point as the body is made, not where its component stands.
      let c = b.place.columns
      let from = @values.vec3(x - c[3][0], y - c[3][1], z - c[3][2])
      let along = (k : Int32) => {
        from.x * c[k][0] + from.y * c[k][1] + from.z * c[k][2]
      }
      faces.push({
        "body": Json::string(b.name),
        "point": point(@values.vec3(along(0), along(1), along(2))),
        "look": {
          "name": "Custom",
          "color": [Json::number(r), Json::number(g), Json::number(blue)],
          "opacity": Json::number(opacity),
        },
        "name": Json::string(name.name),
      })
    }
    if faces.is_empty() {
      table.remove("faces")
    } else {
      table["faces"] = Json::array(faces)
    }
    keep_table(root, "appearances", table)
    s.model.design.take_root(root)
  })
}

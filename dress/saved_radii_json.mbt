// The sizes of a reduced round as a design holds them: the field `saved_radii` of a fillet. Ported
// from the fields of `SavedRadii`, `SavedRound`, `RoundedShape` and `NearFace` of
// crates/doc/src/saved_radii.rs (crates/doc/src/format/v99/fillet-saved-radii.rs).

///|
/// Whether every number is one: a file can hold anything.
fn RoundedShape::sound(self : RoundedShape) -> Bool {
  let finite = (x : Double) => !x.is_nan() && !x.is_inf()
  !self.faces.is_empty() &&
  finite(self.ends.0) &&
  finite(self.ends.1) &&
  finite(self.turn) &&
  self.faces
  .iter()
  .all(f => {
    [
      f.away,
      f.area,
      f.centre,
      f.from_ends.0,
      f.from_ends.1,
      f.along.0,
      f.along.1,
      f.rim.1,
      f.rim.2,
      f.spread.0,
      f.spread.1,
    ]
    .iter()
    .all(x => finite(x))
  })
}

///|
fn RoundedShape::written(self : RoundedShape) -> Json {
  let faces = self.faces.map(f => {
    let face : Json = {
      "along": numbers([f.along.0, f.along.1]),
      "area": Json::number(f.area),
      "away": Json::number(f.away),
      "centre": numbers([f.centre, f.from_ends.0, f.from_ends.1]),
      "rim": numbers([f.rim.0.to_double(), f.rim.1, f.rim.2]),
      "spread": numbers([f.spread.0, f.spread.1]),
    }
    face
  })
  {
    "ends": numbers([self.ends.0, self.ends.1]),
    "faces": Json::array(faces),
    "turn": Json::number(self.turn),
  }
}

///|
/// The field `saved_radii` of the fillet. None where a shape can't be told here.
pub fn SavedRadii::to_json(self : SavedRadii) -> Json? {
  let all : Array[Json] = []
  for s in self.shapes {
    let drafts : Array[(@brep.Brep, Draft)] = []
    let edges : Array[Json] = []
    for e in s.edges {
      let shape = e.rounded(s.asked, drafts) catch { _ => return None }
      guard shape.sound() else { return None }
      edges.push({
        "at": numbers([e.at.x, e.at.y, e.at.z]),
        "radius": Json::number(e.radius),
        "shape": shape.written(),
      })
    }
    all.push({ "asked": Json::number(s.asked), "edges": Json::array(edges) })
  }
  Some(Json::array(all))
}

///|
/// Exactly `n` numbers.
fn numbers_in(value : Json?, n : Int32) -> Array[Double]? {
  guard value is Some(Array(items)) && items.length() == n else { return None }
  let out : Array[Double] = []
  for x in items {
    guard x is Number(x, ..) && !x.is_nan() && !x.is_inf() else { return None }
    out.push(x)
  }
  Some(out)
}

///|
fn shape_in(value : Json?) -> RoundedShape? {
  guard value is Some(Object(shape)) &&
    numbers_in(shape.get("ends"), 2) is Some([a, b]) &&
    shape.get("turn") is Some(Number(turn, ..)) &&
    shape.get("faces") is Some(Array(items)) else {
    return None
  }
  let faces : Array[NearFace] = []
  for f in items {
    guard f is Object(f) &&
      f.get("away") is Some(Number(away, ..)) &&
      f.get("area") is Some(Number(area, ..)) &&
      numbers_in(f.get("centre"), 3) is Some([centre, x, y]) &&
      numbers_in(f.get("along"), 2) is Some([u, v]) &&
      numbers_in(f.get("rim"), 3) is Some([count, mean, square]) &&
      numbers_in(f.get("spread"), 2) is Some([s, t]) &&
      count >= 0.0 &&
      count <= 1.0e6 &&
      count == count.floor() else {
      return None
    }
    faces.push({
      away,
      area,
      centre,
      from_ends: (x, y),
      along: (u, v),
      rim: (count.to_int(), mean, square),
      spread: (s, t),
    })
  }
  Some({ ends: (a, b), turn, faces, })
}

///|
/// The sizes a fillet's field `saved_radii` holds; None for one that is not such a list.
pub fn SavedRadii::from_json(value : Json) -> SavedRadii? {
  guard value is Array(items) else { return None }
  let shapes : Array[SavedShape] = []
  for s in items {
    guard s is Object(s) &&
      s.get("asked") is Some(Number(asked, ..)) &&
      s.get("edges") is Some(Array(items)) else {
      return None
    }
    let edges : Array[SavedRound] = []
    for e in items {
      guard e is Object(e) &&
        e.get("radius") is Some(Number(radius, ..)) &&
        numbers_in(e.get("at"), 3) is Some([x, y, z]) &&
        shape_in(e.get("shape")) is Some(shape) else {
        return None
      }
      edges.push({ radius, at: v3(x, y, z), shape: Told(shape), })
    }
    shapes.push({ asked, edges, })
  }
  Some({ shapes, })
}

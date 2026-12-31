// A face or an edge picked on a body, found again by its name.

///|
/// What a saved name finds on a body.
pub(all) enum NamedPick {
  /// The face or edge, and whether the point picked still lies on it.
  At(Int32, on~ : Bool)
  /// Several answer to it.
  Several(Array[Int32])
  Gone
  /// SolidCraft may still find it, by ways this package lacks.
  Unsure
}

///|
/// The edge `name` finds, `near` where it was picked, and the point of it to keep
/// (`locate_edge`).
pub fn Shown::locate_edge(
  self : Shown,
  name : String,
  near : @values.Vec3,
) -> (NamedPick, @values.Vec3) {
  let makers = { ..Makers::none(), sheets: self.metal, }
  guard EdgeTable::of(Shape::new(self.brep, self.faces), makers~) is Some(table) else {
    return (Gone, near)
  }
  // a hole's wall by the name this port gave it once in a sheet
  let now = table.by_number(name)
  let found = if now != name && table.numbered(now, near) is Some(One(hit)) {
    Lookup::One(hit)
  } else {
    table.of_former_band(name, near, table.locate_named(name, near))
  }
  match table.of_other_number(name, near, found) {
    // Between two pieces of one wall of a sheet: gone with the line that parted them there.
    One(hit) if self.metal && !hit.on_point && parts_one_wall(name) =>
      (Gone, near)
    One(hit) => (At(hit.edge, on=hit.on_point), hit.point)
    Pieces(hits) => (Several(hits.map(h => h.edge)), near)
    Gone => (Gone, near)
    Unsure => (Unsure, near)
  }
}

///|
/// Whether `name` is of the edge between two pieces of one wall, or two faces of a step that only have
/// a number, which may be such pieces.
fn parts_one_wall(name : String) -> Bool {
  ways_to_split(strip_edge_number(name)).any(way => {
    let a = instance_suffix(way.0).0
    let b = instance_suffix(way.1).0
    a != b &&
    (
      strip_piece(a) == strip_piece(b) ||
      (numbered_maker(a) is Some(maker) && numbered_maker(b) == Some(maker))
    )
  })
}

///|
/// The face `name` finds on a body, `near` where it was picked (`locate_on`).
pub fn Model::locate_face(
  self : Model,
  body : Shown,
  name : String,
  near : @values.Vec3,
) -> NamedPick {
  let run = self.run
  guard EdgeTable::of(Shape::new(body.brep, body.faces), makers=run.makers())
    is Some(table) else {
    return Gone
  }
  let f : Feature = {
    id: 0,
    name: "",
    kind: "",
    component: 0,
    suppressed: false,
    body_names: [],
    fields: Map([]),
  }
  let finder : FaceFinder = { run, f, tables: { 0: table }, plain: false, }
  try {
    match finder.among([0], name, near) {
      At(_, i) => At(i, on=!finder.on(0, [i], near, on_reach).is_empty())
      Several => Several(table.with_stem(name))
      Gone =>
        match table.with_stem(name) {
          [_, _, ..] as pieces => Several(pieces)
          _ => if needs_more(name) { Unsure } else { Gone }
        }
    }
  } catch {
    _ => Unsure
  }
}

///|
/// An edge of the body and those it runs on into smoothly, until they branch (`curve_chain`).
pub fn Shown::edge_chain(self : Shown, edge : Int32) -> Array[Int32] {
  match self.brep {
    Some(brep) => curve_chain(brep, edge)
    None => [edge]
  }
}

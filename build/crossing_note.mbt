// New in this port, not ported: what is said of a finished body whose edges run over one
// another. The original's kernel checks each step's result and refuses such a one; here the
// bodies are looked at once, before they are shown.

///|
/// The steps that move faces, or make a sheet's bends anew: after these alone have edges been
/// seen to cross.
fn moves_faces(kind : String) -> Bool {
  match kind {
    "offset_face"
    | "transform_face"
    | "replace_face"
    | "delete_face"
    | "draft"
    | "parting_draft"
    | "shell"
    | "thicken"
    | "surface_offset"
    | "surface_chamfer"
    | "surface_fillet" => true
    _ => kind.has_prefix("sheet_")
  }
}

///|
/// The steps that make a body of others, whose own steps it doesn't list.
fn takes_others_in(kind : String) -> Bool {
  match kind {
    "combine"
    | "mirror"
    | "pattern"
    | "split"
    | "body_transfer"
    | "boundary_fill"
    | "stitch"
    | "unstitch" => true
    _ => false
  }
}

///|
/// Whether a step that moves faces may have had a part in the body.
fn Model::had_faces_moved(self : Model, body : Body) -> Bool {
  let features = self.run.document.features
  let mut last : Int32 = -1
  let mut others = false
  for i in body.changed {
    guard features.get(i) is Some(f) else { continue }
    if moves_faces(f.kind) {
      return true
    }
    others = others || takes_others_in(f.kind)
    last = Int32::max(last, i)
  }
  if others {
    for i in 0..<last {
      if features.get(i) is Some(f) && !f.suppressed && moves_faces(f.kind) {
        return true
      }
    }
  }
  false
}

///|
/// What was found of the last bodies looked at: the design is worked out again after every
/// edit, most of its bodies being the same records.
let crossings_known : Array[(@brep.Brep, Double?)] = []

///|
/// Most bodies remembered.
const MOST_CROSSINGS_KNOWN = 256

///|
/// What to say of a finished body whose edges cross.
fn Model::crossing_note(self : Model, body : Body) -> String? {
  guard body.shape.brep is Some(brep) && self.had_faces_moved(body) else {
    return None
  }
  let wide = match crossings_known.search_by(k => physical_equal(k.0, brep)) {
    Some(i) => {
      let one = crossings_known.remove(i)
      crossings_known.push(one)
      one.1
    }
    None => {
      let wide = @faces.crossed_edges(brep)
      if crossings_known.length() >= MOST_CROSSINGS_KNOWN {
        ignore(crossings_known.remove(0))
      }
      crossings_known.push((brep, wide))
      wide
    }
  }
  let size = if body.is_surface() { "area" } else { "volume" }
  wide.map(x => {
    "Some edges of this body cross by up to \{up_to_thousandths(x)} mm; its \{size} can be off."
  })
}

///|
/// A width rounded up to thousandths.
fn up_to_thousandths(x : Double) -> String {
  let n = (x * 1000.0).ceil().to_int()
  let rest = (n % 1000).to_string()
  let rest = "000"[rest.length():].to_owned() + rest
  "\{n / 1000}.\{rest}"
}

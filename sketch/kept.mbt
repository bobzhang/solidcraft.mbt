// What a sketch keeps of a design as it was saved: its links to the
// model, its 3D curves and the formulas of its curves. Each is saved as it was
// read. Ported from what `crates/sketch/src/link.rs`, `wire.rs`, `wire_solve.rs`
// and `equation.rs` keep. Formulas are worked out in `equation.mbt`, and 3D curves solved in
// `wire_solve.mbt`. Links are followed in `relink.mbt`; laying out text is not ported.

///|
/// How the geometry of a link was brought in.
#derive(Eq, Debug)
pub(all) enum LinkKind {
  /// Projected onto the sketch plane along its normal.
  Project
  /// Included as it is.
  Include
  /// Where a body or a face meets the sketch plane.
  Intersect
  /// The outlines of a text, drawn like normal geometry.
  Text
}

///|
/// A link that owns points or curves of the sketch.
#derive(Eq, Debug)
pub struct Link {
  id : String
  kind : LinkKind
  priv saved : Json
}

///|
/// A 3D curve, or a constraint between 3D curves.
#derive(Eq, Debug)
pub struct WireRecord {
  id : String
  /// The link that made a 3D curve.
  link : String?
  priv saved : Json
}

///|
/// The formulas of a curve: a fit spline of the sketch by id, or a 3D curve.
#derive(Eq, Debug)
pub struct EquationCurve {
  curve : String
  priv saved : Json
}

///|
/// What of the sketch is shown while it is edited, and how it is drawn in.
#derive(Eq, Debug)
pub(all) struct SketchView {
  mut hide_profile : Bool
  mut hide_points : Bool
  mut hide_dimensions : Bool
  mut hide_constraints : Bool
  mut hide_projected : Bool
  mut hide_construction : Bool
  mut hide_control_polygons : Bool
  mut hide_grid : Bool
  mut no_snap : Bool
  /// Cut away the model in front of the sketch plane.
  mut slice : Bool
  /// Drawing may leave the sketch plane.
  mut three_d : Bool
  mut no_plane_chosen : Bool
  /// The sketch's own colour: red, green and blue.
  mut color : (Byte, Byte, Byte)?
}

///|
/// Everything is shown, with the grid, and clicks snap to it.
pub fn SketchView::default() -> SketchView {
  {
    hide_profile: false,
    hide_points: false,
    hide_dimensions: false,
    hide_constraints: false,
    hide_projected: false,
    hide_construction: false,
    hide_control_polygons: false,
    hide_grid: false,
    no_snap: false,
    slice: false,
    three_d: false,
    no_plane_chosen: false,
    color: None,
  }
}

///|
/// The link with this id.
pub fn Sketch::link(self : Sketch, id : String) -> Link? {
  self.links.iter().find_first(l => l.id == id)
}

///|
/// Did a link make this curve.
pub fn Sketch::is_linked_curve(self : Sketch, curve : Int32) -> Bool {
  self.curves.get(curve) is Some({ link: Some(_), .. })
}

///|
/// Is this curve part of a text's outline: linked, but drawn like normal geometry.
pub fn Sketch::is_text_curve(self : Sketch, curve : Int32) -> Bool {
  self.curves.get(curve) is Some({ link: Some(id), .. }) &&
  self.link(id) is Some({ kind: Text, .. })
}

///|
/// Which curves are hidden because pieces were cut from them (#8979), by index.
pub fn Sketch::cut_sources(self : Sketch) -> Array[Bool] {
  let named = Set::from_iter(self.curves.iter().filter_map(c => c.cut_from))
  self.curves.map(c => c.link is Some(_) && named.contains(c.id))
}

///|
/// Pieces of a linked curve that is gone become ordinary curves where they lie.
fn Sketch::release_cut_pieces(self : Sketch) -> Unit {
  if self.curves.all(c => c.cut_from is None) {
    return
  }
  let linked = Set::from_iter(
    self.curves.iter().filter(c => c.link is Some(_)).map(c => c.id),
  )
  for c in self.curves {
    if c.cut_from is Some(id) && !linked.contains(id) {
      c.cut_from = None
    }
  }
}

///|
/// Forget the links that own nothing any more.
fn Sketch::prune_links(self : Sketch) -> Unit {
  if self.links.is_empty() {
    return
  }
  let used : Set[String?] = Set([])
  for c in self.curves {
    used.insert(c.link)
  }
  for p in self.points {
    used.insert(p.link)
  }
  for w in self.wires {
    used.insert(w.link)
  }
  self.links = self.links.filter(l => used.contains(Some(l.id)))
}

///|
/// Forget the formulas of the curves `gone`, which are about to go.
fn Sketch::prune_equations(self : Sketch, gone : Array[Int32]) -> Unit {
  if self.equations.is_empty() {
    return
  }
  let ids = Set(gone.filter_map(i => self.curves.get(i).map(c => c.id)))
  self.equations = self.equations.filter(e => !ids.contains(e.curve))
}

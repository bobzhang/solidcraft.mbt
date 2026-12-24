// Drawing a view in short steps, so that a page can tell how far it is and stop between them. The
// original draws beside its window instead.

///|
/// Do the next step of what drawing `view` needs, or without one of what placing a view needs, and
/// tell which it was; None when nothing is left. A step that fails is left to the drawing itself,
/// which says why.
pub fn Bodies::ahead(self : Bodies, view? : ResolvedView) -> String? {
  let count = self.bodies.length()
  let of = (i : Int32) => "body \{i + 1} of \{count}"
  try {
    for i, b in self.bodies {
      if b.shape.rough is None {
        ignore(b.shape.rough(b.name))
        return Some("Measuring \{of(i)}")
      }
    }
    guard view is Some(view) else { return None }
    if view.cut is Some(cut) && self.caps.is_empty() {
      for i in 0..<count {
        if !self.cut_parts.contains("\{i};\{cut.key()}") {
          ignore(self.cut_part(i, cut))
          return Some("Cutting \{of(i)}")
        }
      }
      return self.cut(cut).ahead(view~)
    }
    if self.drawn.get(view.key()) is Some(_) {
      return None
    }
    for i, b in self.bodies {
      let kept = if view.tangent_edges {
        b.shape.showing
      } else {
        b.shape.hiding
      }
      if kept is None {
        ignore(b.shape.prepared(view.tangent_edges))
        return Some("Preparing \{of(i)}")
      }
    }
    let basis = view.drawn()
    let chord = view.chord() / view.scale.factor()
    let from_mesh = drawn_from_mesh(
      self.bodies,
      self.bodies.map(b => b.shape.prepared(view.tangent_edges)),
      basis,
      chord,
    ).map(why => why is Some(_))
    if from_mesh.contains(true) {
      let needed = ViewBoxes::new(self.bodies, basis, chord).needed(
        from_mesh, 0.0,
      )
      for i, b in self.bodies {
        if needed[i] && !(b.shape.mesh is Some((at, _)) && at == chord) {
          ignore(b.shape.mesh(b.name, chord))
          return Some("Meshing \{of(i)}")
        }
      }
    }
  } catch {
    _ => ()
  }
  guard view is Some(view) else { return None }
  if self.drawn.get(view.key()) is Some(_) {
    return None
  }
  ignore(self.picture(view)) catch {
    _ => ()
  }
  Some("Drawing the lines")
}

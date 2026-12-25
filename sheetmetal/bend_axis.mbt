// The axes of a sheet's bends as it is folded, for the notes on them: `folded_bends` of
// crates/doc/src/sheet_surface_convert.rs.

///|
/// The axis of a bend where the folded sheet has it.
pub(all) struct BendAxis {
  /// The bend's number, as in `FlatDrawing.bends`.
  number : Int32
  /// A point of the axis, and its unit direction.
  at : @values.Vec3
  along : @values.Vec3
}

///|
/// The axis of each bend of the sheet, in the frame its body is in; none of a sheet that lies flat.
pub fn Sheet::bend_axes(self : Sheet) -> Array[BendAxis] raise SheetError {
  if self.unfolded {
    return []
  }
  let sheet = self.settle().0
  let out = []
  let mut number = 0
  for z in sheet.flat().zones {
    guard sheet.bend(z.joint) is Some((_, { roll: None, .. })) else { continue }
    number += 1
    let { axis, along, .. } = sheet.bend_chart(z, 0.0)
    out.push({ number, at: axis.o, along, })
  }
  out
}

///|
/// What made the places of a flat that a drawing names: `bend_makers` and `hole_makers` of
/// crates/doc/src/drawing/flat_ref.rs.
pub(all) struct FlatMakers {
  /// Of each bend, in the order of their numbers, the panel it makes, as the original's key for it
  /// (`F3/F2/side.l3`); None where that isn't known here.
  bends : Array[String?]
  /// The edges cuts left, where they lie in `FlatDrawing.regions`, each with the name of the wall
  /// along it (`F5:side:c1`).
  holes : Array[(@values.Seg2, String)]
}

///|
/// The key of panel `i`: its feature, and what it was made from or on.
fn Sheet::panel_key(self : Sheet, i : Int32, depth : Int32) -> String? {
  guard depth < 100 && self.panels.get(i) is Some(panel) else { return None }
  let (prefix, after) = panel.name
  guard prefix.strip_suffix(":") is Some(feature) else { return None }
  match panel.made {
    Parted(_, _, _) => return None
    _ => ()
  }
  for j in self.joints {
    guard j.kind is Bent(_) &&
      j.b.panel == i &&
      self.panels.get(j.a.panel) is Some(on) else {
      continue
    }
    if on.made is Parted(_, _, _) {
      return None
    }
    if after == "" {
      // Nothing says what made the rim the bend is on.
      return self
        .panel_key(j.a.panel, depth + 1)
        .map(key => "\{feature}/\{key}/?")
    }
    let (p, q) = on.name
    guard after.strip_prefix(":" + p) is Some(rest) &&
      rest.strip_suffix(q) is Some(role) &&
      self.panel_key(j.a.panel, depth + 1) is Some(key) else {
      continue
    }
    return Some("\{feature}/\{key}/\{role.replace_all(old=":", new=".")}")
  }
  match after.strip_prefix(":") {
    Some(rest) => Some("\{feature}/\{rest}")
    None => if after == "" { Some(feature.to_owned()) } else { None }
  }
}

///|
/// What made the bends and the cut-outs of the flat.
pub fn Sheet::flat_makers(self : Sheet) -> FlatMakers raise SheetError {
  let sheet = self.settle().0
  let flat = sheet.flat()
  let back = self.flat_frame(flat.places)
  let bends : Array[String?] = []
  for z in flat.zones {
    guard sheet.bend(z.joint) is Some((joint, { roll: None, .. })) else {
      continue
    }
    // Several panels of one key are told apart by a number, which isn't worked out here.
    let key = sheet.panel_key(joint.b.panel, 0)
    let shared = key is Some(_) &&
      Array::makei(sheet.panels.length(), i => i).any(i => {
        i != joint.b.panel && sheet.panel_key(i, 0) == key
      })
    bends.push(if shared { None } else { key })
  }
  let holes = []
  for h in sheet.holes {
    guard flat.places.get(h.panel) is Some(place) else { continue }
    for s in h.segs {
      let laid = carried_seg(back, carried_seg(place, s.0))
      holes.push((turned_over_seg(laid), s.1))
    }
  }
  { bends, holes, }
}

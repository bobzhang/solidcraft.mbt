// Ported from hit in crates/engine/src/drawing_scene.rs (drawing.scene.hit).

///|
/// What is under a point of a sheet.
#derive(Eq, @debug.Debug)
pub(all) struct Hit {
  /// Its id; a view's label has the id of its view.
  object : UInt64
  kind : ObjectKind
  /// Whether the point is near its box's edge, where a view is grabbed.
  on_edge : Bool
}

///|
/// Of the boxes round what is drawn that hold `at` within `band_mm`, the smallest, of equal ones the
/// topmost. A view's box is its boundary. Not the border and the title block, and not a view that
/// can't be drawn.
pub fn SheetPicture::hit(
  self : SheetPicture,
  at : Vec2,
  band_mm : Double,
) -> Hit? {
  let boxes : Array[(UInt64, ObjectKind, Aabb2)] = []
  let places : Map[(UInt64, String), Int32] = Map([])
  let add = (group : Group) => {
    let box = group.bounds()
    if box.is_empty() {
      return
    }
    let key = (group.object, group.kind.name())
    match places.get(key) {
      Some(i) => boxes[i] = (group.object, group.kind, boxes[i].2.union(box))
      None => {
        places[key] = boxes.length()
        boxes.push((group.object, group.kind, box))
      }
    }
  }
  for group in self.scene.groups {
    if group.kind is SheetImage {
      add(group)
    }
  }
  for view in self.views {
    if view.boundary is Some(box) {
      boxes.push((view.id, View, box))
    }
  }
  for group in self.scene.groups {
    if !(group.kind
      is (SheetBorder
      | DrawingBorder
      | TitleBlock
      | SheetImage
      | View
      | Provenance)) {
      add(group)
    }
  }
  hit_box(boxes, at, band_mm)
}

///|
/// The smallest box, in paint order, that holds `at` within the band.
fn hit_box(
  boxes : Array[(UInt64, ObjectKind, Aabb2)],
  at : Vec2,
  band_mm : Double,
) -> Hit? {
  if !at.is_finite() || !finite(band_mm) || band_mm < 0.0 {
    return None
  }
  let mut found : (Double, Hit)? = None
  for one in boxes {
    let (object, kind, box) = one
    if !box.inflated(band_mm).contains(at) {
      continue
    }
    let size = box.max - box.min
    let area = size.x * size.y
    if found is Some((smallest, _)) && area > smallest {
      continue
    }
    let on_edge = [
        at.x - box.min.x,
        box.max.x - at.x,
        at.y - box.min.y,
        box.max.y - at.y,
      ]
      .iter()
      .any(gap => gap.abs() <= band_mm)
    found = Some((area, { object, kind, on_edge, }))
  }
  found.map(f => f.1)
}

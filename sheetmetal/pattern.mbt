// The flat pattern's outline and bend lines: `SurfaceSheet::shown` and the outline part of
// `laid_out` of crates/doc/src/sheet_surface_convert.rs. The bend table, labels and DXF are not
// ported.

///|
/// A bend in the flat pattern.
pub(all) struct FlatBend {
  /// Its middle line.
  start : @values.Vec2
  end : @values.Vec2
  /// What it takes of the flat.
  zone : @values.Region2
  angle : Double
  radius : Double
  k_factor : Double
  /// Whether it rises to the side the flat is seen from, the sheet's surface.
  up : Bool
}

///|
/// The sheet laid flat, seen from its surface: a base flange's flat is its sketch's outline.
pub(all) struct FlatPattern {
  regions : Array[@values.Region2]
  bends : Array[FlatBend]
}

///|
/// The flat pattern of the sheet, folded or not. Perforations are not in its outline.
pub fn Sheet::flat_pattern(self : Sheet) -> FlatPattern raise SheetError {
  let (sheet, _) = self.settle()
  let flat = sheet.flat()
  let pieces = flat.pieces()
  for l in sheet.loose {
    pieces.push((OfPanel(l.0), carried(at(flat.places, l.0), l.1)))
  }
  for i, p in pieces {
    for k in (i + 1)..<pieces.length() {
      if common(p.1, pieces[k].1).any(r => width_of(r) > 1.0e-6) {
        raise NotCovered("flanges that overlap in the flat pattern")
      }
    }
  }
  let read = sheet.reader(flat)
  let back = at(flat.places, self.laid).inverse()
  let point = (p : @values.Vec2) => {
    let q = back.point(p)
    v2(q.x, -q.y)
  }
  let bends = []
  for z in flat.zones {
    guard sheet.bend(z.joint) is Some((_, b)) else { continue }
    bends.push({
      start: point(z.near.1.lerp2(z.far.1, 0.5)),
      end: point(z.near.0.lerp2(z.far.0, 0.5)),
      zone: read(z.region),
      angle: b.angle,
      radius: b.radius,
      k_factor: b.k(self.rule),
      up: !b.toward,
    })
  }
  { regions: union_all(pieces.map(p => p.1)).map(read), bends, }
}

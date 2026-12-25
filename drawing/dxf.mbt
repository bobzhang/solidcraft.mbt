// Ported from crates/io/src/paper/dxf.rs: a sheet as a DXF file in millimetres, with a layer for
// each kind of line. The file itself is written by dxf/.

///|
/// The least width of a wide line of the sheet's own furniture, drawn in fixed widths.
const FURNITURE_WIDE_MM : Double = 0.5

///|
/// The layers of a sheet's file, in the order they are declared.
priv enum DxfLayer {
  Visible
  Thin
  Hidden
  Dashed
  Text
  Fill
}

///|
/// Its name, its colour and its linetype.
fn DxfLayer::look(self : DxfLayer) -> (String, Int32, @dxf.Linetype) {
  match self {
    Visible => ("VISIBLE", 7, Continuous)
    Thin => ("THIN", 4, Continuous)
    Hidden => ("HIDDEN", 8, Hidden)
    Dashed => ("DASHED", 1, Dashed)
    Text => ("TEXT", 2, Continuous)
    Fill => ("FILL", 7, Continuous)
  }
}

///|
/// The layer of a stroke, dashed in `pattern` lengths, among lines whose wide one is `wide`.
fn stroke_layer(
  width : Double,
  pattern : Int32?,
  wide : Double,
  kind : ObjectKind,
) -> DxfLayer {
  let furniture = kind
    is (SheetBorder | DrawingBorder | TitleBlock | PartsList | RevisionTable)
  match pattern {
    Some(2) => Hidden
    Some(_) => Dashed
    None => {
      let least = if furniture { FURNITURE_WIDE_MM } else { 0.75 * wide }
      if width >= least {
        Visible
      } else {
        Thin
      }
    }
  }
}

///|
let standard_weights : ReadOnlyArray[Int32] = [
  0, 5, 9, 13, 15, 18, 20, 25, 30, 35, 40, 50, 53, 60, 70, 80, 90, 100, 106, 120,
  140, 158, 200, 211,
]

///|
/// The nearest standard line weight, in hundredths of a millimetre, the heavier of two as near;
/// `None` past the heaviest.
fn line_weight(mm : Double) -> Int32? {
  if !(mm >= 0.0 && mm <= 2.11) {
    return None
  }
  for i in 1..<standard_weights.length() {
    let middle = (standard_weights[i - 1] + standard_weights[i]).to_double()
    let scaled = mm * 200.0
    if scaled < middle ||
      (scaled == middle && @det.fma(mm, 200.0, -scaled) < 0.0) {
      return Some(standard_weights[i - 1])
    }
  }
  Some(211)
}

///|
/// A path's lines and arcs as shapes.
fn dxf_shapes(
  segs : Array[Seg2],
  closed : Bool,
) -> Array[@dxf.Shape] raise DrawingError {
  @dxf.polylines(segs, closed) catch {
    e => raise Invalid(e.message())
  }
}

///|
/// The scene as a DXF file. `wide` gives the wide line of each object's line group.
pub fn Scene::to_dxf(
  self : Scene,
  wide : (UInt64) -> Double,
) -> String raise DrawingError {
  self.validate()
  let used : Array[@dxf.Layer] = []
  let entities : Array[@dxf.Entity] = []
  let on = (layer : DxfLayer, wide : Double) => {
    let (name, color, linetype) = layer.look()
    if !used.iter().any(u => u.name == name) {
      let width = if layer is Visible { wide } else { wide / 2.0 }
      used.push({ name, color, linetype, weight: line_weight(width), })
    }
  }
  for group in self.groups {
    let wide = wide(group.object)
    require(
      finite(wide) && wide > 0.0,
      "a sheet DXF's wide line is above 0 mm, not \{wide}",
    )
    for item in group.items {
      match item {
        Stroke(path~, closed~, width~, pattern~) => {
          let layer = stroke_layer(
            width,
            pattern.map(p => p.lengths.length()),
            wide,
            group.kind,
          )
          on(layer, wide)
          for shape in dxf_shapes(path, closed) {
            entities.push({
              layer: layer.look().0,
              shape,
              weight: line_weight(width),
            })
          }
        }
        // A DXF names pictures by files of their own: they are left out.
        Picture(_) => ()
        Fill(loops) => {
          on(Fill, wide)
          for l in loops {
            for shape in dxf_shapes(l, true) {
              entities.push({
                layer: DxfLayer::Fill.look().0,
                shape,
                weight: None,
              })
            }
          }
        }
        Text(run) => {
          on(DxfLayer::Text, wide)
          for l in run.outlines() {
            if l.iter().all(seg => seg is Line(a~, b~) && a == b) {
              continue
            }
            for shape in dxf_shapes(l, true) {
              entities.push({
                layer: DxfLayer::Text.look().0,
                shape,
                weight: None,
              })
            }
          }
        }
      }
    }
  }
  @dxf.write(used, entities, unit=Millimetre) catch {
    e => raise Invalid(e.message())
  }
}

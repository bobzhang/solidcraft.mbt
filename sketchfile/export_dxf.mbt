// Ported from crates/engine/src/cmd/sketch_import.rs (`sketch.export_dxf`): a sketch as a DXF file.

///|
/// The character that keeps a name from being a layer's.
fn layer_refusal(name : String) -> Char? {
  name
  .iter()
  .find_first(c => {
    c
    is ('<'
    | '>'
    | '/'
    | '\\'
    | '"'
    | ':'
    | ';'
    | '?'
    | '*'
    | '|'
    | '='
    | ','
    | '\''
    | '`') ||
    c.is_control()
  })
}

///|
/// How ellipses, splines and other free curves are written.
#derive(Eq, @debug.Debug)
pub(all) enum Curves {
  /// As short lines.
  Lines
  /// As what they are.
  Exact
  /// As arcs and lines within a thousandth of a millimetre.
  Arcs
}

///|
/// `None` for short lines.
fn Curves::style(self : Curves) -> @dxf.Style? {
  match self {
    Lines => None
    Exact => Some(Exact)
    Arcs => Some(Arcs(tolerance=1.0e-3, certify=true))
  }
}

///|
/// One curve's pieces, as shapes in the file's unit.
fn curve_shapes(
  sk : Sketch,
  i : Int32,
  scale : Double,
  style : @dxf.Style,
) -> Array[@dxf.Shape] raise Refused {
  let curve = sk.curves[i]
  let pt = (k : Int32) => at_point(sk, k).scale(scale)
  match curve.kind {
    Line(a~, b~) => return [Line(pt(a), pt(b))]
    Circle(c~, r~) => return [Circle(c=pt(c), r=r * scale)]
    _ => ()
  }
  let segs = sk.exact_pieces(i)
  let closed = !segs.is_empty() &&
    segs[0].start() == segs[segs.length() - 1].end()
  let shapes = @dxf.path_shapes(segs, closed~, style) catch {
    Invalid(why) => raise Refused("curve \{curve.id}: \{why}")
  }
  shapes.map(s => s.scaled(scale))
}

///|
/// A closed outline as one polyline, its arcs as bulges and other curves as lines.
fn outline_polyline(l : Loop2, scale : Double) -> @dxf.Shape {
  let vertices : Array[@dxf.Vertex] = []
  let add = (at : Vec2, bulge : Double) => {
    vertices.push({ at: at.scale(scale), bulge, })
  }
  for s in l.segs {
    match s {
      Line(a~, ..) => add(a, 0.0)
      Arc(center~, radius~, start~, sweep~) => {
        let on = (angle : Double) => {
          let (sin, cos) = @det.sin_cos(angle)
          center + vec2(cos, sin).scale(radius)
        }
        if (sweep.abs() - TAU).abs() < 1.0e-9 {
          let bulge = if sweep >= 0.0 { 1.0 } else { -1.0 }
          add(on(start), bulge)
          add(on(start + PI), bulge)
        } else if sweep.abs() > PI + 1.0e-9 {
          let half = sweep * 0.5
          let bulge = @det.tan(half / 4.0)
          add(on(start), bulge)
          add(on(start + half), bulge)
        } else {
          add(on(start), @det.tan(sweep / 4.0))
        }
      }
      _ => {
        let points = s.polyline(0.01)
        for i in 0..<(points.length() - 1) {
          add(points[i], 0.0)
        }
      }
    }
  }
  Plain(vertices~, closed=true)
}

///|
/// The sketch as a DXF file with its lengths in `unit`, on `layer` or by what a curve is for.
/// Without `join` every curve stands on its own, else each outline is one polyline, broken where
/// `curves` writes something else. Construction curves are left out.
pub fn export_dxf(
  sk : Sketch,
  unit~ : @dxf.LengthUnit = Millimetre,
  layer~ : String = "0",
  layers~ : Layers = Single,
  join~ : Bool = false,
  curves~ : Curves = Lines,
) -> Exported raise Refused {
  let base = if layer.trim().is_empty() { "0" } else { layer.trim().to_owned() }
  if layer_refusal(base) is Some(c) {
    raise Refused(
      "`layer` \"\{base}\" cannot be a DXF layer name: it holds '\{c}'; use letters, digits, spaces and - _ . $ ( ) # +",
    )
  }
  let roles = layers is Roles
  let scale = unit.per_mm()
  let style = curves.style()
  let (text, count) = if join {
    joined_file(sk, unit, scale, base, roles, style)
  } else {
    let layer_of = role_layers(sk, base, roles)
    if style is Some(style) {
      let entities : Array[@dxf.Entity] = []
      for i, c in sk.curves {
        if !c.construction {
          for shape in curve_shapes(sk, i, scale, style) {
            entities.push({ layer: layer_of(c.id), shape, weight: None, })
          }
        }
      }
      (drawing(entities, roles, unit), entities.length())
    } else {
      let marks = plain_marks(sk, scale, layer_of)
      (@dxf.write_plain(marks, unit~), marks.length())
    }
  }
  let left_out = space_curves(sk)
  if count == 0 {
    raise Refused(
      if left_out > 0 {
        "\{leaves_out(left_out)}, and there is nothing else to write"
      } else {
        "the sketch has no curves to export (construction curves are left out), so no file was written"
      },
    )
  }
  let warning = if left_out > 0 { Some(leaves_out(left_out)) } else { None }
  { text, curves: count, warning, }
}

///|
/// The layer each curve goes on.
fn role_layers(sk : Sketch, base : String, roles : Bool) -> (String) -> String {
  if !roles {
    return _ => base
  }
  let profiles = @regions.find_profiles(sk)
  let cut = Set([])
  for p in profiles {
    for hole in p.hole_curves {
      cut.insert(sorted(hole))
    }
  }
  let (_, holes) = profile_curves(profiles)
  let outline = Set([])
  for p in profiles {
    if !cut.contains(sorted(p.outer_curves)) {
      for id in p.outer_curves {
        outline.insert(id)
      }
    }
  }
  id => {
    if holes.contains(id) {
      "CUT"
    } else if outline.contains(id) {
      "OUTLINE"
    } else {
      base
    }
  }
}

///|
/// Lines, circles and arcs as they are, everything else as lines.
fn plain_marks(
  sk : Sketch,
  scale : Double,
  layer_of : (String) -> String,
) -> Array[(String, @dxf.Mark)] {
  let marks : Array[(String, @dxf.Mark)] = []
  let pt = (k : Int32) => at_point(sk, k).scale(scale)
  for i, c in sk.curves {
    if c.construction {
      continue
    }
    let layer = layer_of(c.id)
    match c.kind {
      Line(a~, b~) => marks.push((layer, Line(pt(a), pt(b))))
      Circle(c~, r~) => marks.push((layer, Circle(pt(c), r * scale)))
      Arc(c~, a~, b~) => marks.push((layer, Arc(c=pt(c), a=pt(a), b=pt(b))))
      _ => {
        let points = sk.polyline(i)
        for k in 1..<points.length() {
          marks.push(
            (layer, Line(points[k - 1].scale(scale), points[k].scale(scale))),
          )
        }
      }
    }
  }
  marks
}

///|
/// The file of `entities` with the layers they are on, in the order of their names.
fn drawing(
  entities : Array[@dxf.Entity],
  roles : Bool,
  unit : @dxf.LengthUnit,
) -> String raise Refused {
  let names = Set([])
  if roles {
    names.insert("OUTLINE")
    names.insert("CUT")
  }
  for e in entities {
    names.insert(e.layer)
  }
  let names = names.to_array()
  names.sort_by((a, b) => a.lexical_compare(b))
  let layers : Array[@dxf.Layer] = names.map(name => {
    name,
    color: if name == "CUT" {
      4
    } else {
      7
    },
    linetype: Continuous,
    weight: None,
  })
  @dxf.write(layers, entities, unit~) catch {
    Invalid(why) => raise Refused(why)
  }
}

///|
/// Each outline and each hole as one closed polyline, and every other curve on its own.
fn joined_file(
  sk : Sketch,
  unit : @dxf.LengthUnit,
  scale : Double,
  base : String,
  roles : Bool,
  style : @dxf.Style?,
) -> (String, Int32) raise Refused {
  let profiles = @regions.find_profiles(sk)
  let (outline, cut) = profile_curves(profiles)
  let in_profile = outline.union(cut)
  let drawn = drawn_profiles(profiles)
  let entities : Array[@dxf.Entity] = []
  let put = (layer : String, shape : @dxf.Shape) => {
    entities.push({ layer, shape, weight: None, })
  }
  for d in drawn {
    let (p, in_hole) = d
    let outer_layer = if !roles {
      base
    } else if in_hole {
      "CUT"
    } else {
      "OUTLINE"
    }
    let hole_layer = if roles { "CUT" } else { base }
    for k, l in [p.region.outer, ..p.region.holes] {
      let layer = if k == 0 { outer_layer } else { hole_layer }
      if style is Some(style) {
        let style : @dxf.Style = if style is Exact { Joined } else { style }
        let shapes = @dxf.path_shapes(l.segs, closed=true, style) catch {
          Invalid(why) => raise Refused(why)
        }
        for shape in shapes {
          put(layer, shape.scaled(scale))
        }
      } else {
        put(layer, outline_polyline(l, scale))
      }
    }
  }
  for seg in past_outlines(sk, drawn, in_profile) {
    let shapes = @dxf.path_shapes([seg], closed=false, style.unwrap_or(Exact)) catch {
      Invalid(why) =>
        if style is Some(_) {
          raise Refused(why)
        } else {
          @dxf.path_shapes([seg], closed=false, Joined) catch {
            Invalid(why) => raise Refused(why)
          }
        }
    }
    for shape in shapes {
      put(base, shape.scaled(scale))
    }
  }
  for i, c in sk.curves {
    if c.construction || in_profile.contains(c.id) {
      continue
    }
    if style is Some(style) {
      for shape in curve_shapes(sk, i, scale, style) {
        put(base, shape)
      }
      continue
    }
    let pt = (k : Int32) => at_point(sk, k).scale(scale)
    put(
      base,
      match c.kind {
        Line(a~, b~) => Line(pt(a), pt(b))
        Circle(c~, r~) => Circle(c=pt(c), r=r * scale)
        Arc(c~, a~, b~) => {
          let (c, a, b) = (pt(c), pt(a), pt(b))
          let degrees = (p : Vec2) => {
            let d = (p - c).angle() * (180.0 / PI) % 360.0
            if d < 0.0 {
              d + 360.0
            } else {
              d
            }
          }
          Arc(c~, r=c.dist(a), a0=degrees(a), a1=degrees(b))
        }
        _ =>
          Plain(
            vertices=sk
              .polyline(i)
              .map(p => { at: p.scale(scale), bulge: 0.0, }),
            closed=false,
          )
      },
    )
  }
  (drawing(entities, roles, unit), entities.length())
}

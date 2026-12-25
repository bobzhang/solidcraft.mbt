// Ported from crates/io/src/dxf.rs (`write_dxf_entities`): a plain file of lines, circles and
// arcs, as release 12 has it.

///|
/// A line, a circle or a counter-clockwise arc from `a` to `b`, on its layer.
#derive(Eq, @debug.Debug)
pub(all) enum Mark {
  Line(Vec2, Vec2)
  Circle(Vec2, Double)
  Arc(c~ : Vec2, a~ : Vec2, b~ : Vec2)
}

///|
/// The plain file of `marks`, each with its layer, their lengths in `unit`.
pub fn write_plain(marks : Array[(String, Mark)], unit~ : LengthUnit) -> String {
  let out = StringBuilder()
  let code = (c : Int32, v : String) => {
    out.write_string(c.to_string())
    out.write_char('\n')
    out.write_string(v)
    out.write_char('\n')
  }
  let number = (c : Int32, v : Double) => code(c, fixed(v, 9))
  let point = (c : Int32, p : Vec2) => {
    number(c, p.x)
    number(c + 10, p.y)
  }
  code(0, "SECTION")
  code(2, "HEADER")
  code(9, "$INSUNITS")
  code(70, unit.code().to_string())
  code(0, "ENDSEC")
  code(0, "SECTION")
  code(2, "ENTITIES")
  for m in marks {
    let (layer, mark) = m
    let layer = if layer.trim().is_empty() {
      "0"
    } else {
      layer.trim().to_owned()
    }
    match mark {
      Line(a, b) => {
        code(0, "LINE")
        code(8, layer)
        point(10, a)
        point(11, b)
      }
      Circle(c, r) => {
        code(0, "CIRCLE")
        code(8, layer)
        point(10, c)
        number(40, r)
      }
      Arc(c~, a~, b~) => {
        code(0, "ARC")
        code(8, layer)
        point(10, c)
        number(40, c.dist(a))
        number(50, (a - c).angle() * (180.0 / PI))
        number(51, (b - c).angle() * (180.0 / PI))
      }
    }
  }
  code(0, "ENDSEC")
  code(0, "EOF")
  out.to_string()
}

// Patterns of what is drawn, from `crates/engine/src/cmd/sketch_pattern.rs`: new ones only, by
// count and spacing or by count and angle.

///|
/// Most copies of one pattern.
const MAX_COPIES : Int32 = 500

///|
/// The curves then the points of `ids`, each once, in the order of the sketch.
fn seeds(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> Array[String] raise Refused {
  let (cs, ps) = entities(sk, ids)
  if !sk.groups_touching(cs, ps).is_empty() {
    raise Refused("patterns of a group's curves are not supported")
  }
  let out = []
  for i, c in sk.curves {
    if cs.contains(i) {
      out.push(c.id)
    }
  }
  for i, p in sk.points {
    if ps.contains(i) {
      out.push(p.id)
    }
  }
  out
}

///|
fn copies_in_range(n : Int32) -> Unit raise Refused {
  if n < 1 || n > MAX_COPIES {
    raise Refused("`count` must be a positive integer from 1 to \{MAX_COPIES}")
  }
}

///|
fn add_pattern(
  sk : @sketch.Sketch,
  entities : Array[String],
  kind : @sketch.SketchPatternKind,
) -> String raise Refused {
  let id = sk.fresh("pat") catch { e => raise Refused(words(e)) }
  sk.patterns.push({
    id,
    entities,
    kind,
    count_expression: None,
    instances: [],
    expressions: Map([]),
  })
  sk.update_pattern(sk.patterns.length() - 1, kind) catch {
    e => raise Refused(words(e))
  }
  id
}

///|
/// `count` of the curves and points `ids`, with the ones there are, round the point `center`
/// over `angle` degrees. The pattern's id.
pub fn circular_pattern(
  sk : @sketch.Sketch,
  ids : Array[String],
  center : Int32,
  count : Int32,
  angle~ : Double = 360.0,
) -> String raise Refused {
  let ids = seeds(sk, ids)
  copies_in_range(count)
  if !(angle.abs() > 1.0e-9 && angle.abs() <= 360.0) {
    raise Refused("`angle` must be nonzero and at most 360 degrees")
  }
  add_pattern(
    sk,
    ids,
    Circular({
      center: point_id(sk, center),
      count,
      angle,
      alignment: Right,
      reversed: false,
    }),
  )
}

///|
/// Rows of the curves and points `ids`: `count` along `along`, a line's id, or the x axis of
/// the sketch, `spacing` apart, and `count2` such rows across. The pattern's id, and those of
/// the dimensions of its spacings.
pub fn rectangular_pattern(
  sk : @sketch.Sketch,
  ids : Array[String],
  count : Int32,
  spacing : Double,
  count2~ : Int32 = 1,
  spacing2~ : Double = spacing,
  along? : String,
) -> (String, Array[String]) raise Refused {
  let ids = seeds(sk, ids)
  copies_in_range(count)
  copies_in_range(count2)
  if count * count2 > MAX_COPIES {
    raise Refused("too many copies")
  }
  if along is Some(id) && !(sk.curve_index(id) is Some(l) && is_line(sk, l)) {
    raise Refused("`direction` must reference a nondegenerate sketch line")
  }
  let id = add_pattern(
    sk,
    ids,
    Rectangular({
      dir: @values.vec2(1.0, 0.0),
      dir2: None,
      direction: along,
      direction2: None,
      count,
      spacing,
      count2,
      spacing2,
      alignment: Right,
      alignment2: Right,
      reversed: false,
      reversed2: false,
      row: @sketch.SketchPatternRow::plain(),
      row2: @sketch.SketchPatternRow::plain(),
    }),
  )
  let sizes = []
  for row in [(false, count, spacing), (true, count2, spacing2)] {
    let (second, n, value) = row
    if n > 1 {
      sizes.push(add_c(sk, PatternSpacing(pattern=id, second~, value~)))
    }
  }
  (id, sizes)
}

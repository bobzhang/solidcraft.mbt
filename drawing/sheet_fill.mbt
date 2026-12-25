// Filled outlines of a sheet's sketches: crates/doc/src/drawing/fill.rs and hatch.rs, and
// crates/engine/src/drawing_scene/fill.rs.

///|
/// A family of parallel lines of a pattern, in millimetres of paper.
priv struct LineFamily {
  /// In radians.
  angle : Double
  origin : Vec2
  /// How far along itself each line starts after the one before, and how far off it is.
  delta_x : Double
  delta_y : Double
  /// Dashes above zero, gaps below, dots at zero; none for unbroken lines.
  dashes : Array[Double]
}

///|
/// A pattern a drawing carries.
priv struct FillPattern {
  id : UInt64
  families : Array[LineFamily]
}

///|
/// How a fill is painted.
priv enum FillPaint {
  Solid
  /// A pattern and the pen's width.
  Hatch(UInt64, Double)
}

///|
/// A fill of one outline, with its holes, of a sheet's sketch: the outline by the ids of its curves.
priv struct SheetFill {
  id : UInt64
  sketch : UInt64
  outer : Array[String]
  holes : Array[Array[String]]
  paint : FillPaint
  /// The outline as it last was.
  last : @values.Region2
}

///|
fn Drawing::sheet_fills(self : Drawing) -> Array[SheetFill] raise DrawingError {
  guard self.record.get("fills") is Some(items) else { return [] }
  let out = as_list(items, "the sheet fills").map(read_fill)
  out.sort_by((a, b) => a.id.compare(b.id))
  out
}

///|
fn read_fill(item : Json) -> SheetFill raise DrawingError {
  let fields = fields_of(item, "a sheet fill", [
    "id", "sketch", "boundary", "paint", "last_region",
  ])
  let boundary = fields_of(needed(fields, "boundary"), "a fill's outline", [
    "outer", "holes",
  ])
  let ids = (json : Json) => {
    as_list(json, "a fill's outline").map(id => as_text(id, "a curve's id"))
  }
  let paint = needed(fields, "paint")
  guard paint is Object(how) && how.get("kind") is Some(String(kind)) else {
    damaged("a fill's paint")
  }
  let paint : FillPaint = match kind {
    "solid" => Solid
    "hatch" => {
      let width = as_number(needed(how, "pen_width_mm"), "a pen's width")
      require(
        width > 0.0 && width <= MAX_LINE_MM,
        "sheet fill: pen width must be finite, above zero and at most 10 paper mm",
      )
      Hatch(as_id(needed(how, "pattern")), width)
    }
    _ => damaged("a fill's paint is `\{kind}`")
  }
  {
    id: as_id(needed(fields, "id")),
    sketch: as_id(needed(fields, "sketch")),
    outer: ids(needed(boundary, "outer")),
    holes: match given(boundary, "holes") {
      Some(json) => as_list(json, "a fill's holes").map(ids)
      None => []
    },
    paint,
    last: stored_region(needed(fields, "last_region")),
  }
}

///|
fn Drawing::fill_patterns(
  self : Drawing,
) -> Array[FillPattern] raise DrawingError {
  guard self.record.get("patterns") is Some(items) else { return [] }
  as_list(items, "the fill patterns").map(item => {
    let fields = fields_of(item, "a fill pattern", ["id", "pattern"])
    let pattern = fields_of(needed(fields, "pattern"), "a fill pattern", [
      "name", "description", "families",
    ])
    let families = as_list(needed(pattern, "families"), "a pattern's lines").map(
      read_family,
    )
    require(
      !families.is_empty() && families.length() <= 64,
      "sheet fill: hatch pattern: a pattern needs 1 to 64 families",
    )
    { id: as_id(needed(fields, "id")), families, }
  })
}

///|
fn read_family(json : Json) -> LineFamily raise DrawingError {
  let fields = fields_of(json, "a pattern's lines", [
    "angle", "origin", "delta_x", "delta_y", "dashes",
  ])
  let number = (key : String) => {
    as_number(needed(fields, key), "a pattern's \{key}")
  }
  let family = {
    angle: number("angle"),
    origin: stored_point(needed(fields, "origin")),
    delta_x: number("delta_x"),
    delta_y: number("delta_y"),
    dashes: match given(fields, "dashes") {
      Some(json) =>
        as_list(json, "a pattern's dashes").map(d => as_number(d, "a dash"))
      None => []
    },
  }
  require(
    family.delta_y != 0.0,
    "sheet fill: hatch pattern: lines need a spacing",
  )
  require(
    family.dashes.length() <= 6 &&
    (family.dashes.is_empty() || family.dashes.any(d => d != 0.0)),
    "sheet fill: hatch pattern: dash cycle must have a positive period",
  )
  family
}

///|
fn stored_point(json : Json) -> Vec2 raise DrawingError {
  let at = as_numbers(json, 2, "a point")
  vec2(at[0], at[1])
}

///|
fn stored_region(json : Json) -> @values.Region2 raise DrawingError {
  let fields = fields_of(json, "a fill's region", ["outer", "holes"])
  let ring = (json : Json) => {
    let ring = fields_of(json, "a fill's ring", ["segs"])
    let segs = as_list(needed(ring, "segs"), "a ring's pieces").map(
      stored_piece,
    )
    check_path(segs, true) catch {
      e => raise Invalid("sheet fill: \{e.message()}")
    }
    ({ segs, } : @values.Loop2)
  }
  {
    outer: ring(needed(fields, "outer")),
    holes: match given(fields, "holes") {
      Some(json) => as_list(json, "a region's holes").map(ring)
      None => []
    },
  }
}

///|
fn stored_piece(json : Json) -> Seg2 raise DrawingError {
  guard json is Object(fields) && fields.get("type") is Some(String(kind)) else {
    damaged("a ring's piece")
  }
  let at = (key : String) => stored_point(needed(fields, key))
  let number = (key : String) => {
    as_number(needed(fields, key), "a piece's \{key}")
  }
  match kind {
    "line" => Line(a=at("a"), b=at("b"))
    "arc" =>
      Arc(
        center=at("center"),
        radius=number("radius"),
        start=number("start"),
        sweep=number("sweep"),
      )
    "cubic" => Cubic(p0=at("p0"), p1=at("p1"), p2=at("p2"), p3=at("p3"))
    "conic" => Conic(a=at("a"), apex=at("apex"), b=at("b"), w=number("w"))
    "bezier" => {
      let n = number("n").to_int()
      let points = as_list(needed(fields, "p"), "a piece's points")
      if n < 4 || n > 9 || points.length() <= n {
        damaged("a piece of degree \{n}")
      }
      Bezier(points[:n + 1].to_owned().map(stored_point))
    }
    _ => damaged("a piece is `\{kind}`")
  }
}

///|
/// The fill's outline in its solved sketch; None when that no longer has it.
fn SheetFill::region(
  self : SheetFill,
  sk : @sketch.Sketch,
) -> @values.Region2? raise DrawingError {
  let search = @regions.find_profiles_checked(sk)
  if search.incomplete {
    raise Invalid(
      "sheet fill: profile search is incomplete; no boundary can be certified",
    )
  }
  let mut found = None
  for p in search.profiles {
    guard p.whole_curve_boundaries() is Some((outer, holes)) else { continue }
    if outer == self.outer && holes == self.holes {
      if found is Some(_) {
        raise Invalid(
          "sheet fill: ambiguous complete source profile in sheet sketch",
        )
      }
      found = Some(p.region)
    }
  }
  found
}

///|
/// A fill's paint over a region.
fn SheetFill::items(
  self : SheetFill,
  region : @values.Region2,
  patterns : Array[FillPattern],
) -> Array[Item] raise DrawingError {
  match self.paint {
    Solid => [Item::Fill(region.loops().map(l => l.segs))]
    Hatch(id, width) => {
      guard patterns.iter().find_first(p => p.id == id) is Some(pattern) else {
        raise Invalid("sheet fill: pattern snapshot does not exist")
      }
      pattern.items(region, width) catch {
        NoHatch(why) => raise Invalid("sheet fill: hatch pattern: \{why}")
      }
    }
  }
}

///|
/// The pattern's marks over a region: strokes `width` wide, and dots as wide.
fn FillPattern::items(
  self : FillPattern,
  region : @values.Region2,
  width : Double,
) -> Array[Item] raise NoHatch {
  let round = region
    .loops()
    .iter()
    .all(l => l.segs.iter().all(s => s is Arc(..)))
  let out = []
  let stroke = (a : Vec2, b : Vec2) => {
    out.push(
      Item::Stroke(path=[Line(a~, b~)], closed=false, width~, pattern=None),
    )
  }
  for family in self.families {
    let origin = family.origin
    let lines = if round {
      round_lines(region, family)
    } else {
      hatch_lines(
        region.loops().map(corners),
        family.angle,
        origin,
        family.delta_y,
      )
    }
    if family.dashes.is_empty() {
      for seg in lines {
        stroke(seg.start(), seg.end())
      }
      continue
    }
    let along = vec2(@det.cos(family.angle), @det.sin(family.angle))
    let across = vec2(-along.y, along.x)
    let period = family.dashes.fold(init=0.0, (sum, d) => sum + d.abs())
    for seg in lines {
      let k = ((seg.start() - origin).dot(across) / family.delta_y).round()
      let base = origin + across.scale(k * family.delta_y)
      let phase = k * family.delta_x
      let lo = (seg.start() - base).dot(along)
      let hi = (seg.end() - base).dot(along)
      let near = 1.0e-9 * (1.0 + fmax(lo.abs(), hi.abs()))
      let first = ((lo - phase) / period).floor() - 1.0
      let last = ((hi - phase) / period).floor() + 1.0
      if !(last - first < 100000.0) {
        raise NoHatch("dash budget exhausted")
      }
      let mut j = first
      while j <= last {
        let mut at = phase + j * period
        for d in family.dashes {
          let end = at + d.abs()
          if d == 0.0 {
            if at > lo + near && at < hi - near {
              out.push(dot_item(base + along.scale(at), width))
            }
          } else if d > 0.0 {
            let (a, b) = (fmax(at, lo), fmin(end, hi))
            if b > a + near {
              stroke(base + along.scale(a), base + along.scale(b))
            }
          }
          if out.length() > 40000 {
            raise NoHatch("output mark budget exhausted")
          }
          at = end
        }
        j += 1.0
      }
    }
  }
  out
}

///|
fn dot_item(at : Vec2, width : Double) -> Item {
  let quarter = PI / 2.0
  Item::Fill([
    Array::makei(4, i => {
      Arc(
        center=at,
        radius=width / 2.0,
        start=i.to_double() * quarter,
        sweep=quarter,
      )
    }),
  ])
}

///|
/// The lines of a family inside a disk, or a disk with one round hole at its middle.
fn round_lines(
  region : @values.Region2,
  family : LineFamily,
) -> Array[Seg2] raise NoHatch {
  let unsure = NoHatch(
    "only a disk, or one with a round hole at its middle, is hatched between round sides",
  )
  let disk = (l : @values.Loop2) => {
    guard l.segs is [Arc(center~, radius~, ..), ..] else { raise unsure }
    let mut turn = 0.0
    for seg in l.segs {
      guard seg is Arc(center=c, radius=r, sweep~, ..) &&
        c == center &&
        r == radius else {
        raise unsure
      }
      turn += sweep
    }
    if (turn.abs() - TAU).abs() > 1.0e-9 {
      raise unsure
    }
    (center, radius)
  }
  let (centre, r) = disk(region.outer)
  let inner = match region.holes {
    [] => 0.0
    [hole] => {
      let (c, inner) = disk(hole)
      guard c == centre && inner < r else { raise unsure }
      inner
    }
    _ => raise unsure
  }
  let along = vec2(@det.cos(family.angle), @det.sin(family.angle))
  let across = vec2(-along.y, along.x)
  let off = (centre - family.origin).dot(across)
  let spacing = family.delta_y
  let ends = ((off - r) / spacing, (off + r) / spacing)
  let first = fmin(ends.0, ends.1).floor() - 1.0
  let last = fmax(ends.0, ends.1).ceil() + 1.0
  if !(last - first < 10000.0) {
    raise NoHatch("candidate line budget exhausted")
  }
  let out = []
  let mut k = first
  while k <= last {
    let h = k * spacing - off
    let foot = centre + across.scale(h)
    if h.abs() < r {
      let half = ((r - h) * (r + h)).sqrt()
      let ends = if h.abs() < inner {
        let gap = ((inner - h) * (inner + h)).sqrt()
        [(-half, -gap), (gap, half)]
      } else {
        [(-half, half)]
      }
      for one in ends {
        let (a, b) = (foot + along.scale(one.0), foot + along.scale(one.1))
        if (b - a).len() > 1.0e-9 {
          out.push(Seg2::Line(a~, b~))
        }
      }
    }
    k += 1.0
  }
  out
}

///|
/// The fills and then the sketches of a sheet and of its drawn views, by id. What can't be drawn
/// goes to `missing`.
fn Drawing::sketched(
  self : Drawing,
  sheet : Sheet,
  on_views : Map[UInt64, (ResolvedView, ViewPicture)],
  bodies : () -> Result[Bodies, DrawingError],
  subject : () -> Result[Subject, DrawingError],
  missing : Array[String],
) -> Array[Group] {
  let fills = []
  let strokes = []
  let sketches = self.sheet_sketches() catch {
    e => {
      missing.push("the sketches (\{e.message()})")
      return []
    }
  }
  let paints = self.sheet_fills() catch {
    e => {
      missing.push("the fills (\{e.message()})")
      []
    }
  }
  let patterns = self.fill_patterns() catch {
    e => {
      missing.push("the fill patterns (\{e.message()})")
      []
    }
  }
  let mut known : Map[String, @expr.Value]? = None
  let values = () => {
    if known is Some(known) {
      return known
    }
    let made = HoleInputs::of(subject().unwrap_or_error().model.design, Map([])).values
    known = Some(made)
    made
  }
  for one in sketches {
    if one.sheet != sheet.id {
      continue
    }
    let mine = paints.filter(f => f.sketch == one.id)
    let solved = one.solved(self.sources.length(), values) catch {
      e => {
        missing.push("a sketch (\{e.message()})")
        for _ in mine {
          missing.push("a fill (its sketch can't be solved)")
        }
        continue
      }
    }
    for fill in mine {
      try {
        if one.view is Some(_) {
          raise NotYet("a fill on a view sketch")
        }
        let region = match fill.region(solved) {
          Some(region) => region
          None => {
            missing.push(
              "a fill whose outline is no longer in its sketch: it is shown as it last was",
            )
            fill.last
          }
        }
        fills.push({
          object: fill.id,
          kind: Fill,
          items: fill.items(region, patterns),
        })
      } catch {
        e => missing.push("a fill (\{e.message()})")
      }
    }
    try {
      let iso = sheet.paper.is_iso_a()
      let items = match one.view {
        None =>
          sketch_strokes(
            solved,
            sheet.line_group.unwrap_or(self.line_group),
            iso,
          )
        Some(view) => {
          guard on_views.get(view) is Some((resolved, _)) else {
            raise Invalid("its view isn't drawn")
          }
          if resolved.breaks is Some(_) {
            raise NotYet("a sketch on a broken view")
          }
          let frame = self
            .source_bodies(resolved, bodies)
            .view_frame(resolved, vec2(0.0, 0.0))
          let centre = self.view_centre(view)
          through_view(
            sketch_strokes(solved, resolved.line_group, iso),
            frame,
            resolved.rotation,
          ).filter_map(item => moved(item, centre))
        }
      }
      if !items.is_empty() {
        strokes.push({ object: one.id, kind: Sketch, items, })
      }
    } catch {
      e => missing.push("a sketch (\{e.message()})")
    }
  }
  fills.sort_by((a, b) => a.object.compare(b.object))
  [..fills, ..strokes]
}

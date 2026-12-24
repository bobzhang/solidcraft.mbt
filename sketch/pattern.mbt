// Patterns: copies of curves in rows or round a centre that follow the original.
// Ported from `crates/sketch/src/pattern.rs`.
//
// The relations of a pattern are ordinary constraints of the sketch. Not ported:
// saving and reading. The settings of the two kinds are structs of their own.

///|
/// On which side of the original the copies go, along the pattern's direction.
#derive(Eq, Debug)
pub(all) enum PatternAlignment {
  Left
  Center
  Right
}

///|
/// Where the copy `index` stands, in spacings; the original is 0. Centred copies
/// go to one side and the other in turn, so that each keeps its place.
pub fn PatternAlignment::multiplier(
  self : PatternAlignment,
  index : Int32,
  reversed : Bool,
) -> Double {
  let value = match self {
    Left => -index.to_double()
    Right => index.to_double()
    Center =>
      if index % 2 == 0 {
        -(index / 2).to_double()
      } else {
        ((index + 1) / 2).to_double()
      }
  }
  if reversed {
    -value
  } else {
    value
  }
}

///|
/// What a direction of a rectangular pattern is given, the rest being worked out.
#derive(Eq, Debug)
pub(all) enum PatternDistance {
  CountSpacing
  /// The count, and the extent from the first copy to the last.
  CountExtent
  /// The count, and the length occupied (solid patterns only).
  CountTotal
  /// The spacing and the extent: as many copies as fit.
  SpacingExtent
  /// The count, and spacings used in turn.
  CountList
}

///|
pub fn PatternDistance::is_default(self : PatternDistance) -> Bool {
  self is CountSpacing
}

///|
/// The word that names it.
pub fn PatternDistance::as_str(self : PatternDistance) -> String {
  match self {
    CountSpacing => "count_spacing"
    CountExtent => "count_extent"
    CountTotal => "count_total"
    SpacingExtent => "spacing_extent"
    CountList => "count_list"
  }
}

///|
/// The one a word names.
pub fn PatternDistance::from_word(word : String) -> PatternDistance? {
  match word {
    "count_spacing" => Some(CountSpacing)
    "count_extent" => Some(CountExtent)
    "count_total" => Some(CountTotal)
    "spacing_extent" => Some(SpacingExtent)
    "count_list" => Some(CountList)
    _ => None
  }
}

///|
/// Is the count given.
pub fn PatternDistance::uses_count(self : PatternDistance) -> Bool {
  !(self is SpacingExtent)
}

///|
/// Is one spacing given.
pub fn PatternDistance::uses_spacing(self : PatternDistance) -> Bool {
  self is (CountSpacing | SpacingExtent)
}

///|
/// Is an extent given.
pub fn PatternDistance::uses_extent(self : PatternDistance) -> Bool {
  self is (CountExtent | CountTotal | SpacingExtent)
}

///|
/// Is a list of spacings given.
pub fn PatternDistance::uses_list(self : PatternDistance) -> Bool {
  self is CountList
}

///|
/// How a direction is set when not by count and spacing. The pattern's count and
/// spacing always hold what it came to.
#derive(Eq, Debug)
pub(all) struct SketchPatternRow {
  distance : PatternDistance
  /// From the original to the last copy, an expression.
  extent : String?
  /// The gaps going out from the original, expressions used in turn.
  spacing_list : Array[String]
  /// One more copy at the extent's end when the spacing does not divide it.
  copy_at_end : Bool
  /// Where each copy stands along the direction, the original's 0 first; empty
  /// when they are all a spacing apart.
  offsets : Array[Double]
}

///|
/// Count and spacing, with nothing else kept.
pub fn SketchPatternRow::plain() -> SketchPatternRow {
  {
    distance: CountSpacing,
    extent: None,
    spacing_list: [],
    copy_at_end: false,
    offsets: [],
  }
}

///|
pub fn SketchPatternRow::is_plain(self : SketchPatternRow) -> Bool {
  self == SketchPatternRow::plain()
}

///|
/// The expressions the row holds: its extent and its spacings.
pub fn SketchPatternRow::expressions(self : SketchPatternRow) -> Array[String] {
  let out = []
  if self.extent is Some(e) {
    out.push(e)
  }
  out.append(self.spacing_list)
  out
}

///|
fn row_text(e : String) -> Bool {
  !e.trim().is_empty() && utf8_length(e) <= 4096
}

///|
/// The bytes of `s` in UTF-8, which the limits on text count.
fn utf8_length(s : String) -> Int32 {
  let mut n = 0
  for c in s {
    let c = c.to_int()
    n += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  n
}

///|
/// Do the row's settings check out for `count` copies.
fn SketchPatternRow::valid(self : SketchPatternRow, count : Int32) -> Bool {
  self.spacing_list.length() <= 500 &&
  self.expressions().all(row_text) &&
  (self.offsets.is_empty() || self.offsets.length() == count) &&
  self.offsets.all(v => @values.is_finite(v) && v.abs() <= MAX_COORD) &&
  (self.offsets.get(0) is None || self.offsets.get(0) == Some(0.0))
}

///|
/// Where the copy `index` stands along the direction.
fn SketchPatternRow::offset(
  self : SketchPatternRow,
  index : Int32,
  spacing : Double,
  alignment : PatternAlignment,
  reversed : Bool,
) -> Double {
  match self.offsets.get(index) {
    Some(v) => v
    None => spacing * alignment.multiplier(index, reversed)
  }
}

///|
/// Copies round a centre.
#derive(Eq, Debug)
pub(all) struct CircularPattern {
  /// The centre, a point's id or `<curve>.center`.
  center : String
  count : Int32
  /// Degrees: from the first to the last, or all the way round.
  angle : Double
  alignment : PatternAlignment
  reversed : Bool
}

///|
/// Copies in rows along one direction or two.
#derive(Eq, Debug)
pub(all) struct RectangularPattern {
  dir : @values.Vec2
  /// Without a second direction, the second goes square to the first.
  dir2 : @values.Vec2?
  /// The lines that give the directions instead, by id.
  direction : String?
  direction2 : String?
  count : Int32
  spacing : Double
  count2 : Int32
  spacing2 : Double
  alignment : PatternAlignment
  alignment2 : PatternAlignment
  reversed : Bool
  reversed2 : Bool
  row : SketchPatternRow
  row2 : SketchPatternRow
}

///|
#derive(Eq, Debug)
pub(all) enum SketchPatternKind {
  Circular(CircularPattern)
  Rectangular(RectangularPattern)
}

///|
/// The settings of a rectangular pattern's two directions.
pub fn SketchPatternKind::rows(
  self : SketchPatternKind,
) -> (SketchPatternRow, SketchPatternRow)? {
  match self {
    Rectangular(r) => Some((r.row, r.row2))
    Circular(_) => None
  }
}

///|
/// Has a rectangular pattern a copy along its second direction, or its first.
fn SketchPatternKind::steps(self : SketchPatternKind, second : Bool) -> Bool {
  match self {
    Rectangular(r) => (if second { r.count2 } else { r.count }) > 1
    Circular(_) => false
  }
}

///|
/// The expressions of the rows, each with the input it is: `extent`,
/// `spacing_list`, and `extent2`, `spacing_list2` for the second direction.
pub fn SketchPatternKind::row_inputs(
  self : SketchPatternKind,
) -> Array[(String, String)] {
  let out = []
  guard self.rows() is Some((row, row2)) else { return out }
  for
    entry in [
      (row, "extent", "spacing_list"),
      (row2, "extent2", "spacing_list2"),
    ] {
    let (row, extent, list) = entry
    if row.extent is Some(e) {
      out.push((extent, e))
    }
    for e in row.spacing_list {
      out.push((list, e))
    }
  }
  out
}

///|
/// The expressions the rows hold, beside the pattern's own.
pub fn SketchPatternKind::row_expressions(
  self : SketchPatternKind,
) -> Array[String] {
  self.row_inputs().map(e => e.1)
}

///|
/// One copy, by ids.
#derive(Eq, Debug)
pub(all) struct PatternInstance {
  /// Its place along each direction; (0, 0) is the original.
  index : (Int32, Int32)
  curves : Array[String]
  /// Each point of the original with the copy's.
  points : Array[(String, String)]
  constraints : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) struct SketchPattern {
  id : String
  /// The curves and points copied, by id.
  mut entities : Array[String]
  mut kind : SketchPatternKind
  /// The expression that gives the count of a circular pattern.
  mut count_expression : String?
  mut instances : Array[PatternInstance]
  mut expressions : Map[String, String]
}

///|
fn SketchPattern::copy(self : SketchPattern) -> SketchPattern {
  {
    ..self,
    entities: self.entities.copy(),
    instances: self.instances.map(i => {
      index: i.index,
      curves: i.curves.copy(),
      points: i.points.copy(),
      constraints: i.constraints.copy(),
    }),
    expressions: self.expressions.copy(),
  }
}

///|
/// The count an evaluated quantity gives: a whole number from 2 to 500.
pub fn SketchPattern::circular_quantity(
  value : Double,
) -> Int32 raise SketchError {
  let count = @values.round_half_away(value)
  if !@values.is_finite(value) ||
    !(value >= 1.0 && value <= 500.0) ||
    count < 2.0 ||
    (value - count).abs() > 1.0e-9 {
    raise Invalid(
      "circular pattern Quantity must be a whole number from 2 to 500",
    )
  }
  count.to_int()
}

///|
/// Does an expression set any of the pattern's inputs.
pub fn SketchPattern::has_expressions(self : SketchPattern) -> Bool {
  self.count_expression is Some(_) ||
  !self.expressions.is_empty() ||
  !self.kind.row_expressions().is_empty()
}

///|
/// Is the curve or point `entity` part of the pattern: copied, a copy, its centre
/// or a line that gives a direction.
pub fn SketchPattern::contains(self : SketchPattern, entity : String) -> Bool {
  self.entities.contains(entity) ||
  self.instances.any(i => {
    i.curves.contains(entity) || i.points.any(p => p.1 == entity)
  }) ||
  (match self.kind {
    Circular(c) => c.center == entity
    Rectangular(r) =>
      r.direction == Some(entity) || r.direction2 == Some(entity)
  })
}

///|
/// Rebuild a circular pattern with another count; the copies that stay keep their
/// ids.
pub fn Sketch::resize_circular_pattern(
  self : Sketch,
  id : String,
  count : Int32,
) -> Unit raise SketchError {
  if count < 2 || count > 500 {
    raise Invalid("circular pattern Quantity must be 2…500")
  }
  self.validate_patterns()
  guard self.pattern_index(id) is Some(index) else {
    raise Invalid("missing sketch pattern")
  }
  guard self.patterns[index].kind is Circular(c) else {
    raise Invalid("Quantity expression requires a circular pattern")
  }
  if c.count != count {
    self.update_pattern(index, Circular({ ..c, count, }))
  }
}

///|
fn Sketch::pattern_index(self : Sketch, id : String) -> Int32? {
  self.patterns.search_by(p => p.id == id)
}

///|
fn check_pattern_count(n : Int32) -> Unit raise SketchError {
  if n < 1 || n > 500 {
    raise Invalid("pattern count must be a positive integer from 1 to 500")
  }
}

///|
/// Do the counts make at most 500 copies.
fn counts_fit(a : Int32, b : Int32) -> Bool {
  a.to_int64() * b.to_int64() <= 500L
}

///|
/// Rebuild the pattern at `index` as `kind`: copies are added, moved or removed,
/// and the ones that stay keep their ids. Settings that do not check out are
/// refused with nothing changed; a refusal after that leaves the sketch part way,
/// so the caller works on a copy.
pub fn Sketch::update_pattern(
  self : Sketch,
  index : Int32,
  kind : SketchPatternKind,
) -> Unit raise SketchError {
  guard self.patterns.get(index) is Some(old) else {
    raise Invalid("missing sketch pattern")
  }
  match kind {
    Circular(c) => {
      check_pattern_count(c.count)
      if !@values.is_finite(c.angle) ||
        c.angle.abs() <= 1.0e-9 ||
        c.angle.abs() > 360.0 {
        raise Invalid("pattern angle must be nonzero and at most 360 degrees")
      }
    }
    Rectangular(r) => {
      check_pattern_count(r.count)
      check_pattern_count(r.count2)
      if !counts_fit(r.count, r.count2) {
        raise Invalid("pattern counts must make at most 500 instances total")
      }
      for v in [r.spacing, r.spacing2] {
        if !@values.is_finite(v) || v.abs() > MAX_COORD {
          raise Invalid("pattern spacing must be finite and in range")
        }
      }
      if !r.row.valid(r.count) || !r.row2.valid(r.count2) {
        raise Invalid("invalid sketch pattern distance settings")
      }
    }
  }
  self.patterns.remove(index) |> ignore
  // Each copy's place, and how far it is turned.
  let slots : Array[((Int32, Int32), Double)] = []
  let mut center_id = None
  match kind {
    Circular(c) => {
      guard self.resolve_point(c.center) is Some(center) else {
        raise Invalid("missing pattern center")
      }
      center_id = self.points.get(center).map(p => p.id)
      let full = (c.angle.abs() - 360.0).abs() < 1.0e-9
      let gaps = if full {
        c.count
      } else if c.count < 2 {
        1
      } else {
        c.count - 1
      }
      let step = c.angle / gaps.to_double()
      for i in 1..<c.count {
        let turn = step * c.alignment.multiplier(i, c.reversed)
        slots.push(((i, 0), turn * (PI / 180.0)))
      }
    }
    Rectangular(r) =>
      for i in 0..<r.count {
        for j in 0..<r.count2 {
          if i != 0 || j != 0 {
            slots.push(((i, j), 0.0))
          }
        }
      }
  }
  // What is no longer a copy goes first: the rest is found again by id.
  for instance in old.instances {
    if slots.any(s => s.0 == instance.index) {
      continue
    }
    let curves = instance.curves.filter_map(id => self.curve_index(id))
    self.constraints = self.constraints.filter(c => {
      !instance.constraints.contains(c.id)
    })
    self.remove_curves(curves)
    self.remove_points(instance.points.filter_map(p => self.resolve_point(p.1)))
  }
  if kind is Rectangular(r) {
    for id in [r.direction, r.direction2] {
      if id is Some(id) && self.curve_index(id) is None {
        raise Invalid(
          "the direction belongs to an instance removed by this edit",
        )
      }
    }
  }
  let center = match center_id {
    Some(id) => self.resolve_point(id)
    None => None
  }
  if center_id is Some(_) && center is None {
    raise Invalid("the center belongs to an instance removed by this edit")
  }
  let instances = []
  for slot in slots {
    let (at, angle) = slot
    let (offset, directions) = self.linear_displacement(kind, at)
    let c = match center {
      Some(i) => self.point(i).unwrap_or(@values.vec2_zero)
      None => @values.vec2_zero
    }
    let displacement = self.displacement(offset, directions)
    fn transform(p : @values.Vec2) -> @values.Vec2 {
      turned_about(c, p, angle) + displacement
    }

    match old.instances.iter().find_first(i => i.index == at) {
      Some(instance) => {
        for cid in instance.constraints {
          if self.constraints.iter().find_first(c => c.id == cid) is Some(k) &&
            k.kind is PatternPoint(p~, q~, ..) {
            k.kind = PatternPoint(p~, q~, center~, angle~, offset~, directions~)
          }
        }
        for pair in instance.points {
          guard self.resolve_point(pair.0) is Some(seed) &&
            self.point(seed) is Some(pos) else {
            raise Invalid("missing seed point")
          }
          if self.resolve_point(pair.1) is Some(copy) {
            let to = transform(pos)
            if !in_range(to) {
              raise Invalid("pattern point is out of range")
            }
            self.points[copy].pos = to
          }
        }
        instances.push(instance)
      }
      None => {
        let cs = old.entities.filter_map(id => self.curve_index(id))
        self.add_guides_of(cs, self.splines_among(cs))
        let ps = []
        for id in old.entities {
          if self.curve_index(id) is None && self.resolve_point(id) is Some(p) {
            ps.push(p)
          }
        }
        let (made, map) = self.copy_through(cs, ps, transform)
        let relations = []
        for pair in map {
          relations.push(
            self.add_constraint(
              PatternPoint(
                p=pair.0,
                q=pair.1,
                center~,
                angle~,
                offset~,
                directions~,
              ),
            ),
          )
        }
        for i, copy in made {
          let (seed, copy) = (cs[i], copy)
          if self.curves[seed].kind is (Circle(..) | Ellipse(..)) {
            relations.push(self.add_constraint(PatternRadius(a=seed, b=copy)))
          }
        }
        instances.push({
          index: at,
          curves: made.map(i => self.curves[i].id),
          points: map.map(e => (self.points[e.0].id, self.points[e.1].id)),
          constraints: relations,
        })
      }
    }
  }
  let place = if index < self.patterns.length() {
    index
  } else {
    self.patterns.length()
  }
  self.patterns.insert(place, { ..old, kind, instances, })
  self.follow_pattern_seeds()
}

///|
fn turned_about(
  c : @values.Vec2,
  p : @values.Vec2,
  angle : Double,
) -> @values.Vec2 {
  let d = p - c
  let (sin, cos) = @det.sin_cos(angle)
  c + @values.vec2(d.x * cos - d.y * sin, d.x * sin + d.y * cos)
}

///|
/// `offset` with the distances along and square to each line added.
fn Sketch::displacement(
  self : Sketch,
  offset : @values.Vec2,
  directions : Array[(Int32, @values.Vec2)?],
) -> @values.Vec2 {
  let mut out = offset
  for d in directions {
    guard d is Some(d) else { continue }
    if self.curves.get(d.0) is Some({ kind: Line(a~, b~), .. }) &&
      self.point(a) is Some(a) &&
      self.point(b) is Some(b) &&
      (b - a).normalized() is Some(u) {
      out = out + (u.scale(d.1.x) + u.perp().scale(d.1.y))
    }
  }
  out
}

///|
/// Put the copies where the seeds now are, for an edit that moved seed geometry
/// outright. A drag leaves this to the solver, which can also move a seed by its
/// copy.
pub fn Sketch::follow_pattern_seeds(self : Sketch) -> Unit {
  if self.patterns.is_empty() {
    return
  }
  let relations : Map[String, Constraint] = Map([])
  for c in self.constraints {
    relations[c.id] = c
  }
  for pattern in self.patterns {
    for instance in pattern.instances {
      for cid in instance.constraints {
        match relations.get(cid).map(c => c.kind) {
          Some(PatternPoint(p~, q~, center~, angle~, offset~, directions~)) => {
            let offset = self.displacement(offset, directions)
            guard self.point(p) is Some(seed) else { continue }
            let c = match center {
              Some(c) => self.point(c).unwrap_or(@values.vec2_zero)
              None => @values.vec2_zero
            }
            if self.points.get(q) is Some(copy) {
              copy.pos = turned_about(c, seed, angle) + offset
            }
          }
          Some(PatternRadius(a~, b~)) => {
            let r = match self.curves.get(a) {
              Some({ kind: Circle(r~, ..) | Ellipse(r~, ..), .. }) => r
              _ => continue
            }
            match self.curves.get(b) {
              Some({ kind: Circle(c~, ..), .. } as copy) =>
                copy.kind = Circle(c~, r~)
              Some({ kind: Ellipse(c~, m~, ..), .. } as copy) =>
                copy.kind = Ellipse(c~, m~, r~)
              _ => ()
            }
          }
          _ => ()
        }
      }
    }
  }
  self.refresh_pattern_shapes()
}

///|
/// Drop the radius relations of a circle about to be opened into arcs, and with
/// them the patterns they belong to; the geometry stays.
pub fn Sketch::release_pattern_radius(self : Sketch, ci : Int32) -> Unit {
  let before = self.constraints.length()
  self.constraints = self.constraints.filter(c => {
    !(c.kind is PatternRadius(a~, b~) && (a == ci || b == ci))
  })
  if self.constraints.length() != before {
    self.prune_patterns()
  }
}

///|
/// Drop each pattern that lost a curve, a point or a relation, with the relations
/// it has left: its geometry stays as ordinary geometry.
pub fn Sketch::prune_patterns(self : Sketch) -> Unit {
  if self.patterns.is_empty() {
    return
  }
  let curves = Set::from_iter(self.curves.iter().map(c => c.id))
  let points = Set::from_iter(self.points.iter().map(p => p.id))
  let relations = Set::from_iter(self.constraints.iter().map(c => c.id))
  fn curve_there(id : String?) {
    match id {
      Some(id) => curves.contains(id)
      None => true
    }
  }

  let retired = Set([])
  let gone = Set([])
  for p in self.patterns {
    let whole = p.entities.all(id => curves.contains(id) || points.contains(id)) &&
      (match p.kind {
        Circular(c) => points.contains(c.center)
        Rectangular(r) => curve_there(r.direction) && curve_there(r.direction2)
      }) &&
      p.instances.all(i => {
        i.curves.all(id => curves.contains(id)) &&
        i.points.all(e => points.contains(e.0) && points.contains(e.1)) &&
        i.constraints.all(id => relations.contains(id))
      })
    if !whole {
      retired.insert(p.id)
    }
  }
  if retired.is_empty() {
    return
  }
  // By id: patterns that share the id of a retired one go with it.
  for p in self.patterns {
    if retired.contains(p.id) {
      for i in p.instances {
        for id in i.constraints {
          gone.insert(id)
        }
      }
    }
  }
  self.patterns = self.patterns.filter(p => !retired.contains(p.id))
  self.constraints = self.constraints.filter(c => {
    !gone.contains(c.id) &&
    !(c.kind is PatternSpacing(pattern~, ..) && retired.contains(pattern))
  })
}

///|
/// The first index of each id.
fn first_index(ids : Iter[String]) -> Map[String, Int32] {
  let map = Map([])
  let mut i = 0
  for id in ids {
    if !map.contains(id) {
      map[id] = i
    }
    i += 1
  }
  map
}

///|
/// Give the copies the shapes that are no unknowns of the solver: a conic's rho,
/// and which way an arc runs.
fn Sketch::refresh_pattern_shapes(self : Sketch) -> Unit {
  if self.patterns.is_empty() ||
    !self.curves.any(c => c.kind is (Conic(..) | Arc(..))) {
    return
  }
  let curves = first_index(self.curves.iter().map(c => c.id))
  let points = first_index(self.points.iter().map(p => p.id))
  for pattern in self.patterns {
    let sources = pattern.entities.filter_map(id => curves.get(id))
    for instance in pattern.instances {
      for k, seed in sources {
        guard instance.curves.get(k) is Some(id) && curves.get(id) is Some(copy) else {
          continue
        }
        let (source, copy) = (self.curves[seed], self.curves[copy])
        match source.kind {
          Conic(rho~, ..) =>
            if copy.kind is Conic(a~, b~, apex~, ..) {
              copy.kind = Conic(a~, b~, apex~, rho~)
            }
          Arc(c~, a~, b~) => {
            fn mapped(p : Int32) -> Int32? {
              guard self.points.get(p) is Some(p) &&
                instance.points.iter().find_first(e => e.0 == p.id)
                is Some((_, id)) else {
                return None
              }
              points.get(id)
            }

            if mapped(c) is Some(c) &&
              mapped(a) is Some(a) &&
              mapped(b) is Some(b) {
              copy.kind = Arc(c~, a~, b~)
              copy.reversed = source.reversed
            }
          }
          _ => ()
        }
      }
    }
  }
}

///|
/// Do the patterns check out: their settings, and that they name what the sketch
/// has.
pub fn Sketch::validate_patterns(self : Sketch) -> Unit raise SketchError {
  if self.patterns.length() > CEILING_CONSTRAINTS {
    raise TooLarge
  }
  if !self.patterns.is_empty() {
    self.check_patterns()
  }
  for c in self.constraints {
    if c.kind is (PatternPoint(..) | PatternRadius(..)) {
      self.validate(c.kind)
    }
  }
}

///|
/// The checks of each pattern. What it names is looked up in tables built once.
fn Sketch::check_patterns(self : Sketch) -> Unit raise SketchError {
  let curves = first_index(self.curves.iter().map(c => c.id))
  let points = Set::from_iter(self.points.iter().map(p => p.id))
  let relations = Set([])
  for c in self.constraints {
    if c.kind is (PatternPoint(..) | PatternRadius(..)) {
      relations.insert(c.id)
    }
  }
  // As `resolve_point` finds it: a point's id first.
  fn resolves(r : String) -> Bool {
    points.contains(r) ||
    (
      curve_and_role(r) is Some((id, role)) &&
      curves.get(id) is Some(c) &&
      self.curves[c].point_at(role) is Some(_)
    )
  }

  fn line(id : String?) -> Bool {
    match id {
      Some(id) => curves.get(id) is Some(c) && self.is_line(c)
      None => true
    }
  }

  fn text(e : String) {
    !e.trim().is_empty() && utf8_length(e) <= 4096
  }

  fn valid_id(id : String) {
    !id.is_empty() && utf8_length(id) <= 512
  }

  fn finite(v : Double) {
    @values.is_finite(v) && v.abs() <= MAX_COORD
  }

  fn unit(d : @values.Vec2) {
    finite(d.x) && finite(d.y) && (d.len() - 1.0).abs() < 1.0e-6
  }

  fn valid_count(n : Int32) {
    n >= 1 && n <= 500
  }

  let ids = Set([])
  for pattern in self.patterns {
    if pattern.expressions.length() > 5 {
      raise Invalid("invalid sketch pattern expression")
    }
    for key, expression in pattern.expressions {
      if !(key is ("count" | "count2" | "spacing" | "spacing2" | "angle")) ||
        !text(expression) {
        raise Invalid("invalid sketch pattern expression")
      }
    }
    if pattern.count_expression is Some(e) &&
      !(text(e) && pattern.kind is Circular(_)) {
      raise Invalid("invalid circular pattern Quantity expression")
    }
    if !valid_id(pattern.id) ||
      !ids.insert_and_check(pattern.id) ||
      pattern.entities.is_empty() ||
      pattern.entities.length() > CEILING_CURVES + CEILING_POINTS ||
      pattern.instances.length() >= 500 {
      raise Invalid("invalid sketch pattern")
    }
    let (valid, n1, n2) = match pattern.kind {
      Circular(c) =>
        (
          valid_count(c.count) &&
          @values.is_finite(c.angle) &&
          c.angle.abs() > 1.0e-9 &&
          c.angle.abs() <= 360.0 &&
          resolves(c.center),
          c.count,
          1,
        )
      Rectangular(r) =>
        (
          valid_count(r.count) &&
          r.row.valid(r.count) &&
          r.row2.valid(r.count2) &&
          valid_count(r.count2) &&
          counts_fit(r.count, r.count2) &&
          finite(r.spacing) &&
          finite(r.spacing2) &&
          unit(r.dir) &&
          (match r.dir2 {
            Some(d) => unit(d)
            None => true
          }) &&
          line(r.direction) &&
          line(r.direction2),
          r.count,
          r.count2,
        )
    }
    if !valid {
      raise Invalid("invalid sketch pattern settings")
    }
    if pattern.instances.length() != n1 * n2 - 1 {
      raise Invalid("incomplete sketch pattern")
    }
    let slots = Set([])
    for instance in pattern.instances {
      let (i, j) = instance.index
      if i < 0 ||
        j < 0 ||
        i >= n1 ||
        j >= n2 ||
        (i == 0 && j == 0) ||
        !slots.insert_and_check(instance.index) ||
        instance.points.length() > CEILING_POINTS ||
        instance.curves.length() > CEILING_CURVES ||
        instance.constraints.length() > CEILING_CONSTRAINTS ||
        !instance.curves.all(id => valid_id(id) && curves.contains(id)) ||
        !instance.points.all(e => {
          valid_id(e.0) &&
          valid_id(e.1) &&
          points.contains(e.0) &&
          points.contains(e.1)
        }) ||
        !instance.constraints.all(id => valid_id(id) && relations.contains(id)) {
        raise Invalid("invalid sketch pattern instance")
      }
    }
  }
}

///|
/// How the copy at a place is moved: a fixed displacement, and for each line that
/// gives a direction the distances along it and square to it. A direction kept as
/// a vector stays what it was; a line is followed as it turns.
fn Sketch::linear_displacement(
  self : Sketch,
  kind : SketchPatternKind,
  at : (Int32, Int32),
) -> (@values.Vec2, Array[(Int32, @values.Vec2)?]) {
  guard kind is Rectangular(r) else { return (@values.vec2_zero, [None, None]) }
  let mut offset = @values.vec2_zero
  let directions = [None, None]
  let d1 = r.row.offset(at.0, r.spacing, r.alignment, r.reversed)
  let d2 = r.row2.offset(at.1, r.spacing2, r.alignment2, r.reversed2)
  let square = r.dir2 is None && r.direction2 is None
  match self.line_named(r.direction) {
    Some(l) =>
      directions[0] = Some((l, @values.vec2(d1, if square { d2 } else { 0.0 })))
    None => {
      offset = offset + r.dir.scale(d1)
      if square {
        offset = offset + r.dir.perp().scale(d2)
      }
    }
  }
  match self.line_named(r.direction2) {
    Some(l) => directions[1] = Some((l, @values.vec2(d2, 0.0)))
    None => if r.dir2 is Some(dir2) { offset = offset + dir2.scale(d2) }
  }
  (offset, directions)
}

///|
fn Sketch::line_named(self : Sketch, id : String?) -> Int32? {
  match id {
    Some(id) => self.curve_index(id)
    None => None
  }
}

///|
/// Copy curves with their points, and the points `ps`, each point through `f`:
/// the new curves, and each point with its copy.
fn Sketch::copy_through(
  self : Sketch,
  cs : Array[Int32],
  ps : Array[Int32],
  f : (@values.Vec2) -> @values.Vec2,
) -> (Array[Int32], Array[(Int32, Int32)]) raise SketchError {
  if self.curves.length() + cs.length() > max_curves() {
    raise TooLarge
  }
  let copies : Map[Int32, Int32] = Map([])
  let map = []
  fn copy(p : Int32) -> Unit raise SketchError {
    if copies.contains(p) {
      return
    }
    let pos = self.point(p).unwrap_or(@values.vec2_zero)
    let n = self.add_point(f(pos))
    copies[p] = n
    map.push((p, n))
  }

  for c in cs {
    for p in self.curves[c].kind.point_ids() {
      copy(p)
    }
  }
  for p in ps {
    copy(p)
  }
  let clones = []
  // The copy of each curve, by id.
  let named = Map([])
  for c in cs {
    let curve = self.curves[c]
    let kind = curve.kind.map_points(p => copies.get(p).unwrap_or(p))
    let prefix = match kind {
      _ if curve.spline_guide_owner() is Some(_) => "h"
      Ellipse(..) => "e"
      Spline(..) => "s"
      Conic(..) => "n"
      Line(..) => "l"
      Circle(..) => "c"
      Arc(..) => "a"
    }
    let id = self.next_id(prefix)
    named[curve.id] = id
    clones.push({
      ..curve,
      id,
      kind,
      fixed: false,
      link: None,
      cut_from: None,
      centerline: false,
      infinite: curve.infinite && kind is Line(..),
    })
  }
  // A guide line's copy belongs to the copy of its spline.
  fn owner(id : String?) -> String? raise SketchError {
    guard id is Some(id) else { return None }
    match named.get(id) {
      Some(_) as copy => copy
      None => raise Invalid("missing spline handle parent")
    }
  }

  for clone in clones {
    clone.spline_handle_of = owner(clone.spline_handle_of)
    clone.spline_control_polygon_of = owner(clone.spline_control_polygon_of)
  }
  let first = self.curves.length()
  self.curves.append(clones)
  (Array::makei(clones.length(), i => first + i), map)
}

///|
/// A direction a driven pattern steps along.
priv enum Way {
  Along(@values.Vec2)
  /// Along a line, or square to it.
  OnLine(Int32)
  Across(Int32)
}

///|
/// A rectangular pattern with a driven spacing, as the solve reads it: each copy
/// point is its seed point moved by its steps of each spacing. A driven spacing
/// is one more unknown, measured by the first copy along that direction, which
/// keeps only its row across it.
priv struct DrivenPattern {
  /// The seed point, its copy, and the copy's steps along each direction: of the
  /// spacing along a driven one, else a distance.
  pairs : Array[(Int32, Int32, Double, Double)]
  ways : (Way, Way)
  /// The pair that measures each spacing, -1 where the steps are distances.
  measured : (Int32, Int32)
}

///|
fn State::way(self : State, way : Way) -> @values.Vec2 {
  fn along(l : Int32) {
    let (a, b) = self.line(l)
    (b - a).normalized().unwrap_or(@values.vec2_x)
  }

  match way {
    Along(u) => u
    OnLine(l) => along(l)
    Across(l) => along(l).perp()
  }
}

///|
/// The directions the pattern steps along, and its spacings.
fn DrivenPattern::spacings(
  self : DrivenPattern,
  s : State,
) -> (@values.Vec2, @values.Vec2, Double, Double) {
  let (u1, u2) = (s.way(self.ways.0), s.way(self.ways.1))
  let s1 = match self.pairs.get(self.measured.0) {
    Some((a, b, m, _)) => (s.p(b) - s.p(a)).dot(u1) / m
    None => 1.0
  }
  let s2 = match self.pairs.get(self.measured.1) {
    Some((a, b, _, m)) => (s.p(b) - s.p(a)).dot(u2) / m
    None => 1.0
  }
  (u1, u2, s1, s2)
}

///|
fn DrivenPattern::rows(
  self : DrivenPattern,
  s : State,
  out : Array[Double],
) -> Unit {
  let (u1, u2, s1, s2) = self.spacings(s)
  for n, pair in self.pairs {
    let (a, b, m1, m2) = pair
    let delta = s.p(b) - s.p(a) - u1.scale(m1 * s1) - u2.scale(m2 * s2)
    if n == self.measured.0 {
      out.push(delta.dot(u1.perp()))
    } else if n == self.measured.1 {
      out.push(delta.dot(u2.perp()))
    } else {
      push2(out, delta)
    }
  }
}

///|
/// Each rectangular pattern with a driven spacing, with the relations its block
/// stands for.
fn Sketch::driven_patterns(
  self : Sketch,
) -> Array[(DrivenPattern, Array[Int32])] {
  let driven = Set([])
  for c in self.constraints {
    if c.driven && c.kind is PatternSpacing(pattern~, second~, ..) {
      driven.insert((pattern, second))
    }
  }
  let out = []
  if driven.is_empty() {
    return out
  }
  for pattern in self.patterns {
    let first = driven.contains((pattern.id, false)) &&
      pattern.kind.steps(false)
    let second = driven.contains((pattern.id, true)) && pattern.kind.steps(true)
    if (first || second) &&
      self.driven_pattern(pattern, first, second) is Some(d) {
      out.push(d)
    }
  }
  out
}

///|
/// A pattern as a solve reads it with these spacings driven. `None` unless it is
/// rectangular, each driven direction set by count and spacing and having a copy.
fn Sketch::driven_pattern(
  self : Sketch,
  pattern : SketchPattern,
  first : Bool,
  second : Bool,
) -> (DrivenPattern, Array[Int32])? {
  guard pattern.kind is Rectangular(r) else { return None }
  fn plain(row : SketchPatternRow) {
    row.distance is CountSpacing && row.offsets.is_empty()
  }

  if (first && !plain(r.row)) || (second && !plain(r.row2)) {
    return None
  }
  let (l1, l2) = (self.line_named(r.direction), self.line_named(r.direction2))
  let square = r.dir2 is None && r.direction2 is None
  let way1 = match l1 {
    Some(l) => OnLine(l)
    None => Along(r.dir)
  }
  let way2 = match (l2, l1) {
    (Some(l), _) => OnLine(l)
    (None, Some(l)) if square => Across(l)
    (None, None) if square => Along(r.dir.perp())
    _ => Along(r.dir2.unwrap_or(@values.vec2_zero))
  }
  let ids : Map[String, Int32] = Map([])
  for i, c in self.constraints {
    ids[c.id] = i
  }
  let pairs = []
  let relations = []
  let mut measure1 = -1
  let mut measure2 = -1
  for instance in pattern.instances {
    let (i, j) = instance.index
    let m1 = if first {
      r.alignment.multiplier(i, r.reversed)
    } else {
      r.row.offset(i, r.spacing, r.alignment, r.reversed)
    }
    let m2 = if second {
      r.alignment2.multiplier(j, r.reversed2)
    } else {
      r.row2.offset(j, r.spacing2, r.alignment2, r.reversed2)
    }
    for cid in instance.constraints {
      guard ids.get(cid) is Some(ci) &&
        self.constraints[ci].kind is PatternPoint(p~, q~, ..) else {
        continue
      }
      relations.push(ci)
      if measure1 < 0 && j == 0 && m1 != 0.0 {
        measure1 = pairs.length()
      } else if measure2 < 0 && i == 0 && m2 != 0.0 {
        measure2 = pairs.length()
      }
      pairs.push((p, q, m1, m2))
    }
  }
  if (first && measure1 < 0) || (second && measure2 < 0) {
    return None
  }
  let measured = (
    if first {
      measure1
    } else {
      -1
    },
    if second {
      measure2
    } else {
      -1
    },
  )
  Some(({ pairs, ways: (way1, way2), measured, }, relations))
}

///|
/// The spacing dimensions: the pattern, whether of its second direction, the
/// value and whether it is driven.
fn Sketch::spacing_dimensions(
  self : Sketch,
) -> Array[(Int32, Bool, Double, Bool)] {
  let out = []
  for c in self.constraints {
    if c.kind is PatternSpacing(pattern~, second~, value~) &&
      self.pattern_index(pattern) is Some(index) {
      out.push((index, second, value, c.driven))
    }
  }
  out
}

///|
fn SketchPatternKind::with_spacing(
  self : SketchPatternKind,
  second : Bool,
  value : Double,
) -> SketchPatternKind {
  match self {
    Rectangular(r) if second => Rectangular({ ..r, spacing2: value, })
    Rectangular(r) => Rectangular({ ..r, spacing: value, })
    Circular(_) => self
  }
}

///|
/// Give each pattern the spacings its driving dimensions ask for, and refuse a
/// driven one the solve cannot find. A driven spacing with no copy along it waits
/// for one.
pub fn Sketch::refresh_pattern_spacings(
  self : Sketch,
) -> Unit raise SketchError {
  for entry in self.spacing_dimensions() {
    let (index, second, value, driven) = entry
    guard self.patterns.get(index) is Some(pattern) else { continue }
    if driven {
      if pattern.kind.steps(second) &&
        self.driven_pattern(pattern, !second, second) is None {
        raise Invalid(
          "only a rectangular pattern set by count and spacing can have a driven spacing",
        )
      }
      continue
    }
    if pattern.kind is Rectangular(r) &&
      (if second { r.spacing2 } else { r.spacing }) == value {
      continue
    }
    self.update_pattern(index, pattern.kind.with_spacing(second, value))
  }
}

///|
/// Make each driven spacing's measured value the pattern's own, and restate its
/// relations there.
fn Sketch::keep_driven_spacings(self : Sketch) -> Unit {
  let mut ids : Map[String, Constraint]? = None
  for entry in self.spacing_dimensions() {
    let (index, second, value, driven) = entry
    if !driven || !@values.is_finite(value) || value.abs() > MAX_COORD {
      continue
    }
    guard self.patterns.get(index) is Some(pattern) else { continue }
    pattern.kind = pattern.kind.with_spacing(second, value)
    let relations = match ids {
      Some(m) => m
      None => {
        let m : Map[String, Constraint] = Map([])
        for c in self.constraints {
          m[c.id] = c
        }
        ids = Some(m)
        m
      }
    }
    for instance in pattern.instances {
      let (offset, directions) = self.linear_displacement(
        pattern.kind,
        instance.index,
      )
      for cid in instance.constraints {
        if relations.get(cid) is Some(c) &&
          c.kind is PatternPoint(p~, q~, center~, angle~, ..) {
          c.kind = PatternPoint(p~, q~, center~, angle~, offset~, directions~)
        }
      }
    }
  }
}

///|
/// What a spacing dimension of the pattern `id` measures while it is driven.
fn State::measured_spacing(self : State, id : String, second : Bool) -> Double? {
  guard self.sk.patterns.iter().find_first(p => p.id == id) is Some(pattern) &&
    self.sk.driven_pattern(pattern, !second, second) is Some((d, _)) else {
    return None
  }
  let (_, _, s1, s2) = d.spacings(self)
  Some(if second { s2 } else { s1 })
}

///|
/// Where a spacing dimension of the pattern `id` runs: from the seed's first point
/// to its copy one step along the direction.
pub fn Sketch::pattern_spacing_points(
  self : Sketch,
  id : String,
  second : Bool,
) -> (@values.Vec2, @values.Vec2)? {
  let slot = if second { (0, 1) } else { (1, 0) }
  guard self.patterns.iter().find_first(p => p.id == id) is Some(pattern) &&
    pattern.instances.iter().find_first(i => i.index == slot) is Some(i) &&
    i.points.get(0) is Some((seed, copy)) &&
    self.resolve_point(seed) is Some(seed) &&
    self.resolve_point(copy) is Some(copy) &&
    self.point(seed) is Some(a) &&
    self.point(copy) is Some(b) else {
    return None
  }
  Some((a, b))
}

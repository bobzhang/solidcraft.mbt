// Ported from crates/geom/src/paper.rs: what a sheet shows, as strokes and fills in sheet
// millimetres from its lower-left corner, y up, for the writers that put it in a file. Not
// here yet: clips.

///|
/// The widest line, in millimetres.
const MAX_LINE_MM : Double = 10.0

///|
/// The longest dash or gap, in millimetres.
const MAX_DASH_MM : Double = 1000.0

///|
/// The most dashes along a stroke.
const MAX_DASHES : Double = 1.0e6

///|
/// The most groups, items, loops and curve pieces a scene has in all.
pub const MAX_RECORDS : Int32 = 100_000

///|
/// The largest coordinate or radius a scene stores, in millimetres.
const MAX_COORDINATE_MM : Double = 1.0e5

///|
/// A sheet's drawing: its size and its groups in paint order.
#derive(Eq, @debug.Debug)
pub(all) struct Scene {
  size : Vec2
  groups : Array[Group]
}

///|
/// What one object of the sheet draws.
#derive(Eq, @debug.Debug)
pub(all) struct Group {
  object : UInt64
  kind : ObjectKind
  items : Array[Item]
}

///|
/// What kind of object drew a group.
#derive(Eq, @debug.Debug)
pub(all) enum ObjectKind {
  SheetBorder
  DrawingBorder
  TitleBlock
  PartsList
  RevisionTable
  SheetImage
  View
  Dimension
  Note
  CentreMark
  CentreLine
  ViewLabel
  Balloon
  RevisionTag
  Sketch
  Fill
  PlacedSymbol
  FeatureFrame
  DatumFeature
  Provenance
}

///|
/// Its name as SVG and saved scenes write it.
pub fn ObjectKind::name(self : ObjectKind) -> String {
  match self {
    SheetBorder => "sheet_border"
    DrawingBorder => "drawing_border"
    TitleBlock => "title_block"
    PartsList => "parts_list"
    RevisionTable => "revision_table"
    SheetImage => "sheet_image"
    View => "view"
    Dimension => "dimension"
    Note => "note"
    CentreMark => "centre_mark"
    CentreLine => "centre_line"
    ViewLabel => "view_label"
    Balloon => "balloon"
    RevisionTag => "revision_tag"
    Sketch => "sketch"
    Fill => "fill"
    PlacedSymbol => "placed_symbol"
    FeatureFrame => "feature_frame"
    DatumFeature => "datum_feature"
    Provenance => "provenance"
  }
}

///|
/// The paint band of a sheet's own object: lower bands are painted first. (A note on a view is
/// in the view's annotations' band, 3.)
fn ObjectKind::band(self : ObjectKind) -> Int32 {
  match self {
    SheetBorder | DrawingBorder => 0
    SheetImage => 1
    View => 2
    Dimension
    | CentreMark
    | CentreLine
    | ViewLabel
    | Balloon
    | FeatureFrame
    | DatumFeature => 3
    PartsList | RevisionTable | Fill => 4
    Note | Sketch | PlacedSymbol | RevisionTag => 5
    TitleBlock | Provenance => 6
  }
}

///|
/// One thing a group paints.
#derive(Eq, @debug.Debug)
pub(all) enum Item {
  /// A line of a width along pieces that meet end to start, with round caps and joins; dashed
  /// when it has a pattern.
  Stroke(
    path~ : Array[Seg2],
    closed~ : Bool,
    width~ : Double,
    pattern~ : Dashes?,
  )
  /// Closed loops, filled even-odd.
  Fill(Array[Array[Seg2]])
  /// Letters, filled in the lines' colour.
  Text(TextRun)
  /// The pixels of an image file over a rectangle.
  Picture(Picture)
}

///|
fn Item::records(self : Item) -> Int32 {
  match self {
    Stroke(path~, ..) => path.length() + 1
    Fill(loops) => loops.iter().fold(init=1, (n, l) => n + 1 + l.length())
    Text(run) => 1 + run.glyphs.length()
    Picture(_) => 1
  }
}

///|
/// How many records of a scene's limit the group takes.
fn Group::records(self : Group) -> Int32 {
  self.items.iter().fold(init=1, (n, item) => n + item.records())
}

///|
/// A dash pattern in millimetres: dash and gap lengths in turn, and how far into them the
/// stroke starts.
#derive(Eq, @debug.Debug)
pub(all) struct Dashes {
  lengths : Array[Double]
  phase : Double
}

///|
fn paper_require(holds : Bool, why : String) -> Unit raise DrawingError {
  if !holds {
    raise Invalid("paper scene: \{why}")
  }
}

///|
fn sum(numbers : Array[Double]) -> Double {
  numbers.iter().fold(init=0.0, (a, b) => a + b)
}

///|
fn Dashes::check(self : Dashes, path : Array[Seg2]) -> Unit raise DrawingError {
  let n = self.lengths.length()
  paper_require(
    n >= 2 && n <= 12 && n % 2 == 0,
    "a dash pattern has an even count of 2 to 12 lengths",
  )
  paper_require(
    self.lengths.iter().all(l => l > 0.0 && l <= MAX_DASH_MM),
    "each dash and gap is above 0 and at most 1000 mm",
  )
  let period = sum(self.lengths)
  paper_require(
    self.phase >= 0.0 && self.phase < period,
    "a dash pattern's phase is from 0 up to its length",
  )
  let length = sum(path.map(seg => seg.length()))
  paper_require(
    length / period * (n / 2).to_double() <= MAX_DASHES,
    "a dashed line needs at most 1,000,000 dashes",
  )
}

///|
/// The pattern to stroke with round caps so that each dash is as long as this one says: a dash
/// loses the width its caps add, the gaps beside it grow by as much.
fn Dashes::under_round_caps(self : Dashes, width : Double) -> Dashes {
  let n = self.lengths.length()
  if n < 2 || n % 2 != 0 {
    return self
  }
  let width = if finite(width) { fmax(width, 0.0) } else { 0.0 }
  let cut = (i : Int32) => {
    if i % 2 == 0 {
      fmax(fmin(self.lengths[i], width), 0.0)
    } else {
      0.0
    }
  }
  let lengths = self.lengths.mapi((i, l) => {
    if i % 2 == 0 {
      l - cut(i)
    } else {
      l + (cut(i - 1) + cut((i + 1) % n)) / 2.0
    }
  })
  let period = sum(lengths)
  let phase = if period > 0.0 {
    rem_euclid(self.phase - cut(0) / 2.0, period)
  } else {
    0.0
  }
  { lengths, phase: if phase < period { phase } else { 0.0 }, }
}

///|
fn check_pieces(segs : Array[Seg2]) -> Unit raise DrawingError {
  for seg in segs {
    seg.check(MAX_COORDINATE_MM) catch {
      SegmentRefused(why) => raise Invalid("paper scene: \{why}")
    }
  }
}

///|
/// Whether `b` starts where `a` ends.
fn meet(a : Seg2, b : Seg2) -> Bool {
  a.end().dist(b.start()) <= EPS
}

///|
fn check_path(path : Array[Seg2], closed : Bool) -> Unit raise DrawingError {
  paper_require(!path.is_empty(), "a stroke has at least one piece")
  check_pieces(path)
  for i in 1..<path.length() {
    paper_require(
      meet(path[i - 1], path[i]),
      "a stroke's pieces meet end to start",
    )
  }
  paper_require(
    !closed || meet(path[path.length() - 1], path[0]),
    "a closed stroke ends where it starts",
  )
}

///|
/// Checks the scene against the limits a writer relies on.
pub fn Scene::validate(self : Scene) -> Unit raise DrawingError {
  let mut records = 0
  for group in self.groups {
    records += group.records()
    paper_require(
      records <= MAX_RECORDS,
      "more than 100,000 groups, items, loops and pieces",
    )
  }
  for side in [self.size.x, self.size.y] {
    paper_require(
      side > 0.0 && side <= MAX_SIDE_MM,
      "each side of the sheet is above 0 and at most 5000 mm",
    )
  }
  for group in self.groups {
    for item in group.items {
      match item {
        Stroke(path~, closed~, width~, pattern~) => {
          paper_require(
            width > 0.0 && width <= MAX_LINE_MM,
            "a line is above 0 and at most 10 mm wide",
          )
          check_path(path, closed)
          if pattern is Some(dashes) {
            dashes.check(path)
          }
        }
        Fill(loops) =>
          for l in loops {
            check_pieces(l)
            paper_require(
              !l.is_empty() &&
              Int32::until(0, l.length()).all(i => {
                meet(l[i], l[(i + 1) % l.length()])
              }),
              "each loop of a fill is closed",
            )
          }
        Text(run) => {
          let within = (v : Double) => finite(v) && v.abs() <= MAX_COORDINATE_MM
          paper_require(
            within(run.origin.x) &&
            within(run.origin.y) &&
            run.glyphs.iter().all(g => within(g.x) && within(g.advance)),
            "a run of text is within the paper's coordinates",
          )
        }
        Picture({ rect: { min, max, }, .. }) =>
          paper_require(
            [min.x, min.y, max.x, max.y]
            .iter()
            .all(v => finite(v) && v.abs() <= MAX_COORDINATE_MM) &&
            min.x < max.x &&
            min.y < max.y,
            "a picture's rectangle is within 1e5 mm and above 0 on each side",
          )
      }
    }
  }
}

///|
/// The ends of the pieces of at most a quarter turn an arc is written in, the last its own end.
fn arc_pieces(
  center : Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
) -> Array[Vec2] {
  let turns = (sweep.abs() / (PI / 2.0) - 1.0e-9).ceil()
  let n = fmin(fmax(turns, 1.0), 4.0).to_int()
  Array::makei(n, i => {
    let k = i + 1
    let angle = if k == n {
      start + sweep
    } else {
      start + sweep * (k.to_double() / n.to_double())
    }
    center + from_angle(angle).scale(radius)
  })
}

///|
/// The box round what the group paints, its texts by their glyphs' outlines.
fn Group::bounds(self : Group) -> Aabb2 {
  let mut all = Aabb2::from_iter(Iter::empty())
  for item in self.items {
    let loops = match item {
      Stroke(path~, ..) => [path]
      Fill(loops) => loops
      Text(run) => run.outlines()
      Picture(picture) => [rectangle(picture.rect)]
    }
    for path in loops {
      for seg in path {
        all = all.union(seg.bounds())
      }
    }
  }
  all
}

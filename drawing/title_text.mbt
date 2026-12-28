// Ported from crates/engine/src/title_block_text.rs: a title block's labels and values and the
// border's letters, set by the cell text rule. A line too wide is set smaller, then broken or cut.

///|
/// The least a value is shrunk to fit, as a part of its height, and in millimetres.
const MIN_SHRINK : Double = 0.4

///|
const MIN_CAP_MM : Double = 2.5

///|
/// The most sizes a value broken between words is tried at.
const BREAK_TRIES : Double = 32.0

///|
/// The least height a value set at `cap` is shrunk to.
fn least_cap(cap : Double) -> Double {
  fmax(fmin(cap, MIN_CAP_MM), cap * MIN_SHRINK)
}

///|
/// `value`'s lines in `value_box`, and where the first starts.
fn Lettering::value_lines(
  self : Lettering,
  cell : TextCell,
  value_box : Aabb2,
  value : String,
) -> (PaperLines, Vec2) raise DrawingError {
  let width = value_box.max.x - value_box.min.x
  let wrap = if cell.wrap { Some(width) } else { None }
  let mut lines = self.lines(value, cell.cap, wrap, cell.align)
  if lines.widest() > width + EPS {
    let cap = fmax(
      cell.cap * width / lines.widest() * (1.0 - 1.0e-9),
      least_cap(cell.cap),
    )
    lines = self.lines(value, cap, wrap, cell.align)
    if lines.widest() > width + EPS {
      if !cell.wrap &&
        self.broken_to_fit(cell, value_box, value) is Some(broken) {
        return broken
      }
      lines = self.clipped(value, cap, wrap, width, cell.align)
    }
  }
  let (at, _) = place_lines(
    value_box,
    lines.lines.length(),
    cell.cap,
    lines.pitch,
    cell.align,
    cell.wrap,
  )
  (lines, at)
}

///|
/// The most of `text`'s characters that fit `width` and three dots; nothing when the dots don't.
fn Lettering::clipped(
  self : Lettering,
  text : String,
  cap : Double,
  wrap : Double?,
  width : Double,
  align : TextAlign,
) -> PaperLines raise DrawingError {
  let chars = text.to_array()
  let kept = (count : Int32) => {
    let short = StringBuilder()
    for c in chars[:count] {
      short.write_char(c)
    }
    short.write_string("...")
    self.lines(short.to_string(), cap, wrap, align)
  }
  let mut fits : PaperLines? = None
  let mut low = 0
  let mut over = chars.length()
  while low < over {
    let mid = low + (over - low + 1) / 2
    let tried = kept(mid)
    if tried.widest() > width + EPS {
      over = mid - 1
    } else {
      low = mid
      fits = Some(tried)
    }
  }
  let lines = match fits {
    Some(lines) => lines
    None => kept(0)
  }
  if lines.widest() > width + EPS {
    self.lines("", cap, wrap, align)
  } else {
    lines
  }
}

///|
/// A label's one line, no wider than `width`.
fn Lettering::label_lines(
  self : Lettering,
  text : String,
  cap : Double,
  width : Double,
) -> PaperLines raise DrawingError {
  let lines = self.lines(text, cap, None, Left)
  if !(lines.widest() > width + EPS) {
    return lines
  }
  let least = fmax(
    cap * width / lines.widest() * (1.0 - 1.0e-9),
    least_cap(cap),
  )
  let lines = self.lines(text, least, None, Left)
  if lines.widest() > width + EPS {
    self.clipped(text, least, None, width, Left)
  } else {
    lines
  }
}

///|
/// `value` broken between words onto lines that fit the box, at the largest height that fits.
fn Lettering::broken_to_fit(
  self : Lettering,
  cell : TextCell,
  value_box : Aabb2,
  value : String,
) -> (PaperLines, Vec2)? raise DrawingError {
  let width = value_box.max.x - value_box.min.x
  let least = least_cap(cell.cap)
  let step = fmax((cell.cap - least) / BREAK_TRIES, 0.25)
  let mut cap = cell.cap
  while true {
    let lines = self.lines(value, cap, Some(width), cell.align)
    if lines.lines.iter().all(line => line.1 <= width + EPS) {
      let (at, over) = place_lines(
        value_box,
        lines.lines.length(),
        cap,
        lines.pitch,
        cell.align,
        true,
      )
      if !over {
        return Some((lines, at))
      }
    }
    if cap.is_nan() || cap <= least {
      return None
    }
    cap = fmax(cap - step, least)
  }
  None
}

///|
/// The labels and values of `block` where `layout` places them. A text that can't be set or told
/// is left off and named in `missing`.
fn Lettering::block_text(
  self : Lettering,
  block : TitleBlock,
  layout : BlockLayout,
  values : FieldValues,
  missing : Array[String],
) -> Array[Item] {
  let items = []
  for i, cell in block.cells {
    let placed = layout.cells[i]
    let add = (what : String, set : () -> (PaperLines, Vec2) raise DrawingError) => {
      try set() catch {
        e =>
          missing.push(
            "the \{what} `\{cell.name}` of the title block (\{e.message()})",
          )
      } noraise {
        (lines, at) =>
          for run in lines.set(at) {
            items.push(Item::Text(run))
          }
      }
    }
    if cell.label is Some((text, cap)) && placed.label_at is Some(at) {
      let width = placed.value_box.max.x - placed.value_box.min.x
      add("label of", () => (self.label_lines(text, cap, width), at))
    }
    if cell.kind is Value(text) && text.image is None {
      add("cell", () => {
        let value = match values.sheet.overrides.get(cell.name) {
          Some(typed) => typed
          None => values.text(text)
        }
        self.value_lines(text, placed.value_box, value)
      })
    }
  }
  items
}

///|
/// The border's letters and numbers and the sheet's size.
fn Lettering::frame_text(
  self : Lettering,
  sheet : SheetLayout,
) -> Array[Item] raise DrawingError {
  let items = []
  for label in sheet.frame_labels() {
    let align : TextAlign = if label.centred { Center } else { Left }
    let lines = self.lines(label.text, label.cap, None, align)
    for run in lines.set(vec2(label.at.x, label.at.y - label.cap / 2.0)) {
      items.push(Item::Text(run))
    }
  }
  items
}

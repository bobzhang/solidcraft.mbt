// The press-in hardware of the parts a list lists. Ported from `HardwareCount` and
// `Tree::press_in_hardware` of crates/doc/src/bom.rs.

///|
/// How many of one kind, thread and length of press-in hardware.
pub(all) struct HardwareCount {
  /// "nut", "flush_nut", "stud" or "standoff".
  kind : String
  /// As written, `M3`.
  thread : String
  /// A stud's or standoff's, in millimetres.
  length : Double?
  /// The id of the part, `nut.m3`.
  part : String
  count : Int64
}

///|
/// A length to the micrometre, so that equal lengths gather.
fn micrometres(mm : Double?) -> Int64? {
  match mm {
    Some(v) if v.abs() < 1.0e12 => Some((v * 1000.0).round().to_int64())
    _ => None
  }
}

///|
/// Adds `times` of `one` to the entry of its kind, thread and length, or starts one.
fn count_hardware(
  into : Array[HardwareCount],
  one : HardwareCount,
  times : Int64,
) -> Unit {
  for i, c in into {
    if c.kind == one.kind &&
      c.thread == one.thread &&
      micrometres(c.length) == micrometres(one.length) {
      into[i] = { ..c, count: capped_sum(c.count, times), }
      return
    }
  }
  into.push({ ..one, count: times, })
}

///|
/// The sum and the product of two counts, at most the largest there is.
fn capped_sum(a : Int64, b : Int64) -> Int64 {
  if a > @int64.MAX_VALUE - b {
    @int64.MAX_VALUE
  } else {
    a + b
  }
}

///|
fn capped_product(a : Int64, b : Int64) -> Int64 {
  if a > 0L && b > @int64.MAX_VALUE / a {
    @int64.MAX_VALUE
  } else {
    a * b
  }
}

///|
/// By kind, then the thread by its size, `M3` before `M10`, then the length.
fn HardwareCount::order(a : HardwareCount, b : HardwareCount) -> Int32 {
  let place = (kind : String) => {
    match kind {
      "nut" => 0
      "flush_nut" => 1
      "stud" => 2
      _ => 3
    }
  }
  let size = (thread : String) => {
    let mut rest = thread[:]
    while rest is ['M' | 'm', .. left] {
      rest = left
    }
    Some((@string.parse_double(rest) * 1000.0).to_int64()) catch {
      _ => None
    }
  }
  let by = place(a.kind).compare(place(b.kind))
  if by != 0 {
    return by
  }
  let by = size(a.thread).compare(size(b.thread))
  if by != 0 {
    return by
  }
  let by = text_order(a.thread, b.thread)
  if by != 0 {
    return by
  }
  micrometres(a.length).compare(micrometres(b.length))
}

///|
/// The component the placement at `path` from `source` is of.
fn Tree::component_at(
  self : Tree,
  source : UInt64,
  path : Array[UInt64],
) -> UInt64? {
  if path.length() > MAX_PLACEMENT_DEPTH {
    return None
  }
  let mut component = source
  for id in path {
    guard self.contents(component).iter().find_first(p => p.occurrence == id)
      is Some(placed) else {
      return None
    }
    component = placed.what.component
  }
  Some(component)
}

///|
/// The press-in hardware of the parts `list`, made with its members, lists: one for each mounting
/// hole a part's sheets still have, times the part's placements in the list, each its whole number
/// of pieces.
pub fn Tree::press_in_hardware(
  self : Tree,
  list : Bom,
) -> Array[HardwareCount] raise BomError {
  let found = []
  let per_part : Map[UInt64, Array[HardwareCount]] = Map([])
  for one in list.rows_deep() {
    let row = one.1
    let placed : Map[UInt64, Int64] = Map([])
    for path in row.members {
      if self.component_at(list.source, path) is Some(component) {
        placed[component] = capped_sum(
          placed.get(component).unwrap_or(0L),
          self.per_placement(component).to_int64(),
        )
      }
    }
    if placed.is_empty() && row.components is [first, ..] {
      placed[first] = row.count
    }
    let parts = placed.to_array()
    parts.sort_by_key(p => p.0)
    for part in parts {
      let (component, placements) = part
      let pieces = match self.amounts.get(component) {
        Some(Some(Pieces(n))) if n == n.floor() && n >= 0.0 => n.to_int64()
        _ => 1L
      }
      let own = match per_part.get(component) {
        Some(own) => own
        None => {
          let own = self.hardware_of(component)
          per_part[component] = own
          own
        }
      }
      let times = capped_product(placements, pieces)
      for h in own {
        count_hardware(found, h, capped_product(h.count, times))
      }
    }
  }
  found.sort_by(HardwareCount::order)
  found
}

///|
/// The press-in hardware one of a component holds.
fn Tree::hardware_of(
  self : Tree,
  id : UInt64,
) -> Array[HardwareCount] raise BomError {
  let out = []
  for body in self.own_bodies(id) {
    for h in (body.pressed)() {
      count_hardware(out, h, 1L)
    }
  }
  out
}

///|
/// The press-in hardware in a body of the model.
fn pressed_into(
  model : @build.Model,
  body : @build.Body,
) -> Array[HardwareCount] raise BomError {
  if !body.not_final.is_empty() {
    raise NotYet(
      "the press-in hardware of the body \"\{body.name}\", which isn't built as the design says: \{body.not_final.join(" ")}",
    )
  }
  match model.press_in_hardware(body.name) {
    Ok(all) =>
      all.map(h => {
        kind: h.kind,
        thread: h.thread,
        length: h.length,
        part: h.part,
        count: 1L,
      })
    Err(why) =>
      raise NotYet("the press-in hardware of the body \"\{body.name}\": \{why}")
  }
}

// Which size of a part a hole was made for. Ported from `size_in_hole`, `picked_thread` and
// `first_hole_size` of crates/engine/src/cmd/parts.rs.

///|
/// How near a hole's diameter is to a drill's, or to what a part goes through.
const HOLE = 0.03

///|
/// How near a hole's diameter is to that of a thread to be cut.
const BORE = 0.005

///|
/// The size of a family for a hole of diameter `hole`, tapped with `thread` by its own step: that
/// thread's, else the thread it is the drill or the bore of, else the largest that goes through.
fn size_in_hole(
  family : String,
  hole : Double,
  thread : @threads.Thread?,
) -> String? {
  let barrel = family == "tee_nut"
  let rows = []
  for row in family_sizes(family) {
    if row.get("size") is Some(String(size)) &&
      row.get(if barrel { "barrel_diameter" } else { "d" })
      is Some(Number(d, ..)) {
      rows.push((size, d))
    }
  }
  if thread is Some(thread) &&
    rows.iter().find_first(row => (row.1 - thread.major).abs() <= 1.0e-6)
    is Some(row) {
    return Some(row.0)
  }
  if !(@values.is_finite(hole) && hole > 0.0) {
    return None
  }
  let own = threaded(family) && !barrel
  if own {
    for row in rows {
      let thread = @threads.read(row.0) catch { _ => continue }
      if thread.drill_range() is Some((bore, drill)) &&
        ((hole - drill).abs() <= HOLE || (hole - bore).abs() <= BORE) {
        return Some(row.0)
      }
    }
  }
  let reach = if own { hole - HOLE } else { hole + HOLE }
  let mut best : (String, Double)? = None
  for row in rows {
    if row.1 <= reach && !(best is Some(b) && b.1 > row.1) {
      best = Some(row)
    }
  }
  best.map(b => b.0)
}

///|
/// The thread that the hole step which made a face taps it with, as it is written there.
fn tapped_with(model : @build.Model, name : String) -> String? {
  guard name.strip_prefix("F") is Some(rest) &&
    rest.split_once(":") is Some((id, _)) else {
    return None
  }
  let id = id.to_owned()
  let root = model.design.root() catch { _ => return None }
  if root.get("features") is Some(Array(features)) {
    for f in features {
      if f is Object(f) &&
        whole_id(f.get("id")).to_string() == id &&
        f.get("type") is Some(String("hole")) &&
        f.get("thread") is Some(String(text)) {
        return Some(text)
      }
    }
  }
  None
}

///|
/// The hole that a face or an edge was picked on: its diameter, and the thread its own step taps
/// it with.
fn picked_hole(
  model : @build.Model,
  solids : Array[Solid],
  pick : Picked,
) -> (Double, @threads.Thread?)? raise @timeline.Refused {
  let solid = body_called(solids, pick.body)
  guard solid.picked_wall(pick, inner=true) is Some((wall, face)) else {
    return None
  }
  let thread = match solid.names.get(face) {
    Some(name) =>
      match tapped_with(model, name) {
        Some(text) => Some(@threads.read(text)) catch { _ => None }
        None => None
      }
    None => None
  }
  Some((2.0 * wall.radius, thread))
}

///|
/// The size the first picked hole was made for.
fn first_size(
  model : @build.Model,
  family : String,
  asked : Map[String, Json],
  solids : Array[Solid],
) -> String raise @timeline.Refused {
  let (hole, thread) = if picks_in(asked) is [pick, ..] {
    match picked_hole(model, solids, pick) {
      Some(hole) => hole
      None => refuse("pick 1 must be on a hole's wall or rim: give `size`")
    }
  } else if points_at(asked) is [p, ..] {
    match hole_at(solids, p) {
      Some((wall, _)) => (2.0 * wall.radius, None)
      None => refuse("the point at `at` is on no hole: give `size`")
    }
  } else {
    refuse("`size` is required: give one, or pick a hole with `at` or `picks`")
  }
  match size_in_hole(family, hole, thread) {
    Some(size) => size
    None =>
      refuse(
        "no \{family} size fits a \{two_places(hole)} mm hole: give `size`",
      )
  }
}

///|
fn two_places(v : Double) -> String {
  let n = (v * 100.0).round().to_int64()
  let cents = (n % 100).to_string()
  "\{n / 100}.\{if cents.length() < 2 { "0" + cents } else { cents }}"
}

///|
/// The size of `family` that the hole of the first of `picks` was made for: what `insert` makes
/// there when it is given no size.
pub fn hole_size(
  model : @build.Model,
  asked : Map[String, Json],
) -> HoleSize raise @timeline.Refused {
  guard given(asked, "family") is Some(String(family)) else {
    refuse("`family` is required (parts.library)")
  }
  guard picks_in(asked) is [pick, ..] else {
    refuse("`picks` takes 1 to \{MAX_HOLES} bore wall or rim picks")
  }
  let family = canonical_family(family)
  guard picked_hole(model, solids(model), pick) is Some((hole, thread)) else {
    refuse("the pick must be on a hole's wall or rim")
  }
  {
    diameter: hole,
    size: size_in_hole(family, hole, thread),
    thread: thread.map(t => t.designation),
  }
}

///|
/// What a hole was made for.
pub struct HoleSize {
  diameter : Double
  /// The size of the family that was asked for, where one fits.
  size : String?
  /// The thread its own step taps it with.
  thread : String?
}

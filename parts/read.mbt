// Reading a family, a size and a length as they are written. Ported from
// crates/engine/src/cmd/parts.rs.

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused(why)
}

///|
const INCH = 25.4

///|
/// The number `text` is, written plainly.
fn number(text : StringView) -> Double? {
  guard !text.is_empty() &&
    text.iter().all(c => c is ('0'..<='9' | '.' | 'e' | 'E' | '+' | '-')) else {
    return None
  }
  Some(@string.parse_double(text)) catch {
    _ => None
  }
}

///|
/// The number in a size such as `4`, `d4` or `Ø4`.
fn diameter(size : String) -> Double? {
  let mut rest = size.trim()
  while rest is ['d' | 'D' | 'Ø', .. tail] {
    rest = tail
  }
  number(rest.trim())
}

///|
/// The row of `table` for the size `key` gives, in any case.
fn[T] row(table : ReadOnlyArray[T], size : String, key : (T) -> String) -> T? {
  let wanted = size.trim().to_owned().to_lower()
  table.iter().find_first(r => key(r).to_lower() == wanted)
}

///|
/// The row of `table` whose diameter `key` gives.
fn[T] of_diameter(
  table : ReadOnlyArray[T],
  size : String,
  key : (T) -> Double,
) -> T? {
  guard diameter(size) is Some(d) else { return None }
  table.iter().find_first(r => (key(r) - d).abs() < 1.0e-9)
}

///|
/// The ISO metric coarse thread that `size` names, in any case.
fn metric(size : String) -> @threads.Thread? {
  let wanted = size.trim().to_owned().to_lower()
  @threads.Coarse
  .sizes()
  .unwrap_or([])
  .iter()
  .find_first(t => t.designation.to_lower() == wanted)
}

///|
/// The UNC or UNF thread that `size` names, and its nominal size (`1/2`).
fn unified(size : String) -> (String, @threads.Thread)? {
  let thread = @threads.read(size) catch { _ => return None }
  guard thread.series is (Unc | Unf) &&
    thread.class is None &&
    !thread.left_hand else {
    return None
  }
  Some((nominal(thread), thread))
}

///|
/// The size of an inch thread without its pitch: `1/2` of `1/2-13 UNC`.
fn nominal(thread : @threads.Thread) -> String {
  match thread.designation.rev_find("-") {
    Some(i) => thread.designation[:i].to_owned()
    None => thread.designation
  }
}

///|
/// The UNC threads and then the UNF threads of a nominal size.
fn unified_of(size : String) -> Array[@threads.Thread] {
  let out = []
  for series in ([Unc, Unf] : Array[@threads.Series]) {
    for thread in series.sizes().unwrap_or([]) {
      if nominal(thread) == size {
        out.push(thread)
      }
    }
  }
  out
}

///|
/// The id of the family that `name` is, or is another name of.
fn canonical_family(name : String) -> String {
  let wanted = name.trim().to_owned().to_lower()
  match family_aliases.iter().find_first(a => a.0 == wanted) {
    Some(found) => found.1
    None => name
  }
}

///|
/// A size as its standard writes it: `M6` for `m6`, `1/4-20 UNC` for `1/4-20 unc`.
fn canonical_size(family : String, size : String) -> String {
  let listed = match family {
    "hex_cap_screw_inch" | "hex_nut_inch" =>
      unified(size).map(t => t.1.designation)
    "wood_screw" => of_diameter(wood_screws, size, r => r.1).map(r => r.0)
    "parallel_pin_unhardened" =>
      of_diameter(soft_pins, size, r => r.0).map(r => r.0.to_string())
    "bearing" => row(bearings, size, r => r.0).map(r => r.0)
    _ => metric(size).map(t => t.designation)
  }
  listed.unwrap_or(size.trim().to_owned())
}

///|
fn is_inch(family : String) -> Bool {
  family
  is ("hex_cap_screw_inch" | "hex_nut_inch" | "washer_sae" | "washer_uss")
}

///|
/// Whether the parts of a family have a metric thread.
fn threaded(family : String) -> Bool {
  family
  is ("socket_head_cap_screw"
  | "button_head_cap_screw"
  | "countersunk_socket_screw"
  | "pan_head_screw"
  | "hex_bolt"
  | "hex_nut"
  | "hex_nut_thin"
  | "set_screw"
  | "set_screw_cone"
  | "set_screw_dog"
  | "shoulder_screw"
  | "tee_nut")
}

///|
/// Whether a size is sold under the name of a standard that does not have it.
fn off_standard(family : String, size : String) -> Bool {
  family == "button_head_cap_screw" && size.trim().to_lower() is ("m2" | "m2.5")
}

///|
/// The size a family is first shown with, where it is not its smallest.
fn default_size(family : String) -> String? {
  if family
    is ("button_head_cap_screw" | "countersunk_socket_screw" | "set_screw") {
    Some("M3")
  } else {
    None
  }
}

///|
/// What the parts of a family are made in, the usual one first; none for a bearing.
fn materials(family : String) -> ReadOnlyArray[String] {
  match family {
    "dowel_pin" | "dowel_pin_gost" | "parallel_pin_unhardened" => pin_materials
    "bearing" => []
    _ => materials_made
  }
}

///|
/// The families whose parts have a hardness class.
fn has_hardness(family : String) -> Bool {
  family is ("washer" | "washer_narrow")
}

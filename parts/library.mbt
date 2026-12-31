// The list of standard parts and the names they get. Ported from crates/engine/src/cmd/parts.rs.

///|
/// The standard lengths of a family, for those that have some.
fn family_lengths(family : String) -> Array[Double]? {
  let lengths : ReadOnlyArray[Double] = match family {
    "socket_head_cap_screw"
    | "button_head_cap_screw"
    | "countersunk_socket_screw"
    | "pan_head_screw"
    | "hex_bolt"
    | "set_screw"
    | "set_screw_cone"
    | "set_screw_dog"
    | "dowel_pin" => screw_lengths
    "shoulder_screw" => shoulder_lengths
    "hex_bolt_gost" => gost_bolt_lengths
    "socket_head_cap_screw_gost" => gost_screw_lengths
    "set_screw_gost" => gost_set_screw_lengths
    "dowel_pin_gost" => gost_pin_lengths
    "parallel_pin_unhardened" => soft_pin_lengths
    "hex_cap_screw_inch" =>
      return Some(inch_screw_lengths.iter().map(l => l * INCH).to_array())
    "wood_screw" => wood_screw_lengths
    _ => return None
  }
  Some(lengths.iter().to_array())
}

///|
/// A row of the list: a size and its measures.
fn listed(size : String, sizes : Array[(String, Double)]) -> Map[String, Json] {
  let out = Map([("size", Json::string(size))])
  for size in sizes {
    out[size.0] = Json::number(size.1)
  }
  out
}

///|
/// The same with the metric thread of the size.
fn with_thread(
  size : String,
  sizes : Array[(String, Double)],
) -> Map[String, Json] {
  match metric(size) {
    Some(t) => listed(size, [("d", t.major), ("pitch", t.pitch), ..sizes])
    None => listed(size, sizes)
  }
}

///|
/// The sizes of a family, in the order of its standard, each with its measures in millimetres.
fn family_sizes(family : String) -> Array[Map[String, Json]] {
  // Sizes of heads with a hex socket, of nuts, and of washers.
  let heads = (table : ReadOnlyArray[(String, Double, Double, Double, Double)]) => {
    table
    .iter()
    .map(r => {
      with_thread(r.0, [
        ("head_diameter", r.1),
        ("head_height", r.2),
        ("socket", r.3),
        ("socket_depth", r.4),
      ])
    })
    .to_array()
  }
  let nuts = (table : ReadOnlyArray[(String, Double, Double)]) => {
    table
    .iter()
    .map(r => with_thread(r.0, [("across_flats", r.1), ("height", r.2)]))
    .to_array()
  }
  let set_screws = (table : ReadOnlyArray[(String, Double, Double)]) => {
    table
    .iter()
    .map(r => with_thread(r.0, [("socket", r.1), ("socket_depth", r.2)]))
    .to_array()
  }
  let rings = (
    table : ReadOnlyArray[(String, Double, Double, Double)],
    unit : Double,
  ) => {
    table
    .iter()
    .map(r => {
      listed(r.0, [
        ("inner", r.1 * unit),
        ("outer", r.2 * unit),
        ("thickness", r.3 * unit),
      ])
    })
    .to_array()
  }
  let pins = (table : ReadOnlyArray[(Double, Double)]) => {
    table
    .iter()
    .map(r => listed(r.0.to_string(), [("d", r.0), ("max_round_length", r.1)]))
    .to_array()
  }
  let inch = (table : ReadOnlyArray[(String, Double, Double)], height : String) => {
    let out = []
    for r in table {
      for t in unified_of(r.0) {
        out.push(
          listed(t.designation, [
            ("d", t.major),
            ("pitch", t.pitch),
            ("across_flats", r.1 * INCH),
            (height, r.2 * INCH),
          ]),
        )
      }
    }
    out
  }
  match family {
    "socket_head_cap_screw" => heads(socket_heads)
    "button_head_cap_screw" => {
      let rows = heads(button_heads)
      for r in rows {
        if r.get("size") is Some(String(size)) && off_standard(family, size) {
          r["in_standard"] = false
        }
      }
      rows
    }
    "countersunk_socket_screw" => heads(countersunk_heads)
    "socket_head_cap_screw_gost" => heads(gost_socket_heads)
    "pan_head_screw" =>
      pan_heads
      .iter()
      .map(r => {
        with_thread(r.0, [
          ("head_diameter", r.1),
          ("head_height", r.2),
          ("crown_radius", r.3),
          ("recess", r.4),
          ("recess_depth", r.5),
        ])
      })
      .to_array()
    "hex_bolt" =>
      hex_heads
      .iter()
      .map(r => with_thread(r.0, [("across_flats", r.1), ("head_height", r.2)]))
      .to_array()
    "hex_bolt_gost" => {
      let out = []
      for r in gost_hexes {
        if r.2 is Some(k) {
          out.push(
            with_thread(r.0, [("across_flats", r.1), ("head_height", k)]),
          )
        }
      }
      out
    }
    "hex_nut" => nuts(hex_nuts)
    "hex_nut_thin" => nuts(thin_nuts)
    "hex_nut_gost" =>
      gost_hexes
      .iter()
      .map(r => with_thread(r.0, [("across_flats", r.1), ("height", r.3)]))
      .to_array()
    "hex_nut_thin_gost" => nuts(gost_thin_nuts)
    "washer" => rings(washers, 1.0)
    "washer_narrow" => rings(narrow_washers, 1.0)
    "washer_gost" => rings(gost_washers, 1.0)
    "washer_large_gost" => rings(gost_large_washers, 1.0)
    "washer_sae" => rings(sae_washers, INCH)
    "washer_uss" => rings(uss_washers, INCH)
    "set_screw" => set_screws(flat_set_screws)
    "set_screw_gost" => set_screws(gost_set_screws)
    "set_screw_cone" =>
      cone_set_screws
      .iter()
      .map(r => {
        with_thread(r.0, [
          ("socket", r.1),
          ("socket_depth", r.2),
          ("point_flat_diameter", r.3),
        ])
      })
      .to_array()
    "set_screw_dog" =>
      dog_set_screws
      .iter()
      .map(r => {
        with_thread(r.0, [
          ("socket", r.1),
          ("socket_depth", r.2),
          ("dog_diameter", r.3),
          ("dog_length", r.4),
        ])
      })
      .to_array()
    "dowel_pin" => pins(dowels)
    "parallel_pin_unhardened" => pins(soft_pins)
    "dowel_pin_gost" => pins(gost_pins)
    "bearing" =>
      bearings
      .iter()
      .map(r => {
        listed(r.0, [
          ("bore", r.1),
          ("outer", r.2),
          ("width", r.3),
          ("od_chamfer", r.4),
          ("id_chamfer", r.5),
          ("boundary", r.6),
        ])
      })
      .to_array()
    "spring_washer" =>
      spring_washers
      .iter()
      .map(r => {
        listed(r.0, [
          ("inner", r.1),
          ("outer", r.2),
          ("width", r.3),
          ("thickness", r.4),
          ("free_height", r.5),
        ])
      })
      .to_array()
    "shoulder_screw" =>
      shoulder_screws
      .iter()
      .map(r => {
        listed(r.shoulder.to_string(), [
          ("shoulder", r.shoulder),
          ("thread", r.thread),
          ("thread_length", r.thread_length),
          ("head_diameter", r.head_diameter),
          ("head_height", r.head_height),
          ("socket", r.socket),
          ("socket_depth", r.socket_depth),
        ])
      })
      .to_array()
    "hex_cap_screw_inch" => inch(inch_hex_heads, "head_height")
    "hex_nut_inch" => inch(inch_hex_nuts, "height")
    "wood_screw" =>
      wood_screws
      .iter()
      .map(r => {
        listed(r.0, [("d", r.1), ("head_diameter", r.2), ("head_height", r.3)])
      })
      .to_array()
    "tee_nut" =>
      tee_nuts
      .iter()
      .map(r => {
        let row = with_thread(r.0, [
          ("barrel_diameter", r.1),
          ("flange_diameter", r.2),
          ("flange_thickness", r.3),
        ])
        row["lengths"] = Json::array(r.4.map(h => Json::number(h)))
        row
      })
      .to_array()
    _ => []
  }
}

///|
/// A family as `parts.library` lists it.
fn family_json(row : (String, String, String)) -> Map[String, Json] {
  let (id, name, standard) = row
  let sizes = family_sizes(id)
  let out : Map[String, Json] = Map([
    ("family", Json::string(id)),
    ("name", Json::string(name)),
    ("standard", Json::string(standard)),
    ("system", if is_inch(id) { "inch" } else { "metric" }),
  ])
  let lengths = family_lengths(id)
  for size in sizes {
    guard size.get("size") is Some(String(name)) else { continue }
    if lengths is Some(_) &&
      (shape(id, name, None) catch { _ => continue }).length() is Some(len) {
      size["default_length"] = Json::number(len)
    }
    if default_size(id) == Some(name) {
      size["default_size"] = true
    }
  }
  out["sizes"] = Json::array(sizes.map(s => Json::object(s)))
  if lengths is Some(lengths) {
    out["lengths"] = Json::array(lengths.map(l => Json::number(l)))
  }
  if threaded(id) {
    out["threads"] = ["cosmetic", "modeled"]
  }
  let made = materials(id)
  if !made.is_empty() {
    out["materials"] = Json::array(
      made.iter().map(m => Json::string(m)).to_array(),
    )
  }
  out
}

///|
/// The standard parts there are, as `parts.library` gives them: every family with its sizes, its
/// lengths, its threads and its materials. All measures are in millimetres.
pub fn library() -> Json {
  let families = family_rows
    .iter()
    .map(r => Json::object(family_json(r)))
    .to_array()
  { "families": Json::array(families) }
}

///|
/// One family of them, by its id or another name of it (`din_127`).
pub fn family(name : String) -> Json raise @timeline.Refused {
  let id = canonical_family(name)
  match family_rows.iter().find_first(r => r.0 == id) {
    Some(row) => Json::object(family_json(row))
    None => refuse("unknown part family `\{name}`")
  }
}

///|
/// A length in inches, to the nearest 1/64 (`1-1/2`); none for one that is off it.
fn inch_fraction(mm : Double) -> String? {
  let n = mm / INCH * 64.0
  let r = n.round()
  if !(r > 0.0 && r <= 1.0e6) || (n - r).abs() > 1.0e-6 {
    return None
  }
  let r = r.to_int()
  let whole = r / 64
  let mut a = r % 64
  let mut b = 64
  while a > 0 && a % 2 == 0 {
    a /= 2
    b /= 2
  }
  Some(
    match (whole, a) {
      (w, 0) => w.to_string()
      (0, a) => "\{a}/\{b}"
      (w, a) => "\{w}-\{a}/\{b}"
    },
  )
}

///|
/// The length of an inch part as it is shown, `1-1/2 in`; none for a metric part.
pub fn length_label(family : String, mm : Double) -> String? {
  if is_inch(family) {
    inch_fraction(mm).map(f => "\{f} in")
  } else {
    None
  }
}

///|
/// A size with its length, `M6x20` or `1/2-13 UNC x 2`; the size alone for a part without one.
fn full_size(family : String, size : String, shape : Shape) -> String {
  match shape.length() {
    Some(len) => with_length(family, size, len)
    None => size
  }
}

///|
fn with_length(family : String, size : String, len : Double) -> String {
  if is_inch(family) && inch_fraction(len) is Some(l) {
    "\{size} x \{l}"
  } else {
    "\{size}x\{len}"
  }
}

///|
/// The short word a part is named with.
fn label(family : String) -> String {
  match family {
    "socket_head_cap_screw" | "socket_head_cap_screw_gost" => "SHCS"
    "button_head_cap_screw" => "BHCS"
    "countersunk_socket_screw" => "CSK"
    "pan_head_screw" => "Pan Head"
    "hex_bolt" | "hex_bolt_gost" => "Hex Bolt"
    "hex_nut" | "hex_nut_gost" | "hex_nut_inch" => "Hex Nut"
    "hex_nut_thin" | "hex_nut_thin_gost" => "Thin Hex Nut"
    "washer" | "washer_gost" => "Washer"
    "washer_narrow" => "Narrow Washer"
    "washer_large_gost" => "Large Washer"
    "washer_sae" => "SAE Washer"
    "washer_uss" => "USS Washer"
    "spring_washer" => "Spring Washer"
    "shoulder_screw" => "Shoulder Screw"
    "set_screw" | "set_screw_gost" | "set_screw_cone" | "set_screw_dog" =>
      "Set Screw"
    "dowel_pin" | "dowel_pin_gost" | "parallel_pin_unhardened" => "Dowel Pin"
    "hex_cap_screw_inch" => "Hex Cap Screw"
    "wood_screw" => "Wood Screw"
    "tee_nut" => "Tee Nut"
    _ => "Bearing"
  }
}

///|
/// The name a part's component gets.
fn part_name(family : String, size : String, shape : Shape) -> String {
  "\{label(family)} \{full_size(family, size, shape)}"
}

///|
/// The standard a part number names. A hex bolt is ISO 4017, threaded to the head, but for one
/// whose cut thread leaves a plain shank.
fn standard(family : String, plain_shank : Bool) -> String {
  match family {
    "socket_head_cap_screw" => "ISO 4762"
    "button_head_cap_screw" => "ISO 7380-1"
    "countersunk_socket_screw" => "ISO 10642"
    "pan_head_screw" => "ISO 7045"
    "hex_bolt" => if plain_shank { "ISO 4014" } else { "ISO 4017" }
    "hex_nut" => "ISO 4032"
    "hex_nut_thin" => "ISO 4035"
    "washer" => "ISO 7089"
    "washer_narrow" => "ISO 7092"
    "spring_washer" => "DIN 127"
    "set_screw" => "ISO 4026"
    "set_screw_cone" => "ISO 4027"
    "set_screw_dog" => "ISO 4028"
    "shoulder_screw" => "ISO 7379 (similar to)"
    "dowel_pin" => "ISO 8734"
    "parallel_pin_unhardened" => "ISO 2338"
    "wood_screw" => "DIN 7997"
    "tee_nut" => "DIN 1624"
    "hex_bolt_gost" => "GOST 7798-70"
    "socket_head_cap_screw_gost" => "GOST 11738-84"
    "set_screw_gost" => "GOST 11074-93"
    "hex_nut_gost" => "GOST 5915-70"
    "hex_nut_thin_gost" => "GOST 5916-70"
    "washer_gost" => "GOST 11371-78"
    "washer_large_gost" => "GOST 6958-78"
    "dowel_pin_gost" => "GOST 3128-70"
    "hex_cap_screw_inch" => "ASME B18.2.1"
    "hex_nut_inch" => "ASME B18.2.2"
    "washer_sae" | "washer_uss" => "ANSI B18.22.1"
    _ => ""
  }
}

///|
/// The part number and the description of a part: `ISO 4762 M6x20` and
/// `Socket head cap screw M6x20`.
fn identity(
  family : String,
  size : String,
  shape : Shape,
  modeled : Bool,
) -> (String, String) {
  let full = full_size(family, size, shape)
  let plain_shank = modeled &&
    shape is Screw(d~, pitch=Some(p), len~, ..) &&
    thread_length(family, d, p, len) is Some(_)
  let standard = standard(family, plain_shank)
  let series = match family {
    "washer_sae" => " N"
    "washer_uss" => " W"
    _ => ""
  }
  let name = match family_rows.iter().find_first(r => r.0 == family) {
    Some(row) => row.1
    None => "Part"
  }
  let number = if standard == "" || off_standard(family, size) {
    full
  } else {
    "\{standard} \{full}\{series}"
  }
  (number, "\{name} \{full}")
}

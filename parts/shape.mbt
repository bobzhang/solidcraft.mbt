// The form of a standard part: what its table and its length make of it. Ported from
// crates/engine/src/cmd/parts.rs.

///|
/// A part in its own frame: a screw's head stands on z = 0 and its shank goes down.
priv enum Shape {
  /// A head, a shank and a hex socket (width, depth) in the head. `tip` is the chamfer at the end.
  Screw(
    d~ : Double,
    pitch~ : Double?,
    len~ : Double,
    head~ : Head,
    socket~ : (Double, Double)?,
    tip~ : Double,
  )
  /// A hex prism with a hole, chamfered `chamfer` in from its corners.
  Nut(
    d~ : Double,
    pitch~ : Double?,
    s~ : Double,
    m~ : Double,
    chamfer~ : Double,
  )
  Ring(d_in~ : Double, d_out~ : Double, h~ : Double)
  /// Almost one turn of a spring with a section `width` by `thickness`.
  SpringWasher(
    inner~ : Double,
    outer~ : Double,
    width~ : Double,
    thickness~ : Double,
    free_height~ : Double,
  )
  Shoulder(row~ : ShoulderRow, len~ : Double)
  Bearing(
    bore~ : Double,
    outer~ : Double,
    width~ : Double,
    outer_chamfer~ : Double,
    inner_chamfer~ : Double,
    land~ : Double,
  )
  /// A cylinder down from z = 0: a set screw, with a socket, or a pin.
  Rod(
    d~ : Double,
    pitch~ : Double?,
    len~ : Double,
    socket~ : (Double, Double)?,
    foot~ : Foot,
  )
  /// A flange `c` thick on z = 0, a barrel down from it and a thread through both, `h` over all.
  TeeNut(
    d~ : Double,
    pitch~ : Double,
    barrel~ : Double,
    flange~ : Double,
    c~ : Double,
    h~ : Double,
  )
}

///|
/// The end of a rod.
priv enum Foot {
  Flat(chamfer~ : Double)
  /// Rounded, `crown` high.
  Crowned(crown~ : Double)
  Cone(flat~ : Double, chamfer~ : Double)
  Dog(diameter~ : Double, length~ : Double, chamfer~ : Double)
}

///|
/// The head of a screw, `dk` wide and `k` high.
priv enum Head {
  /// With its upper edge rounded.
  Round(dk~ : Double, k~ : Double, round~ : Double)
  /// A button head, with a flat of radius `flat` about the socket.
  Dome(dk~ : Double, k~ : Double, flat~ : Double)
  /// With a crown of radius `rf` and a cross recess (width, depth).
  Pan(dk~ : Double, k~ : Double, rf~ : Double, cross~ : (Double, Double))
  /// A cone below z = 0, under a rim `rim` high.
  Countersunk(dk~ : Double, k~ : Double, rim~ : Double)
  Hex(s~ : Double, k~ : Double)
}

///|
/// The first of `lengths` that is at least `least`, or the longest.
fn first_length(lengths : ReadOnlyArray[Double], least : Double) -> Double {
  for l in lengths {
    if l >= least {
      return l
    }
  }
  lengths[lengths.length() - 1]
}

///|
/// The length a metric screw has when none is given.
fn default_length(d : Double) -> Double {
  screw_lengths.iter().find_first(l => l >= 2.5 * d).unwrap_or(100.0)
}

///|
/// The same for an inch screw. A 1/2 screw's 2.5 d is just 1 1/4 inch, so rounding is allowed for.
fn default_inch_length(d : Double) -> Double {
  for l in inch_screw_lengths {
    if l * INCH >= 2.5 * d - 1.0e-9 {
      return l * INCH
    }
  }
  8.0 * INCH
}

///|
fn set_screw_length(d : Double) -> Double {
  let least = if d > 4.0 { d } else { 4.0 }
  screw_lengths.iter().find_first(l => l >= least).unwrap_or(d)
}

///|
/// The chamfer at the end of a thread.
fn thread_chamfer(pitch : Double) -> Double {
  (0.6134 * pitch * 100.0).round() / 100.0
}

///|
/// How far the chamfers of a hex nut reach in from its corners.
fn nut_chamfer(s : Double) -> Double {
  0.12 * s
}

///|
/// The round at the upper edge of a socket head.
fn head_round(d : Double) -> Double {
  0.1 * d
}

///|
/// The flat top of a button head, as a share of its socket.
const BUTTON_FLAT = 0.7

///|
fn[T] found(
  r : T?,
  size : String,
  standard : String,
) -> T raise @timeline.Refused {
  guard r is Some(r) else {
    refuse("no \{standard} size `\{size}` (parts.library lists them)")
  }
  r
}

///|
/// The form of a part of a family in one size and, for a screw or a pin, one length. Refused
/// where the tables have no such part.
fn shape(
  family : String,
  size : String,
  length : Double?,
) -> Shape raise @timeline.Refused {
  let none = (what : String) => {
    @timeline.Refused("no \{what} size `\{size}` (parts.library lists them)")
  }
  // The thread of a metric part, and the row of its table.
  let thread = () => {
    guard metric(size) is Some(t) else { raise none("metric") }
    (t.major, t.pitch)
  }
  let longer = (len : Double, k : Double, what : String) => {
    if !(len > k) {
      refuse(
        "a \{size} \{what} screw's length counts its head, so it must be over \{k} mm (it is \{len} mm)",
      )
    }
  }
  match family {
    "socket_head_cap_screw" => {
      let (d, pitch) = thread()
      let (_, dk, k, s, t) = found(
        row(socket_heads, size, r => r.0),
        size,
        "ISO 4762",
      )
      Screw(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => default_length(d)),
        head=Round(dk~, k~, round=head_round(d)),
        socket=Some((s, t)),
        tip=thread_chamfer(pitch),
      )
    }
    "button_head_cap_screw" => {
      let (d, pitch) = thread()
      let (_, dk, k, s, t) = found(
        row(button_heads, size, r => r.0),
        size,
        "ISO 7380-1",
      )
      Screw(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => default_length(d)),
        head=Dome(dk~, k~, flat=BUTTON_FLAT * s),
        socket=Some((s, t)),
        tip=thread_chamfer(pitch),
      )
    }
    "countersunk_socket_screw" => {
      let (d, pitch) = thread()
      let (_, dk, k, s, t) = found(
        row(countersunk_heads, size, r => r.0),
        size,
        "ISO 10642",
      )
      let len = length.unwrap_or_else(() => default_length(d))
      longer(len, k, "countersunk")
      Screw(
        d~,
        pitch=Some(pitch),
        len~,
        head=Countersunk(dk~, k~, rim=0.0),
        socket=Some((s, t)),
        tip=thread_chamfer(pitch),
      )
    }
    "wood_screw" => {
      let (_, d, dk, k) = found(
        of_diameter(wood_screws, size, r => r.1),
        size,
        "DIN 7997",
      )
      let len = length.unwrap_or_else(() => {
        first_length(wood_screw_lengths, 2.5 * d)
      })
      longer(len, k, "wood")
      Screw(
        d~,
        pitch=None,
        len~,
        head=Countersunk(dk~, k~, rim=k - (dk - d) / 2.0),
        socket=None,
        tip=0.0,
      )
    }
    "tee_nut" => {
      let (_, barrel, flange, c, heights) = found(
        row(tee_nuts, size, r => r.0),
        size,
        "DIN 1624",
      )
      let (d, pitch) = thread()
      let h = match length {
        None => heights[0]
        Some(l) =>
          match heights.iter().find_first(h => (h - l).abs() < 1.0e-6) {
            Some(h) => h
            None => {
              let listed = heights.map(h => h.to_string()).join(" or ")
              refuse(
                "a \{size} tee nut is \{listed} mm high overall, not \{l} mm",
              )
            }
          }
      }
      TeeNut(d~, pitch~, barrel~, flange~, c~, h~)
    }
    "pan_head_screw" => {
      let (d, pitch) = thread()
      let (_, dk, k, rf, across, depth) = found(
        row(pan_heads, size, r => r.0),
        size,
        "ISO 7045",
      )
      Screw(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => default_length(d)),
        head=Pan(dk~, k~, rf~, cross=(across, depth)),
        socket=None,
        tip=thread_chamfer(pitch),
      )
    }
    "hex_bolt" => {
      let (d, pitch) = thread()
      let (_, s, k) = found(row(hex_heads, size, r => r.0), size, "ISO 4014")
      Screw(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => default_length(d)),
        head=Hex(s~, k~),
        socket=None,
        tip=thread_chamfer(pitch),
      )
    }
    "hex_nut" => {
      let (d, pitch) = thread()
      let (_, s, m) = found(row(hex_nuts, size, r => r.0), size, "ISO 4032")
      Nut(d~, pitch=Some(pitch), s~, m~, chamfer=nut_chamfer(s))
    }
    "hex_nut_thin" => {
      let (d, pitch) = thread()
      let (_, s, m) = found(row(thin_nuts, size, r => r.0), size, "ISO 4035")
      Nut(d~, pitch=Some(pitch), s~, m~, chamfer=nut_chamfer(s))
    }
    "hex_bolt_gost" => {
      guard row(gost_hexes, size, r => r.0) is Some((_, s, Some(k), _)) else {
        raise none("GOST 7798-70")
      }
      let (d, pitch) = thread()
      Screw(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => first_length(gost_bolt_lengths, 2.5 * d)),
        head=Hex(s~, k~),
        socket=None,
        tip=thread_chamfer(pitch),
      )
    }
    "socket_head_cap_screw_gost" => {
      let (_, dk, k, s, t) = found(
        row(gost_socket_heads, size, r => r.0),
        size,
        "GOST 11738-84",
      )
      let (d, pitch) = thread()
      Screw(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => {
          first_length(gost_screw_lengths, 2.5 * d)
        }),
        head=Round(dk~, k~, round=head_round(d)),
        socket=Some((s, t)),
        tip=thread_chamfer(pitch),
      )
    }
    "set_screw" => {
      let (d, pitch) = thread()
      let (_, s, t) = found(
        row(flat_set_screws, size, r => r.0),
        size,
        "ISO 4026",
      )
      Rod(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => set_screw_length(d)),
        socket=Some((s, t)),
        foot=Flat(chamfer=thread_chamfer(pitch)),
      )
    }
    "set_screw_cone" => {
      let (d, pitch) = thread()
      let (_, s, t, flat) = found(
        row(cone_set_screws, size, r => r.0),
        size,
        "ISO 4027",
      )
      Rod(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => set_screw_length(d)),
        socket=Some((s, t)),
        foot=Cone(flat~, chamfer=thread_chamfer(pitch)),
      )
    }
    "set_screw_dog" => {
      let (d, pitch) = thread()
      let (_, s, t, diameter, dog) = found(
        row(dog_set_screws, size, r => r.0),
        size,
        "ISO 4028",
      )
      Rod(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => set_screw_length(d)),
        socket=Some((s, t)),
        foot=Dog(diameter~, length=dog, chamfer=thread_chamfer(pitch)),
      )
    }
    "set_screw_gost" => {
      let (_, s, t) = found(
        row(gost_set_screws, size, r => r.0),
        size,
        "GOST 11074-93",
      )
      let (d, pitch) = thread()
      Rod(
        d~,
        pitch=Some(pitch),
        len=length.unwrap_or_else(() => first_length(gost_set_screw_lengths, d)),
        socket=Some((s, t)),
        foot=Flat(chamfer=thread_chamfer(pitch)),
      )
    }
    "spring_washer" => {
      let (_, inner, outer, width, thickness, free_height) = found(
        row(spring_washers, size, r => r.0),
        size,
        "DIN 127",
      )
      SpringWasher(inner~, outer~, width~, thickness~, free_height~)
    }
    "shoulder_screw" => {
      guard diameter(size) is Some(_) else { raise none("shoulder screw") }
      let r = found(
        of_diameter(shoulder_screws, size, r => r.shoulder),
        size,
        "ISO 7379",
      )
      Shoulder(
        row=r,
        len=length.unwrap_or_else(() => {
          first_length(shoulder_lengths, 2.5 * r.shoulder)
        }),
      )
    }
    "hex_nut_gost" => {
      let (_, s, _, m) = found(
        row(gost_hexes, size, r => r.0),
        size,
        "GOST 5915-70",
      )
      let (d, pitch) = thread()
      Nut(d~, pitch=Some(pitch), s~, m~, chamfer=nut_chamfer(s))
    }
    "hex_nut_thin_gost" => {
      let (_, s, m) = found(
        row(gost_thin_nuts, size, r => r.0),
        size,
        "GOST 5916-70",
      )
      let (d, pitch) = thread()
      Nut(d~, pitch=Some(pitch), s~, m~, chamfer=nut_chamfer(s))
    }
    "washer" => {
      let (_, d_in, d_out, h) = found(
        row(washers, size, r => r.0),
        size,
        "ISO 7089",
      )
      Ring(d_in~, d_out~, h~)
    }
    "washer_narrow" => {
      let (_, d_in, d_out, h) = found(
        row(narrow_washers, size, r => r.0),
        size,
        "ISO 7092",
      )
      Ring(d_in~, d_out~, h~)
    }
    "washer_gost" => {
      let (_, d_in, d_out, h) = found(
        row(gost_washers, size, r => r.0),
        size,
        "GOST 11371-78",
      )
      Ring(d_in~, d_out~, h~)
    }
    "washer_large_gost" => {
      let (_, d_in, d_out, h) = found(
        row(gost_large_washers, size, r => r.0),
        size,
        "GOST 6958-78",
      )
      Ring(d_in~, d_out~, h~)
    }
    "washer_sae" | "washer_uss" => {
      let table = if family == "washer_sae" { sae_washers } else { uss_washers }
      let (_, d_in, d_out, h) = found(
        row(table, size, r => r.0),
        size,
        "ANSI B18.22.1",
      )
      Ring(d_in=d_in * INCH, d_out=d_out * INCH, h=h * INCH)
    }
    "dowel_pin" => {
      guard diameter(size) is Some(_) else { raise none("dowel pin") }
      let (d, crown) = found(
        of_diameter(dowels, size, r => r.0),
        size,
        "ISO 8734",
      )
      Rod(
        d~,
        pitch=None,
        len=length.unwrap_or_else(() => default_length(d * 1.6)),
        socket=None,
        foot=Crowned(crown~),
      )
    }
    "parallel_pin_unhardened" => {
      guard diameter(size) is Some(_) else { raise none("parallel pin") }
      let (d, crown) = found(
        of_diameter(soft_pins, size, r => r.0),
        size,
        "ISO 2338",
      )
      Rod(
        d~,
        pitch=None,
        len=length.unwrap_or_else(() => first_length(soft_pin_lengths, 4.0 * d)),
        socket=None,
        foot=Crowned(crown~),
      )
    }
    "dowel_pin_gost" => {
      guard diameter(size) is Some(_) else { raise none("dowel pin") }
      let (d, crown) = found(
        of_diameter(gost_pins, size, r => r.0),
        size,
        "GOST 3128-70",
      )
      Rod(
        d~,
        pitch=None,
        len=length.unwrap_or_else(() => first_length(gost_pin_lengths, 4.0 * d)),
        socket=None,
        foot=Crowned(crown~),
      )
    }
    "hex_cap_screw_inch" => {
      guard unified(size) is Some((nominal, t)) else { raise none("UNC/UNF") }
      let (_, s, k) = found(
        row(inch_hex_heads, nominal, r => r.0),
        size,
        "ASME B18.2.1",
      )
      Screw(
        d=t.major,
        pitch=None,
        len=length.unwrap_or_else(() => default_inch_length(t.major)),
        head=Hex(s=s * INCH, k=k * INCH),
        socket=None,
        tip=thread_chamfer(t.pitch),
      )
    }
    "hex_nut_inch" => {
      guard unified(size) is Some((nominal, t)) else { raise none("UNC/UNF") }
      let (_, s, m) = found(
        row(inch_hex_nuts, nominal, r => r.0),
        size,
        "ASME B18.2.2",
      )
      Nut(
        d=t.major,
        pitch=None,
        s=s * INCH,
        m=m * INCH,
        chamfer=nut_chamfer(s * INCH),
      )
    }
    "bearing" => {
      let (_, bore, outer, width, outer_chamfer, inner_chamfer, land) = found(
        row(bearings, size, r => r.0),
        size,
        "bearing",
      )
      Bearing(bore~, outer~, width~, outer_chamfer~, inner_chamfer~, land~)
    }
    _ => refuse("unknown part family `\{family}` (parts.library lists them)")
  }
}

///|
/// The length a part is asked for by, where its family has one.
fn Shape::length(self : Shape) -> Double? {
  match self {
    Screw(len~, ..) | Rod(len~, ..) | Shoulder(len~, ..) => Some(len)
    TeeNut(h~, ..) => Some(h)
    _ => None
  }
}

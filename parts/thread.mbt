// The threads of standard parts. Ported from crates/engine/src/cmd/parts.rs.

///|
/// The most turns a thread is cut with into a part.
const MAX_TURNS = 80.0

///|
/// How far the thread of a screw runs from its tip where its standard leaves a plain part under
/// the head, and the shank is long enough for one.
fn thread_length(
  family : String,
  d : Double,
  pitch : Double,
  shank : Double,
) -> Double? {
  match family {
    "socket_head_cap_screw" | "countersunk_socket_screw" => {
      let b = 2.0 * d + 12.0
      if shank - b > 7.0 * pitch {
        Some(b)
      } else {
        None
      }
    }
    "hex_bolt" => {
      let b = if shank <= 125.0 { 2.0 * d + 6.0 } else { 2.0 * d + 12.0 }
      if shank - b > 10.0 * pitch {
        Some(b)
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// The length of the thread a part gets when it is cut, and its pitch.
fn cut_thread(family : String, shape : Shape) -> (Double, Double)? {
  match shape {
    Screw(d~, pitch=Some(p), len~, head~, ..) => {
      let shank = if head is Countersunk(k~, ..) { len - k } else { len }
      Some((thread_length(family, d, p, shank).unwrap_or(shank), p))
    }
    Rod(pitch=Some(p), len~, ..) => Some((len, p))
    Nut(pitch=Some(p), m~, ..) => Some((m, p))
    TeeNut(pitch~, h~, ..) => Some((h, pitch))
    Shoulder(row~, ..) =>
      metric("M\{row.thread}").map(t => (row.thread_length, t.pitch))
    _ => None
  }
}

///|
/// Refuse a cut thread of too many turns.
fn check_turns(
  family : String,
  shape : Shape,
  modeled : Bool,
) -> Unit raise @timeline.Refused {
  if modeled &&
    cut_thread(family, shape) is Some((length, pitch)) &&
    length / pitch > MAX_TURNS {
    refuse(
      "a modelled thread of \{whole(length / pitch)} turns takes too long to cut (the limit is \{whole(MAX_TURNS)}): use `thread: cosmetic` for this part, or a length of \{(MAX_TURNS * pitch).floor()} mm or less",
    )
  }
}

///|
/// A number without its decimals, half a unit going to the even neighbour.
fn whole(v : Double) -> String {
  let below = v.floor()
  let part = v - below
  let up = part > 0.5 || (part == 0.5 && below / 2.0 != (below / 2.0).floor())
  (if up { below + 1.0 } else { below }).to_string()
}

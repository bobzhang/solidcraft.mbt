// Where a spot weld sits: the sheets its line goes through, and what is off in their stack. Ported
// from `crates/feature-weld/src/weld_spot.rs`.

///|
/// Why a stack doesn't take a spot, in the original's words; what kind of reason matters where the
/// builder tries something else.
priv enum SpotWhy {
  Apart(String)
  Pressed(String)
  NotFlat(String)
  Other(String)
}

///|
fn SpotWhy::text(self : SpotWhy) -> String {
  match self {
    Apart(why) | Pressed(why) | NotFlat(why) | Other(why) => why
  }
}

///|
/// Something off in a stack that still takes the spot; sheets by their place in the stack's list.
priv enum SpotFault {
  Off(sheet~ : Int32, by~ : Double)
  Into(sheet~ : Int32, by~ : Double)
  Leaning(sheet~ : Int32, angle~ : Double)
}

///|
fn SpotFault::sheet(self : SpotFault) -> Int32 {
  match self {
    Off(sheet~, ..) | Into(sheet~, ..) | Leaning(sheet~, ..) => sheet
  }
}

///|
/// A sheet a spot's line crosses: its place in the list, and where the line enters and leaves it.
priv struct SpotSheet {
  sheet : Int32
  near : @boolean.Hit
  far : @boolean.Hit
}

///|
fn SpotSheet::thickness(self : SpotSheet) -> Double {
  self.far.distance - self.near.distance
}

///|
priv struct SpotSite {
  frame : SpotFrame
  /// In stack order, the picked one first.
  sheets : Array[SpotSheet]
  /// How far the line is from the nearest edge of a face it crosses.
  room : Double
  /// One between each sheet and the next.
  gaps : Array[Double]
  /// Where the last sheet's outer face leans: the point the line leaves by, and its normal there.
  tilted : SpotFrame?
  faults : Array[SpotFault]
}

///|
/// Where the half line from `p` along `d` meets the part, one that starts on a face included.
fn Part::hits_from(
  self : Part,
  p : Vec3,
  d : Vec3,
) -> Array[@boolean.Hit] raise Refusal {
  let back = 1.0e-7
  self
  .hits(p - d.scale(back), d)
  .map(h => { ..h, distance: (h.distance - back).max(0.0), })
}

///|
/// How far the line through `p` along `n` is from an edge.
fn Part::line_to_edge(
  self : Part,
  edge : Int32,
  p : Vec3,
  n : Vec3,
) -> Double raise Refusal {
  let one = self.brep.edges[edge]
  // round the line, as a hole's rim is
  if one.curve is Circle(frame~, radius~) &&
    length(cross(cross(frame.x_axis, frame.y_axis), n)) < 1.0e-9 {
    let v = p - frame.origin
    let (x, y) = (dot(v, frame.x_axis), dot(v, frame.y_axis))
    let around = @det.atan2(y, x)
    let (from, to) = self.arc(edge, frame)
    let turns = ((from - around) / (2.0 * PI)).ceil()
    if around + 2.0 * PI * turns <= to || one.vertices.0 == one.vertices.1 {
      return ((x * x + y * y).sqrt() - radius).abs()
    }
  }
  if one.curve is Circle(frame~, radius~) {
    return line_to_arc(frame, radius, self.arc(edge, frame), p, n)
  }
  let flat = self.rim(edge).map(q => q - n.scale(dot(q - p, n)))
  match on_chain(p, flat) {
    Some((d, _)) => d
    None => @double.infinity
  }
}

///|
/// How far the line through `p` along `n` is from an arc.
fn line_to_arc(
  frame : @brep.Frame,
  radius : Double,
  angles : (Double, Double),
  p : Vec3,
  n : Vec3,
) -> Double {
  let off = (angle : Double) => {
    let q = frame.origin +
      frame.x_axis.scale(radius * @det.cos(angle)) +
      frame.y_axis.scale(radius * @det.sin(angle)) -
      p
    length(q - n.scale(dot(q, n)))
  }
  let count = 64
  let step = (angles.1 - angles.0) / count.to_double()
  let mut at = 0
  for i in 1..<=count {
    if off(angles.0 + step * i.to_double()) <
      off(angles.0 + step * at.to_double()) {
      at = i
    }
  }
  let mut lo = angles.0 + step * (at - 1).max(0).to_double()
  let mut hi = angles.0 + step * (at + 1).min(count).to_double()
  for _ in 0..<80 {
    let (a, b) = (lo + (hi - lo) / 3.0, hi - (hi - lo) / 3.0)
    if off(a) <= off(b) {
      hi = b
    } else {
      lo = a
    }
  }
  off((lo + hi) / 2.0)
}

///|
/// How far the line through `p` along `n` is from the edges a face ends at; infinite for none.
fn Part::line_to_rim(
  self : Part,
  face : Int32,
  p : Vec3,
  n : Vec3,
) -> Double raise Refusal {
  let mut least = @double.infinity
  for i, e in self.brep.edges {
    let own = e.uses.filter(u => u.face == face).length()
    if own == 1 {
      least = least.min(self.line_to_edge(i, p, n))
    }
  }
  least
}

///|
/// The sheets the line from `p` on `face` of the first one goes through, in stack order, and the
/// gaps between them; a gap or an overlap is a reason to refuse when `strict`.
fn sheets_crossed(
  sheets : Array[Part],
  face : Int32,
  p : Vec3,
  n : Vec3,
  strict : Bool,
) -> Result[(Array[SpotSheet], Array[Double], Array[SpotFault]), SpotWhy] raise Refusal {
  if !(sheets[0].hits_from(p, n) is [first, ..] &&
    first.face == face &&
    first.distance <= ZONE) {
    return Err(Other("the spot's point is not on the picked face"))
  }
  let crossed : Array[SpotSheet] = []
  for sheet, part in sheets {
    match part.hits_from(p, n) {
      [near, far] => crossed.push({ sheet, near, far, })
      [] =>
        return Err(
          Other(
            if part.hits_from(p, -n).is_empty() {
              "the spot's line misses sheet \{sheet}"
            } else {
              "the spot's picked face is not an outer face: sheet \{sheet} lies beyond it"
            },
          ),
        )
      [_] =>
        return Err(
          Pressed(
            "sheet \{sheet} overlaps the sheet before it along the spot's line",
          ),
        )
      // a hollow section: its first wall is the sheet
      [near, far, next, .. rest] if rest.length() % 2 == 1 &&
        next.distance - far.distance > ZONE =>
        crossed.push({ sheet, near, far, })
      _ =>
        return Err(
          Other("the spot's line crosses sheet \{sheet} more than once"),
        )
    }
  }
  let order = Array::makei(crossed.length(), i => i)
  order.sort_by((a, b) => {
    let by = crossed[a].near.distance.compare(crossed[b].near.distance)
    if by == 0 {
      a.compare(b)
    } else {
      by
    }
  })
  let crossed = order.map(i => crossed[i])
  let gaps = []
  let faults : Array[SpotFault] = []
  for i in 1..<crossed.length() {
    let { sheet, near, .. } = crossed[i]
    let gap = near.distance - crossed[i - 1].far.distance
    gaps.push(gap)
    if gap < -ZONE {
      if strict {
        return Err(
          Pressed(
            "sheet \{sheet} overlaps the sheet before it along the spot's line",
          ),
        )
      }
      faults.push(Into(sheet~, by=-gap))
    } else if gap > ZONE {
      if strict {
        return Err(
          Apart(
            "sheet \{sheet} lies \{shown(gap)} from the sheet before it along the spot's line",
          ),
        )
      }
      faults.push(Off(sheet~, by=gap))
    }
  }
  let last = crossed[crossed.length() - 1]
  if last.far.distance - crossed[0].far.distance < ZONE {
    return Err(
      Pressed(
        "sheet \{last.sheet} overlaps the sheet before it along the spot's line",
      ),
    )
  }
  Ok((crossed, gaps, faults))
}

///|
fn site_of(
  p : Vec3,
  normal : Vec3,
  crossed : (Array[SpotSheet], Array[Double], Array[SpotFault]),
  room : Double,
  tilted : SpotFrame?,
) -> SpotSite {
  let (sheets, gaps, faults) = crossed
  {
    // where the line leaves the first sheet
    frame: {
      at: match sheets.get(0) {
        Some(s) => s.far.point
        None => p
      },
      normal,
    },
    sheets,
    room,
    gaps,
    tilted,
    faults,
  }
}

///|
fn past_edge(
  sheet : Int32,
  face : Int32,
  diameter : Double,
  room : Double,
) -> SpotWhy {
  Other(
    "a spot of diameter \{shown(diameter)} passes the edge of face \{face} of sheet \{sheet}; at most \{shown(2.0 * room)} fits",
  )
}

///|
/// The site of a spot at `p` on `face` of the first of flat sheets. `strict` refuses a gap, an
/// overlap and a face that leans; else they are told.
fn flat_site(
  sheets : Array[Part],
  face : Int32,
  p : Vec3,
  diameter : Double,
  strict : Bool,
) -> Result[SpotSite, SpotWhy] raise Refusal {
  let not_flat = (sheet : Int32, face : Int32) => {
    SpotWhy::NotFlat(
      "face \{face} of sheet \{sheet} under the spot is not flat: place a curved spot there",
    )
  }
  if !sheets[0].flat(face) {
    return Err(not_flat(0, face))
  }
  let n = -sheets[0].normal(face, p)
  let crossed = match sheets_crossed(sheets, face, p, n, strict) {
    Ok(crossed) => crossed
    Err(why) => return Err(why)
  }
  let mut tilted : SpotFrame? = None
  let mut tightest : (Double, Int32, Int32)? = None
  for i, one in crossed.0 {
    let part = sheets[one.sheet]
    for hit in [one.near, one.far] {
      if !part.flat(hit.face) {
        return Err(not_flat(one.sheet, hit.face))
      }
      let out = part.normal(hit.face, hit.point)
      let lean = length(cross(out, n))
      if lean > 1.0e-7 {
        if strict {
          return Err(
            Other(
              "face \{hit.face} of sheet \{one.sheet} is not square to the spot's line",
            ),
          )
        }
        crossed.2.push(
          Leaning(sheet=one.sheet, angle=@det.atan2(lean, dot(out, n).abs())),
        )
        if i == crossed.0.length() - 1 && hit.face == one.far.face {
          tilted = Some({ at: hit.point, normal: out, })
        }
      }
      let room = part.line_to_rim(hit.face, hit.point, n)
      if room.is_finite() && !(tightest is Some((least, _, _)) && least <= room) {
        tightest = Some((room, one.sheet, hit.face))
      }
    }
  }
  if tightest is Some((room, sheet, face)) && 2.0 * room < diameter {
    return Err(past_edge(sheet, face, diameter, room))
  }
  let room = match tightest {
    Some((room, _, _)) => room
    None => @double.infinity
  }
  Ok(site_of(p, n, crossed, room, tilted))
}

///|
/// How often a size that fits is looked for.
const FIT_TRIES = 12

///|
/// The largest size under `size` that `works`, by halving.
fn largest_that(size : Double, works : (Double) -> Bool raise) -> Double? raise {
  let mut found : Double? = None
  let mut over = size
  let mut x = size / 2.0
  for _ in 0..<FIT_TRIES {
    if works(x) {
      found = Some(x)
    } else {
      over = x
    }
    x = match found {
      Some(f) => f + (over - f) / 2.0
      None => x / 2.0
    }
  }
  found
}

///|
/// The site of a spot at `p` on `face` of the first of sheets that may be curved: every face it
/// crosses is met once by each line along the spot's within half its diameter.
fn curved_site(
  sheets : Array[Part],
  face : Int32,
  p : Vec3,
  diameter : Double,
) -> Result[SpotSite, SpotWhy] raise Refusal {
  let n = -sheets[0].normal(face, p)
  let crossed = match sheets_crossed(sheets, face, p, n, true) {
    Ok(crossed) => crossed
    Err(why) => return Err(why)
  }
  let r = diameter / 2.0
  let mut tightest : (Double, Int32, Int32)? = None
  let mut folded : (Int32, Int32)? = None
  let mut proved = r
  for one in crossed.0 {
    let part = sheets[one.sheet]
    for hit in [one.near, one.far] {
      let room = part.line_to_rim(hit.face, hit.point, n)
      if room.is_finite() && !(tightest is Some((least, _, _)) && least <= room) {
        tightest = Some((room, one.sheet, hit.face))
      }
      let skin = Skin::of(part, hit.face, hit.point)
      let again = part
        .hits_from(hit.point - n.scale(1.0e6), n)
        .filter(h => h.face == hit.face)
        .length() >
        1
      let once = (x : Double) => !again && skin.once_within(hit.point, n, x)
      if !once(r) {
        if folded is None {
          folded = Some((one.sheet, hit.face))
        }
        if proved > 0.0 && !(proved < r && once(proved)) {
          proved = made(() => largest_that(proved, x => once(x))).unwrap_or(0.0)
        }
      }
    }
  }
  if tightest is Some((room, sheet, face)) && 2.0 * room < diameter {
    return Err(past_edge(sheet, face, diameter, room))
  }
  let room = match tightest {
    Some((room, _, _)) => room
    None => @double.infinity
  }
  if folded is Some((sheet, face)) {
    let fits = if proved > 0.0 {
      "; at most \{shown(2.0 * proved.min(room))} fits"
    } else {
      ""
    }
    return Err(
      Other(
        "face \{face} of sheet \{sheet} is not proved single-valued over a spot of diameter \{shown(diameter)}\{fits}",
      ),
    )
  }
  Ok(site_of(p, n, crossed, room, None))
}

///|
/// What sheets that don't touch are refused with where they are curved.
fn apart_on_curved(
  sheets : Array[Part],
  face : Int32,
  p : Vec3,
) -> SpotWhy? raise Refusal {
  let n = -sheets[0].normal(face, p)
  match sheets_crossed(sheets, face, p, n, false) {
    Err(why) => Some(why)
    Ok((_, _, faults)) => {
      for fault in faults {
        match fault {
          Off(sheet~, by~) =>
            return Some(
              Other(
                "on curved sheets, sheet \{sheet} lies \{shown(by)} from the sheet before it: close the gap, or flatten the face",
              ),
            )
          Into(sheet~, by~) =>
            return Some(
              Other(
                "on curved sheets, sheet \{sheet} is pressed \{shown(by)} into the sheet before it: close the gap, or flatten the face",
              ),
            )
          Leaning(..) => ()
        }
      }
      None
    }
  }
}

// What a designation names (`read_as_written` in `catalogue.rs`; the messages are
// `refusal`'s in `thread_forms.rs`).

///|
/// A number above zero in units of ten to the minus `places`.
fn fixed(text : StringView, places : Int32) -> Int64? {
  let (whole, part) = text.split_once(".").unwrap_or((text, ""))
  let mut end = part.length()
  while end > 0 && part[end - 1] == '0' {
    end -= 1
  }
  let part = part[:end]
  let digits = (s : StringView) => s.iter().all(c => c.is_ascii_digit())
  if !digits(whole) ||
    !digits(part) ||
    whole.length() > 9 ||
    part.length() > places ||
    (whole.is_empty() && text.length() <= 1) {
    return None
  }
  let mut value = 0L
  for c in whole {
    value = value * 10L + (c.to_int() - '0').to_int64()
  }
  for c in part {
    value = value * 10L + (c.to_int() - '0').to_int64()
  }
  for _ in 0..<(places - part.length()) {
    value *= 10L
  }
  if value > 0L {
    Some(value)
  } else {
    None
  }
}

///|
/// At most 64 characters of a text for a message.
fn shown(text : String) -> String {
  let out = StringBuilder()
  let mut n = 0
  for c in text {
    if n == 64 {
      break
    }
    out.write_char(c)
    n += 1
  }
  out.to_string()
}

///|
fn unknown(text : String) -> Unread {
  let kind = if text.has_prefix("M") || text.has_prefix("m") {
    "metric thread"
  } else {
    "thread"
  }
  Refused(
    "unknown \{kind} `\{shown(text)}`: no series of the thread catalogue reads it (such as M8, M8x1, 1/4-20 UNC, Tr20x4, G 1/2 or 1/2-14 NPT)",
  )
}

///|
/// The thread a designation names. Refused in the original's words where it is certain that no
/// family reads it; the other families are `NotCovered`.
pub fn read(designation : String) -> Thread raise Unread {
  let text = designation.trim().to_owned()
  if text.is_empty() {
    raise Refused("a thread needs a designation")
  }
  if text.length() > 64 {
    raise NotCovered("so long a thread designation")
  }
  let plain = text.replace_all(old="\u{2013}", new="-")
  let upper = plain.to_upper()
  let (plain, left_hand) = if upper.has_suffix("LH") {
    let mut head = plain[:plain.length() - 2].trim()
    while head.has_suffix("-") {
      head = head[:head.length() - 1]
    }
    (head.trim().to_owned(), true)
  } else {
    (plain, false)
  }
  let upper = plain.to_upper()
  let thread = if upper.has_prefix("M") {
    if upper.has_prefix("MJ") || upper.has_suffix("STI") {
      raise NotCovered("the thread `\{shown(text)}`")
    }
    read_metric(plain, text)
  } else if ["UNC", "UNF", "UNEF", "UN", "UNS"]
    .iter()
    .any(s => upper.has_suffix(" \{s}") || upper.contains(" \{s}-")) {
    read_unified(upper, text)
  } else {
    raise NotCovered("the thread `\{shown(text)}`")
  }
  { ..thread, left_hand, }
}

///|
fn read_metric(plain : String, text : String) -> Thread raise Unread {
  let squeezed = StringBuilder()
  for c in plain {
    if !c.is_whitespace() {
      squeezed.write_char(c)
    }
  }
  let squeezed = squeezed.to_string()
  let (body, class) = match squeezed.rev_find("-") {
    None => (squeezed, None)
    Some(i) => {
      let class = squeezed[i + 1:].to_owned()
      guard Class::from_name(class) is Some(found) else {
        raise if has_class_shape(class) {
          Refused(not_a_class(class))
        } else {
          unknown(text)
        }
      }
      if found.name() != class {
        raise Refused(not_a_class(class))
      }
      (squeezed[:i].to_owned(), Some(class))
    }
  }
  let t = body
    .to_upper()
    .replace_all(old="\u{d7}", new="X")
    .replace_all(old=",", new=".")
  let rest = t[1:]
  let refused = (why : String) => Refused("`\{shown(text)}`: \{why}")
  let hundredths = (nm : Int64) => {
    if nm % 10000L == 0L && nm < 10000000000L {
      Some((nm / 10000L).to_int())
    } else {
      None
    }
  }
  guard rest.split_once("X") is Some((diameter, pitch)) else {
    guard fixed(rest, 6) is Some(nm) else { raise unknown(text) }
    guard hundredths(nm) is Some(d) &&
      step(coarse_steps, d) is Some(p) &&
      is_coarse(d, p) else {
      raise unknown(text)
    }
    return { ..metric(Coarse, d, p), class, }
  }
  guard fixed(diameter, 6) is Some(d) else { raise unknown(text) }
  let (p, starts) = if pitch.strip_prefix("PH") is Some(rest) &&
    rest.split_once("P") is Some((lead, pitch)) {
    guard fixed(lead, 6) is Some(lead) && fixed(pitch, 6) is Some(p) else {
      raise unknown(text)
    }
    guard lead % p == 0L && lead / p <= 8L else {
      raise refused("the lead is not 1 to 8 times the pitch")
    }
    (p, (lead / p).to_int())
  } else {
    guard fixed(pitch, 6) is Some(p) else { raise unknown(text) }
    (p, 1)
  }
  if hundredths(d) is Some(hd) && hundredths(p) is Some(hp) {
    if is_coarse(hd, hp) {
      return { ..metric(Coarse, hd, hp), class, starts, }
    }
    if is_fine(hd, hp) {
      return { ..metric(Fine, hd, hp), class, starts, }
    }
  }
  let major = d.to_double() / 1.0e6
  let size = p.to_double() / 1.0e6
  if major > 10000.0 || size > 10000.0 || size > major {
    raise NotCovered("the thread `\{shown(text)}`")
  }
  if major - ROOT_DEPTH * size <= 0.0 {
    raise refused(
      "the pitch is too coarse for the diameter: the minor diameter would not be positive",
    )
  }
  // The drill of a size that is no whole hundredths is another rule's.
  if hundredths(d) is None || hundredths(p) is None || size < 0.05 {
    raise NotCovered("the thread `\{shown(text)}`")
  }
  {
    series: Fine,
    designation: "M\{decimal(d, 6)}x\{decimal(p, 6)}",
    class,
    left_hand: false,
    major,
    pitch: size,
    starts,
  }
}

///|
fn read_unified(upper : String, text : String) -> Thread raise Unread {
  let words = upper
    .split(" ")
    .filter(w => !w.is_empty())
    .map(w => w.to_owned())
    .collect()
  let uncovered = NotCovered("the thread `\{shown(text)}`")
  guard words.pop() is Some(suffix) else { raise uncovered }
  let head = words.join(" ")
  let (symbol, class) = match suffix.split_once("-") {
    Some((symbol, class)) => (symbol.to_owned(), Some(class.to_owned()))
    None => (suffix, None)
  }
  if class is Some(c) && !["1A", "2A", "3A", "1B", "2B", "3B"].contains(c) {
    raise uncovered
  }
  guard head.rev_find("-") is Some(i) else { raise uncovered }
  let (size, tpi) = (head[:i].trim(), head[i + 1:].trim())
  let (size, tpi) = if tpi.contains("/") && !tpi.contains(" ") {
    // `2-4-1/2`
    guard size.rev_find("-") is Some(i) else { raise uncovered }
    (size[:i].trim(), "\{size[i + 1:].trim()} \{tpi}")
  } else {
    (size, tpi.to_owned())
  }
  guard inch_size(size) is Some(units) && per_inch(tpi) is Some(tpi) else {
    raise uncovered
  }
  let mut found = None
  for series in ([Unc, Unf, Unef] : Array[Series]) {
    if found is None && graded(series, units) == Some(tpi) {
      found = Some(series)
    }
  }
  let series = match found {
    Some(series) => series
    None if is_constant_pitch(units, tpi) => Un
    None => Uns
  }
  let thread = unified(series, units, tpi)
  let named : Series? = match symbol {
    "UNC" => Some(Unc)
    "UNF" => Some(Unf)
    "UNEF" => Some(Unef)
    _ => None
  }
  if named is Some(named) && named != series {
    raise Refused(
      "`\{shown(text)}` names no \{named.name()} size: its size and pitch are `\{thread.designation}`",
    )
  }
  if thread.major - ROOT_DEPTH * thread.pitch <= 0.0 {
    raise uncovered
  }
  { ..thread, class, }
}

///|
/// `#10`, `1/4`, `1 1/4`, `1-1/4` or `0.25`, in ten-thousandths of an inch.
fn inch_size(text : StringView) -> Int32? {
  if text.strip_prefix("#") is Some(n) {
    guard fixed(n, 0) is Some(n) else {
      return if n == "0" { Some(600) } else { None }
    }
    return if n <= 12L { Some(600 + 130 * n.to_int()) } else { None }
  }
  if text.contains("/") {
    let (whole, part) = match text.rev_find(" ") {
      Some(i) => (text[:i], text[i + 1:])
      None =>
        match text.rev_find("-") {
          Some(i) => (text[:i], text[i + 1:])
          None => ("0", text)
        }
    }
    let whole = if whole == "0" {
      0L
    } else {
      guard fixed(whole, 0) is Some(w) else { return None }
      w
    }
    guard part.split_once("/") is Some((a, b)) &&
      fixed(a, 0) is Some(a) &&
      fixed(b, 0) is Some(b) &&
      a < b &&
      16L % b == 0L &&
      whole < 1000L else {
      return None
    }
    return Some(((whole * 16L + a * (16L / b)) * 625L).to_int())
  }
  match fixed(text, 4) {
    Some(n) if n < 10000000L => Some(n.to_int())
    _ => None
  }
}

///|
/// Hundredths of a thread per inch.
fn per_inch(text : String) -> Int32? {
  match text.split_once(" ") {
    Some((whole, "1/2")) =>
      match fixed(whole, 0) {
        Some(n) if n < 10000L => Some((n * 100L + 50L).to_int())
        _ => None
      }
    Some(_) => None
    None =>
      match fixed(text, 2) {
        Some(n) if n < 1000000L => Some(n.to_int())
        _ => None
      }
  }
}

// What a design knows of its frame members, for the panel of a member and for a cut list. SolidCraft has neither
// yet (`docs/frames.md`: "Welds and the cut list follow"), so what is told here, and which members count as equal,
// is this port's own; the records are those the steps keep for later steps.

///|
/// How an end of a member is cut.
#derive(Eq)
pub(all) enum EndCut {
  Square
  /// Slanted by so many degrees from square.
  Mitred(Double)
  /// To the shape of a member it meets.
  Shaped
  Coped
}

///|
pub struct MemberEnd {
  /// Where its line ends, in the frame of the member's component.
  at : @values.Vec3
  cut : EndCut
  /// The bodies of the caps and plates put on it.
  parts : Array[String]
  /// Which way the cut looks in the frame of the section, its line the third.
  priv facing : @values.Vec3
}

///|
/// A frame member at the marker, lengths in millimetres.
pub struct MemberInfo {
  body : String
  /// The step that made it, and its line there.
  feature : UInt64
  line : String
  component : UInt64
  /// The profile as the step keeps it, and what it is called.
  profile : Json
  section : String
  /// From tip to tip along its line, as the body is now; along the middle of a bent one. `None` where that
  /// can't be told.
  length : Double?
  bent : Bool
  start : MemberEnd
  end : MemberEnd
  priv outline : String
}

///|
/// Members cut alike.
pub struct CutLine {
  section : String
  length : Double?
  bent : Bool
  start : EndCut
  end : EndCut
  bodies : Array[String]
}

///|
/// The frame member that body `body` is at the marker; `None` for any other body.
pub fn Model::frame_member_info(self : Model, body : String) -> MemberInfo? {
  let name = body.trim().to_owned()
  guard self.own_bodies().iter().find_first(b => b.name == name) is Some(b) else {
    return None
  }
  self.run.member_info(b) catch {
    _ => None
  }
}

///|
/// The members of all frames at the marker cut alike, each counted once: of one section, as long, and with
/// the same cuts the same way round. A member with a fitted or a coped end, a bent one and one whose length
/// can't be told stands alone, as does one that is another's mirror image or lies the other way round.
pub fn Model::cut_list(self : Model) -> Array[CutLine] {
  let lines : Array[CutLine] = []
  let kinds : Array[(MemberInfo, Double)?] = []
  for b in self.own_bodies() {
    guard (self.run.member_info(b) catch { _ => None }) is Some(info) else {
      continue
    }
    let volume = match b.shape.brep {
      Some(brep) if info.is_plainly_cut() =>
        Some(@tess.measure(brep).volume) catch {
          _ => None
        }
      _ => None
    }
    let mut at = None
    if volume is Some(v) {
      for k, kind in kinds {
        if kind is Some((other, w)) &&
          (v - w).abs() <= 1.0e-6 * w.abs() &&
          info.cut_as(other) {
          at = Some(k)
          break
        }
      }
    }
    match at {
      Some(k) => lines[k].bodies.push(info.body)
      None => {
        kinds.push(volume.map(v => (info, v)))
        lines.push({
          section: info.section,
          length: info.length,
          bent: info.bent,
          start: info.start.cut,
          end: info.end.cut,
          bodies: [info.body],
        })
      }
    }
  }
  lines
}

///|
/// The members whose lines meet the line of `body` at its start or its end, in the order they were made: those of
/// its component.
pub fn Model::members_at(
  self : Model,
  body : String,
  at_end : Bool,
) -> Array[String] {
  guard self.frame_member_info(body) is Some(info) else { return [] }
  let here = if at_end { info.end.at } else { info.start.at }
  let out = []
  for b in self.own_bodies() {
    if b.name == info.body || b.component != info.component {
      continue
    }
    let spans = self.run.member_spans(b)
    if spans.any(s => off_segment(here, s.0, s.1) <= MEETS) {
      out.push(b.name)
    }
  }
  out
}

///|
/// Why an End Cap (or an end plate, with `plate`) of component `component` can't go on `end`, an entry of the
/// step's `ends`; `None` when it can. The words are the step's.
pub fn Model::frame_end_refusal(
  self : Model,
  end : Json,
  plate~ : Bool,
  component~ : UInt64 = 0,
) -> String? {
  let step : Feature = {
    id: 0xffffffffffffffffUL,
    name: "",
    kind: if plate {
      "frame_end_plate"
    } else {
      "frame_end_cap"
    },
    component,
    suppressed: false,
    body_names: [],
    fields: Map([]),
  }
  try {
    if plate {
      guard end is Object(fields) else {
        raise bad_frame("an end plate's `ends`")
      }
      self.run.end_frame(step, fields) |> ignore
    } else {
      self.run.planned_cap(step, end, (0.01, 0.0, 0.0), false) |> ignore
    }
    None
  } catch {
    e => Some(e.message())
  }
}

///|
/// Lines this near each other (mm) meet.
const MEETS : Double = 1.0e-3

///|
fn off_segment(p : @values.Vec3, a : @values.Vec3, b : @values.Vec3) -> Double {
  let ab = b - a
  let t = if ab.dot(ab) > 0.0 {
    fmax(0.0, fmin(1.0, (p - a).dot(ab) / ab.dot(ab)))
  } else {
    0.0
  }
  p.dist(a + ab.scale(t))
}

///|
/// The straight parts of a member's line, and the chords of its arcs from end to end.
fn Run::member_spans(
  self : Run,
  body : Body,
) -> Array[(@values.Vec3, @values.Vec3)] {
  for r in self.frame_paths {
    if r.feature == body.feature && r.body == body.name {
      return r.pieces.map(p => (p.a, p.b))
    }
  }
  for r in self.frame_members {
    if r.feature == body.feature && r.body == body.name {
      let s = r.stock.member_at(r.at) catch { _ => return [] }
      return [(s.a, s.b)]
    }
  }
  []
}

///|
fn Run::member_info(self : Run, body : Body) -> MemberInfo? raise Failure {
  guard self.line_of_body(body.feature, body.name) is Some(line) &&
    self.document.feature(body.feature) is Some(f) &&
    f.fields.get("profile") is Some(profile) else {
    return None
  }
  let section = match profile {
    Object({ "source": String("library"), "profile"? : spec, .. }) =>
      self.library_profile(spec).1
    _ => self.member_profile(f).1
  }
  let parts = (at_end : Bool) => {
    self.on_ends
    .filter(p => p.0 == body.name && p.1 == at_end && self.find(p.2) is Some(_))
    .map(p => p.2)
  }
  let square = (at : @values.Vec3, at_end : Bool) => {
    (
      {
        at,
        cut: Square,
        parts: parts(at_end),
        facing: @values.vec3(0.0, 0.0, if at_end { 1.0 } else { -1.0 }),
      } : MemberEnd)
  }
  let coped = (at_end : Bool, end : MemberEnd) => {
    let cut = self.coped.any(c => {
      c.body == body.name && c.data.cuts.any(k => k.0 == at_end)
    })
    if cut {
      { ..end, cut: Coped, }
    } else {
      end
    }
  }
  let info = (length, bent, start, end, outline) => {
    Some(
      (
        {
          body: body.name,
          feature: body.feature,
          line,
          component: body.component,
          profile,
          section,
          length,
          bent,
          start: coped(false, start),
          end: coped(true, end),
          outline,
        } : MemberInfo),
    )
  }
  let is_bent = self.frame_paths.search_by(r => {
    r.feature == body.feature && r.line == line && r.straight is None
  })
  if is_bent is Some(i) {
    let pieces = self.frame_paths[i].pieces
    guard pieces is [first, .., last] else { return None }
    let mut length = Some(0.0)
    for p in pieces {
      length = match (length, p.span.length()) {
        (Some(sum), Some(l)) => Some(sum + l)
        _ => None
      }
    }
    // Something else than a cope may have shortened it.
    if body.shape.brep is Some(brep) &&
      !physical_equal(brep, self.frame_paths[i].built) {
      length = None
    }
    return info(length, true, square(first.a, false), square(last.b, true), "")
  }
  let s = self.end_section(body.feature, line)
  let dir = s.plane.normal()
  let length = if body.missing().is_empty() && body.shape.brep is Some(brep) {
    let (lo, hi) = reach_along(brep, s.plane.origin, dir) catch {
      _ => (0.0, 0.0)
    }
    if hi > lo {
      Some(hi - lo)
    } else {
      None
    }
  } else {
    None
  }
  let outline = [s.region.outer, ..s.region.holes]
    .map(l => l.segs.map(seg_key).join(","))
    .join(";")
  let (a, b) = match self.member_spans(body) {
    [(a, b)] => (a, b)
    _ => (s.plane.origin, s.plane.origin + dir.scale(s.length))
  }
  let (start, end) = (square(a, false), square(b, true))
  guard self.frame_members.search_by(r => {
      r.feature == body.feature && r.line == line
    })
    is Some(i) else {
    return info(length, false, start, end, outline)
  }
  let r = self.frame_members[i]
  let cut_so = (end : MemberEnd, trimmed : @values.Plane?, finish : EndFinish) => {
    let n = match (trimmed, finish) {
      (Some(p), _) => p.normal()
      (None, Cut(c)) => -c.normal
      (None, Fitted) => return { ..end, cut: EndCut::Shaped, }
      (None, Square) => return end
    }
    let facing = @values.vec3(n.dot(s.plane.x), n.dot(s.plane.y), n.dot(dir))
    let across = (facing.x * facing.x + facing.y * facing.y).sqrt()
    let tilt = @frame.to_degrees(@det.atan2(across, facing.z.abs()))
    if tilt < 1.0e-6 {
      end
    } else {
      { ..end, cut: Mitred(tilt), facing, }
    }
  }
  info(
    length,
    false,
    cut_so(start, r.ends.0, r.finished.0),
    cut_so(end, r.ends.1, r.finished.1),
    outline,
  )
}

///|
fn MemberInfo::is_plainly_cut(self : MemberInfo) -> Bool {
  !self.bent &&
  self.length is Some(_) &&
  self.start.cut is (Square | Mitred(_)) &&
  self.end.cut is (Square | Mitred(_))
}

///|
fn MemberInfo::cut_as(self : MemberInfo, other : MemberInfo) -> Bool {
  self.section == other.section &&
  self.outline == other.outline &&
  self.length is Some(a) &&
  other.length is Some(b) &&
  (a - b).abs() <= 1.0e-3 &&
  self.start.facing.dist(other.start.facing) <= 1.0e-6 &&
  self.end.facing.dist(other.end.facing) <= 1.0e-6
}

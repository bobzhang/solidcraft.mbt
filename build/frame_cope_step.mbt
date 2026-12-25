// Cope Member: the straight end of a round tube cut to fit the outsides of the tubes it meets. Ported from
// `crates/doc/src/frame_cope.rs` and `cope`, `tube_record` and `stock_records` of `eval_frame.rs`,
// `cope_records` of `frame_paths.rs`; how a mate fits an end is `frame`'s (`tube_cope.mbt`).
//
// The original certifies a frame's round tubes as stock when it builds them; here a tube is looked up
// when a cope asks for it, by the very shape its frame or an earlier cope gave it.

///|
/// Most mating members one cope may cut against.
const MAX_CUTTERS : Int32 = 16

///|
/// A round tube as its frame made it: its straight ends (`other`: boxes about the rest of its path),
/// and the copes made since: at its end, how far in, and the axis and radius of each mate.
priv struct RoundMember {
  radius : Double
  start : (@frame.Terminal, Array[@frame.Box3])?
  end : (@frame.Terminal, Array[@frame.Box3])?
  straight : Bool
  cuts : Array[(Bool, Double, Array[(@values.Vec3, Double)])]
}

///|
/// A coped tube, and the body it is.
priv struct CopedMember {
  body : String
  shape : @brep.Brep
  data : RoundMember
}

///|
/// Whether a frame leaves its members as they are cut from stock (`stock_eligible`).
fn stock_eligible(f : Feature) -> Bool raise Failure {
  corner_named(field(f.fields, "corner")).is_none() &&
  list_in(f.fields, "corners").is_empty() &&
  !is_on(f.fields, "fit_ends") &&
  !is_on(f.fields, "coped") &&
  !is_on(f.fields, "flip") &&
  field(f.fields, "gap") is None
}

///|
/// The outside radius of a library round tube's section, its centre at the section's origin.
fn tube_radius(f : Feature, region : @values.Region2) -> Double? {
  guard f.fields.get("profile")
    is Some(Object({ "source": String("library"), .. })) &&
    region.holes is [hole] else {
    return None
  }
  let circle = (l : @values.Loop2) => {
    guard l.segs is [Arc(center~, radius~, ..), ..] else { return None }
    let mut turned = 0.0
    for s in l.segs {
      guard s is Arc(center=c, radius=r, sweep~, ..) &&
        r == radius &&
        c.x == center.x &&
        c.y == center.y else {
        return None
      }
      turned += sweep.abs()
    }
    if (turned - @values.TAU).abs() <= 1.0e-9 {
      Some(radius)
    } else {
      None
    }
  }
  guard circle(hole) is Some(_) else { return None }
  circle(region.outer)
}

///|
fn tube_end(
  plane : @values.Plane,
  length : Double,
  at_end : Bool,
) -> @frame.Terminal raise Failure {
  @frame.terminal_at(plane.origin, plane.x, plane.y, length, at_end) catch {
    Invalid(e) =>
      raise Failure::Invalid(
        "the member's cope datum could not be placed: \{e}",
      )
    e => raise frame_failure(e)
  }
}

///|
/// The record of a straight tube of `length` from `plane` (`tube_record`).
fn straight_tube(
  radius : Double,
  plane : @values.Plane,
  length : Double,
) -> RoundMember raise Failure {
  let far = { ..plane, origin: plane.origin + plane.normal().scale(length), }
  {
    radius,
    start: Some((tube_end(plane, length, false), [])),
    end: Some((tube_end(far, length, true), [])),
    straight: true,
    cuts: [],
  }
}

///|
/// The record of a tube bent along a path (`tube_record`): `None` where its section's centre isn't on
/// the path.
fn PathMember::bent_tube(
  self : PathMember,
  radius : Double,
) -> RoundMember? raise Failure {
  let (at, turn) = self.place
  if at.x.abs() > 1.0e-9 || at.y.abs() > 1.0e-9 {
    return None
  }
  guard self.pieces is [first, ..] && self.pieces.last() is Some(last) else {
    raise Invalid("empty member path")
  }
  let boxes = self.pieces.map(p => {
    match p.span {
      Arc(center~, ..) => @frame.arc_box(p.a, center, radius)
      _ => @frame.line_box(p.a, p.b, radius)
    }
  })
  let (start, end) = @frame.stock_terminal_planes(
    self.pieces,
    @values.vec2_zero,
    turn,
  ) catch {
    e =>
      raise Invalid("the member's cope datum could not be placed: \{e.words()}")
  }
  let n = boxes.length()
  Some({
    radius,
    start: match first.line_length() {
      Some(l) => Some((tube_end(start, l, false), boxes[1:].to_owned()))
      None => None
    },
    end: match last.line_length() {
      Some(l) => Some((tube_end(end, l, true), boxes[:n - 1].to_owned()))
      None => None
    },
    straight: n == 1 && first.line_length() is Some(_),
    cuts: [],
  })
}

///|
/// A round tube nothing has changed but copes (`round_member`).
fn Run::round_member(self : Run, body : Body) -> RoundMember raise Failure {
  let unfit = Failure::Invalid(
    "not supported yet: select an unmodified round-tube frame member with corner None and no finishing options, or a retained cope result",
  )
  if !body.missing().is_empty() {
    raise NotCovered("a cope of a member that lacks a step")
  }
  guard body.shape.brep is Some(brep) else { raise unfit }
  for c in self.coped {
    if c.body == body.name && physical_equal(c.shape, brep) {
      return c.data
    }
  }
  for r in self.frame_members {
    guard r.body == body.name && r.built is Some(b) && physical_equal(b, brep) else {
      continue
    }
    guard r.ends is (None, None) &&
      self.document.feature(r.feature) is Some(f) &&
      stock_eligible(f) else {
      raise unfit
    }
    let section = self.end_section(r.feature, r.line)
    guard tube_radius(f, section.region) is Some(radius) else { raise unfit }
    return straight_tube(radius, section.plane, section.length)
  }
  for r in self.frame_paths {
    guard r.body == body.name && physical_equal(r.built, brep) else { continue }
    guard self.document.feature(r.feature) is Some(f) &&
      stock_eligible(f) &&
      tube_radius(f, r.region) is Some(radius) else {
      raise unfit
    }
    if r.straight is Some((plane, length)) {
      return straight_tube(radius, plane, length)
    }
    guard r.bent_tube(radius) is Some(data) else { raise unfit }
    return data
  }
  raise unfit
}

///|
/// The refusal a person reads for a mate that can't be used, naming the mate and what failed
/// (`refusal`).
fn cope_refused(
  why : @frame.CopeRefusal,
  at_end : Bool,
  name : String,
) -> Failure {
  let to = (v : Double, digits : Int32) => fixed(v, digits)
  Invalid(
    match why {
      OffAxis(distance) =>
        "not supported yet: the \{if at_end { "end" } else { "start" }} end is \{to(distance, 6)} mm from the axis of `\{name}`; a cope needs the member drawn to its mate's axis, not its wall"
      Smaller(mate_diameter~, tube_diameter~) =>
        "not supported yet: `\{name}` (OD \{to(mate_diameter, 3)} mm) is smaller than this member (OD \{to(tube_diameter, 3)} mm); a mate's OD must be at least the member's"
      Parallel(sine) =>
        "not supported yet: `\{name}` runs almost parallel to this member (joint sine \{to(sine, 6)}, at least 0.001 needed)"
      PastTerminal => "the cope reaches the next bend or the other end"
      MateEnd =>
        "not supported yet: a mating tube end cap may intersect the cope; use a longer straight mating member"
      MateCope =>
        "not supported yet: this joint reaches a coped end of `\{name}`; keep the joint clear of that cope or cope this member first"
      MeetsOther =>
        "not supported yet: the cutter may also meet a bend or another portion of this member"
    },
  )
}

///|
/// How far the copes at one end of a tube reach in.
fn RoundMember::reach(self : RoundMember, at_end : Bool) -> Double {
  let mut most = 0.0
  for cut in self.cuts {
    if cut.0 == at_end {
      most = fmax(most, cut.1)
    }
  }
  most
}

///|
/// A Cope Member feature (`cope`). The mating member's bore is filled for the cut: a cope meets its
/// outside wall and must never retain the disconnected stub a subtraction of hollow stock would leave
/// inside it.
fn Run::frame_cope_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a cope", ["member", "tools", "end"])
  let tools = f.names("tools")
  guard field(f.fields, "member") is Some(String(member_)) else {
    raise bad_frame("a cope's `member`")
  }
  let at_end = match field(f.fields, "end") {
    Some(String("start")) => false
    Some(String("end")) => true
    _ => raise bad_frame("a cope's `end`")
  }
  if tools.is_empty() || tools.length() > MAX_CUTTERS {
    raise Invalid("a cope needs 1..16 mating members")
  }
  let offsets = object_in(self.document.root.get("body_offsets"))
  guard self.find(member_) is Some(at) else {
    raise Unknown("member \{member_}")
  }
  let body = self.bodies[at]
  let data = self.round_member(body)
  if offsets.contains(member_) {
    raise Invalid("not supported yet: cope of an offset member")
  }
  let seen : Set[String] = Set([])
  let mates : Array[(String, @frame.Mate)] = []
  for name in tools {
    if name == member_ || !insert_new(seen, name) {
      raise Invalid("cope members must be distinct")
    }
    guard self.find(name) is Some(i) else { raise Unknown("member \{name}") }
    let tool = self.bodies[i]
    if tool.component != body.component || offsets.contains(name) {
      raise Invalid(
        "not supported yet: cope members must share a component and have no body offsets",
      )
    }
    let mate = self.round_member(tool)
    if !mate.straight {
      raise Invalid(
        "not supported yet: a mating member must be straight; `\{name}` bends",
      )
    }
    guard mate.start is Some((t, _)) else {
      raise Invalid(
        "not supported yet: this end has no straight cylindrical terminal",
      )
    }
    // A mate may already be coped at its ends; a joint that reaches one is refused.
    mates.push(
      (
        name,
        {
          origin: t.origin,
          axis: t.axis,
          radius: mate.radius,
          length: t.length,
          coped_start: mate.reach(false),
          coped_end: mate.reach(true),
        },
      ),
    )
  }
  if data.cuts.any(c => c.0 == at_end) {
    raise Invalid(
      "a cope needs 1..16 cutters and an end without an existing cope (edit its feature instead)",
    )
  }
  guard (if at_end { data.end } else { data.start }) is Some((t, others)) else {
    raise Invalid(
      "not supported yet: this end has no straight cylindrical terminal",
    )
  }
  let mut depth = 0.0
  let cutters : Array[Operand] = []
  for one in mates {
    let (name, mate) = one
    let fit = t.fit(data.radius, mate, others) catch {
      Invalid(e) =>
        raise Failure::Invalid(
          "the cope could not be fitted: invalid input: \{e}",
        )
      e => raise frame_failure(e)
    }
    match fit {
      Err(why) => raise cope_refused(why, at_end, name)
      Ok(fit) => {
        depth = fmax(depth, fit.depth)
        cutters.push(numbered_cylinder(f, fit.origin, mate))
      }
    }
  }
  if data.straight &&
    data.cuts.any(c => @frame.ends_cross(c.1, depth, t.length)) {
    raise Invalid("the two end treatments may cross")
  }
  let mut shape = body.shape
  for tool in cutters {
    shape = self.after_boolean(f, body.name, shape, tool, Cut)
    if shape.brep is None {
      raise Invalid("the cope removed the whole member")
    }
  }
  guard shape.brep is Some(made) else {
    raise Invalid("the cope removed the whole member")
  }
  self.change(at, shape)
  self.coped.push({
    body: body.name,
    shape: made,
    data: {
      ..data,
      cuts: [
        ..data.cuts,
        (at_end, depth, mates.map(m => (m.1.axis, m.1.radius))),
      ],
    },
  })
}

///|
/// A mate's outside as a solid cylinder whose faces are named by their places (`numbered_tool`).
fn numbered_cylinder(
  f : Feature,
  origin : @values.Vec3,
  m : @frame.Mate,
) -> Operand raise Failure {
  let brep = (@primitives.make_cylinder(origin, m.axis, m.radius, m.length) catch {
      e => raise Kernel("\{e}")
    }).brep
  {
    brep,
    names: numbered_names(brep, f.id),
    key: [
      "cope",
      f.id.to_string(),
      ..[
        origin.x,
        origin.y,
        origin.z,
        m.axis.x,
        m.axis.y,
        m.axis.z,
        m.radius,
        m.length,
      ].map(bits),
    ].join("|"),
    trace: None,
  }
}

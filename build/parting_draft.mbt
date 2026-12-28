// Parting Draft: every wall of a body drafted away from a parting plane, on both sides, with no
// face picked. Ported from `crates/doc/src/parting_draft.rs`; the facts about each face are
// `pull_side.mbt`'s.
//
// Faces on free-form surfaces, and a side the faces package can't draft, are `NotCovered`: the
// original then says what its own kernel found. What was done with each face (its report) isn't
// kept.

///|
/// The gap between a face's normals and the quarter turn that still counts as the angle's draft.
const DRAFT_SLACK : Double = 1.0e-9

///|
/// How far a face may lean back before it counts as an undercut: 0.01°.
let undercut_slack : Double = 0.01 * (@values.TAU / 2.0) / 180.0

///|
/// The least lean that counts as leaning away at all.
const LEANS_AWAY : Double = 1.0e-6

///|
let quarter_turn : Double = @values.TAU / 4.0

///|
/// Why a face is refused, the worst first.
#derive(Eq, Compare)
priv enum Undraftable {
  Undercut
  KeptTangent
  HoleAcross
  DraftedLess
  NearlySquare
  TooLittle
  /// Its normals aren't known: the kernel bounds none on a sphere with its poles.
  Unproved
}

///|
/// What the draft does with a face, by precedence.
#derive(Eq, Compare)
priv enum Drafting {
  Kept
  Drafted
  KeptTaper
  NaturalDraft
  LeftAlone
}

///|
priv struct SortedSide {
  refused : Array[(Int32, Undraftable)]
  done : Array[Drafting]
}

///|
/// A name cut short at its first nested part.
fn short_face_name(name : String) -> String {
  match name.find_by(c => c is ('(' | '#')) {
    Some(i) => "\{name[:i]}…"
    None => name
  }
}

///|
/// An angle in degrees, without trailing zeros.
fn plain_degrees(a : Double) -> String {
  let d = show_fixed(a * (180.0 / (@values.TAU / 2.0)), 3)
  "\{d.trim_end(chars="0").trim_end(chars=".")}°"
}

///|
/// Whether normals up to `hi` from the pull lean away from the plane by at least `angle`.
fn has_angle(hi : Double, angle : Double) -> Bool {
  hi <= quarter_turn - angle + DRAFT_SLACK && hi < quarter_turn - DRAFT_SLACK
}

///|
fn has_draft(facts : Array[PullFacts], i : Int32, angle : Double) -> Bool {
  facts.get(i) is Some({ normals: Some((_, hi)), .. }) && has_angle(hi, angle)
}

///|
/// Whether a round across the pull runs only between planes that already have the angle.
fn rides_drafted_planes(
  facts : Array[PullFacts],
  i : Int32,
  angle : Double,
  hi : Double,
) -> Bool {
  if hi > quarter_turn + undercut_slack {
    return false
  }
  guard facts.get(i)
    is Some({ surface: Some(Round(_, _, _)), lie: RoundAcross, tangent, .. }) else {
    return false
  }
  let planes = []
  for t in tangent {
    if t.1 &&
      facts.get(t.0) is Some({ plane: Some(plane), .. }) &&
      !planes.contains(plane) &&
      has_draft(facts, t.0, angle) {
      planes.push(plane)
    }
  }
  planes.length() >= 2
}

///|
/// How the draft treats each face of one side of the body (`sort_side`).
fn sort_side(
  facts : Array[PullFacts],
  angle : Double,
  kept : Array[Int32],
) -> SortedSide raise Failure {
  let wall = (i : Int32) => {
    facts.get(i) is Some({ lie: Along, .. }) && !kept.contains(i)
  }
  let flat = (i : Int32) => {
    facts.get(i) is Some({ surface: Some(Flat(_, _)), .. })
  }
  let refused = []
  for i, f in facts {
    if kept.contains(i) {
      // It can't stay as drawn where the wall it runs on from is drafted.
      if f.tangent.any(t => t.1 && wall(t.0)) {
        refused.push((i, Undraftable::KeptTangent))
      }
      continue
    }
    // Of a round held as a blend nothing is proved; it meets its wall tangentially, though.
    let (lo, hi) = match f.normals {
      Some(range) => range
      None =>
        if f.surface is Some(Ring(_, _, _, _)) {
          (0.0, quarter_turn)
        } else if f.surface is Some(Ball(_, _)) {
          if f.lie is Slanted {
            refused.push((i, Undraftable::Unproved))
          }
          continue
        } else {
          raise NotCovered("a parting draft of a body with free-form faces")
        }
    }
    match f.lie {
      Along =>
        if f.surface is Some(Pointed(_, _, _)) {
          if hi > quarter_turn + undercut_slack {
            refused.push((i, Undercut))
          } else if !has_angle(hi, angle) {
            refused.push((i, DraftedLess))
          }
        }
      CutThroughAxis =>
        if f.surface is Some(Ring(_, _, _, _)) &&
          f.tangent.any(t => t.1 && wall(t.0) && flat(t.0)) {
          refused.push((i, TooLittle))
        }
      Across => if f.catch_ is Overhang { refused.push((i, Undercut)) }
      RoundAcross | Slanted => {
        if has_angle(hi, angle) || rides_drafted_planes(facts, i, angle, hi) {
          continue
        }
        let is_flat = f.surface is Some(Flat(_, _))
        let why = if rides_drafted_planes(facts, i, LEANS_AWAY, hi) {
          Undraftable::DraftedLess
        } else if is_flat &&
          (0.5 * (lo + hi) - quarter_turn).abs() < undercut_slack {
          NearlySquare
        } else if f.catch_ is Bore {
          HoleAcross
        } else if f.catch_ is FacesBack || hi > quarter_turn + undercut_slack {
          Undercut
        } else if is_flat {
          DraftedLess
        } else {
          TooLittle
        }
        refused.push((i, why))
      }
    }
  }
  if !refused.is_empty() {
    return { refused, done: [], }
  }
  let done = facts.mapi((i, f) => {
    if kept.contains(i) {
      return Drafting::Kept
    }
    match f.lie {
      Along => if has_draft(facts, i, angle) { KeptTaper } else { Drafted }
      CutThroughAxis => NaturalDraft
      Across => LeftAlone
      RoundAcross | Slanted => KeptTaper
    }
  })
  { refused, done, }
}

///|
/// Whether a Parting Draft could come before the step, so that its faces come after the draft.
fn Feature::goes_after_the_draft(self : Feature) -> Bool {
  match self.kind {
    "fillet" | "chamfer" | "vertex_chamfer" | "hole" => true
    "extrude"
    | "revolve"
    | "box"
    | "cylinder"
    | "sphere"
    | "torus"
    | "cone"
    | "wedge"
    | "loft"
    | "sweep"
    | "pipe"
    | "solid_sweep"
    | "coil"
    | "boundary_fill"
    | "thicken"
    | "surface_network" => self.text("operation", "") == "cut"
    _ => false
  }
}

///|
/// The id of the feature a face named so was made by.
fn feature_of_name(name : String) -> UInt64? {
  guard name.strip_prefix("F") is Some(rest) else { return None }
  let mut n = 0UL
  let mut any = false
  for c in rest {
    guard c is ('0'..<='9') else { break }
    if n > 1_000_000_000_000_000_000UL {
      return None
    }
    n = n * 10UL + (c.to_int() - 48).to_uint64()
    any = true
  }
  if any {
    Some(n)
  } else {
    None
  }
}

///|
/// The feature that made a face of the body: where it stands, its name, and whether Parting Draft
/// could move before it.
fn Run::maker(self : Run, body : Body, name : String) -> (Int32, String, Bool)? {
  guard feature_of_name(name) is Some(id) else { return None }
  let features = self.document.features
  guard features.search_by(f => f.id == id) is Some(at) else { return None }
  let feature = features[at]
  let later = features.search_by(f => f.id == body.feature) is Some(own) &&
    at > own &&
    feature.goes_after_the_draft() &&
    ({
      let on_body = body.shape.faces.filter_map(n => feature_of_name(n.name))
      !features[at + 1:].any(g => {
        on_body.contains(g.id) && !g.goes_after_the_draft()
      })
    })
  Some((at, feature.name, later))
}

///|
/// Names as a list reads: "A", "A and B", "A, B and C".
fn and_list(names : Array[String]) -> String {
  match names {
    [] => ""
    [one] => one
    [.. rest, last] => "\{rest.to_owned().join(", ")} and \{last}"
  }
}

///|
/// What can be done about rounds that can't follow the drafted walls (`rounds_advice`,
/// `rounds_words`): each face's name and whether it is a full round.
fn Run::rounds_words(
  self : Run,
  body : Body,
  faces : Array[(String, Bool)],
) -> String {
  let later : Array[(Int32, String)] = []
  let square : Array[(Int32, String)] = []
  let full : Array[(Int32, String)] = []
  let mut unnamed = false
  for face in faces {
    guard self.maker(body, face.0) is Some((at, feature, movable)) else {
      unnamed = true
      continue
    }
    let list = if movable { later } else if face.1 { full } else { square }
    if !list.any(x => x.0 == at) {
      list.push((at, feature))
    }
  }
  let names = (list : Array[(Int32, String)]) => {
    list.sort_by_key(x => x.0)
    list.map(x => x.1)
  }
  let said = []
  if !later.is_empty() {
    said.push(
      "move Parting Draft before \{and_list(names(later))} in the History, so the rounds come after it",
    )
  }
  if !square.is_empty() {
    said.push(
      "draw these corners square in \{and_list(names(square))}, then round them after the draft",
    )
  }
  if !full.is_empty() || unnamed {
    said.push(
      if said.is_empty() {
        "these can't follow the drafted walls yet"
      } else if full.is_empty() {
        "the others can't follow the drafted walls yet"
      } else {
        "those from \{and_list(names(full))} can't follow the drafted walls yet"
      },
    )
  }
  said.join("; ")
}

///|
fn Run::draft_advice(
  self : Run,
  body : Body,
  why : Undraftable,
  faces : Array[(String, Bool)],
  angle : Double,
) -> String {
  match why {
    Undercut => "keep them undrafted, or check the parting plane"
    KeptTangent => {
      let listed = if faces.length() == 1 {
        "the listed face"
      } else {
        "the listed faces"
      }
      "remove \{listed} from Keep undrafted, or add the walls next to \{listed} to Keep undrafted"
    }
    HoleAcross => "keep them undrafted"
    DraftedLess =>
      "give them at least \{plain_degrees(angle)} where they're made: their sketch or an earlier draft"
    NearlySquare => "make them exactly along the pull where they're made"
    TooLittle => self.rounds_words(body, faces)
    Unproved => "draft these faces by hand"
  }
}

///|
/// What is wrong with faces refused for a reason: of one, and of several.
fn Undraftable::words(self : Undraftable) -> (String, String) {
  match self {
    Undercut =>
      (
        "leans back toward the parting plane (an undercut)", "lean back toward the parting plane (undercuts)",
      )
    HoleAcross =>
      (
        "is a hole or inside round not square to the parting plane", "are holes or inside rounds not square to the parting plane",
      )
    DraftedLess =>
      (
        "already leans away, but by less than the angle", "already lean away, but by less than the angle",
      )
    TooLittle =>
      (
        "has less than the draft angle and can't follow the drafted walls yet", "have less than the draft angle and can't follow the drafted walls yet",
      )
    KeptTangent =>
      (
        "is tangent to a drafted wall and cannot be kept undrafted", "are tangent to a drafted wall and cannot be kept undrafted",
      )
    Unproved => ("can't be checked for draft", "can't be checked for draft")
    NearlySquare =>
      (
        "is almost, but not exactly, along the pull (within 0.01°)", "are almost, but not exactly, along the pull (within 0.01°)",
      )
  }
}

///|
/// The refusal for faces of the body, grouped by why and by the feature that made them.
fn Run::draft_refusal(
  self : Run,
  body : Body,
  refused : Array[(Int32, Undraftable)],
  angle : Double,
  facts : Array[PullFacts],
) -> String {
  let parts = []
  for
    why in [
      Undraftable::Undercut,
      KeptTangent,
      HoleAcross,
      DraftedLess,
      NearlySquare,
      TooLittle,
      Unproved,
    ] {
    let faces = refused
      .filter(r => r.1 == why)
      .map(r => {
        let name = match body.shape.faces.get(r.0) {
          Some(n) => n.name
          None => "face \{r.0}"
        }
        (name, facts.get(r.0) is Some({ full_round: true, .. }))
      })
    if faces.is_empty() {
      continue
    }
    let by_feature : Array[(String, Int32)] = []
    for face in faces {
      let feature = match self.maker(body, face.0) {
        Some((_, name, _)) => name
        None => "an earlier feature"
      }
      match by_feature.search_by(x => x.0 == feature) {
        Some(k) => by_feature[k] = (feature, by_feature[k].1 + 1)
        None => by_feature.push((feature, 1))
      }
    }
    let from = by_feature.map(x => "\{x.1} from \{x.0}").join(", ")
    let some = faces
      .iter()
      .take(3)
      .map(f => short_face_name(f.0))
      .to_array()
      .join(", ")
    let more = if faces.length() > 3 { ", …" } else { "" }
    let (one, several) = why.words()
    let what = if faces.length() == 1 { one } else { several }
    parts.push(
      "\{faces.length()} \{what} (\{from}: \{some}\{more}): \{self.draft_advice(body, why, faces, angle)}",
    )
  }
  let at = plain_degrees(angle)
  let head = if refused.length() == 1 {
    "can't draft one face at \{at}"
  } else {
    "can't draft \{refused.length()} faces at \{at}"
  }
  "\{head}: \{parts.join("; ")}"
}

///|
/// The lowest and highest level of the body along the plane's normal, from the plane.
fn heights_along(
  brep : @brep.Brep,
  plane : @values.Plane,
) -> (Double, Double) raise Failure {
  let n = plane.normal()
  let level = n.dot(plane.origin)
  let box = exact_box(brep)
  for
    axis in [
      (n.x, box.lo.x, box.hi.x),
      (n.y, box.lo.y, box.hi.y),
      (n.z, box.lo.z, box.hi.z),
    ] {
    if axis.0 == 1.0 {
      return (axis.1 - level, axis.2 - level)
    }
    if axis.0 == -1.0 {
      return (-axis.2 - level, -axis.1 - level)
    }
  }
  // Laid flat, its box tells.
  let place = Placement::identity()
  for c, v in [plane.x, plane.y, n, plane.origin] {
    place.columns[c][0] = v.x
    place.columns[c][1] = v.y
    place.columns[c][2] = v.z
  }
  guard place.inverse() is Some(back) else {
    raise NotCovered("a parting plane like this one")
  }
  let laid = Shape::new(Some(brep), []).at(back)
  guard laid.brep is Some(laid) else {
    raise NotCovered("a parting plane like this one")
  }
  let box = exact_box(laid)
  (box.lo.z, box.hi.z)
}

///|
/// The plane, facing the other way for a negative `side`.
fn facing(plane : @values.Plane, side : Double) -> @values.Plane {
  if side > 0.0 {
    plane
  } else {
    { ..plane, y: -plane.y, }
  }
}

///|
/// The one face of operand `operand` a face came from.
fn from_face(
  origins : Array[Array[(Int32, Int32)]],
  face : Int32,
  operand : Int32,
) -> Int32? {
  guard origins.get(face) is Some(from) else { return None }
  match from.filter(o => o.0 == operand) {
    [first, .. rest] if rest.iter().all(o => o.1 == first.1) => Some(first.1)
    _ => None
  }
}

///|
/// One side of the parting plane, drafted, with the face of the body before each of its faces
/// came from.
priv struct DraftedSide {
  shape : Shape
  from : Array[Int32?]
}

///|
fn Run::parting_draft_step(self : Run, f : Feature) -> Unit raise Failure {
  let angle = self.value_of(f.fields, "angle", Angle)
  if !(angle > 0.0 && angle < 45.0 * (@values.TAU / 2.0) / 180.0) {
    raise Invalid(
      "the draft angle must be more than 0 deg and less than 45 deg",
    )
  }
  let seat = self.plane(f, f.fields.get("plane"), 0)
  if seat.left {
    raise NotCovered("a parting draft from the plane of a face that has moved")
  }
  // The sides are named after the normal recorded when the feature was made.
  let same_way = seat.plane.normal().dot(vector_in(f.fields, "normal")) >= 0.0
  let plane = square_to_axes(
    facing(seat.plane, if same_way { 1.0 } else { -1.0 }),
  )
  let n = plane.normal()
  let at = match text_in(f.fields, "body") {
    Some(name) => {
      guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
      i
    }
    None =>
      match self.bodies.length() {
        1 => 0
        0 => raise Invalid("there is no body to draft")
        _ => raise Invalid("there are several bodies: name the one to draft")
      }
  }
  let body = self.bodies[at]
  if self.world(body) != self.document.component_transform(f.component) {
    raise NotCovered("a parting draft of a body of another component")
  }
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  if body.is_surface() {
    raise NotCovered("a parting draft of a surface")
  }
  let size = exact_size(brep)
  let on_plane = fmax(size * 1.0e-9, 1.0e-9)
  let reach = fmax(size * 1.0e-4, 1.0e-4)
  let kept : Array[Int32] = []
  for p in points_of(f, "exclude") {
    let far = face_distances(brep, p)
    let mut near = None
    for i, d in far {
      if d <= reach && !(near is Some((_, least)) && least <= d) {
        near = Some((i, d))
      }
    }
    guard near is Some((face, least)) else {
      raise Invalid(
        "Keep undrafted: no face of the body at [\{show_fixed(p.x, 3)}, \{show_fixed(p.y, 3)}, \{show_fixed(p.z, 3)}]",
      )
    }
    if far.filter(d => d <= least + 1.0e-9).length() > 1 {
      raise NotCovered("telling which face at an edge is kept undrafted")
    }
    if !kept.contains(face) {
      kept.push(face)
    }
  }
  let pull = (side : Double) => {
    ({ origin: plane.origin, direction: n.scale(side), on_plane, size, } : Pull)
  }
  let facts = pull(1.0).facts(brep)
  if !facts.any(x => x.lie is Along) {
    raise Invalid(
      if facts.any(x => x.lie is (Slanted | RoundAcross)) {
        "the body has no walls left to draft: its sides already lean away from the parting plane (drafted before?), and no planes along its normal or cylinders or cones around it remain"
      } else {
        "the body has no walls to draft: no planes along the parting plane's normal, and no cylinders or cones around it"
      },
    )
  }
  let (lo, hi) = heights_along(brep, plane)
  if lo > on_plane || hi < -on_plane {
    raise Invalid(
      "the parting plane doesn't reach the body: pick a plane through it, or on one of its faces",
    )
  }
  let method_ = f.text("method", "enlarge")
  let far = match method_ {
    "enlarge" => fmax(hi, -lo)
    "shrink" => 0.0
    _ => raise Invalid("damaged design: `method` is not one of a parting draft")
  }
  // One side with its walls drafted. `from` tells the body's face each of the side's comes from.
  let draft = (
    cut : Shape,
    from : Array[Int32?],
    side : Double,
    which : String,
    done : Array[Drafting],
  ) => {
    let walls = []
    for i, d in done {
      if d is Drafted {
        walls.push(i)
      }
    }
    if walls.is_empty() {
      return ({ shape: cut, from, } : DraftedSide)
    }
    guard cut.brep is Some(brep) else {
      raise Failure::NotCovered("`\{body.name}`, which this step works on,")
    }
    let neutral = facing(
      { ..plane, origin: plane.origin + n.scale(side * far), },
      side,
    )
    let list = walls.map(i => i.to_string()).join(",")
    let shape = self.one(
      "parting|\{f.id}|\{cut.revision}|\{list}|\{plane_key(neutral)}|\{bits(angle)}\{self.naming_key(body.name)}",
      () => {
        for at in kept_poles(brep, walls, edges_of_faces(brep)) {
          if at.on_wall && method_ == "enlarge" {
            raise Failure::Invalid(
              "can't draft \{which} with Enlarge: the kernel can't close the drafted walls around the faces kept beside them. Try Shrink",
            )
          }
          raise Failure::NotCovered(
            "drafting walls from a plane beside a ball's pole",
          )
        }
        let said = Ref("")
        let made = drafted_walls(
          brep,
          walls,
          neutral,
          n.scale(side),
          angle,
          divided_faces(cut.faces),
          "drafting walls from a plane:",
          // Whatever it refuses here, the original's own kernel may give another reason for.
          e => {
            match e {
              Refused(why) | Unsupported(why) | Broken(why) =>
                Failure::NotCovered("drafting walls from a plane: \{why}")
            }
          },
          said,
        )
        if said.val != "" {
          raise Failure::NotCovered(
            "drafting walls from a plane beside a ball's seam",
          )
        }
        let names = edited_names(
          cut,
          made.body,
          made.faces,
          self.document.format >= 29,
          f.id,
        )
        Shape::new(
          Some(made.body),
          self.names_in(body.name, names),
          origins=made.faces.map(l => l.map(i => (0, i))),
        )
      },
    )
    let from = shape.faces.mapi((i, _) => {
      from_face(shape.origins, i, 0).bind(k => from.get(k).unwrap_or(None))
    })
    ({ shape, from, } : DraftedSide)
  }
  if lo >= -on_plane || hi <= on_plane {
    // The plane lies on a face: the whole body is drafted away from it.
    let side = if hi > on_plane { 1.0 } else { -1.0 }
    let facts_here = if side > 0.0 { facts } else { pull(side).facts(brep) }
    let sorted = sort_side(facts_here, angle, kept)
    if !sorted.refused.is_empty() {
      raise Invalid(self.draft_refusal(body, sorted.refused, angle, facts))
    }
    let from = brep.faces.mapi((i, _) => Some(i))
    self.change(
      at,
      draft(body.shape, from, side, "the walls", sorted.done).shape,
    )
    return
  }
  let sides = [1.0, -1.0].map(side => {
    let cut = self.half(f, body, plane, side > 0.0, ["parting"])
    guard cut.brep is Some(half) else {
      raise Failure::Invalid("the parting plane left nothing on one side")
    }
    let from = cut.faces.mapi((i, _) => from_face(cut.origins, i, 0))
    let kept_here = []
    for i, face in from {
      if face is Some(face) && kept.contains(face) {
        kept_here.push(i)
      }
    }
    let half_pull : Pull = { ..pull(side), size: exact_size(half), }
    (cut, from, sort_side(half_pull.facts(half), angle, kept_here), side)
  })
  // A face the plane cuts is named once, for the worse of its two sides.
  let refused : Map[Int32, Undraftable] = Map([])
  let done : Map[Int32, Drafting] = Map([])
  for one in sides {
    let (_, from, sorted, _) = one
    for r in sorted.refused {
      let face = from.get(r.0).unwrap_or(None).unwrap_or(r.0)
      match refused.get(face) {
        Some(why) if why <= r.1 => ()
        _ => refused[face] = r.1
      }
    }
    for i, d in sorted.done {
      guard from.get(i) is Some(Some(face)) else { continue }
      match done.get(face) {
        Some(first) if first <= d => ()
        _ => done[face] = d
      }
    }
  }
  if !refused.is_empty() {
    let list = refused.to_array()
    list.sort_by_key(r => r.0)
    raise Invalid(self.draft_refusal(body, list, angle, facts))
  }
  let drafted = sides.map(one => {
    let which = if one.3 > 0.0 {
      "the walls on the normal side"
    } else {
      "the walls on the other side"
    }
    draft(one.0, one.1, one.3, which, one.2.done)
  })
  guard drafted is [pos, neg] else {
    raise Invalid("the parting plane left nothing on one side")
  }
  // The faces the plane cuts have a piece on each side: those are called by their side.
  let on_both = (face : Int32?) => {
    face is Some(_) && sides[0].1.contains(face) && sides[1].1.contains(face)
  }
  let parent = (face : Int32?) => {
    match face {
      Some(i) => body.shape.faces.get(i)
      None => None
    }
  }
  if is_on(f.fields, "split") {
    let taken = self.names()
    taken.remove(body.name)
    let made = []
    for k, side in drafted {
      let word = if k == 0 { "pos" } else { "neg" }
      guard side.shape.brep is Some(half) else { continue }
      let shape = self.one("parting|\{side.shape.revision}|\{word}", () => {
        let names = role_names(
          half,
          side.shape.faces,
          None,
          side.from.map(parent),
          side.from.map(i => if on_both(i) { Some(word) } else { None }),
          f.id,
        )
        Shape::new(Some(half), self.names_in(body.name, names))
      })
      let mut name = match f.body_names.get(k) {
        Some(n) if !n.trim().is_empty() => n
        _ => "\{body.name} (\{word})"
      }
      while taken.contains(name) {
        name = name + "'"
      }
      taken.insert(name)
      self.touch(name)
      made.push({
        ..body,
        name,
        shape,
        prism: None,
        feature: f.id,
        threads: [],
        threads_doubt: if body.threads.is_empty() {
          body.threads_doubt
        } else {
          Some("the threads of `\{body.name}` aren't followed onto its halves")
        },
        split_from: Some(body.name),
        separated_from: None,
      })
    }
    self.bodies = [
      ..self.bodies[:at],
      ..made,
      ..self.bodies[at + 1:].to_owned(),
    ]
    return
  }
  guard neg.shape.brep is Some(lower) else {
    raise Invalid("joining the two sides left nothing")
  }
  let joined = self.after_boolean(
    f,
    body.name,
    pos.shape,
    {
      brep: lower,
      names: neg.shape.faces,
      key: "parting|\{neg.shape.revision}",
      trace: None,
    },
    Join,
  )
  guard joined.brep is Some(whole) else {
    raise Invalid("joining the two sides left nothing")
  }
  let after = pull(1.0).faces_in_plane(whole)
  let before = pull(1.0).faces_in_plane(brep)
  let read_all = before.0 == before.1 + before.2
  let new_way = (now : Int32, was : Int32) => read_all && now > 0 && was == 0
  if after.0 > before.0 ||
    new_way(after.1, before.1) ||
    new_way(after.2, before.2) {
    let still = []
    for i, name in body.shape.faces {
      if done.get(i) is Some(NaturalDraft) {
        still.push(short_face_name(name.name))
      }
    }
    let where_ = if still.is_empty() {
      ""
    } else {
      ", where \{still.join(", ")} (left alone: axis in the parting plane) meets a wall drafted on the other side"
    }
    let try_this = if method_ == "enlarge" {
      ". Try Shrink, which keeps the walls' size at the parting line, or check the parting plane"
    } else {
      ""
    }
    raise Invalid(
      "the two sides don't meet on the same outline at the parting line: the draft would leave a step\{where_}\{try_this}",
    )
  }
  let shape = self.one("parting|\{joined.revision}", () => {
    // Each face of the join from one side alone.
    let parents : Array[FaceName?] = []
    let roles : Array[String?] = []
    for i in 0..<joined.faces.length() {
      let from = joined.origins.get(i).unwrap_or([])
      let k = if from.is_empty() {
        None
      } else if from.all(o => o.0 == 0) {
        Some((0, pos, "pos"))
      } else if from.all(o => o.0 == 1) {
        Some((1, neg, "neg"))
      } else {
        None
      }
      let mut role = None
      let mut own = None
      if k is Some((operand, side, word)) &&
        from_face(joined.origins, i, operand) is Some(j) &&
        side.from.get(j) is Some(face) &&
        on_both(face) {
        role = Some(word)
        own = parent(face)
      }
      parents.push(own)
      roles.push(role)
    }
    let names = role_names(whole, joined.faces, None, parents, roles, f.id)
    Shape::new(Some(whole), self.names_in(body.name, names))
  })
  self.change(at, shape)
}

///|
/// What is unknown to feature `f`, with the bodies to pick named where it is a body that a Parting
/// Draft's Split body changed: turned on, the body named is now its two sides; turned off, a side
/// named is the body again (`name_body_choices`). `there`: the bodies before `f`.
fn Run::body_choices(
  self : Run,
  f : Feature,
  what : String,
  there : Array[Body],
) -> String {
  guard what.strip_prefix("body `") is Some(rest) &&
    rest.strip_suffix("`") is Some(name) else {
    return what
  }
  let name = name.to_owned()
  let partings = []
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    if !g.suppressed && g.kind == "parting_draft" {
      partings.push(g)
    }
  }
  let choices = there
    .filter(b => {
      b.split_from == Some(name) && partings.any(g => g.id == b.feature)
    })
    .map(b => b.name)
  if choices.is_empty() {
    let base = match name.strip_suffix(" (pos)") {
      Some(base) => Some(base.to_owned())
      None => name.strip_suffix(" (neg)").map(base => base.to_owned())
    }
    for g in partings {
      if is_on(g.fields, "split") {
        continue
      }
      let was = match g.fields.get("body") {
        Some(String(body)) =>
          if g.body_names.contains(name) || base == Some(body) {
            Some(body)
          } else {
            None
          }
        _ => base
      }
      if was is Some(was) &&
        there.any(b => b.name == was) &&
        !choices.contains(was) {
        choices.push(was)
      }
    }
  }
  let pick = match choices {
    [] => return what
    [one] => one
    [.. rest, last] => "\{rest.to_owned().join(", ")} or \{last}"
  }
  "\{what}: Split body in Parting Draft names the bodies here; pick \{pick}"
}

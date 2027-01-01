// Fillets, chamfers and shells: which body their picks are on, and the names of the faces
// they make. Ported from `crates/doc/src/eval.rs` (`blend_bodies`, `named_body`, `blend_body`),
// `crates/doc/src/naming.rs` and `crates/doc/src/history_names.rs` (`from_origins`). The picks on a body are found, and the blends built, by `dress`.

///|
/// The faces along an edge, each once.
fn used_faces(edge : @brep.Edge) -> Array[Int32] {
  let out = []
  for use_ in edge.uses {
    if !out.contains(use_.face) {
      out.push(use_.face)
    }
  }
  out
}

///|
/// The middle between the ends of an edge.
fn edge_middle(brep : @brep.Brep, edge : Int32) -> @values.Vec3 {
  guard brep.edges.get(edge) is Some(edge) &&
    brep.vertices.get(edge.vertices.0) is Some(a) &&
    brep.vertices.get(edge.vertices.1) is Some(b) else {
    return @values.vec3_zero
  }
  (a.point + b.point).scale(0.5)
}

///|
/// The names of the faces `dress` made from `target`'s.
fn dressed_names(
  target : Shape,
  source : @brep.Brep,
  made : @dress.Dressed,
  by_place : Bool,
  feature : UInt64,
  picked? : Array[Int32],
  unfound? : (@values.Vec3) -> String,
) -> Array[FaceName] {
  let former = former_edge_names(source, target.faces)
  let blends = edge_names(source, target.faces).mapi((i, name) => {
    made_from(
      name,
      former[i],
      source.edges.get(i) is Some(edge) &&
      used_faces(edge).all(f => target.faces.get(f) is Some(n) && n.verified),
      n => "F\{feature}:blend(\{n})",
    )
  })
  let inner = target.faces.map(n => {
    made_from(n.name, n.before(), n.verified, n => "F\{feature}:inner(\{n})")
  })
  let faces = (origins, operands) => {
    derived_names(
      origins,
      operands,
      adjacent_faces(made.body),
      () => face_middles(made.body),
      by_place,
      feature,
    )
  }
  let before = first_origins(source, made)
  let blended = made.faces.filter_map(from => {
    if from is Blend(edge~, ..) {
      Some(edge)
    } else {
      None
    }
  })
  if blended.is_empty() {
    return faces(before, [target.faces, blends, inner])
  }
  let from = blend_origins(
    source,
    made,
    set_of_edges([..blended, ..picked.unwrap_or([])]),
  )
  // A band that comes from none is called after the pick it is nearest.
  let mut middles : Array[@values.Vec3] = []
  let nearest = made.faces.mapi((i, f) => {
    guard f is (Blend(..) | Corner(_)) &&
      from[i].is_empty() &&
      unfound is Some(called) else {
      return FaceName::unverified("")
    }
    if middles.is_empty() {
      middles = face_middles(made.body)
    }
    FaceName::unverified(called(middles[i]))
  })
  let origins = made.faces.mapi((i, f) => {
    if f is (Blend(..) | Corner(_)) {
      if from[i].is_empty() {
        [(3, i)]
      } else {
        from[i].map(e => (1, e))
      }
    } else {
      before[i]
    }
  })
  let names = faces(origins, [target.faces, blends, inner, nearest])
  if origins == before {
    return names
  }
  // Up to version 21 each had the name of its own edge.
  let old = faces(before, [target.faces, blends, inner])
  names.mapi((i, n) => {
    let was = old[i].before()
    let aliases = n.aliases.filter(a => !a.has_prefix(FORMER))
    {
      ..n,
      aliases: if was == n.name {
        aliases
      } else {
        [FORMER + was, ..aliases]
      },
    }
  })
}

///|
fn set_of_edges(edges : Array[Int32]) -> Array[Int32] {
  let out = Set::from_array(edges).to_array()
  out.sort()
  out
}

///|
/// Where the faces of `made` come from as their names had it up to version 21: a band from its own
/// edge, a patch where bands meet from the first of theirs.
fn first_origins(
  source : @brep.Brep,
  made : @dress.Dressed,
) -> Array[Array[(Int32, Int32)]] {
  let blended = made.faces.filter_map(from => {
    if from is Blend(edge~, ..) {
      Some(edge)
    } else {
      None
    }
  })
  made.faces.map(from => {
    match from {
      Operand(i) | Outer(i) => [(0, i)]
      Blend(edge~, ..) => [(1, edge)]
      Corner(v) => {
        let mut first = None
        for e in blended {
          if source.edges.get(e) is Some(edge) &&
            (edge.vertices.0 == v || edge.vertices.1 == v) &&
            !(first is Some(f) && f <= e) {
            first = Some(e)
          }
        }
        first.map_or([], e => [(1, e)])
      }
      Inner(i) => [(2, i)]
      _ => []
    }
  })
}

///|
/// What `dress` refuses, as this package says it.
fn dress_failure(e : @dress.DressError, doing : String) -> Failure {
  match e {
    // `KernelError::TooLarge`
    Refused(why) if why.contains("larger than the faces beside") =>
      Invalid("not supported yet: \{why}")
    Refused(why) => refused(why)
    NotCovered(why) | Broken(why) => NotCovered("\{doing} \{why}")
  }
}

///|
/// Points of a feature's list, `None` when one isn't three numbers.
fn points_in(json : Json?) -> Array[@values.Vec3]? {
  guard json is Some(Array(items)) else { return None }
  let out = []
  for item in items {
    guard item is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
      return None
    }
    out.push(@values.vec3(x, y, z))
  }
  Some(out)
}

///|
fn edge_ref(json : Json) -> @dress.EdgeRef? {
  guard json is Object(fields) &&
    points_in(
      Some(
        Json::array([
          fields.get("dir").unwrap_or(Json::null()),
          fields.get("min").unwrap_or(Json::null()),
          fields.get("max").unwrap_or(Json::null()),
        ]),
      ),
    )
    is Some([dir, min, max]) else {
    return None
  }
  Some({ dir, min, max, })
}

///|
/// The numbers of the steps that made the faces of an edge name, copies included, without those
/// that only tell a face's pieces apart (`edge_maker_ids`).
fn edge_makers(name : String) -> Set[UInt64] {
  let out : Set[UInt64] = Set([])
  let chars = name.to_array()
  let mut deep = 0
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    i += 1
    if c == '#' && chars.get(i) == Some('[') {
      deep += 1
      i += 1
    } else if deep > 0 {
      if c == '[' {
        deep += 1
      } else if c == ']' {
        deep -= 1
      }
    } else if c == 'F' {
      let digits = StringBuilder()
      while chars.get(i) is Some('0'..<='9' as d) {
        digits.write_char(d)
        i += 1
      }
      let id = @string.parse_uint64(digits.to_string()) catch { _ => 0 }
      if id > 0 {
        out.insert(id)
      }
    }
  }
  out
}

///|
/// The names of the suppressed features before `f` that made faces of an edge
/// (`suppressed_edge_makers`).
fn Run::left_out_makers(
  self : Run,
  f : Feature,
  name : String,
) -> Array[String] {
  let ids = edge_makers(name)
  let out = []
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    if g.suppressed && ids.contains(g.id) {
      out.push(g.name)
    }
  }
  out
}

///|
/// The picks of a blend whose edges went with a suppressed step, and the names of those steps:
/// they are skipped.
fn Run::left_out_picks(
  self : Run,
  f : Feature,
  picks : @dress.EdgePicks,
) -> (Set[Int32], Array[String]) raise Failure {
  let out : Set[Int32] = Set([])
  let makers : Array[String] = []
  let none = (out, makers)
  let mut some = false
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    some = some || g.suppressed
  }
  if !some || self.unsure {
    return none
  }
  let trusted = (i : Int32) => {
    match (picks.names.get(i), picks.refs.get(i)) {
      (None | Some(""), _) => None
      (Some(_), Some(r)) if !in_ref_box(r, picks.points[i]) => None
      (name, _) => name
    }
  }
  let skip = (i : Int32, by : Array[String]) => {
    out.insert(i)
    for m in by {
      if !makers.contains(m) {
        makers.push(m)
      }
    }
  }
  let count = picks.points.length()
  let body = match text_in(f.fields, "body") {
    Some(name) =>
      match self.find(name) {
        Some(i) => Some(i)
        None => {
          // the feature that made the body the step names is itself left out
          for g in self.document.features {
            if g.id == f.id {
              break
            }
            if g.suppressed &&
              g
              .names("body_names")
              .any(n => n.trim().to_owned() == name.trim().to_owned()) {
              for i in 0..<count {
                skip(i, [g.name])
              }
              if count == 0 {
                makers.push(g.name)
              }
              return (out, makers)
            }
          }
          let by = Array::makei(count, i => {
            trusted(i).map_or([], name => self.left_out_makers(f, name))
          })
          if !by.is_empty() && by.all(m => !m.is_empty()) {
            for i, m in by {
              skip(i, m)
            }
          }
          return (out, makers)
        }
      }
    None => if self.bodies.length() == 1 { Some(0) } else { None }
  }
  for i in 0..<count {
    guard trusted(i) is Some(name) else { continue }
    let by = self.left_out_makers(f, name)
    if by.is_empty() {
      continue
    }
    let lost = match body {
      Some(b) =>
        match EdgeTable::of(self.bodies[b].shape, makers=self.makers()) {
          Some(table) =>
            overhearing(() => table.locate(name, picks.points[i])).0 is Gone
          None => false
        }
      None => {
        let mut lost = true
        for b in self.bodies {
          match EdgeTable::of(b.shape, makers=self.makers()) {
            Some(table) =>
              lost = lost &&
                overhearing(() => table.locate(name, picks.points[i])).0 is Gone
            None => lost = false
          }
        }
        lost
      }
    }
    if lost {
      skip(i, by)
    }
  }
  (out, makers)
}

///|
/// The body each of a blend's picks is on (`blend_bodies`), and what it says of picks on
/// edges of several.
fn Run::blend_bodies(
  self : Run,
  f : Feature,
  picks : @dress.EdgePicks,
) -> (Array[Int32], Array[String]) raise Failure {
  let count = picks.points.length()
  if field(f.fields, "body") is Some(String(name)) {
    guard self.find(name) is Some(i) else {
      if self.unsure {
        raise NotCovered("what it needs from an earlier step")
      }
      raise Unknown("body `\{name}`")
    }
    return (Array::make(count, i), [])
  }
  if self.bodies.length() == 1 {
    return (Array::make(count, 0), [])
  }
  if picks.names.all(n => n == "") {
    if self.bodies.is_empty() {
      raise Invalid("there is no body")
    }
    return self.bodies_under(picks.points)
  }
  let out = []
  for i, p in picks.points {
    let stored = picks.names.get(i).unwrap_or("")
    if stored == "" {
      raise NotCovered("edges picked partly without names")
    }
    if picks.refs.get(i) is Some(r) && !in_ref_box(r, p) {
      raise reselect(f, stored)
    }
    guard self.named_body(f, stored, p) is Some(k) else {
      raise reselect(f, stored)
    }
    out.push(k)
  }
  (out, [])
}

///|
const BETWEEN_EDGES = "a pick as near to an edge of one body as to one of another (pick the edge again)"

///|
/// The bodies whose edges run through these points (`body_on_edge_noted`).
fn Run::bodies_under(
  self : Run,
  points : Array[@values.Vec3],
) -> (Array[Int32], Array[String]) raise Failure {
  let out = []
  let notes = []
  for p in points {
    let near : Array[(Int32, Double)] = []
    for i, body in self.bodies {
      guard body.shape.brep is Some(brep) else {
        raise NotCovered("an edge that may be on a body not rebuilt")
      }
      if !may_reach(brep, p) {
        continue
      }
      let mut d = @double.infinity
      for edge in brep.edges {
        d = fmin(d, edge_distance(edge, p))
      }
      if d <= exact_size(brep) * 0.05 + 1.0e-3 {
        near.push((i, d))
      }
    }
    let mut best = None
    for one in near {
      if !(best is Some((_, d)) && d <= one.1) {
        best = Some(one)
      }
    }
    guard best is Some((chosen, least)) else {
      raise NotCovered("an edge that is on no body now")
    }
    // Off every edge, as where a cut has taken the picked one, rounding would tell.
    let near_enough = 1.0e-9 * (1.0 + p.len())
    if least > 1.0e-6 &&
      near.any(n => n.0 != chosen && n.1 != least && n.1 - least <= near_enough) {
      raise NotCovered(BETWEEN_EDGES)
    }
    let first = self.bodies[chosen].name
    let names = near
      .filter(n => n.1 <= 2.0 * least + 1.0e-3 && n.0 != chosen)
      .map(n => self.bodies[n.0].name)
    if names is [.. others, last] {
      let others = [first, ..others]
      notes.push(
        "[\{shown(p.x)}, \{shown(p.y)}, \{shown(p.z)}] lies on edges of \{others.length() + 1} bodies, \{others.join(", ")} and \{last}: `\{first}` is blended; name the one to blend with `body`",
      )
    }
    out.push(chosen)
  }
  (out, notes)
}

///|
/// Whether an edge of `brep` can come near `p`: not when all are straight and `p` is far
/// from the box of their ends.
fn may_reach(brep : @brep.Brep, p : @values.Vec3) -> Bool {
  if brep.edges.any(e => !(e.curve is Line(..))) {
    return true
  }
  let box = curve_box(brep).grown(0.0)
  let box = box.grown(box.size() * 0.05 + 1.0e-3)
  !box.apart({ lo: p, hi: p, })
}

///|
/// The edges between each face a fillet picks and its neighbours, by their middles, on the
/// body the face is on.
fn Run::edges_of_faces(
  self : Run,
  f : Feature,
) -> Array[(Int32, Array[@values.Vec3])] raise Failure {
  let out = []
  if field(f.fields, "faces") is None {
    return out
  }
  guard points_in(f.fields.get("faces")) is Some(faces) else {
    raise Invalid("damaged design: `faces` is not a list of points")
  }
  if faces.is_empty() {
    return out
  }
  let names = f.names("face_names")
  let on = text_in(f.fields, "body")
  let finder = FaceFinder::new(self, f)
  for slot, at in faces {
    guard names.get(slot) is Some(name) && name != "" else {
      raise NotCovered("rounding a face picked without a name")
    }
    let name = face_written_now(name)
    let hits = []
    for i, body in self.bodies {
      if on is Some(on) && on != body.name {
        continue
      }
      if finder.locate(Some(i), name, at) is At(b, face) && b == i {
        hits.push((i, face))
      }
    }
    match hits {
      [(i, face)] => {
        let table = finder.table(i)
        let middles = []
        // A round wall in halves is one face, without the seams between them.
        let halves = finder.halves(i, face)
        for edge, sides in table.sides {
          if sides.length() > 1 &&
            sides.any(k => halves.contains(k)) &&
            !sides.all(k => halves.contains(k)) {
            middles.push(edge_middle(table.brep, edge))
          }
        }
        out.push((i, middles))
      }
      [] => {
        if finder.unsure(name) {
          raise NotCovered("finding the face `\{elided(name)}` again")
        }
        if finder.locate(None, name, at) is Gone {
          raise reselect(f, names[slot])
        }
        raise Invalid("fillet face no longer exists")
      }
      _ =>
        raise Invalid("fillet face is shared by several bodies: name its body")
    }
  }
  out
}

///|
/// Whether a fillet sweeps its rounds about the sharp side edges where they turn. Before format
/// 80 `auto` meant that; the original saves `swept` in its place when it opens such a design
/// (`crates/doc/src/format/v80/fillet-auto-mitres-first.rs`).
fn Run::sweeps(self : Run, f : Feature) -> Bool {
  guard f.kind == "fillet" else { return false }
  match f.text("turn", "mitre") {
    "swept" => true
    "auto" => self.design.format < 80
    _ => false
  }
}

///|
fn Run::blend_step(self : Run, f : Feature) -> Unit raise Failure {
  let round = f.kind == "fillet"
  for name in ["style", "corner", "setbacks", "edge_radii"] {
    match field(f.fields, name) {
      None | Some(False) | Some(Array([])) => ()
      Some(Object({ "type": String("constant" | "chord" | "curvature"), .. })) if name ==
        "style" => ()
      Some(String("rolling")) if name == "corner" => ()
      _ => raise NotCovered("a \{f.kind} with `\{name}`")
    }
  }
  guard points_in(f.fields.get("edges")) is Some(points) else {
    raise Invalid("damaged design: `edges` is not a list of points")
  }
  let by_face = if round { self.edges_of_faces(f) } else { [] }
  if points.is_empty() && by_face.is_empty() {
    raise Invalid("no edges selected")
  }
  let size = self.length_of(f, if round { "radius" } else { "distance" })
  let side = if round {
    @dress.ChamferSide::Equal
  } else if field(f.fields, "distance2") is Some(_) {
    Distance(self.length_of(f, "distance2"))
  } else if field(f.fields, "angle") is Some(_) {
    Angle(self.value_of(f.fields, "angle", Angle))
  } else {
    Equal
  }
  let refs = []
  for json in list_in(f.fields, "edge_refs") {
    guard edge_ref(json) is Some(r) else {
      raise Invalid("damaged design: `edge_refs` is not whole")
    }
    refs.push(r)
  }
  let picks : @dress.EdgePicks = { points, refs, names: f.names("edge_names"), }
  let (left_out, makers) = self.left_out_picks(f, picks)
  let suppressed = {
    let list = makers.map(n => "`\{n}`").join(", ")
    "\{list} \{if makers.length() == 1 { "is" } else { "are" }} suppressed"
  }
  let keep = Array::makei(points.length(), i => i).filter(i => {
    !left_out.contains(i)
  })
  if !makers.is_empty() && keep.is_empty() && by_face.is_empty() {
    raise Invalid("nothing to blend: \{suppressed}")
  }
  let points = keep.map(i => points[i])
  let refs = if refs.length() == picks.points.length() {
    keep.map(i => refs[i])
  } else {
    refs
  }
  let picks : @dress.EdgePicks = {
    points,
    refs,
    names: if picks.names.length() == picks.points.length() {
      keep.map(i => picks.names[i])
    } else {
      picks.names
    },
  }
  let (on, notes) = if points.is_empty() {
    ([], [])
  } else {
    self.blend_bodies(f, picks)
  }
  if !left_out.is_empty() {
    notes.push("\{left_out.length()} edge reference(s) skipped: \{suppressed}")
  }
  let from = on.map(i => self.bodies[i].shape)
  self.sources[f.id] = Blend({
    // Where the edges it rounds are now, which is asked only of a feature that is copied.
    points: () => {
      if !by_face.is_empty() {
        raise Failure::NotCovered("copies of a round of a face's edges")
      }
      if style_of(f) != Constant {
        raise Failure::NotCovered(
          "copies of a round by its chord or smooth to the second order",
        )
      }
      // Those on smooth edges were skipped, and are not copied.
      let sharp = (k : Int32, at : Array[@values.Vec3]) => {
        match from[k].brep {
          Some(brep) => at.filter(p => smooth_pick(brep, p) is None)
          None => at
        }
      }
      if picks.names.all(n => n == "") {
        let found = []
        for k, p in points {
          found.append(sharp(k, [p]))
        }
        return found
      }
      let found = []
      for k, p in points {
        guard EdgeTable::of(from[k]) is Some(table) else {
          raise Failure::NotCovered("a body this step works on")
        }
        let one : @dress.EdgePicks = {
          points: [p],
          refs: if refs.length() == points.length() {
            [refs[k]]
          } else {
            []
          },
          names: [picks.names.get(k).unwrap_or("")],
        }
        found.append(sharp(k, self.named_edges(f, one, table).0))
      }
      found
    },
    size,
    side,
    flip: is_on(f.fields, "flip"),
    chain: !(f.fields.get("tangent_chain") is Some(False)),
  })
  let flip = is_on(f.fields, "flip")
  let chain = !(f.fields.get("tangent_chain") is Some(False))
  let allow_nearest = field(f.fields, "body") is Some(_) ||
    self.bodies.length() == 1
  let alone = Set::from_array([..on, ..by_face.map(m => m.0)]).length() == 1
  // All the bodies as they were before this step.
  let saved = self.saved_round(f, size)
  for key in self.used_radii.keys().collect() {
    if key.0 == f.id && (saved is None || !on.contains(key.1)) {
      self.used_radii.remove(key)
    }
  }
  // the picks on body `i`, and the edges of its picked faces
  let part = (i : Int32) => {
    let more = by_face
      .filter(m => m.0 == i)
      .fold(init=[], (all, m) => [..all, ..m.1])
    let own = Array::makei(points.length(), k => k).filter(k => on[k] == i)
    let of = {
      let picked = (k : Int32) => points[k]
      let named = picks.names.any(n => n != "")
      let picks : @dress.EdgePicks = {
        points: own.map(picked),
        refs: if refs.length() == points.length() {
          own.map(k => refs[k])
        } else {
          []
        },
        names: if named {
          own.map(k => picks.names.get(k).unwrap_or(""))
        } else {
          []
        },
      }
      picks
    }
    (of, more)
  }
  // how many edges it rounds in all, where they are of several bodies
  let count = if saved is Some(_) && !alone {
    let mut n = 0
    for i in Set::from_array([..on, ..by_face.map(m => m.0)]) {
      let target = self.bodies[i]
      guard target.shape.brep is Some(brep) else {
        raise NotCovered("`\{target.name}`, which this step works on,")
      }
      let (of, more) = part(i)
      let of = self.picks_on(f, target, brep, of, more, alone, [])
      n += @dress.count_edges(
        brep,
        of,
        face_names=target.shape.faces.map(n => n.name),
        allow_nearest~,
        tangent_chain=chain,
      ) catch {
        e => raise dress_failure(e, "rounding")
      }
    }
    Some(n)
  } else {
    None
  }
  let made : Array[(Int32, Shape)] = []
  for i in [..on, ..by_face.map(m => m.0)] {
    if made.any(m => m.0 == i) {
      continue
    }
    let (of, more) = part(i)
    let target = self.bodies[i]
    guard target.shape.brep is Some(brep) else {
      raise NotCovered("`\{target.name}`, which this step works on,")
    }
    let shape = self.one(
      "blend|\{f.id}|\{style_name(f)}|\{f.text("fit", "exact")}|\{f.text("overflow", "roll_past")}|\{i}|\{target.shape.revision}|\{bits(size)}|\{debug_side(side)}|\{flip}|\{chain}|\{self.sweeps(f)}|\{allow_nearest}\{alone}|\{of.points.map(vec_key).join(",")}|\{more.map(vec_key).join(",")}\{self.naming_key(target.name)}\{if saved is Some(_) { "|saved" } else { "" }}",
      () => {
        self.blended(
          f,
          target,
          brep,
          of,
          more,
          size,
          side,
          flip,
          chain,
          allow_nearest,
          alone,
          saved.map(s => (s, i)),
          count?,
        )
      },
    )
    if shape.said != "" {
      notes.push(shape.said)
    }
    made.push((i, shape))
  }
  if made.all(m => !self.bodies[m.0].differs()) {
    self.notes.append(notes)
  }
  for m in made {
    self.change(m.0, m.1)
  }
}

///|
fn style_name(f : Feature) -> String {
  match style_of(f) {
    Constant => ""
    Chord => "chord"
    Curvature => "curvature"
  }
}

///|
/// A fillet's `style`; a chamfer has none.
fn style_of(f : Feature) -> @dress.FilletStyle {
  match field(f.fields, "style") {
    Some(Object({ "type": String("chord"), .. })) => Chord
    Some(Object({ "type": String("curvature"), .. })) => Curvature
    _ => Constant
  }
}

///|
/// Whether a radius that doesn't fit is refused (`FilletFit::Exact`), not reduced or tapered.
fn fits_exactly(f : Feature) -> Bool {
  !(f.text("fit", "exact") is ("reduce" | "taper"))
}

///|
/// The radii fillet `f`, which asks for `size`, was saved with: those the design has for it, and
/// those of its file's cache, taken when it is opened for the bodies it has then.
fn Run::saved_round(
  self : Run,
  f : Feature,
  size : Double,
) -> SavedRound? raise Failure {
  guard f.kind == "fillet" &&
    f.text("fit", "exact") is "reduce" &&
    style_of(f) == Constant else {
    return None
  }
  if self.saved_radii.get(f.id) is Some(saved) {
    return Some(saved)
  }
  let told = match field(f.fields, "saved_radii") {
    None | Some(Array([])) => None
    Some(value) => {
      guard @dress.SavedRadii::from_json(value) is Some(radii) else {
        raise NotCovered("a fillet whose saved sizes can't be read")
      }
      Some(radii)
    }
  }
  if self.rounds_in_file.get(f.id) is Some(round) {
    let current = round.by == "0.70.0"
    // (what the design has goes before what this version found)
    let before = if current { None } else { told }
    if !(current && told is Some(_)) &&
      @dress.SavedRadii::recorded(
        self.bodies.filter_map(b => b.shape.brep),
        round.edges.map(e => {
          let at : @values.Vec3 = { x: e.0.0, y: e.0.1, z: e.0.2, }
          (at, e.1)
        }),
        size,
        before?,
      )
      is Some(radii) {
      let saved = { radii, current, }
      self.saved_radii[f.id] = saved
      return Some(saved)
    }
  }
  told.map(radii => { radii, current: false, })
}

///|
/// The edges of `target` a blend is for: its picks there and `more`, those of picked faces, without
/// the smooth ones. What there is to say of them goes to `notes`.
fn Run::picks_on(
  self : Run,
  f : Feature,
  target : Body,
  brep : @brep.Brep,
  picks : @dress.EdgePicks,
  more : Array[@values.Vec3],
  alone : Bool,
  notes : Array[String],
) -> @dress.EdgePicks raise Failure {
  let picks = if picks.names.is_empty() {
    picks
  } else {
    guard EdgeTable::of(target.shape, makers=self.makers()) is Some(table) else {
      raise NotCovered("`\{target.name}`, which this step works on,")
    }
    let (points, said) = self.named_edges(f, picks, table)
    notes.append(said)
    @dress.EdgePicks::at(points)
  }
  let picks = if more.is_empty() {
    picks
  } else {
    if !picks.refs.is_empty() {
      raise NotCovered("edges picked partly without names")
    }
    let points = picks.points.copy()
    for p in more {
      if !points.contains(p) {
        points.push(p)
      }
    }
    @dress.EdgePicks::at(points)
  }
  if picks.names.is_empty() {
    let (points, said) = without_smooth(brep, picks.points, alone)
    if said is Some(said) {
      notes.push(said)
      if !picks.refs.is_empty() {
        raise NotCovered("edges picked partly without names")
      }
      @dress.EdgePicks::at(points)
    } else {
      picks
    }
  } else {
    picks
  }
}

///|
/// Body `target`, which is several pieces apart, with the edges at `points` rounded or chamfered:
/// `blend` works on each piece that has any, and the others stay.
fn blended_apart(
  f : Feature,
  target : Body,
  brep : @brep.Brep,
  points : Array[@values.Vec3],
  notes : Array[String],
  blend : (Body, @brep.Brep, @dress.EdgePicks) -> Shape raise Failure,
) -> Shape raise Failure {
  let doing = "a \{f.kind} on a body in several pieces"
  let lumps = @boolean.lumps(brep) catch { _ => raise NotCovered(doing) }
  let picked : Array[Array[@values.Vec3]] = Array::makei(lumps.length(), _ => [])
  for p in points {
    let mut near = (@double.infinity, 0)
    let apart = lumps.map(lump => {
      lump.brep.edges.fold(init=@double.infinity, (least, edge) => {
        fmin(least, edge_distance(edge, p))
      })
    })
    for k, d in apart {
      if d < near.0 {
        near = (d, k)
      }
    }
    if apart
      .mapi((k, d) => (k, d))
      .any(one => one.0 != near.1 && one.1 - near.0 <= 1.0e-9 * (1.0 + p.len())) {
      raise NotCovered(BETWEEN_EDGES)
    }
    picked[near.1].push(p)
  }
  let names = []
  let records = lumps.mapi((k, lump) => {
    let faces = lump.faces.map(i => {
      guard target.shape.faces.get(i) is Some(name) else {
        raise Failure::NotCovered(doing)
      }
      name
    })
    if picked[k].is_empty() {
      names.append(faces)
      return lump.brep
    }
    let shape = Shape::new(Some(lump.brep), faces)
    let made = blend(
      { ..target, shape, },
      lump.brep,
      @dress.EdgePicks::at(picked[k]),
    )
    guard made.brep is Some(brep) else { raise Failure::NotCovered(doing) }
    if made.said != "" {
      notes.push(made.said)
    }
    names.append(made.faces)
    brep
  })
  let whole = @boolean.compound(records) catch { _ => raise NotCovered(doing) }
  Shape::new(
    Some(whole.brep),
    whole.faces.map(i => {
      guard names.get(i) is Some(name) else { raise Failure::NotCovered(doing) }
      name
    }),
    said=notes.join("; "),
  )
}

///|
/// Body `target` with the picked edges rounded or chamfered. `as_kept`: `size` is one another round
/// was saved with, of which this is a copy.
fn Run::blended(
  self : Run,
  f : Feature,
  target : Body,
  brep : @brep.Brep,
  picks : @dress.EdgePicks,
  more : Array[@values.Vec3],
  size : Double,
  side : @dress.ChamferSide,
  flip : Bool,
  chain : Bool,
  allow_nearest : Bool,
  alone : Bool,
  saved : (SavedRound, Int32)?,
  count? : Int32,
  as_kept~ : Bool = false,
) -> Shape raise Failure {
  // A lone blend wider than a face beside its edge ends on that face's far edge, unless its
  // size may be changed to fit.
  let keep_edges = f.text("overflow", "roll_past") is "keep_edges" &&
    fits_exactly(f)
  let notes = []
  let picks = self.picks_on(f, target, brep, picks, more, alone, notes)
  if material_regions(brep) > 1 &&
    saved is None &&
    picks.names.is_empty() &&
    picks.refs.is_empty() {
    return blended_apart(f, target, brep, picks.points, notes, (
      target,
      brep,
      picks,
    ) => {
      self.blended(
        f,
        target,
        brep,
        picks,
        [],
        size,
        side,
        flip,
        chain,
        allow_nearest,
        alone,
        None,
        count?,
        as_kept~,
      )
    })
  }
  let face_names = target.shape.faces.map(n => n.name)
  let sweep = self.sweeps(f) &&
    (@dress.turns_to_sweep(
      brep,
      picks,
      face_names~,
      allow_nearest~,
      tangent_chain=chain,
    ) catch {
      e => raise dress_failure(e, "rounding")
    })
  // the radii it was saved with, while it rounds the same
  let kept = match saved {
    None => None
    Some((saved, i)) => {
      let kept = saved.radii.radii_for(
        brep,
        picks,
        size,
        count?,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
      ) catch {
        e => raise dress_failure(e, "rounding")
      }
      match kept {
        Some(radii) => self.used_radii[(f.id, i)] = radii
        None => self.used_radii.remove((f.id, i))
      }
      kept
    }
  }
  if sweep && !(style_of(f) is Constant && kept is None) {
    raise NotCovered("a fillet that sweeps its turns")
  }
  let made = try {
    let style = style_of(f)
    if sweep {
      @dress.fillet_swept(
        brep,
        picks,
        size,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
      )
    } else if f.kind == "fillet" && style != Constant {
      // the original gives these no fit and no far edge to keep
      @dress.fillet(
        brep,
        picks,
        size,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
        style~,
      )
    } else if f.kind == "fillet" &&
      f.text("fit", "exact") is "reduce" &&
      saved is Some((saved, _)) &&
      kept is Some(radii) {
      @dress.fillet_at(
        brep,
        picks,
        radii,
        size,
        current=saved.current,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
      )
    } else if saved is Some((saved, _)) && !saved.current {
      saved.radii.fit_again(
        brep,
        picks,
        size,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
      )
    } else if f.kind == "fillet" && f.text("fit", "exact") is "reduce" {
      @dress.fillet_to_fit(
        brep,
        picks,
        size,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
      )
    } else if f.kind == "fillet" && f.text("fit", "exact") is "taper" {
      @dress.fillet_tapered(
        brep,
        picks,
        size,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
      )
    } else if f.kind == "fillet" {
      @dress.fillet(
        brep,
        picks,
        size,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
        keep_edges~,
        rounds=target.shape.rounds,
      )
    } else {
      @dress.chamfer(
        brep,
        picks,
        size,
        side~,
        flip~,
        face_names~,
        allow_nearest~,
        tangent_chain=chain,
        keep_edges~,
        exact_walls=self.exact_walls(f, target.name),
      )
    }
  } catch {
    // The original goes on to look for the radii that fit.
    Refused(why) | NotCovered(why) if f.kind == "fillet" &&
      !fits_exactly(f) &&
      why.contains("larger than the faces beside") =>
      raise NotCovered("a fillet whose radius doesn't fit and is to be made to")
    e =>
      raise dress_failure(
        e,
        if f.kind == "fillet" {
          "rounding"
        } else {
          "chamfering"
        },
      )
  }
  if f.kind == "chamfer" {
    self.refuse_straight_splines(target, brep, made)
  }
  let made = { ..made, body: loose_shells(made.body, "a \{f.kind}"), }
  // A strip no wider than the tolerances of two vertices: the original takes the blend at its
  // limit there, where the strip is gone.
  // At a size it was saved with it is there, and one there before is no matter of this blend.
  let strips = (b : @brep.Brep) => {
    b.edges
    .filter(e => {
      e.vertices.0 != e.vertices.1 &&
      b.vertices.get(e.vertices.0) is Some(p) &&
      b.vertices.get(e.vertices.1) is Some(q) &&
      (p.point - q.point).len() <= 5.0e-5
    })
    .length()
  }
  let narrow = kept is None &&
    !as_kept &&
    strips(made.body) > 0 &&
    strips(made.body) > strips(brep)
  if narrow {
    raise NotCovered("a \{f.kind} that leaves a strip next to nothing wide")
  }
  // A round made to fit stops short of a cavity (`with_voids_kept`).
  if f.kind == "fillet" &&
    !fits_exactly(f) &&
    made.body.shells.length() != brep.shells.length() {
    raise NotCovered("a fillet whose radius doesn't fit and is to be made to")
  }
  if made.warning != "" {
    notes.push(made.warning)
  }
  let points = points_in(f.fields.get("edges")).unwrap_or([])
  let saved = f.names("edge_names")
  // Where these can't be told, as beside earlier rounds, the bands go by the edges they took up.
  let picked = @dress.blended_edges(
    brep,
    picks,
    face_names~,
    allow_nearest~,
    tangent_chain=chain,
  ) catch {
    _ => []
  }
  let names = dressed_names(
    target.shape,
    brep,
    made,
    self.document.format >= 29,
    f.id,
    picked~,
    unfound=c => {
      let mut k = 0
      for i, p in points {
        if p.dist(c) < points[k].dist(c) {
          k = i
        }
      }
      let edge = saved.get(k).unwrap_or(k.to_string())
      "F\{f.id}:blend(\{edge})"
    },
  )
  Shape::new(
    Some(made.body),
    self.names_in(target.name, names),
    said=notes.join("; "),
    rounds=if f.kind == "fillet" && style_of(f) == Constant && fits_exactly(f) {
      made.rounds_on_record(target.shape.rounds)
    } else {
      []
    },
  )
}

///|
fn debug_side(side : @dress.ChamferSide) -> String {
  match side {
    Equal => "="
    Distance(d) => "d\{bits(d)}"
    Angle(a) => "a\{bits(a)}"
  }
}

///|
/// The body a shell's picks are on (`body_at`), and the picks as they are looked for on it: the
/// one the first pick is nearest, whatever body its name is of; of bodies as near, the first.
fn Run::shelled_body(
  self : Run,
  f : Feature,
  picks : @dress.FacePicks,
) -> (Int32, @dress.FacePicks) raise Failure {
  if field(f.fields, "body") is Some(String(name)) {
    guard self.find(name) is Some(i) else {
      if self.unsure {
        raise NotCovered("what it needs from an earlier step")
      }
      raise Unknown("body `\{name}`")
    }
    return (i, picks)
  }
  if self.bodies.length() == 1 {
    return (0, picks)
  }
  if picks.points.is_empty() {
    raise Invalid("a shell that opens no face needs the body named")
  }
  let finder = FaceFinder::new(self, f)
  let mut found : Int32? = None
  let mut there = true
  for k, p in picks.points {
    let name = picks.names.get(k).unwrap_or("")
    let on = []
    for i, body in self.bodies {
      if name != "" && body.shape.faces.any(n => n.name == name) {
        on.push(i)
      }
    }
    guard on is [i] else {
      raise NotCovered("faces it can't tell the one body of")
    }
    // A pick off its face is moved onto it first, which isn't done here.
    let table = finder.table(i)
    let mine = []
    for j, n in self.bodies[i].shape.faces {
      if n.name == name {
        mine.push(j)
      }
    }
    if finder.on(i, mine, p, saved_reach).is_empty() {
      if found is Some(b) && b != i {
        raise NotCovered("faces it can't tell the one body of")
      }
      let mut near = false
      for other in 0..<self.bodies.length() {
        if other != i &&
          self.bodies[other].shape.brep is Some(brep) &&
          !outer_box(brep).apart(outer_box(table.brep)) {
          near = true
        }
      }
      if near {
        raise NotCovered("faces it can't tell the one body of")
      }
      found = Some(i)
      continue
    }
    let body = match found {
      Some(b) => b
      None => self.body_nearest(finder, p)
    }
    found = Some(body)
    if body != i {
      there = false
      if !face_distances(finder.table(body).brep, p).any(d => {
          d <= saved_reach(finder.table(body).size)
        }) {
        raise NotCovered("faces it can't tell the one body of")
      }
    }
  }
  (found.unwrap_or(0), if there { picks } else { { ..picks, names: [], } })
}

///|
fn Run::shell_step(self : Run, f : Feature) -> Unit raise Failure {
  let thickness = self.length_of(f, "thickness")
  guard points_in(f.fields.get("faces")) is Some(points) else {
    raise Invalid("damaged design: `faces` is not a list of points")
  }
  let tangent_chain = is_on(f.fields, "tangent_chain")
  let picks : @dress.FacePicks = { points, names: f.names("face_names"), }
  if picks.names.iter().find_first(n => n.has_prefix("?")) is Some(name) {
    raise reselect(f, name)
  }
  let (i, picks) = self.shelled_body(f, picks)
  let found = self.named_picks(f, i, picks.points, picks.names)
  let direction = f.text("direction", "")
  let finder = FaceFinder::new(self, f)
  for k, p in picks.points {
    if found.get(k) is Some(None) {
      finder.within_kernel_reach(i, p)
      finder.single(i, p)
    }
  }
  let picks : @dress.FacePicks = {
    ..picks,
    names: found.map(one => {
      match one {
        Some(face) => "\{self.bodies[i].name}:face:\{face}"
        None => ""
      }
    }),
  }
  let target = self.bodies[i]
  guard target.shape.brep is Some(brep) else {
    raise NotCovered("`\{target.name}`, which this step works on,")
  }
  let shape = self.one(
    "shell|\{f.id}|\{target.shape.revision}|\{bits(thickness)}|\{direction}|\{tangent_chain}\{self.naming_key(target.name)}",
    () => {
      let made = @dress.shell(
        brep,
        picks,
        thickness,
        side=@dress.ShellSide::parse(direction),
        face_names=target.shape.faces.map(n => n.name),
        tangent_chain~,
      ) catch {
        e => raise dress_failure(e, "hollowing")
      }
      let (body, from) = split_islands(made.body)
      let made = {
        ..made,
        body: loose_shells(body, "a shell"),
        faces: from.filter_map(i => made.faces.get(i)),
      }
      let (inwards, outwards) = match direction {
        "both" => (thickness * 0.5, thickness * 0.5)
        "outside" => (0.0, thickness)
        _ => (thickness, 0.0)
      }
      check_hollow(brep, made.body, points, inwards~, outwards~)
      let names = dressed_names(
        target.shape,
        brep,
        made,
        self.document.format >= 29,
        f.id,
      )
      Shape::new(
        Some(made.body),
        self.names_in(target.name, names),
        said=made.warning,
      )
    },
  )
  if shape.said != "" && !target.differs() {
    self.notes.push(shape.said)
  }
  self.change_cut(f, i, shape)
}

// Direct editing: Offset Face, Delete Face, Transform Face, Draft and Split Face. Ported from
// their arms of `eval_feature_kind`, `with_named_face_points`, `body_at`, `deleted_faces`,
// `FaceMotion`, `split_piece_roles`, `split_face_direction` and the copies of face edits of
// `crates/doc/src/eval.rs`; `locate_in`, `locate_face_on_body`, `locate_owned_face`,
// `whole_split_face_points`, `resuffixed_face`, `unqualified_piece` and `replaced_side_line` of
// `crates/doc/src/name_lookup.rs`; `split_pieces`, `former_pieces`, `rank_kept`, `piece_overlap`
// and `qualifier_status` of `crates/doc/src/history_names.rs`; `curve_chains` of
// `crates/doc/src/eval_surface.rs`.
//
// A piece's former name (`FaceInfo::former`) is kept among its synonyms: it is the one synonym
// with the stem of its own name.

///|
/// The faces a step works on, all on one body.
priv struct PickedFaces {
  body : Int32
  /// Each once, in the order picked, with the other halves of round walls.
  faces : Array[Int32]
  /// The pick of each.
  at : Array[@values.Vec3]
  /// The number of the picked face each is, or is a half of.
  which : Array[Int32]
}

///|
/// The bodies' names and faces, as a step looks its picks up.
priv struct FaceFinder {
  run : Run
  f : Feature
  tables : Map[Int32, EdgeTable]
  /// Names saved before a copy could split the faces they name.
  plain : Bool
}

///|
/// What a saved face name finds: a face of a body, or why it finds none.
priv enum FaceLookup {
  At(Int32, Int32)
  /// Several faces answer to it as well.
  Several
  Gone
}

///|
fn FaceFinder::new(run : Run, f : Feature) -> FaceFinder {
  { run, f, tables: Map([]), plain: run.plain_names(f), }
}

///|
/// Whether a step's face names were saved before a copy could split the faces they name: designs
/// of before format 76 are marked so when they are opened (`plain-face-names`).
fn Run::plain_names(_ : Run, f : Feature) -> Bool {
  is_on(f.fields, "plain_face_names")
}

///|
fn FaceFinder::table(
  self : FaceFinder,
  body : Int32,
) -> EdgeTable raise Failure {
  if self.tables.get(body) is Some(table) {
    return table
  }
  guard EdgeTable::of(self.run.bodies[body].shape, makers=self.run.makers())
    is Some(table) else {
    raise NotCovered(
      "`\{self.run.bodies[body].name}`, which this step works on,",
    )
  }
  self.tables[body] = table
  table
}

///|
/// How far `p` is from each face of a body.
fn face_distances(
  brep : @brep.Brep,
  p : @values.Vec3,
) -> Array[Double] raise Failure {
  @faces.distances(brep, p) catch {
    e => raise faces_failure(e, "finding a picked face:")
  }
}

///|
/// A body made ready for `far_from`.
fn skin_of(brep : @brep.Brep) -> @faces.Nearness raise Failure {
  @faces.Nearness::of(brep) catch {
    e => raise faces_failure(e, "finding a picked face:")
  }
}

///|
/// `face_distances` of one point of many.
fn far_from(
  skin : @faces.Nearness,
  p : @values.Vec3,
) -> Array[Double] raise Failure {
  skin.distances(p) catch {
    e => raise faces_failure(e, "finding a picked face:")
  }
}

///|
/// Which of a body's `faces` the point lies on, within `reach`.
fn FaceFinder::on(
  self : FaceFinder,
  body : Int32,
  faces : Array[Int32],
  p : @values.Vec3,
  reach : (Double) -> Double,
) -> Array[Int32] raise Failure {
  let table = self.table(body)
  let far = face_distances(table.brep, p)
  let reach = reach(table.size)
  faces.filter(i => far.get(i) is Some(d) && d <= reach)
}

///|
/// How near a pick lies to a face it is on.
fn on_reach(size : Double) -> Double {
  fmax(size * 1.0e-3, 1.0e-3)
}

///|
/// How far from its face a pick may lie for Offset Face, Transform Face, Draft and Shell
/// (`exact_pick_reach`).
fn kernel_reach(size : Double) -> Double {
  2.0 * (size * 1.0e-3 + 1.0e-6)
}

///|
/// Refuses a pick farther from the body than `kernel_reach`.
fn FaceFinder::within_kernel_reach(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
) -> Unit raise Failure {
  let table = self.table(body)
  let near = face_distances(table.brep, p).fold(init=@double.infinity, fmin)
  guard near <= kernel_reach(table.size) else {
    raise Kernel("no face at \{p}")
  }
}

///|
/// How near a saved pick lies to the face it was made on.
fn saved_reach(size : Double) -> Double {
  fmax(size * 1.0e-7, 1.0e-6)
}

///|
/// Whether a piece's name holds the role a Split Face gave it, or a Fold (`is_piece_role`).
fn is_piece_role(name : String) -> Bool {
  guard name.strip_prefix("F") is Some(rest) &&
    rest.split_once(":") is Some((id, role)) else {
    return false
  }
  all_digits(id) && (role.has_prefix("split:") || role.has_prefix("fold:"))
}

///|
/// The roles in a face's name that tell which piece of a divided face it is, sorted.
fn piece_roles(name : String) -> Array[String] {
  let (_, around, _) = split_piece(instance_suffix(name).0)
  let out = around.filter(is_piece_role)
  out.sort()
  out
}

///|
/// How many of the faces a piece's saved name lists still bound face `i`, of how many: `None`
/// when that can't be compared (`piece_overlap`; `qualifier_status` where the face is one of
/// several of its stem).
fn EdgeTable::overlap(
  self : EdgeTable,
  i : Int32,
  name : String,
  several : Bool,
) -> (Int32, Int32)? {
  guard self.faces.get(i) is Some(face) &&
    (several || instance_suffix(face_written_now(face.name)).0.has_suffix("]")) &&
    self.qualifier_status(i, name, "") is Some(status) &&
    !(several && status.missing.any(is_piece_role)) else {
    return None
  }
  Some((status.matched, status.matched + status.missing.length()))
}

///|
/// Whether face `i` is the piece of the saved number, though it lost faces around it since
/// (`rank_kept`).
fn EdgeTable::rank_kept(self : EdgeTable, i : Int32, saved : String) -> Bool {
  guard self.faces.get(i) is Some(face) && self.bounds.get(i) is Some(bounds) else {
    return false
  }
  let (saved, at) = instance_suffix(saved)
  let (current, here) = instance_suffix(face.name)
  let (stem, old, tie) = split_piece(saved)
  let (own, new, now) = split_piece(current)
  at == here &&
  tie is Some(_) &&
  tie == now &&
  stem == own &&
  new.length() < old.length() &&
  new.all(n => old.contains(n)) &&
  face.verified &&
  old.all(n => new.contains(n) || bounds.contains(n))
}

///|
/// The face the saved name finds on these bodies (`locate_in`).
fn FaceFinder::among(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
) -> FaceLookup raise Failure {
  if self.of_part_side(bodies, name, p) is Some(found) {
    return found
  }
  let found = self.among_now(bodies, name, p) catch {
    NotCovered(why) =>
      match self.of_former_name(bodies, name, p) {
        Some(found) => found
        None => raise NotCovered(why)
      }
    e => raise e
  }
  let found = self.of_other_face(
    bodies,
    name,
    p,
    self.of_former_band(bodies, name, p, found),
  )
  if found is At(b, i) {
    say_of_whole("face", name, [self.table(b).faces[i]])
  }
  found
}

///|
fn FaceFinder::among_now(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
) -> FaceLookup raise Failure {
  if self.numbered(bodies, name, p) is Some(found) {
    return found
  }
  let mut best : Level? = None
  let found : Array[(Int32, Int32)] = []
  let stems : Array[(Int32, Int32)] = []
  for b in bodies {
    let table = self.table(b)
    for i in 0..<table.faces.length() {
      match table.level(i, name) {
        Some(level) if level.exactly() => {
          if best is Some(other) && other > level {
            continue
          }
          if best != Some(level) {
            found.clear()
          }
          best = Some(level)
          found.push((b, i))
        }
        Some(Stem) => stems.push((b, i))
        _ => ()
      }
    }
  }
  if found.is_empty() {
    return self.resuffixed(stems, name, p)
  }
  // The halves of a round wall are one face to the original, and have one name; what a cut parted
  // are two.
  let found = {
    let once : Array[(Int32, Int32)] = []
    for x in found {
      let name = self.table(x.0).faces[x.1].name
      if !once.any(y => {
          y.0 == x.0 &&
          self.table(y.0).faces[y.1].name == name &&
          self.halves(y.0, y.1).contains(x.1)
        }) {
        once.push(x)
      }
    }
    once
  }
  if found is [(b, i)] {
    let face = self.table(b).faces[i]
    return if best is Some(Exact) || face.before() != face.name {
      self.picked_otherwise(b, i, name, p)
    } else {
      At(b, i)
    }
  }
  let first = found[0].0
  if best is Some(Piece) && found.all(x => x.0 == first) {
    // Pieces of one face of one body: a point doesn't tell them apart, their number may.
    let table = self.table(first)
    let pieces = found.map(x => x.1)
    if pieces.filter(i => table.rank_kept(i, name)) is [i] {
      return At(first, i)
    }
    if self.plain && self.on(first, pieces, p, saved_reach) is [i] {
      return At(first, i)
    }
    return Several
  }
  if best != Some(Exact) ||
    Set::from_array(found.map(x => x.0)).length() < found.length() {
    return Several
  }
  // The face of a body and of its copies: the one the pick lies on.
  match found.filter(x => !self.on(x.0, [x.1], p, on_reach).is_empty()) {
    [(b, i)] => At(b, i)
    _ => Several
  }
}

///|
/// Face `i` of a body with the other parts of it: a wall all round is two faces here and one to
/// the original. Pieces divided on purpose are faces of their own.
fn FaceFinder::halves(
  self : FaceFinder,
  body : Int32,
  i : Int32,
) -> Array[Int32] raise Failure {
  let table = self.table(body)
  let own = piece_roles(table.faces[i].name)
  let apart = []
  for k in 0..<table.faces.length() {
    if piece_roles(table.faces[k].name) != own {
      apart.push(k)
    }
  }
  @faces.same_surface(table.brep, [i], apart~) catch {
    e => raise faces_failure(e, "finding a picked face:")
  }
}

///|
/// The face a piece's name still means when only some of the faces around it are there
/// (`resuffixed_face`).
fn FaceFinder::resuffixed(
  self : FaceFinder,
  stems : Array[(Int32, Int32)],
  name : String,
  p : @values.Vec3,
) -> FaceLookup raise Failure {
  if stems.is_empty() || !name.contains("#[") {
    return Gone
  }
  let count = (b : Int32) => stems.filter(x => x.0 == b).length()
  let scored = []
  for x in stems {
    if self.table(x.0).overlap(x.1, name, count(x.0) > 1) is Some((n, of)) {
      scored.push((x, n, of))
    }
  }
  let kept = scored.filter(s => s.1 > 0)
  if Set::from_array(kept.map(s => s.0.0)).length() < kept.length() {
    return Gone
  }
  if !kept.is_empty() && kept.all(s => s.1 * 2 >= s.2) {
    if kept is [(x, _, _)] {
      return At(x.0, x.1)
    }
    return self.the_one_on(kept.map(s => s.0), p)
  }
  let left = if !kept.is_empty() {
    kept.map(s => s.0)
  } else {
    let out = []
    for s in scored {
      let own = self.table(s.0.0).faces[s.0.1].name
      let (_, around, _) = split_piece(instance_suffix(own).0)
      if count(s.0.0) > 1 || !around.is_empty() {
        out.push(s.0)
      }
    }
    out
  }
  self.the_one_on(left, p)
}

///|
fn FaceFinder::the_one_on(
  self : FaceFinder,
  faces : Array[(Int32, Int32)],
  p : @values.Vec3,
) -> FaceLookup raise Failure {
  match faces.filter(x => !self.on(x.0, [x.1], p, on_reach).is_empty()) {
    [(b, i)] => At(b, i)
    _ => Gone
  }
}

///|
/// The face the saved name finds, on the body the step names before any other
/// (`locate_face_on_body`).
fn FaceFinder::locate(
  self : FaceFinder,
  body : Int32?,
  name : String,
  p : @values.Vec3,
) -> FaceLookup raise Failure {
  if name.has_prefix("?") {
    return Gone
  }
  if body is Some(b) {
    match self.among([b], name, p) {
      Gone => ()
      found => return found
    }
  }
  let all = self.run.every_body()
  match self.among(all, name, p) {
    Gone => ()
    found => return found
  }
  // A side whose line was drawn anew where it was.
  if side_line_maker(name) is Some(maker) {
    let on = []
    for b in all {
      let table = self.table(b)
      let sides = []
      for i, own in table.faces {
        if side_line_maker(own.name) == Some(maker) {
          sides.push(i)
        }
      }
      if !sides.is_empty() {
        for i in self.on(b, sides, p, on_reach) {
          on.push((b, i))
        }
      }
    }
    if on is [(b, i)] {
      return At(b, i)
    }
  }
  self.formerly([..body, ..all], name, p).unwrap_or(Gone)
}

///|
fn Run::every_body(self : Run) -> Array[Int32] {
  Array::makei(self.bodies.length(), i => i)
}

///|
/// The feature of a face named after a straight side of its sketch (`side_line_name`).
fn side_line_maker(name : String) -> String? {
  guard name.split_once(":side:l") is Some((stem, id)) &&
    !stem.is_empty() &&
    !stem.contains(":") &&
    all_digits(id) else {
    return None
  }
  Some(stem.to_owned())
}

///|
/// Whether SolidCraft may find a face by this name where this package doesn't: by the number an
/// older build gave it, or where a step made faces that have no names of their own here.
fn FaceFinder::unsure(self : FaceFinder, name : String) -> Bool raise Failure {
  if name.has_prefix("?") {
    return false
  }
  if self.run.unsure {
    return true
  }
  // Its number is that of no face its maker has now.
  if numbered_maker(name) is Some(maker) &&
    self.run.makers().numbers.contains(maker) &&
    self.run.bodies.any(b => {
      b.shape.faces.any(n => {
        !n.verified && numbered_maker(n.name) == Some(maker)
      })
    }) {
    return false
  }
  if name.contains(":face:") || whole_faces(name) is Some(_) {
    return true
  }
  for b in self.run.every_body() {
    let nameless = self.table(b).faces.any(face => {
      face.name.split_once(":face:") is Some((maker, _)) &&
      maker.has_prefix("F") &&
      !self.run.makers().nameless.contains(maker.to_owned()) &&
      name.contains("\{maker}:")
    })
    if nameless {
      return true
    }
  }
  false
}

///|
/// The body the step names, `None` when it names none.
fn Run::named_owner(self : Run, name : String?) -> Int32? raise Failure {
  guard name is Some(name) else { return None }
  guard self.find(name) is Some(i) else {
    if self.unsure {
      raise NotCovered("what it needs from an earlier step")
    }
    raise Unknown("body `\{name}`")
  }
  Some(i)
}

///|
/// The faces picked at `points`, by their saved names where there are any
/// (`with_named_face_points`), and else by where they are. `follow`: a whole face's name stands
/// for every piece it is in now.
fn Run::picked_faces(
  self : Run,
  f : Feature,
  title : String,
  owner : String?,
  points : Array[@values.Vec3],
  names : Array[String],
  follow~ : Bool = false,
  refind~ : Bool = false,
) -> PickedFaces raise Failure {
  if points.is_empty() {
    raise Invalid("no faces selected")
  }
  let finder = FaceFinder::new(self, f)
  let owner = self.named_owner(owner)
  let hits : Array[(Int32, Int32, @values.Vec3)] = []
  // Picks without a name, looked up once it is known which body it is.
  let loose = []
  for k, p in points {
    let stored = names.get(k).unwrap_or("")
    if stored == "" {
      loose.push(p)
      continue
    }
    // Names of before format 14 name no face.
    let name = face_written_now(stored)
    if follow && finder.whole_pieces(name) is Some(pieces) {
      for x in pieces {
        hits.push((x.0, x.1, p))
      }
      continue
    }
    match finder.locate(owner, name, p) {
      At(b, i) => {
        if !finder.table(b).faces[i].verified &&
          finder.on(b, finder.halves(b, i), p, on_reach).is_empty() {
          self.notes.push(
            "face `\{elided(stored)}` was found by geometry, not exact history; check it",
          )
        }
        hits.push((b, i, p))
      }
      lost => {
        if title == "Thread" && finder.wall_piece(name, p) is Some(hit) {
          hits.push(hit)
          continue
        }
        if self.suppressed_makers(f, name) {
          raise NotCovered("a face of a suppressed step")
        }
        if lost is Gone && finder.unsure(name) {
          raise NotCovered("finding the face `\{elided(stored)}` again")
        }
        if !refind {
          raise reselect(f, stored)
        }
        // A face to delete is found by its place as well.
        let on = []
        for
          b in (match owner {
            Some(b) => [b]
            None => self.every_body()
          }) {
          let table = finder.table(b)
          let all = Array::makei(table.faces.length(), i => i)
          for i in finder.on(b, all, p, size => size * 1.0e-3 + 1.0e-6) {
            on.push((b, i, p))
          }
        }
        guard on is [one] else { raise reselect(f, stored) }
        self.notes.push(
          "face `\{stored}` is no longer named so: the one face at [\{p.x}, \{p.y}, \{p.z}] is used",
        )
        hits.push(one)
      }
    }
  }
  let body = match (owner, hits) {
    (Some(b), _) => self.split_since(finder, b, hits.map(h => h.0), loose)
    (None, [(b, _, p), ..]) => {
      // Of bodies that touch there the original takes the first.
      if self.first_box(f, p) is Some(first) && first != b {
        raise NotCovered(
          "telling which body an older design's face is picked on",
        )
      }
      if self.bodies.length() > 1 {
        for other in 0..<b {
          // A Thread looks at the bodies of its own component first.
          if title == "Thread" &&
            self.bodies[b].component == f.component &&
            self.bodies[other].component != f.component {
            continue
          }
          let near = face_distances(finder.table(other).brep, p)
          if near.any(d => d <= 1.0e-6) {
            raise NotCovered("a face picked where two bodies touch")
          }
        }
      }
      b
    }
    (None, []) => self.body_nearest(finder, points[0])
  }
  if hits.any(h => h.0 != body) {
    raise NotCovered("faces of more than one body, or of one split since")
  }
  if !loose.is_empty() {
    for p in loose {
      if title is ("Offset Face" | "Draft") {
        finder.within_kernel_reach(body, p)
      }
      hits.push((body, finder.face_under(body, title, p), p))
    }
  }
  let faces = []
  let at = []
  let which = []
  let mut count = 0
  for h in hits {
    if !faces.contains(h.1) {
      for i in finder.halves(body, h.1) {
        if !faces.contains(i) {
          faces.push(i)
          at.push(h.2)
          which.push(count)
        }
      }
      count = count + 1
    }
  }
  { body, faces, at, which, }
}

///|
/// The faces the picks with a name mean, by their places among the body's; `None` where the point
/// alone tells: without a name, or with that of another body's face, which the point is on.
/// A name no face has now is refused (`with_named_face_points`).
fn Run::named_picks(
  self : Run,
  f : Feature,
  body : Int32,
  points : Array[@values.Vec3],
  names : Array[String],
) -> Array[Int32?] raise Failure {
  let finder = FaceFinder::new(self, f)
  points.mapi((k, p) => {
    let stored = names.get(k).unwrap_or("")
    if stored == "" {
      return None
    }
    let name = face_written_now(stored)
    let lost = () => {
      Failure::NotCovered("finding the face `\{elided(stored)}` again")
    }
    match finder.locate(Some(body), name, p) {
      At(b, i) if b == body => Some(i)
      At(b, i) => {
        // The original moves a point that is off the face onto it first.
        if finder.on(b, finder.halves(b, i), p, saved_reach).is_empty() {
          raise lost()
        }
        None
      }
      Several => raise lost()
      Gone => {
        if self.suppressed_makers(f, name) {
          raise Failure::NotCovered("a face of a suppressed step")
        }
        if finder.unsure(name) {
          raise lost()
        }
        raise reselect(f, stored)
      }
    }
  })
}

///|
/// For the steps that find their faces by the points alone: the names saved with them must still
/// mean the faces the points are on (`with_named_face_points`). Trimming and extending a surface
/// don't look at them.
fn Run::check_face_names(self : Run, f : Feature) -> Unit raise Failure {
  let names = f.names("face_names")
  if names.all(n => n == "") {
    return
  }
  // each pick, with the only body it may be on
  let picks : Array[(@values.Vec3, String?)] = []
  let add = (at : Json?, on : String?) => {
    guard at is Some(at) && points_in(Some([at])) is Some([p]) else { return }
    picks.push((p, on))
  }
  match f.kind {
    "surface_fillet" | "surface_chamfer" =>
      for side in ["a", "b"] {
        let side = object_in(f.fields.get(side))
        add(side.get("point"), text_in(side, "body"))
      }
    "surface_untrim" => {
      let face = object_in(f.fields.get("face"))
      add(face.get("point"), text_in(face, "body"))
    }
    _ => {
      add(field(f.fields, "face"), None)
      for list in ["faces", "exclude", "skip"] {
        for at in list_in(f.fields, list) {
          add(Some(at), None)
        }
      }
    }
  }
  let finder = FaceFinder::new(self, f)
  let owner = text_in(f.fields, "body").bind(name => self.find(name))
  for k, pick in picks {
    let stored = names.get(k).unwrap_or("")
    if stored == "" {
      continue
    }
    let name = face_written_now(stored)
    let hit = match pick.1.bind(on => self.find(on)) {
      Some(b) => finder.among([b], name, pick.0)
      None => finder.locate(owner, name, pick.0)
    }
    match hit {
      At(b, i) => {
        // The original moves a point that is off the face onto it first: that changes nothing
        // where no other face is nearer.
        let away = face_distances(finder.table(b).brep, pick.0)
        let least = away
          .iter()
          .fold(init=@double.infinity, (m, d) => fmin(m, d))
        let own = finder
          .halves(b, i)
          .iter()
          .filter_map(k => away.get(k))
          .fold(init=@double.infinity, (m, d) => fmin(m, d))
        if self.bodies[b].component == f.component &&
          !(own <= least + saved_reach(finder.table(b).size)) {
          raise NotCovered("finding the face `\{elided(stored)}` again")
        }
      }
      Gone if !self.suppressed_makers(f, name) && !finder.unsure(name) =>
        raise reselect(f, stored)
      _ => raise NotCovered("finding the face `\{elided(stored)}` again")
    }
  }
}

///|
/// The body a pick without one took in designs of before format 92 (`v92/box-pick-first-body`):
/// of those whose boxes are nearest the point, the first. None for the steps of newer ones.
fn Run::first_box(
  self : Run,
  f : Feature,
  p : @values.Vec3,
) -> Int32? raise Failure {
  let marked = list_in(self.document.root, "first_box_picks").any(id => {
    whole(Some(id)) == Some(f.id)
  })
  if !marked || self.bodies.length() < 2 {
    return None
  }
  let mut best = (@double.infinity, 0)
  for i, body in self.bodies {
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("telling which body a face is picked on")
    }
    let box = curve_box(brep)
    let out = (x : Double, lo : Double, hi : Double) => {
      fmax(fmax(lo - x, x - hi), 0.0)
    }
    let gap = @values.vec3(
      out(p.x, box.lo.x, box.hi.x),
      out(p.y, box.lo.y, box.hi.y),
      out(p.z, box.lo.z, box.hi.z),
    ).len()
    if gap < best.0 {
      best = (gap, i)
    }
  }
  Some(best.1)
}

///|
/// The body a pick that names body `b` is on (`body_at`): `b`, or where the picks aren't on it
/// the first piece a cut has split off it since that has them all. `found` are the bodies of the
/// picks found by name, `loose` the places of the others.
fn Run::split_since(
  self : Run,
  finder : FaceFinder,
  b : Int32,
  found : Array[Int32],
  loose : Array[@values.Vec3],
) -> Int32 raise Failure {
  let holds = (i : Int32) => {
    if found.any(other => other != i) {
      return false
    }
    for p in loose {
      let all = Array::makei(finder.table(i).faces.length(), k => k)
      if finder.on(i, all, p, on_reach).is_empty() {
        return false
      }
    }
    true
  }
  let name = Some(self.bodies[b].name)
  if !self.bodies.any(other => other.split_from == name) || holds(b) {
    return b
  }
  for i, other in self.bodies {
    if other.split_from == name && holds(i) {
      return i
    }
  }
  b
}

///|
/// The body whose skin is nearest a point; of bodies as near, the first.
fn Run::body_nearest(
  self : Run,
  finder : FaceFinder,
  p : @values.Vec3,
) -> Int32 raise Failure {
  if self.bodies.is_empty() {
    if self.unsure {
      raise NotCovered("what it needs from an earlier step")
    }
    raise Invalid("there is no body")
  }
  if self.bodies.length() == 1 {
    return 0
  }
  let mut best = (@double.infinity, 0)
  for b in 0..<self.bodies.length() {
    let mut near = @double.infinity
    for d in face_distances(finder.table(b).brep, p) {
      near = fmin(near, d)
    }
    if near + 1.0e-6 < best.0 {
      best = (near, b)
    }
  }
  // The original looks at the bodies' boxes first, which says the same of a pick on a body.
  if best.0 > on_reach(finder.table(best.1).size) {
    raise NotCovered("telling which body a face is picked on")
  }
  // The boxes here hold round walls loosely: only a body of flat faces is taken by its box.
  match self.first_box(finder.f, p) {
    Some(first) if first != best.1 =>
      if finder.table(first).brep.faces.all(face => {
          flat_side(face.surface) is Some(_)
        }) {
        first
      } else {
        raise NotCovered(
          "telling which body an older design's face is picked on",
        )
      }
    _ => best.1
  }
}

///|
/// The face of a body a point picks (`face_index_at`): the nearest, not farther than a twentieth
/// of the body's size.
fn FaceFinder::face_under(
  self : FaceFinder,
  body : Int32,
  title : String,
  p : @values.Vec3,
) -> Int32 raise Failure {
  let far = self.distances_from(body, p)
  let size = self.table(body).size
  let near = far.fold(init=@double.infinity, fmin)
  guard near <= fmax(size * 0.05, 1.0e-3) else {
    raise Invalid("\{title}: no face of \{self.run.bodies[body].name} at \{p}")
  }
  self.only_one(body, far, near + 1.0e-6 * (1.0 + size))
}

///|
/// How far `p` is from the faces of a body, those a little farther than the nearest by their edges
/// too: a round rim is a chain of chords to `face_distances`.
fn FaceFinder::distances_from(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
) -> Array[Double] raise Failure {
  let table = self.table(body)
  let far = face_distances(table.brep, p)
  let near = far.fold(init=@double.infinity, fmin)
  let about = near + 0.01 * table.size
  for edge in table.brep.edges {
    if edge.uses.iter().all(u => !(far.get(u.face) is Some(d) && d > near)) ||
      edge_reach(edge.parameters(), p) > about {
      continue
    }
    let d = edge_distance(edge, p)
    for u in edge.uses {
      if far.get(u.face) is Some(was) && d < was {
        far[u.face] = d
      }
    }
  }
  far
}

///|
/// The nearest face, refused where one that isn't a half of it is within `reach` too: SolidCraft
/// takes one of them by its own rounding.
fn FaceFinder::only_one(
  self : FaceFinder,
  body : Int32,
  far : Array[Double],
  reach : Double,
) -> Int32 raise Failure {
  let alike = []
  let mut best = 0
  for i, d in far {
    if d <= reach {
      alike.push(i)
    }
    if d < far[best] {
      best = i
    }
  }
  if alike.length() > 1 {
    // The halves of a round wall are one face to the original.
    let one = self.halves(body, best)
    if alike.any(i => !one.contains(i)) {
      raise NotCovered("a face picked on an edge")
    }
  }
  best
}

///|
/// Refuses a pick on an edge.
fn FaceFinder::single(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
) -> Unit raise Failure {
  let far = self.distances_from(body, p)
  let near = far.fold(init=@double.infinity, fmin)
  ignore(
    self.only_one(body, far, near + 1.0e-6 * (1.0 + self.table(body).size)),
  )
}

///|
/// The pieces a whole face's name stands for, `None` for a piece's name, a face that is whole and
/// pieces on several bodies (`whole_split_face_points`).
fn FaceFinder::whole_pieces(
  self : FaceFinder,
  name : String,
) -> Array[(Int32, Int32)]? raise Failure {
  if self.plain ||
    // so marked when a design of before format 99 is opened
    is_on(self.f.fields, "piece_face_names") ||
    name.has_prefix("?") {
    return None
  }
  let (core, _) = instance_suffix(name)
  if strip_piece(core) != core {
    return None
  }
  let pieces = []
  for b in self.run.every_body() {
    let table = self.table(b)
    for i in 0..<table.faces.length() {
      if table.level(i, name) is Some(level) && level.exactly() {
        pieces.push((b, i))
      }
    }
  }
  if pieces is [(b, _), _, ..] && pieces.all(x => x.0 == b) {
    Some(pieces)
  } else {
    None
  }
}

///|
/// The piece at `p` of a round wall that a slot along it or a groove round it has split, for a
/// thread picked on the whole wall: every piece must lie on the one cylinder, and the one at the
/// pick be told apart by what is around it (`split_thread_face`).
fn FaceFinder::wall_piece(
  self : FaceFinder,
  name : String,
  p : @values.Vec3,
) -> (Int32, Int32, @values.Vec3)? raise Failure {
  let (core, _) = instance_suffix(name)
  if strip_piece(core) != core || name.has_prefix("?") {
    return None
  }
  let mut owner : Int32? = None
  let pieces : Array[Int32] = []
  for b in self.run.every_body() {
    let table = self.table(b)
    for i in 0..<table.faces.length() {
      if table.level(i, name) is Some(level) && level.exactly() {
        if owner is Some(o) && o != b {
          return None
        }
        owner = Some(b)
        pieces.push(i)
      }
    }
  }
  guard owner is Some(b) && pieces.length() >= 2 else { return None }
  let table = self.table(b)
  let round = (i : Int32) => {
    guard table.brep.faces.get(i)
      is Some({ surface: Cylinder(frame~, radius~), .. }) &&
      frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
      return None
    }
    Some((frame.origin, axis, radius))
  }
  guard round(pieces[0]) is Some((origin, axis, radius)) else { return None }
  let near = 1.0e-7
  for i in pieces {
    guard round(i) is Some((o, a, r)) else { return None }
    let off = o - origin
    if (r - radius).abs() > near ||
      a.cross(axis).len() * table.size > near ||
      (off - axis.scale(off.dot(axis))).len() > near {
      return None
    }
  }
  let up = axis.scale((p - origin).dot(axis))
  guard (p - origin - up).normalized() is Some(out) else { return None }
  let foot = origin + up + out.scale(radius)
  // a click on a chord of the picture lies a little inside
  if p.dist(foot) > on_reach(table.size) {
    return None
  }
  guard self.on(b, pieces, foot, _ => near) is [first, .. rest] else {
    return None
  }
  // (a wall all round is two faces here, with a seam a pick can lie on)
  if !table.faces[first].verified ||
    (!rest.is_empty() && !rest.all(i => self.meet_on_a_seam(b, first, i))) {
    return None
  }
  Some((b, first, foot))
}

///|
/// Whether two pieces of a round wall touch along a line of it: one face to the original.
fn FaceFinder::meet_on_a_seam(
  self : FaceFinder,
  body : Int32,
  i : Int32,
  j : Int32,
) -> Bool raise Failure {
  let brep = self.table(body).brep
  brep.edges.any(e => {
    e.curve is Line(..) &&
    e.uses.any(u => u.face == i) &&
    e.uses.any(u => u.face == j)
  })
}

///|
fn faces_failure(e : @faces.FacesError, doing : String) -> Failure {
  match e {
    Refused(why) => refused(why)
    Unsupported(why) | Broken(why) => NotCovered("\{doing} \{why}")
  }
}

///|
/// The names of the faces of an edited body: each the face it was, new ones by their place.
fn edited_names(
  target : Shape,
  made : @brep.Brep,
  from : Array[Array[Int32]],
  by_place : Bool,
  feature : UInt64,
) -> Array[FaceName] {
  derived_names(
    from.map(l => l.map(i => (0, i))),
    [target.faces],
    adjacent_faces(made),
    () => face_middles(made),
    by_place,
    feature,
  )
}

///|
/// The faces divided on purpose, by their names: they stay on their own when faces of one surface
/// are taken together.
fn divided_faces(faces : Array[FaceName]) -> Array[Int32] {
  let out = []
  // Thickening a sheet forgets the lines its faces were split along. A name of a wall at a
  // sheet's free edge (`F6:blend(N~2)`) tells that the pieces `N` were thickened.
  let thickened = (name : String) => {
    faces.any(f => {
      f.name.has_prefix("F") &&
      f.name.split_once(":") is Some((_, rest)) &&
      rest.has_prefix("blend(\{name}~")
    })
  }
  for i, face in faces {
    if !piece_roles(face.name).is_empty() && !thickened(face.name) {
      out.push(i)
    }
  }
  out
}

///|
/// The lines faces of a body were split along on purpose, each as points: the pieces on either
/// side of one count apart (`with_split_lines`).
pub fn split_lines(
  brep : @brep.Brep,
  faces : Array[FaceName],
) -> Array[Array[@values.Vec3]] {
  let divided = divided_faces(faces)
  if divided.is_empty() {
    return []
  }
  let out = []
  for edge in brep.edges {
    guard used_faces(edge) is [a, b] &&
      divided.contains(a) &&
      divided.contains(b) &&
      faces.get(a) is Some(x) &&
      faces.get(b) is Some(y) &&
      strip_piece(instance_suffix(x.name).0) ==
      strip_piece(instance_suffix(y.name).0) &&
      piece_roles(x.name) != piece_roles(y.name) else {
      continue
    }
    let (t0, t1) = edge.interval
    let n = if edge.curve is Line(..) { 1 } else { 64 }
    out.push(
      Array::makei(n + 1, k => {
        curve_point(edge, t0 + (t1 - t0) * k.to_double() / n.to_double())
      }),
    )
  }
  out
}

///|
/// A face edit done, for copies of it.
priv struct FaceEdit {
  /// The body the step names.
  owner : String?
  /// A point on each face it changed, before it did.
  points : () -> Array[@values.Vec3] raise Failure
  /// Does it again to these faces, placed so.
  again : (@brep.Brep, Array[Int32], Array[FaceName], Placement) -> @faces.Edited raise Failure
  /// What tells it from other edits.
  key : String
}

///|
/// Does an edit to the picked faces, and keeps it for copies.
fn Run::edit_faces(
  self : Run,
  f : Feature,
  picked : PickedFaces,
  edit : FaceEdit,
  said~ : Ref[String] = Ref(""),
) -> Unit raise Failure {
  let shape = self.edited(
    f,
    "\{f.id}",
    self.bodies[picked.body],
    picked.faces,
    edit,
    Placement::identity(),
    said~,
  )
  if shape.said != "" {
    self.notes.push(shape.said)
    if shape.said == BESIDE_A_POLE {
      self.doubts.push(shape.said)
    }
  }
  self.change(picked.body, shape)
}

///|
fn Run::edited(
  self : Run,
  f : Feature,
  which : String,
  target : Body,
  faces : Array[Int32],
  edit : FaceEdit,
  by : Placement,
  said~ : Ref[String] = Ref(""),
) -> Shape raise Failure {
  guard target.shape.brep is Some(brep) else {
    raise NotCovered("`\{target.name}`, which this step works on,")
  }
  let list = faces.map(i => i.to_string()).join(",")
  self.one(
    "\{edit.key}|\{which}|\{target.shape.revision}|\{list}|\{by.key()}\{self.naming_key(target.name)}",
    () => {
      let made = (edit.again)(brep, faces, target.shape.faces, by)
      let names = edited_names(
        target.shape,
        made.body,
        made.faces,
        self.document.format >= 29,
        f.id,
      )
      Shape::new(
        Some(made.body),
        self.names_in(target.name, names),
        said=said.val,
      )
    },
  )
}

///|
/// A point on each picked face that picks it again: its pick, where that lies on the face and no
/// other, else one inside the face.
fn pick_points(
  shape : Shape,
  picked : PickedFaces,
) -> Array[@values.Vec3] raise Failure {
  guard shape.brep is Some(brep) else { return picked.at }
  picked.faces.mapi((k, i) => {
    let p = picked.at[k]
    let far = face_distances(brep, p)
    let reach = saved_reach(exact_size(brep))
    if far.get(i) is Some(d) &&
      d <= reach &&
      far.filter(d => d <= reach * 100.0).length() == 1 {
      return p
    }
    @faces.point_inside(brep, i) catch {
      e => raise faces_failure(e, "finding a picked face:")
    }
  })
}

///|
fn owner_of(f : Feature) -> String? {
  text_in(f.fields, "body")
}

///|
const NO_ROOM_SHOWN : String = "SolidCraft may refuse this move: it can't show that there is room behind the face."

///|
const ENDS_LEVEL : String = "SolidCraft may refuse this move: the face ends level with another that it reaches."

///|
fn Run::offset_face_step(self : Run, f : Feature) -> Unit raise Failure {
  let distance = self.length_of(f, "distance")
  let picked = self.picked_faces(
    f,
    "Offset Face",
    owner_of(f),
    points_of(f, "faces"),
    f.names("face_names"),
    follow=true,
  )
  let shape = self.bodies[picked.body].shape
  let said = Ref("")
  let edit : FaceEdit = {
    owner: owner_of(f),
    points: () => pick_points(shape, picked),
    again: (brep, faces, names, _) => {
      let apart = divided_faces(names)
      let canvases = self.canvases(names)
      let (made, in_doubt) = @faces.offset_faces_in_doubt(
        brep,
        faces,
        distance,
        canvases,
        apart~,
      ) catch {
        e => raise faces_failure(e, "offsetting faces:")
      }
      said.val = match in_doubt {
        Some(NoRoom) => NO_ROOM_SHOWN
        Some(Level) => ENDS_LEVEL
        None => ""
      }
      made
    },
    key: "offset_face|\{bits(distance)}",
  }
  // A parameter may pass through 0.
  if distance.abs() >= 1.0e-9 {
    self.edit_faces(f, picked, edit, said~)
    self.sources[f.id] = Faces(edit)
  }
}

///|
/// The numbers of the tapered extrusions.
fn Run::tapered(self : Run) -> Array[String] raise Failure {
  let out = []
  for f in self.document.features {
    guard f.kind == "extrude" && f.fields.get("extent") is Some(Object(extent)) else {
      continue
    }
    for k in ["taper", "taper2"] {
      if expression_in(extent, k) is Some(_) &&
        self.value_of(extent, k, Angle) != 0.0 {
        out.push(f.id.to_string())
        break
      }
    }
  }
  out
}

///|
/// Whether the original keeps the edge between two faces of a body as a spline, however straight
/// it is: one between two walls of a tapered extrusion, or between a wall and an end away from
/// its sketch.
fn spline_edge(
  tapered : Array[String],
  faces : Array[FaceName],
  a : Int32,
  b : Int32,
) -> Bool {
  // the extrusion, the wall's curve or `None` for a cap, and the copy
  let part = (i : Int32) => {
    guard faces.get(i) is Some(face) else { return None }
    let (core, copy) = instance_suffix(face_written_now(face.name))
    guard strip_piece(core).strip_prefix("F") is Some(rest) &&
      rest.split_once(":") is Some((id, role)) &&
      tapered.contains(id.to_owned()) else {
      return None
    }
    match role.strip_prefix("side:") {
      Some(curve) => Some((id.to_owned(), Some(curve.to_owned()), copy))
      None if role is ("top" | "bottom" | "end") =>
        Some((id.to_owned(), None, copy))
      None => None
    }
  }
  part(a) is Some((id, x, one)) &&
  part(b) is Some((other, y, two)) &&
  id == other &&
  one == two &&
  x != y
}

///|
fn Run::delete_face_step(self : Run, f : Feature) -> Unit raise Failure {
  let picked = self.picked_faces(
    f,
    "Delete Face",
    owner_of(f),
    points_of(f, "faces"),
    f.names("face_names"),
    refind=true,
  )
  let heal = !(f.fields.get("heal") is Some(False))
  let grow = is_on(f.fields, "grow")
  let shape = self.bodies[picked.body].shape
  let tapered = self.tapered()
  let edit : FaceEdit = {
    owner: owner_of(f),
    points: () => pick_points(shape, picked),
    again: (brep, faces, names, _) => {
      let apart = divided_faces(names)
      @faces.delete_faces(brep, faces, heal~, grow~, apart~, stiff=(a, b) => {
        spline_edge(tapered, names, a, b)
      }) catch {
        // (`fail` of `delete_face.rs` and the kernel's own failures there)
        Refused(why) =>
          raise if why.has_prefix("the blend failed (") {
            Failure::Invalid("the operation failed: Delete Face: \{why}")
          } else {
            Kernel("Delete Face: \{why}")
          }
        e => raise faces_failure(e, "deleting faces:")
      }
    },
    key: "delete_face|\{heal}|\{grow}",
  }
  self.edit_faces(f, picked, edit)
  self.sources[f.id] = Faces(edit)
}

///|
fn Run::transform_face_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  guard self.find(name) is Some(owner) else { raise Unknown("body `\{name}`") }
  let at = vector_in(f.fields, "face")
  let translate = self.triple(f.fields.get("translate"), Length)
  let axis = vector_in(f.fields, "rotate_axis")
  let angle = match field(f.fields, "angle") {
    None => 0.0
    Some(_) => self.value_of(f.fields, "angle", Angle)
  }
  let finder = FaceFinder::new(self, f)
  let stored = f.names("face_names").get(0).unwrap_or("")
  let face = if stored == "" {
    finder.within_kernel_reach(owner, at)
    finder.face_under(owner, "Transform Face", at)
  } else {
    // On its own body or nowhere.
    let written = face_written_now(stored)
    let found = if written.has_prefix("?") {
      FaceLookup::Gone
    } else {
      finder.among([owner], written, at)
    }
    match found {
      At(_, i) => i
      lost => {
        if self.suppressed_makers(f, written) ||
          (lost is Gone && finder.unsure(written)) {
          raise NotCovered("finding the face `\{elided(stored)}` again")
        }
        raise reselect(f, stored)
      }
    }
  }
  let table = finder.table(owner)
  let on = finder.on(owner, [face], at, on_reach) is [_]
  if stored != "" && !table.faces[face].verified && !on {
    self.notes.push(
      "face `\{elided(stored)}` was found by geometry, not exact history; check it",
    )
  }
  let origin = match field(f.fields, "origin") {
    Some(json) => self.point(Some(json))
    None => {
      // The face turns about the pick, which the original moves onto a face that has left it.
      if angle != 0.0 && finder.on(owner, [face], at, saved_reach).is_empty() {
        raise NotCovered("turning a face about a pick it has left")
      }
      at
    }
  }
  let picked : PickedFaces = {
    body: owner,
    faces: [face],
    at: [at],
    which: [0],
  }
  let edit : FaceEdit = {
    owner: Some(name),
    points: () => [at],
    again: (brep, faces, names, _) => {
      let apart = divided_faces(names)
      @faces.transform_face(
        brep,
        faces[0],
        translate,
        origin,
        axis,
        angle,
        apart~,
      ) catch {
        e => raise faces_failure(e, "moving a face:")
      }
    },
    key: "transform_face|\{vec_key(translate)}|\{vec_key(origin)}|\{vec_key(axis)}|\{bits(angle)}",
  }
  if translate.len() == 0.0 && angle == 0.0 {
    return
  }
  self.edit_faces(f, picked, edit)
}

///|
fn Run::draft_step(self : Run, f : Feature) -> Unit raise Failure {
  let angle = self.value_of(f.fields, "angle", Angle)
  let seat = self.plane(f, f.fields.get("neutral"), 0)
  if seat.left {
    raise NotCovered("a draft about the plane of a face that has moved")
  }
  let pull = vector_in(f.fields, "pull")
  let picked = self.picked_faces(
    f,
    "Draft",
    owner_of(f),
    points_of(f, "faces"),
    f.names("face_names"),
  )
  let shape = self.bodies[picked.body].shape
  let said = Ref("")
  let edit : FaceEdit = {
    owner: owner_of(f),
    points: () => pick_points(shape, picked),
    again: (brep, faces, names, by) => {
      let apart = divided_faces(names)
      guard by.plane(seat.plane) is Some(neutral) else {
        raise NotCovered("a copy of a draft placed so")
      }
      drafted_walls(
        brep,
        faces,
        neutral,
        by.vector(pull),
        angle,
        apart,
        "drafting faces:",
        e => faces_failure(e, "drafting faces:"),
        said,
      )
    },
    key: "draft|\{plane_key(seat.plane)}|\{vec_key(pull)}|\{bits(angle)}",
  }
  self.edit_faces(f, picked, edit, said~)
  self.sources[f.id] = Faces(edit)
}

///|
/// Does a face edit again at the copies' places, each on the body its faces lie on.
fn Run::copy_faces(
  self : Run,
  f : Feature,
  source : Feature,
  edit : FaceEdit,
  copies : Array[Copy],
  copying : Copying,
) -> Unit raise Failure {
  let points = (edit.points)()
  for copy in copies {
    let moved = points.map(p => copy.place.point(p))
    let own = match edit.owner {
      Some(name) => self.instance_targets([name], copy.instance, copying)
      None => None
    }
    let owner = match own {
      Some([name]) => Some(name)
      Some(_) => raise NotCovered("copies of a face edit on several bodies")
      None => edit.owner
    }
    let finder = FaceFinder::new(self, f)
    let body = match self.named_owner(owner) {
      Some(i) => i
      None => self.body_nearest(finder, moved[0])
    }
    let faces = []
    for p in moved {
      if source.kind is ("offset_face" | "draft") {
        finder.within_kernel_reach(body, p)
      }
      let face = finder.face_under(body, source.name, p)
      for i in finder.halves(body, face) {
        if !faces.contains(i) {
          faces.push(i)
        }
      }
    }
    let shape = self.edited(
      f,
      "\{f.id}.\{source.id}.\{copy.instance}",
      self.bodies[body],
      faces,
      edit,
      copy.place,
    )
    self.change(body, shape)
  }
}

///|
/// Splits faces where a plane, another face or sketch curves cross them.
fn Run::split_face_step(self : Run, f : Feature) -> Unit raise Failure {
  let points = points_of(f, "faces")
  let names = f.names("face_names")
  let owners = f.names("face_bodies")
  if !list_in(f.fields, "wires").is_empty() {
    raise NotCovered("splitting faces along 3D curves")
  }
  let targets : Array[PickedFaces] = []
  if owners.is_empty() {
    let names = names[:points.length().min(names.length())].to_owned()
    targets.push(self.picked_faces(f, "Split Face", owner_of(f), points, names))
  } else {
    if owners.length() != points.length() || points.length() > 1000 {
      raise Invalid("Split Face needs one body per face")
    }
    let done = []
    for owner in owners {
      if done.contains(owner) {
        continue
      }
      done.push(owner)
      let own = []
      let called = []
      for k, p in points {
        if owners[k] == owner {
          own.push(p)
          called.push(names.get(k).unwrap_or(""))
        }
      }
      targets.push(self.picked_faces(f, "Split Face", Some(owner), own, called))
    }
  }
  let made = []
  let partly = []
  for picked in targets {
    let target = self.bodies[picked.body]
    guard target.shape.brep is Some(brep) else {
      raise NotCovered("`\{target.name}`, which this step works on,")
    }
    let (tool, key) = self.face_splitter(
      f,
      target,
      names.get(points.length()).unwrap_or(""),
      !owners.is_empty(),
    )
    let list = picked.faces.map(i => i.to_string()).join(",")
    let places = picked.at.map(vec_key).join(";")
    let shape = self.one(
      "split_face|\{f.id}|\{target.shape.revision}|\{list}|\{places}|\{key}\{self.naming_key(target.name)}",
      () => {
        let split = @faces.split_faces(
          brep,
          picked.faces,
          tool,
          apart=divided_faces(target.shape.faces),
        ) catch {
          // spline and turned surfaces are cut as sheets are trimmed
          Unsupported(_)
          | Refused("the tool does not cross the selected faces") =>
            @surfaces.split_faces(brep, picked.faces, tool) catch {
              e => raise sheet_failure(e, "splitting faces")
            }
          e => raise faces_failure(e, "splitting faces:")
        }
        let faces = split_names(
          target.shape,
          split,
          tool,
          self.document.format >= 29,
          f.id,
        )
        let missed = []
        for k, i in picked.faces {
          let n = picked.which[k]
          let first = k == 0 || picked.which[k - 1] != n
          if first &&
            split.missed.contains(i) &&
            !picked.faces
            .iter()
            .zip(picked.which.iter())
            .any(x => x.1 == n && !split.missed.contains(x.0)) {
            let p = picked.at[k]
            missed.push("(\{fixed3(p.x)}, \{fixed3(p.y)}, \{fixed3(p.z)})")
          }
        }
        let said = if missed.is_empty() {
          ""
        } else {
          "the tool does not cross \{missed.length()} of the \{picked.which[picked.which.length() - 1] + 1} picked faces, left whole: at \{missed.join(", ")}"
        }
        Shape::new(Some(split.body), self.names_in(target.name, faces), said~)
      },
    )
    if shape.said != "" && !target.differs() {
      partly.push(shape.said)
    }
    made.push((picked.body, shape))
  }
  for m in made {
    self.change(m.0, m.1)
  }
  if !partly.is_empty() {
    self.notes.push(partly.join("; "))
  }
}

///|
/// A number with three decimals.
fn fixed3(x : Double) -> String {
  if !(x.abs() < 1.0e12) {
    return x.to_string()
  }
  let n = (x.abs() * 1000.0).round().to_int64()
  let digits = (n % 1000L).to_string()
  let zeros = "0".repeat(3 - digits.length())
  "\{if x < 0.0 { "-" } else { "" }}\{n / 1000L}.\{zeros}\{digits}"
}

///|
/// What splits the faces of `target`, in its frame, and what tells it from other tools.
/// `name`: the saved name of the tool's face. `placed`: the step names a body for each face, and
/// its tool is given in the step's own frame.
fn Run::face_splitter(
  self : Run,
  f : Feature,
  target : Body,
  name : String,
  placed : Bool,
) -> (@faces.SplitTool, String) raise Failure {
  if self.document.root.get("body_offsets") is Some(Object(offsets)) &&
    !offsets.is_empty() {
    raise NotCovered("splitting faces of `\{target.name}`")
  }
  // From the step's frame into the body's.
  let into = () => {
    let by = self.seen_from(f, target)
    guard by.inverse() is Some(back) else {
      raise Failure::Invalid(
        "the placement of `\{target.name}` cannot be inverted",
      )
    }
    back
  }
  if field(f.fields, "tool") is Some(tool) {
    guard tool is Object(tool) else {
      raise Invalid("damaged design: `tool` is not a face")
    }
    let called = text_in(tool, "body").unwrap_or("")
    guard self.named_owner(Some(called)) is Some(own) else {
      raise Unknown("body `\{called}`")
    }
    let other = self.bodies[own]
    if self.world(other) != self.world(target) {
      raise NotCovered("splitting faces by a face of another component")
    }
    let finder = FaceFinder::new(self, f)
    let p = vector_in(tool, "point")
    let face = if name == "" {
      let table = finder.table(own)
      let far = face_distances(table.brep, p)
      if !far.any(d => d <= fmax(table.size * 0.05, 1.0e-3)) {
        raise Invalid("no face of `\{called}` at the tool point")
      }
      finder.face_under(own, "Split Face", p)
    } else {
      match finder.locate(Some(own), face_written_now(name), p) {
        At(b, i) if b == own => i
        At(_, _) =>
          raise NotCovered("splitting faces by a face that moved bodies")
        lost => {
          if self.suppressed_makers(f, name) ||
            (lost is Gone && finder.unsure(name)) {
            raise NotCovered("finding the face `\{elided(name)}` again")
          }
          raise reselect(f, name)
        }
      }
    }
    guard other.shape.brep is Some(brep) else {
      raise NotCovered("`\{called}`, which this step works on,")
    }
    return (Face(brep, face), "face|\{other.shape.revision}|\{face}")
  }
  let direction = match field(f.fields, "direction") {
    None => None
    Some(_) => {
      guard vector_in(f.fields, "direction").normalized() is Some(d) else {
        raise Invalid(
          "Split Face: the direction is zero: give it a direction [x, y, z] that isn't [0, 0, 0]",
        )
      }
      Some(d)
    }
  }
  if field(f.fields, "sketch") is Some(id) {
    guard whole(Some(id)) is Some(id) else {
      raise Invalid("damaged design: `sketch` is not a sketch")
    }
    let ss = self.sketch_for(f, id, live=true).placed(into())
    if !ss.sketch.wires.is_empty() &&
      ss.sketch.curves.iter().all(c => c.construction) {
      raise NotCovered("splitting faces along 3D curves")
    }
    let curves = []
    for i, c in ss.sketch.curves {
      if !c.construction {
        let segs = drawn_pieces(ss.sketch, i)
        if !segs.is_empty() {
          curves.push(segs)
        }
      }
    }
    // Lines and arcs were cut along as they are.
    if is_on(f.fields, "drawn_polylines") &&
      !ss.sketch.curves.all(c => {
        c.construction || c.kind is (Line(..) | Circle(..) | Arc(..))
      }) {
      raise NotCovered(
        "splitting faces along the free-form curves of an older design",
      )
    }
    let curves = if is_on(f.fields, "loops") {
      joined_curves(curves)
    } else {
      curves
    }
    if curves.is_empty() {
      raise Invalid("sketch `\{ss.name}` has no curves to split with")
    }
    let along = direction.map(d => into().vector(d))
    return (
      Curves(ss.plane, curves, along),
      "curves|\{ss.revision}|\{plane_key(ss.plane)}|\{is_on(f.fields, "loops")}|\{along.map_or("", vec_key)}",
    )
  }
  let seat = self.plane(f, f.fields.get("plane"), 0)
  if seat.left {
    raise NotCovered("splitting faces by the plane of a face that has moved")
  }
  let plane = if placed {
    guard into().plane(seat.plane) is Some(plane) else {
      raise Invalid(
        "a sketch plane cannot be placed: the placement is not a rigid motion",
      )
    }
    plane
  } else {
    seat.plane
  }
  (Plane(plane), "plane|\{plane_key(plane)}")
}

///|
/// Curves joined end to end (`curve_chains`).
fn joined_curves(
  curves : Array[Array[@values.Seg2]],
) -> Array[Array[@values.Seg2]] {
  let near = (p : @values.Vec2, q : @values.Vec2) => p.dist(q) <= 1.0e-6
  let turned = (p : Array[@values.Seg2]) => {
    let p = p.map(s => s.reversed())
    p.rev_in_place()
    p
  }
  let left = curves.copy()
  let chains = []
  while !left.is_empty() {
    let mut chain = left.remove(0)
    while chain is [first, ..] && chain is [.., last] {
      let (head, tail) = (first.start(), last.end())
      if near(head, tail) {
        break
      }
      let next = left.search_by(p => {
        p is [a, ..] &&
        p is [.., b] &&
        [a.start(), b.end()].any(q => near(q, head) || near(q, tail))
      })
      guard next is Some(i) else { break }
      let p = left.remove(i)
      guard p is [a, ..] && p is [.., b] else { continue }
      let (s, e) = (a.start(), b.end())
      chain = if near(s, tail) {
        [..chain, ..p]
      } else if near(e, tail) {
        [..chain, ..turned(p)]
      } else if near(e, head) {
        [..p, ..chain]
      } else {
        [..turned(p), ..chain]
      }
    }
    chains.push(chain)
  }
  chains
}

///|
/// The names of a body with faces split: each piece is the face it came from, told apart by its
/// side of the tool (`split_pieces`, `split_piece_roles`).
fn split_names(
  target : Shape,
  split : @faces.Split,
  tool : @faces.SplitTool,
  by_place : Bool,
  feature : UInt64,
) -> Array[FaceName] raise Failure {
  let from = split.faces.map(i => [i])
  let brep = split.body
  let names = edited_names(target, brep, from, by_place, feature)
  // What a curve's sides are called, and whether its left is the first.
  let sides : Array[(String, String, Bool, Bool)] = match tool {
    Plane(_) | Face(_, _) => [("+", "-", false, true)]
    Curves(_, curves, _) =>
      curves.map(c => {
        let closed = c is [first, ..] &&
          c is [.., last] &&
          (first.start() - last.end()).len() <=
          1.0e-9 * (1.0 + first.start().len())
        if closed {
          let loop_ : @values.Loop2 = { segs: c, }
          ("in", "out", true, @profile.Loop2Geom::is_ccw(loop_))
        } else {
          ("left", "right", false, true)
        }
      })
  }
  let many = sides.length() > 1
  let roles = split.sides.map(own => {
    guard !own.is_empty() && own.length() == sides.length() else { return None }
    let parts = []
    for k, side in own {
      if side == 0 {
        return None
      }
      let (first, second, closed, ahead) = sides[k]
      let is_first = (side > 0) == ahead
      if closed && !is_first && many {
        continue
      }
      let word = if is_first { first } else { second }
      parts.push(if many { "\{word}:\{k + 1}" } else { word })
    }
    Some(if parts.is_empty() { "out" } else { parts.join(".") })
  })
  // The names builds before gave pieces of pieces.
  let former = target.faces.map(former_name)
  let then = if former.any(n => n is Some(_)) {
    let faces = target.faces.mapi((i, n) => {
      match former[i] {
        Some(name) => { ..n, name, }
        None => n
      }
    })
    Some(edited_names({ ..target, faces, }, brep, from, by_place, feature))
  } else {
    None
  }
  role_names(
    brep,
    names,
    then,
    split.faces.map(i => target.faces.get(i)),
    roles,
    feature,
  )
}

///|
/// `names`, with each piece of a face that has a role in `feature` called by that: `parents` are
/// the faces they are pieces of, and `then` what builds before called pieces of pieces.
fn role_names(
  brep : @brep.Brep,
  names : Array[FaceName],
  then : Array[FaceName]?,
  parents : Array[FaceName?],
  roles : Array[String?],
  feature : UInt64,
) -> Array[FaceName] raise Failure {
  let out = names.copy()
  let renamed : Map[String, Array[Int32]] = Map([])
  for i, role in roles {
    guard role is Some(role) && parents.get(i) is Some(Some(parent)) else {
      continue
    }
    let (stem, inherited, tie) = split_piece(parent.name)
    let name = piece_name(
      stem,
      set_of([..inherited, "F\{feature}:split:\{role}"]),
      tie,
    )
    let before = match (former_name(parent), then) {
      (Some(_), Some(then)) => then[i].name
      _ => names[i].name
    }
    let synonyms = names[i].synonyms.filter(s => {
      former_name(parent) != Some(s) && s != name
    })
    if before != name {
      synonyms.push(before)
    }
    out[i] = { ..names[i], name, synonyms, verified: parent.verified, }
    match renamed.get(name) {
      Some(same) => same.push(i)
      None => renamed[name] = [i]
    }
  }
  // Pieces on one side of every curve: numbered as they lie.
  for name, same in renamed {
    if same.length() < 2 {
      continue
    }
    // The halves of a round wall go by one name.
    let others = []
    for i in 0..<brep.faces.length() {
      if !same.contains(i) {
        others.push(i)
      }
    }
    let groups : Map[Int32, Array[Int32]] = Map([])
    for i in same {
      if !groups.iter().any(g => g.1.contains(i)) {
        groups[i] = @faces.same_surface(brep, [i], apart=others) catch {
          e => raise faces_failure(e, "splitting faces:")
        }
      }
    }
    if groups.length() < 2 {
      continue
    }
    let middles = face_middles(brep)
    let firsts = groups.keys().map(i => (i, middles[i])).to_array()
    for k, first in along_spread(firsts) {
      for i in groups.get_or_default(first, []) {
        if same.contains(i) {
          out[i] = { ..out[i], name: "\{name}#\{k + 1}", verified: false, }
        }
      }
    }
  }
  out
}

///|
/// What a piece a Split Face cut was called by the faces around it (`FaceInfo::former`).
fn former_name(face : FaceName) -> String? {
  let (core, _) = instance_suffix(face.name)
  let (stem, around, _) = split_piece(core)
  if !around.any(is_piece_role) {
    return None
  }
  let root = strip_piece(stem)
  match
    face.synonyms.search_by(s => strip_piece(instance_suffix(s).0) == root) {
    Some(i) => Some(face.synonyms[i])
    None => None
  }
}

///|
/// A step of a design of before format 14 with the face and edge names it saved marked `?`
/// (`v13_to_v14` of `crates/doc/src/format.rs`): they were worked out from geometry, and find
/// nothing.
fn with_older_names_marked(
  fields : Map[String, Json],
  kind : String,
) -> Map[String, Json] {
  fn mark(json : Json) -> Json {
    match json {
      String(s) if s != "" && !s.has_prefix("?") => Json::string("?\{s}")
      _ => json
    }
  }
  fn visit(json : Json) -> Json {
    match json {
      Object(fields) => {
        let picked = fields.get("type") is Some(String("face" | "edge")) &&
          fields.contains("at")
        let out = Map([])
        for key, value in fields {
          out[key] = if picked && key == "name" {
            mark(value)
          } else {
            visit(value)
          }
        }
        Json::object(out)
      }
      Array(items) => Json::array(items.map(visit))
      _ => json
    }
  }
  let out = Map([])
  for key, value in fields {
    let value = visit(value)
    out[key] = match (key, value) {
      ("face_names", Array(names)) => Json::array(names.map(mark))
      ("edge_names", Array(names)) if kind is ("fillet" | "chamfer") =>
        Json::array(names.map(mark))
      ("sketch", Object(sketch)) if kind == "sketch" &&
        sketch.get("links") is Some(Array(links)) => {
        let sketch = sketch.copy()
        sketch["links"] = Json::array(
          links.map(link => {
            guard link is Object(link) && link.get("face_name") is Some(name) else {
              return link
            }
            let link = link.copy()
            link["face_name"] = mark(name)
            Json::object(link)
          }),
        )
        Json::object(sketch)
      }
      _ => value
    }
  }
  out
}

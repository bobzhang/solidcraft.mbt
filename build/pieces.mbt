// Bodies a cut leaves in pieces. Ported from `newly_separated_pieces`, `named_pieces_of`,
// `cut_split_note` and `CutSplit::note` of `crates/doc/src/eval.rs`, and `order_lumps`,
// `piece_key`, `largest_piece`, `recorded_piece` and `stem_piece` of `crates/doc/src/lineage.rs`.

///|
/// The pieces one body was split into in the step being worked out.
priv struct Family {
  /// The pieces by name, with the revision of the shape each was made with.
  members : Array[(String, Int32)]
  /// Whether a cut left them, and not a join of what stays apart.
  cut : Bool
}

///|
/// What a piece is ordered by (`PieceKey`): whether it holds none of the body's faces, the
/// least name of the faces the step made on it, its least face name.
priv struct PieceKey {
  outside : Bool
  made : String?
  least : String
}

///|
fn PieceKey::compare(self : PieceKey, other : PieceKey) -> Int32 {
  if self.outside != other.outside {
    return if self.outside { 1 } else { -1 }
  }
  let c = match (self.made, other.made) {
    (None, None) => 0
    (None, Some(_)) => -1
    (Some(_), None) => 1
    (Some(a), Some(b)) => str_cmp(a, b)
  }
  if c != 0 {
    c
  } else {
    str_cmp(self.least, other.least)
  }
}

///|
/// Whether two names sort by the number of a face told only by its place in a list, which goes
/// by the kernel's order of faces.
fn by_number(a : String, b : String) -> Bool {
  a != b &&
  ({
    let (a, b) = (numbers_out(a), numbers_out(b))
    let mut same = 0
    while same < a.length() && same < b.length() && a[same] == b[same] {
      same += 1
    }
    a[:same].to_owned().contains(":face:")
  })
}

///|
/// Whether SolidCraft may have the two pieces in the other order: a number decides it, or nothing.
fn PieceKey::unsure(self : PieceKey, other : PieceKey) -> Bool {
  if self.outside != other.outside {
    return false
  }
  match (self.made, other.made) {
    (Some(a), Some(b)) if a != b => by_number(a, b)
    (None, Some(_)) | (Some(_), None) => false
    _ => self.least == other.least || by_number(self.least, other.least)
  }
}

///|
/// The pieces of one body with their keys, in the order of these.
priv struct Prepared {
  places : Array[Int32]
  keyed : Array[(PieceKey, Int32)]
  /// The feature that made the body, when it was there before the step.
  source : UInt64?
  /// The stems of the names its faces had then.
  had : Set[String]?
}

///|
/// Whether every piece holds faces of the body and faces the step cut on it.
fn Prepared::eligible(self : Prepared) -> Bool {
  self.source is Some(_) &&
  self.keyed.all(one => !one.0.outside && one.0.made is Some(_))
}

///|
/// Body `i` with the shape a cut left. When that is in more pieces than the body was, each is a
/// body of its own: the first keeps the name, the others are the step's and come right after it.
fn Run::change_cut(
  self : Run,
  f : Feature,
  i : Int32,
  shape : Shape,
) -> Unit raise Failure {
  if self.cut_sheet(f, i, shape) {
    return
  }
  let had = {
    let n = before_regions(self.bodies[i].shape)
    if n > 1 {
      n
    } else {
      1
    }
  }
  self.change(i, shape)
  guard shape.brep is Some(brep) && material_regions(brep) > had else { return }
  self.divide(
    i,
    @boolean.material_regions(brep).map(r => [r]),
    f.id,
    f.body_names,
    cut=true,
    "a cut that leaves `\{self.bodies[i].name}` in pieces",
  )
}

///|
/// Body `i` as a body for each of `parts`, which are its regions (`named_pieces_of`). The first
/// keeps the name; the others, `feature`'s, take the names `stored`. `touching`: the join that
/// parts them, and which of the others touch another.
fn Run::divide(
  self : Run,
  i : Int32,
  parts : Array[Array[Int32]],
  feature : UInt64,
  stored : Array[String],
  cut~ : Bool,
  doing : String,
  touching~ : (UInt64, Array[Bool]) = (0, []),
) -> Unit raise Failure {
  let whole = self.bodies[i]
  let shape = whole.shape
  guard shape.brep is Some(brep) else { return }
  // A body with an offset of its own hands it to the other pieces.
  if self.document.root.get("body_offsets") is Some(Object(offsets)) &&
    !offsets.is_empty() {
    raise NotCovered(doing)
  }
  let lumps = parts.map(regions => {
    @boolean.part(brep, regions) catch {
      _ => raise Failure::NotCovered(doing)
    }
  })
  let taken = self.names()
  let members : Array[(String, Int32)] = []
  let pieces = lumps.mapi((k, lump) => {
    let name = if k == 0 {
      whole.name
    } else {
      let stored = stored.get(self.extra)
      self.extra += 1
      match stored {
        Some(n) if !n.trim().is_empty() && !taken.contains(n) => n
        _ => first_free(taken, "\{whole.name} (\{k})", whole.name, k)
      }
    }
    taken.insert(name)
    let regions = parts[k].map(r => r.to_string()).join(",")
    let piece = self.one("piece|\{shape.revision}|\{regions}", () => {
      let faces = []
      for at in lump.faces {
        guard shape.faces.get(at) is Some(name) else {
          raise Failure::NotCovered(doing)
        }
        faces.push(name)
      }
      let trace = shape.trace.map(t => {
        ..t,
        paths: lump.faces.map(at => t.paths.get(at).unwrap_or([])),
      })
      Shape::new(Some(lump.brep), faces, trace?)
    })
    members.push((name, piece.revision))
    self.touch(name)
    if k == 0 {
      { ..whole, shape: piece, }
    } else {
      {
        ..whole,
        name,
        shape: piece,
        feature,
        // The original leaves them on the first piece, by its name.
        threads: [],
        split_from: Some(whole.name),
        separated_from: if touching.1.get(k - 1) == Some(true) {
          Some((whole.name, touching.0))
        } else {
          None
        },
      }
    }
  })
  self.families.push({ members, cut, })
  let rest = self.bodies[i + 1:].to_owned()
  self.bodies = [..self.bodies[:i], ..pieces, ..rest]
}

///|
/// Whether the step gives a body's name to the largest of the pieces it splits it into
/// (`names_pieces_by_size`).
fn Feature::names_by_size(self : Feature) -> Bool {
  self.kind == "hole" || self.text("operation", "") == "cut"
}

///|
/// The pieces of `family` with their keys (`piece_key`): those that are as the split left them,
/// for one the step changed again is no longer of it. `None` when fewer than two are left.
fn Run::prepared(
  self : Run,
  f : Feature,
  family : Family,
  before : Array[Body],
  by_least : Bool,
) -> Prepared? {
  let places = family.members.filter_map(m => {
    match self.find(m.0) {
      Some(i) if self.bodies[i].shape.revision == m.1 => Some(i)
      _ => None
    }
  })
  places.sort()
  guard places is [first, _, ..] else { return None }
  let maker = self.bodies[first].feature
  if places.any(i => self.bodies[i].feature != maker) &&
    places.filter(i => self.bodies[i].feature != f.id).length() > 1 {
    return None
  }
  // The body they were split off, or else the one with a piece's name (`source_body`).
  let was = (name : String) => before.iter().find_first(b => b.name == name)
  let off = places
    .iter()
    .filter_map(i => self.bodies[i].split_from)
    .filter_map(was)
    .next()
  let source = match off {
    Some(_) => off
    None => places.iter().filter_map(i => was(self.bodies[i].name)).next()
  }
  let had = match source {
    Some(body) if !by_least => {
      let stems : Set[String] = Set([])
      for n in body.shape.faces {
        stems.insert(strip_piece(n.name))
      }
      Some(stems)
    }
    _ => None
  }
  let less = (n : String, other : String?) => {
    match other {
      Some(o) => str_cmp(n, o) < 0
      None => true
    }
  }
  let keyed = places.map(i => {
    let mut least : String? = None
    let mut made : String? = None
    let mut kept = false
    for face in self.bodies[i].shape.faces {
      let n = face.name
      if less(n, least) {
        least = Some(n)
      }
      if had is Some(had) {
        if had.contains(strip_piece(n)) {
          kept = true
        } else if less(n, made) {
          made = Some(n)
        }
      }
    }
    let key : PieceKey = {
      outside: had is Some(_) && !kept,
      made: if kept {
        made
      } else {
        None
      },
      least: least.unwrap_or(""),
    }
    (key, i)
  })
  // Pieces of equal keys keep their order.
  keyed.sort_by((a, b) => {
    let c = a.0.compare(b.0)
    if c != 0 {
      c
    } else {
      a.1.compare(b.1)
    }
  })
  Some({ places, keyed, source: source.map(b => b.feature), had, })
}

///|
/// Hands out the names of the pieces of each split body in the order of their faces' names, and
/// the body's own to the largest piece or the one the design says (`order_lumps`).
fn Run::order_pieces(
  self : Run,
  f : Feature,
  before : Array[Body],
) -> Unit raise Failure {
  if self.families.is_empty() {
    return
  }
  if is_on(f.fields, "shell_piece_order") {
    if field(f.fields, "keep_name_at") is None {
      for family in self.families {
        self.order_older_pieces(f, family)
      }
    }
    if f.kind != "shell" && self.families.any(m => m.cut) {
      self.note_split(before)
    }
    return
  }
  let by_least = is_on(f.fields, "least_face_piece_order")
  let families = self.families.filter_map(m => {
    self.prepared(f, m, before, by_least)
  })
  let eligible = []
  for k, family in families {
    if family.eligible() {
      eligible.push(k)
    }
  }
  // The piece of each family that keeps the body's name, when it is not the first.
  let ahead : Map[Int32, Int32] = Map([])
  if f.names_by_size() && field(f.fields, "name_kept_by") is Some(record) {
    match record {
      Array([]) =>
        if eligible is [k] &&
          before.filter(b => Some(b.feature) == families[k].source).length() ==
          1 {
          if self.largest(families[k].keyed.map(one => one.1)) is Some(at) {
            ahead[k] = at
          }
        }
      Array([Array([id, String(key)])]) =>
        if recorded_piece(self, families, eligible, whole(Some(id)), key)
          is Some((k, at)) {
          ahead[k] = at
        }
      Array(_) => ()
      _ => raise Invalid("damaged design: `name_kept_by` is not a list")
    }
  }
  for k, family in families {
    let keyed = family.keyed.copy()
    let mut chosen : PieceKey? = None
    if ahead.get(k) is Some(at) {
      let first = keyed.remove(at)
      keyed.insert(0, first)
      chosen = Some(first.0)
    }
    let order = keyed.map(one => one.1)
    // The piece put first for its size is that one whatever the order, but among equals.
    let unsure = keyed.mapi((n, one) => {
      keyed
      .mapi((m, other) => (m, other))
      .any(pair => {
        let (m, other) = pair
        m != n &&
        one.0.unsure(other.0) &&
        (chosen is None || (n != 0 && m != 0) || self.same_size(one.1, other.1))
      })
    })
    // Names, owners and places go together; the shapes move.
    let shapes = order.map(i => self.bodies[i].shape)
    for n, place in family.places {
      self.bodies[place] = { ..self.bodies[place], shape: shapes[n], }
    }
    let whole = match family.places {
      [first, ..] => self.bodies[first].name
      [] => ""
    }
    let why = "\{f.name} left `\{whole}` in pieces, and which of them SolidCraft gives this name can't be told yet."
    for n, place in family.places {
      if unsure[n] {
        self.bodies[place] = { ..self.bodies[place], name_note: Some(why), }
      }
    }
  }
  if f.kind != "shell" && self.families.any(m => m.cut) {
    self.note_split(before)
  }
}

///|
/// Hands out the names of a split body's pieces as designs of before format 14 have them
/// (`order_legacy_family`): each to the piece the later features that name it were picked on.
/// The other pieces keep the kernel's order, which isn't known here for what a cut left.
fn Run::order_older_pieces(
  self : Run,
  f : Feature,
  family : Family,
) -> Unit raise Failure {
  let places = family.members.filter_map(m => {
    match self.find(m.0) {
      Some(i) if self.bodies[i].shape.revision == m.1 => Some(i)
      _ => None
    }
  })
  places.sort()
  guard places.length() > 1 else { return }
  let was = places.map(i => self.bodies[i])
  let names = was.map(b => b.name)
  // The piece of each name, where one is picked.
  let mut order : Array[Int32?] = Array::make(names.length(), None)
  let mut free = Array::makei(names.length(), i => i)
  if names.length() <= 64 {
    let picks = self.later_picks(f, names)
    for k, points in picks {
      if points.is_empty() {
        continue
      }
      let mut best : (Double, Int32)? = None
      for i in free {
        guard was[i].shape.brep is Some(brep) else {
          raise NotCovered("pieces of a body named the older way")
        }
        let far = points
          .map(p => face_distances(brep, p).fold(init=@double.infinity, fmin))
          .fold(init=0.0, fmax)
        if best is None || (best is Some((d, _)) && far < d) {
          best = Some((far, i))
        }
      }
      // A pick off every piece tells nothing, and then none does.
      guard best is Some((far, i)) &&
        was[i].shape.brep is Some(brep) &&
        far <= fmax(exact_size(brep), 1.0) * 1.0e-3 else {
        order = Array::make(names.length(), None)
        free = Array::makei(names.length(), i => i)
        break
      }
      order[k] = Some(i)
      free = free.filter(j => j != i)
    }
  }
  let why = if free.length() > 1 &&
    (family.cut || free.any(i => was[i].name_note is Some(_))) {
    Some(
      "\{f.name} left `\{names[0]}` in pieces, and which of them SolidCraft gives this name can't be told yet.",
    )
  } else {
    None
  }
  let rest = free.iter()
  for k, name in names {
    let (piece, name_note) = match order[k] {
      Some(i) => (i, None)
      None => (rest.next().unwrap_or(k), why)
    }
    self.bodies[places[piece]] = {
      ..was[piece],
      name,
      split_from: was[k].split_from,
      separated_from: was[k].separated_from,
      threads: was[k].threads,
      thread_doubts: was[k].thread_doubts,
      name_note,
    }
  }
}

///|
/// For each of the names, the points the features after `f` that name that body have on it.
fn Run::later_picks(
  self : Run,
  f : Feature,
  names : Array[String],
) -> Array[Array[@values.Vec3]] {
  let picks : Array[Array[@values.Vec3]] = names.map(_ => [])
  let mut later = false
  for g in self.document.features {
    if !later {
      later = g.id == f.id
      continue
    }
    guard g.fields.get("body") is Some(String(name)) &&
      names.search(name) is Some(k) else {
      continue
    }
    for key in ["edges", "faces", "face", "position"] {
      guard g.fields.get(key) is Some(Array(items) as value) else { continue }
      if number_triple(value) is Some(p) {
        picks[k].push(p)
      } else {
        picks[k].append(items.filter_map(number_triple))
      }
    }
  }
  picks
}

///|
fn number_triple(value : Json) -> @values.Vec3? {
  guard value is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
    return None
  }
  Some(@values.vec3(x, y, z))
}

///|
/// The family and the place in it of the piece a cut's record names (`recorded_piece`).
fn recorded_piece(
  run : Run,
  families : Array[Prepared],
  eligible : Array[Int32],
  id : UInt64?,
  key : String,
) -> (Int32, Int32)? {
  let of_body = eligible.filter(k => id is Some(_) && families[k].source == id)
  let found = []
  for k in of_body {
    if families[k].keyed.search_by(one => one.0.made == Some(key)) is Some(at) {
      found.push((k, at))
    }
  }
  if found.is_empty() {
    let stem = strip_piece(key)
    for k in of_body {
      guard families[k].had is Some(had) && !had.contains(stem) else {
        continue
      }
      let mut with_stem = []
      for at, one in families[k].keyed {
        if run.bodies[one.1].shape.faces.any(n => strip_piece(n.name) == stem) {
          with_stem = [..with_stem, at]
        }
      }
      if with_stem is [at] {
        found.push((k, at))
      }
    }
  }
  if found is [one] {
    Some(one)
  } else {
    None
  }
}

///|
/// Says which pieces the step split bodies into (`cut_split_note`).
fn Run::note_split(self : Run, before : Array[Body]) -> Unit {
  if self.bodies.any(b => b.differs()) {
    return
  }
  let said = []
  for body in before {
    let prefix = "\{body.name} ("
    let pieces = self.bodies.filter(b => {
      b.name.has_prefix(prefix) && !before.any(old => old.name == b.name)
    })
    if self.find(body.name) is Some(i) && !pieces.is_empty() {
      let each = [self.bodies[i], ..pieces].map(b => {
        let volume = match b.shape.brep {
          Some(brep) => volume_of(brep)
          None => None
        }
        match volume {
          Some(v) => "`\{b.name}` (\{show_mm(v.round())} mm³)"
          None => "`\{b.name}` (?)"
        }
      })
      said.push(
        "the cut split `\{body.name}` into \{each.length()} bodies: \{each.join(", ")}",
      )
    }
  }
  if !said.is_empty() {
    self.notes.push(said.join("; "))
  }
}

///|
/// Whether two pieces are as large, as `largest` has it.
fn Run::same_size(self : Run, a : Int32, b : Int32) -> Bool {
  guard self.bodies[a].shape.brep is Some(one) &&
    self.bodies[b].shape.brep is Some(two) &&
    volume_of(one) is Some(v) &&
    volume_of(two) is Some(w) else {
    return true
  }
  (v - w).abs() <= 1.0e-6 * fmax(v, w)
}

///|
/// The first of the largest pieces (`largest_piece`).
fn Run::largest(self : Run, places : Array[Int32]) -> Int32? {
  let volumes = []
  for i in places {
    guard self.bodies[i].shape.brep is Some(brep) &&
      volume_of(brep) is Some(v) &&
      @values.is_finite(v) else {
      return None
    }
    volumes.push(v)
  }
  let max = volumes.fold(init=0.0, fmax)
  if !(max > 0.0) {
    return None
  }
  volumes.search_by(v => v >= max * (1.0 - 1.0e-6))
}

///|
/// Whether a field is a mark an older design gets as it is opened (`design/steps.mbt`), or one
/// saved beside it, that is read where bodies are joined, split and named, for every step alike.
fn is_format_mark(name : String) -> Bool {
  name
  is ("shell_piece_order"
  | "kernel_piece_order"
  | "least_face_piece_order"
  | "plain_face_names"
  | "touching"
  | "split_names")
}

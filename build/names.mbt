// Names of faces that last: what a feature made each for, and pieces told apart by the
// faces around them. Ported from `crates/doc/src/history_names.rs` (`from_origins`,
// `merged`, `qualify_at`), `crates/doc/src/piece_names.rs` and `along_spread` of
// `crates/doc/src/naming.rs`.

///|
/// A face's name.
#derive(Eq, Debug)
pub struct FaceName {
  name : String
  /// What it answers to besides, as the feature that made it says.
  synonyms : Array[String]
  /// Names of the faces that merged into it.
  aliases : Array[String]
  /// The name follows from what made the face, and not from its place in a list.
  verified : Bool
  /// Rounding decides which piece of a face its number is: it may be another's in SolidCraft.
  level : Bool
}

///|
/// A face's name before pieces are told apart.
priv struct Named {
  face : FaceName
  /// The faces it came from: the operand's number, and the face's there.
  origins : Array[(Int32, Int32)]
  /// Its place among the faces of its name, where its feature says it.
  place : Int32?
}

///|
fn FaceName::unverified(name : String) -> FaceName {
  { name, synonyms: [], aliases: [], verified: false, level: false, }
}

///|
/// The names of a body `feature` built, by its faces' roles; one after `FORMER` is what the face was
/// called up to version 21. One without a role has none yet:
/// it is named by its place in the body it ends up in.
fn made_names(
  roles : Array[Array[String]],
  feature : UInt64,
) -> Array[FaceName] {
  roles.map(own => {
    match own {
      [first, .. rest] =>
        {
          name: "F\{feature}:\{first}",
          synonyms: rest
          .iter()
          .filter(r => !r.has_prefix(FORMER))
          .map(r => "F\{feature}:\{r}")
          .to_array(),
          aliases: rest
          .iter()
          .filter_map(r => r.strip_prefix(FORMER))
          .map(r => "\{FORMER}F\{feature}:\{r}")
          .to_array(),
          verified: true,
          level: false,
        }
      [] => FaceName::unverified("")
    }
  })
}

///|
/// Whether the face has no name of its own in what `feature` makes: it was built without a
/// role, or numbered by an earlier union of the same step.
fn FaceName::unnamed(self : FaceName, feature : UInt64) -> Bool {
  if self.verified {
    return false
  }
  if self.name == "" {
    return true
  }
  strip_piece(self.name).split_once("F\{feature}:face:") is Some(("", place)) &&
  !place.is_empty() &&
  place.iter().all(c => c is ('0'..<='9'))
}

///|
/// The names of a body past `MAX_NAMED_DEPTH`: by place alone.
fn placed_names(body : String, count : Int32) -> Array[FaceName] {
  Array::makei(count, k => {
    FaceName::unverified(strip_piece("\{body}:face:\{k}"))
  })
}

///|
/// The names of a pattern's or a mirror's copy.
fn copied_names(
  names : Array[FaceName],
  feature : UInt64,
  instance : Int32,
) -> Array[FaceName] {
  let copied = (n : String) => {
    if n == "" {
      n
    } else {
      "\{n}@F\{feature}.\{instance}"
    }
  }
  names.map(n => {
    name: copied(n.name),
    synonyms: n.synonyms.map(copied),
    aliases: n.aliases.map(copied),
    verified: n.verified,
    level: n.level,
  })
}

///|
/// The names of the faces of a boolean's result: `origins` says which faces of which
/// operands each came from, `adjacent` which share an edge, `centres` where each lies
/// (asked only when pieces tie). `by_place` is false for designs older than format 29.
fn derived_names(
  origins : Array[Array[(Int32, Int32)]],
  operands : Array[Array[FaceName]],
  adjacent : Array[(Int32, Int32)],
  centres : () -> Array[@values.Vec3],
  by_place : Bool,
  feature : UInt64,
  places~ : Array[Int32?] = [],
) -> Array[FaceName] {
  let named = origins.mapi((i, from) => {
    let from = from.copy()
    from.sort()
    let names : Array[FaceName] = []
    for origin in from {
      let (operand, face) = origin
      if operands.get(operand) is Some(names_of) &&
        names_of.get(face) is Some(n) &&
        !n.unnamed(feature) &&
        !names.any(m => m.name == n.name) {
        names.push(n)
      }
    }
    let face = merged(names).unwrap_or(
      FaceName::unverified("F\{feature}:face:\{i}"),
    )
    { face, origins: from, place: places.get(i).bind(x => x), }
  })
  qualified(named, adjacent, if by_place { Some(centres) } else { None })
}

///|
/// One name for a face made of faces with these names: the face they are all pieces of,
/// else the first; the others become aliases.
fn merged(names : Array[FaceName]) -> FaceName? {
  guard names is [head, ..] else { return None }
  let verified = names.all(n => n.verified)
  let level = names.any(n => n.level)
  let first = head.name
  let mut common = Some(first)
  while common is Some(c) {
    if names.all(n => descends(n.name, c)) {
      break
    }
    common = parent_piece(c)
  }
  let name = match common_piece(names) {
    Some(name) => name
    None => common.unwrap_or(first)
  }
  let aliases = []
  let synonyms = []
  for n in names {
    let gone = if n.name == name {
      for synonym in n.synonyms {
        if synonym != name && !synonyms.contains(synonym) {
          synonyms.push(synonym)
        }
      }
      n.aliases
    } else {
      [n.name, ..n.synonyms, ..n.aliases]
    }
    for other in gone {
      if other != name && !aliases.contains(other) {
        aliases.push(other)
      }
    }
  }
  Some({ name, synonyms, aliases, verified, level, })
}

///|
/// The name the faces have in common: their stem, the faces their qualifiers share and
/// their number, when all have it.
fn common_piece(names : Array[FaceName]) -> String? {
  guard names is [head, .. rest] else { return None }
  let (stem, around, tie) = split_piece(head.name)
  let mut shared = set_of(around)
  let mut same_tie = tie
  for n in rest {
    let (other_stem, around, other_tie) = split_piece(n.name)
    if other_stem != stem {
      return None
    }
    shared = shared.filter(x => around.contains(x))
    if same_tie != other_tie {
      same_tie = None
    }
  }
  let name = if shared.is_empty() {
    stem
  } else {
    "\{stem}#[\{shared.join(",")}]"
  }
  match same_tie {
    Some(tie) => Some("\{name}#\{tie}")
    None => Some(name)
  }
}

///|
/// `ids` in order, each once.
fn set_of(ids : Array[String]) -> Array[String] {
  sorted(Set::from_array(ids).to_array())
}

///|
/// Whether `name` is `stem` or a piece of it, at any depth.
fn descends(name : String, stem : String) -> Bool {
  let mut current = Some(name)
  while current is Some(n) {
    if n == stem {
      return true
    }
    current = parent_piece(n)
  }
  false
}

///|
/// Tells pieces apart: faces that share a name are named by the faces around them that
/// the others lack, and numbered when nothing around them does.
fn qualified(
  named : Array[Named],
  adjacent : Array[(Int32, Int32)],
  centres : (() -> Array[@values.Vec3])?,
) -> Array[FaceName] {
  let names = named.map(x => x.face.name)
  let verified = named.map(x => x.face.verified)
  let level = named.map(x => x.face.level)
  let n = named.length()
  let former : Map[Int32, String] = Map([])
  let mut worked_out : Array[@values.Vec3]? = None
  let in_order = (tied : Array[Int32]) => {
    let at = match (worked_out, centres) {
      (Some(at), _) => at
      (None, Some(centres)) => {
        let at = centres()
        worked_out = Some(at)
        at
      }
      (None, None) => []
    }
    if at.length() != n {
      tied
    } else {
      let centres = tied.map(i => (i, at[i]))
      let order = along_spread(centres)
      if hangs_on_rounding(centres, order) {
        for i in order {
          level[i] = true
        }
      }
      order
    }
  }
  let bounds : Array[Set[String]] = Array::makei(n, _ => Set([]))
  for pair in adjacent {
    let (a, b) = pair
    guard named.get(a) is Some(na) && named.get(b) is Some(nb) else { continue }
    let sa = strip_piece(na.face.name)
    let sb = strip_piece(nb.face.name)
    if a == b || sa == sb {
      continue
    }
    if qualifies_neighbours(sb, nb.face) {
      bounds[a].insert(sb)
    }
    if qualifies_neighbours(sa, na.face) {
      bounds[b].insert(sa)
    }
  }
  for group in groups_of(names) {
    let (base, members) = group
    guard members is [head, _, ..] else { continue }
    let common = Set::from_array(
      bounds[head]
      .to_array()
      .filter(x => members.all(i => bounds[i].contains(x))),
    )
    let (stem, inherited, tie) = split_piece(base)
    let keys = members.map(i => {
      let own = bounds[i].to_array().filter(x => !common.contains(x))
      if own.is_empty() {
        base
      } else {
        piece_name(stem, set_of([..inherited, ..own]), tie)
      }
    })
    for entry in groups_of(keys) {
      let (key, at) = entry
      let tied = at.map(k => members[k])
      if tied is [i] {
        names[i] = key
        continue
      }
      // Numbered by what they came from when that differs, else as they lie.
      let from = i => named[i].origins.map(o => "\{o.0}.\{o.1}").join(" ")
      let places = tied.filter_map(i => named[i].place)
      let along = places.length() == tied.length() &&
        count_distinct(places.map(p => p.to_string())) == tied.length()
      let distinct = along || count_distinct(tied.map(from)) == tied.length()
      let tied = if along {
        // up to version 21 they were numbered as they lie
        let known = tied.map(i => level[i])
        for k, i in in_order(tied.copy()) {
          former[i] = "\{FORMER}\{key}#\{k + 1}"
        }
        for k, i in tied {
          level[i] = known[k]
        }
        stable_sort(tied, (a, b) => named[a].place.compare(named[b].place))
        tied
      } else if !distinct {
        in_order(tied)
      } else if centres is None {
        stable_sort(tied, (a, b) => named[a].origins.compare(named[b].origins))
        tied
      } else {
        // By the operands they came from, not by where a face stood in its operand's
        // list; those of one kind by place.
        let kinds : Array[(Array[Int32], Array[Int32])] = []
        for i in tied {
          let kind = named[i].origins.map(o => o.0)
          match kinds.search_by(k => k.0 == kind) {
            Some(at) => kinds[at].1.push(i)
            None => kinds.push((kind, [i]))
          }
        }
        stable_sort(kinds, (a, b) => a.0.compare(b.0))
        let out = []
        for kind in kinds {
          out.append(in_order(kind.1))
        }
        out
      }
      for k, i in tied {
        names[i] = "\{key}#\{k + 1}"
        if !distinct {
          verified[i] = false
        }
      }
    }
  }
  // A piece's new name can be one a face already had: numbered too, never shared.
  for group in groups_of(names) {
    let (name, same) = group
    if same.length() > 1 {
      for k, i in in_order(same) {
        names[i] = "\{name}#\{k + 1}"
        verified[i] = false
      }
    }
  }
  named.mapi((i, x) => {
    ..x.face,
    name: names[i],
    aliases: match former.get(i) {
      Some(name) if name != FORMER + names[i] => [..x.face.aliases, name]
      _ => x.face.aliases
    },
    verified: verified[i],
    level: level[i],
  })
}

///|
/// Where each name stands in the list, names in order.
fn groups_of(names : Array[String]) -> Array[(String, Array[Int32])] {
  let groups : Map[String, Array[Int32]] = Map([])
  for i, name in names {
    match groups.get(name) {
      Some(members) => members.push(i)
      None => groups[name] = [i]
    }
  }
  sorted(groups.keys().to_array()).map(name => {
    (name, groups.get(name).unwrap_or([]))
  })
}

///|
/// Whether a face may tell its neighbours apart: not one named by its place, nor the
/// side of a sphere, which once was.
fn qualifies_neighbours(stem : String, face : FaceName) -> Bool {
  if !face.verified && named_by_index(stem) {
    return false
  }
  if face.synonyms.is_empty() {
    return true
  }
  let (core, instance) = instance_suffix(stem)
  guard strip_piece(core).strip_suffix(":side") is Some(feature) else {
    return true
  }
  !face.synonyms.any(s => {
    let (role, copy) = instance_suffix(s)
    copy == instance && role.strip_suffix(":sphere") == Some(feature)
  })
}

///|
/// A name and the pattern instances after it (`@F7.2`, one after another).
fn instance_suffix(name : String) -> (String, String) {
  let mut core = name
  while core.rev_find("@") is Some(at) &&
        core[at + 1:].strip_prefix("F") is Some(tail) &&
        tail.split_once(".") is Some((feature, k)) &&
        all_digits(feature) &&
        all_digits(k) {
    core = core[:at].to_owned()
  }
  (core, name[core.length():].to_owned())
}

///|
fn all_digits(s : StringView) -> Bool {
  !s.is_empty() && s.iter().all(c => c >= '0' && c <= '9')
}

///|
fn named_by_index(stem : String) -> Bool {
  match stem.rev_find(":face:") {
    Some(at) => all_digits(stem[at + 6:])
    None => false
  }
}

///|
/// The most bytes a face name may take.
const MAX_NAME_BYTES : Int32 = 512

///|
/// A piece's name: the face's stem, as many of the faces around the piece as the name can
/// hold, and the number that told pieces apart.
fn piece_name(stem : String, faces : Array[String], tie : String?) -> String {
  let kept = []
  // The stem, the `#[` and the `]`.
  let mut len = @utf8.encode(stem).length() + 3
  for face in faces {
    let more = @utf8.encode(face).length() +
      (if kept.is_empty() { 0 } else { 1 })
    if len + more > MAX_NAME_BYTES {
      break
    }
    len += more
    kept.push(face)
  }
  let name = if kept.is_empty() { stem } else { "\{stem}#[\{kept.join(",")}]" }
  match tie {
    Some(tie) => "\{name}#\{tie}"
    None => name
  }
}

///|
/// A piece name's stem, the faces its qualifier lists and its number.
fn split_piece(name : String) -> (String, Array[String], String?) {
  let (stem, around) = match piece_split(name) {
    Some((stem, Some(around))) => (stem, split_top_level(around))
    Some((stem, None)) => (stem, [])
    None => (name, [])
  }
  let tie = match name.rev_find("#") {
    Some(i) if all_digits(name[i + 1:]) => Some(name[i + 1:].to_owned())
    _ => None
  }
  (stem, around, tie)
}

///|
/// The face a piece name is a piece of, `None` when it is not one.
fn parent_piece(name : String) -> String? {
  match piece_split(name) {
    Some((stem, _)) => Some(stem)
    None => None
  }
}

///|
/// The face at the root of a piece's name.
fn strip_piece(name : String) -> String {
  let mut n = name
  while parent_piece(n) is Some(stem) {
    n = stem
  }
  n
}

///|
/// `name` as its stem and what its qualifier holds: `stem#[…]`, `stem#[…]#k` or `stem#k`.
fn piece_split(name : String) -> (String, String?)? {
  let mut rest = name
  let mut numbered = false
  if rest.rev_find("#") is Some(i) && all_digits(rest[i + 1:]) {
    rest = rest[:i].to_owned()
    numbered = true
  }
  if rest.has_suffix("]") {
    let end = rest.length() - 1
    guard matching_open(rest, end) is Some(open) && open >= 1 else {
      return None
    }
    if open > 1 && rest[open - 1:open] == "#" {
      return Some(
        (rest[:open - 1].to_owned(), Some(rest[open + 1:end].to_owned())),
      )
    }
  }
  if numbered && !rest.is_empty() {
    Some((rest, None))
  } else {
    None
  }
}

///|
/// Where the `[` is that the `]` at `close` closes.
fn matching_open(s : String, close : Int32) -> Int32? {
  let mut depth = 0
  for i = close; i >= 0; i = i - 1 {
    if s[i] == ']' {
      depth += 1
    } else if s[i] == '[' {
      depth -= 1
      if depth == 0 {
        return Some(i)
      }
    }
  }
  None
}

///|
/// `s` split at the commas outside brackets and parentheses.
fn split_top_level(s : String) -> Array[String] {
  let out = []
  let mut depth = 0
  let mut parens = 0
  let mut from = 0
  for i in 0..<s.length() {
    let c = s[i]
    if c == '[' {
      depth += 1
    } else if c == ']' {
      depth = if depth > 0 { depth - 1 } else { 0 }
    } else if c == '(' {
      parens += 1
    } else if c == ')' {
      parens = if parens > 0 { parens - 1 } else { 0 }
    } else if c == ',' && depth == 0 && parens == 0 {
      if i > from {
        out.push(s[from:i].to_owned())
      }
      from = i + 1
    }
  }
  if s.length() > from {
    out.push(s[from:].to_owned())
  }
  out
}

///|
/// The items (number, centre) in order along the longest axis of their centres' spread,
/// then the next: how the pieces of one face are numbered.
fn along_spread(centres : Array[(Int32, @values.Vec3)]) -> Array[Int32] {
  guard centres is [head, ..] else { return [] }
  let mut lo = head.1
  let mut hi = head.1
  for c in centres {
    let p = c.1
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let ext = hi - lo
  let tol = fmax(fmax(fmax(ext.x, ext.y), ext.z), 1.0) * 1.0e-9
  let key = (c : @values.Vec3) => {
    let (a, b, d) = if ext.x >= ext.y && ext.x >= ext.z {
      (c.x, c.y, c.z)
    } else if ext.y >= ext.z {
      (c.y, c.z, c.x)
    } else {
      (c.z, c.x, c.y)
    }
    [(a / tol).round(), (b / tol).round(), (d / tol).round()]
  }
  let keyed = centres.map(c => (c.0, key(c.1)))
  stable_sort(keyed, (a, b) => {
    for k in 0..<3 {
      let c = total_cmp(a.1[k], b.1[k])
      if c != 0 {
        return c
      }
    }
    0
  })
  keyed.map(k => k.0)
}

///|
/// How near the centres of two pieces are for rounding to order them: SolidCraft reads them off a
/// mesh.
const LEVEL_PIECES : Double = 1.0e-5

///|
/// Whether rounding decides the order `along_spread` gave `centres`: two that follow each other
/// lie level along the leading axis, or another axis is as long and orders them otherwise.
fn hangs_on_rounding(
  centres : Array[(Int32, @values.Vec3)],
  order : Array[Int32],
) -> Bool {
  let at = Map::from_array(centres)
  let points = order.filter_map(i => at.get(i))
  let axes : Array[(@values.Vec3) -> Double] = [p => p.x, p => p.y, p => p.z]
  let spans = axes.map(along => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for p in points {
      lo = fmin(lo, along(p))
      hi = fmax(hi, along(p))
    }
    hi - lo
  })
  let longest = spans.fold(init=0.0, fmax)
  for k, along in axes {
    if spans[k] < longest - LEVEL_PIECES {
      continue
    }
    for i in 1..<points.length() {
      if !(along(points[i]) - along(points[i - 1]) >= LEVEL_PIECES) {
        return true
      }
    }
  }
  false
}

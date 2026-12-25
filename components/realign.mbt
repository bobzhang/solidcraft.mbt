// Which body of a linked design's new version is which body of the old one. Ported from
// `realign_linked_bodies_with_records` and `same_bodies_by_faces` of
// `crates/engine/src/cmd/component_link.rs`.

///|
/// The bodies of a version of a linked design.
priv struct Version {
  /// Their names in the link's feature, their own names in the design, and those of their faces.
  names : Array[String]
  own : Array[String]
  faces : Array[Array[String]]
}

///|
priv struct Realigned {
  /// The names of the new bodies here, and the old place of each one that was there.
  names : Array[String]
  slots : Array[Int32?]
  /// Names here whose bodies are gone.
  removed : Array[String]
  matched : Int32
}

///|
/// A body's name without the numbers that tell bodies of one name apart.
fn name_family(name : String) -> String {
  let mut base = name.trim().to_owned()
  while base.strip_suffix(")") is Some(inner) &&
        inner.rev_find(" (") is Some(at) &&
        !inner[:at].trim().is_empty() &&
        !inner[at + 2:].iter().any(c => c is ('(' | ')')) {
    base = inner[:at].trim_end().to_owned()
  }
  base
}

///|
/// Each face's name with the one body that has it; `None` when several do.
fn face_owners(faces : Array[Array[String]]) -> Map[String, Int32?] {
  let out : Map[String, Int32?] = Map([])
  for k, names in faces {
    for name in names {
      if name.is_empty() {
        continue
      }
      match out.get(name) {
        None => out[name] = Some(k)
        Some(Some(was)) if was == k => ()
        _ => out[name] = None
      }
    }
  }
  out
}

///|
/// The body of `to` that shares more of these face names than any other does.
fn best_match(
  names : Array[String],
  own : Int32,
  from : Map[String, Int32?],
  to : Map[String, Int32?],
) -> Int32? {
  let votes : Map[Int32, Int32] = Map([])
  for name in Set::from_array(names) {
    if from.get(name) is Some(Some(k)) &&
      k == own &&
      to.get(name) is Some(Some(k)) {
      votes[k] = votes.get(k).unwrap_or(0) + 1
    }
  }
  let mut most = 0
  let mut found = None
  for k, n in votes {
    if n > most {
      most = n
      found = Some(k)
    } else if n == most {
      found = None
    }
  }
  found
}

///|
/// For each new body the old one that the names of their faces show to be the same.
fn same_by_faces(old : Version, new : Version) -> Array[Int32?] {
  if old.faces.length() != old.names.length() ||
    new.faces.length() != new.names.length() ||
    old.faces.is_empty() ||
    new.faces.is_empty() {
    return Array::make(new.names.length(), None)
  }
  let (of_old, of_new) = (face_owners(old.faces), face_owners(new.faces))
  let pairs = new.faces.mapi((j, names) => {
    guard best_match(names, j, of_new, of_old) is Some(k) &&
      best_match(old.faces[k], k, of_old, of_new) is Some(back) &&
      back == j else {
      return None
    }
    let family = name_family(new.names[j])
    if family != "" && family == name_family(old.names[k]) {
      Some(k)
    } else {
      None
    }
  })
  let only = (names : Array[String], name : String) => {
    names.iter().filter(n => n == name).count() == 1
  }
  let sure = pairs.mapi((j, pair) => {
    pair is Some(k) &&
    old.own.length() == old.names.length() &&
    new.own.length() == new.names.length() &&
    old.own[k] != "" &&
    new.own[j] == old.own[k] &&
    only(old.own, old.own[k]) &&
    only(new.own, old.own[k])
  })
  // The exact name on a body the faces leave alone says more than they do.
  for ;; {
    let paired = Set::from_iter(pairs.iter().filter_map(p => p))
    let lone_new = Set([])
    for j, pair in pairs {
      if pair is None {
        lone_new.insert(new.names[j])
      }
    }
    let lone_old = Set([])
    for k, name in old.names {
      if !paired.contains(k) {
        lone_old.insert(name)
      }
    }
    let mut dropped = false
    for j, pair in pairs {
      if pair is Some(k) &&
        !sure[j] &&
        (lone_new.contains(old.names[k]) || lone_old.contains(new.names[j])) {
        pairs[j] = None
        dropped = true
      }
    }
    if !dropped {
      return pairs
    }
  }
}

///|
/// The bodies of `new` with the names their old ones have here, `here`; a new body gets a name
/// that none has or had, `others` being the names of other features' bodies.
fn realign(
  old : Version,
  new : Version,
  here : Array[String],
  others : Set[String],
) -> Realigned {
  let same = same_by_faces(old, new)
  if old.names == new.names &&
    same.mapi((j, k) => k is None || k == Some(j)).all(ok => ok) {
    return {
      names: here,
      slots: new.names.mapi((j, _) => Some(j)),
      removed: [],
      matched: new.names.length(),
    }
  }
  let by_name : Map[String, Array[Int32]] = Map([])
  for k, name in old.names {
    if name != "" {
      by_name.get_or_init(name, () => []).push(k)
    }
  }
  let claimed = Set::from_iter(same.iter().filter_map(p => p))
  let seen : Map[String, Int32] = Map([])
  let slots : Array[Int32?] = new.names.mapi((j, name) => {
    if same[j] is Some(k) {
      return Some(k)
    }
    if name == "" {
      return None
    }
    let nth = seen.get(name).unwrap_or(0)
    seen[name] = nth + 1
    guard by_name.get(name) is Some(places) &&
      places.get(nth) is Some(k) &&
      !claimed.contains(k) else {
      return None
    }
    claimed.insert(k)
    Some(k)
  })
  // By the bodies' own names, when the design's name, which stands for a placeholder, changed.
  if new.own.length() == new.names.length() {
    let own = if old.own.length() == here.length() { old.own } else { here }
    for j, slot in slots {
      if slot is None && new.own[j] != "" {
        for k, name in own {
          if name == new.own[j] && !claimed.contains(k) {
            claimed.insert(k)
            slots[j] = Some(k)
            break
          }
        }
      }
    }
  }
  let kept = Set([])
  for slot in slots {
    if slot is Some(k) && here.get(k) is Some(name) && name != "" {
      kept.insert(name)
    }
  }
  let reserved = kept.copy()
  for name in here {
    if name != "" {
      reserved.insert(name)
    }
  }
  for name in others {
    reserved.insert(name)
  }
  let names = new.names.mapi((j, name) => {
    if slots[j] is Some(k) && here.get(k) is Some(had) && had != "" {
      return had
    }
    let mut free = name
    let mut n = 2
    while free != "" && reserved.contains(free) {
      free = "\{name} (\{n})"
      n += 1
    }
    reserved.insert(free)
    free
  })
  let removed = []
  for k, name in here {
    if name != "" && !claimed.contains(k) && !kept.contains(name) {
      removed.push(name)
    }
  }
  { names, slots, removed, matched: claimed.length(), }
}

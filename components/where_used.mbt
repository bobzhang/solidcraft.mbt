// Which designs link a design, directly or through others, and bringing them up to date, children
// before parents. Ported from `crates/engine/src/cmd/where_used.rs`. SolidCraft scans a folder; here
// the designs are files given by their paths.

///|
/// The levels of designs above one that are followed when none are named.
const DEFAULT_LEVELS : Int32 = 32

///|
const MAX_LEVELS : Int32 = 256

///|
/// The most designs that are read.
const MAX_DESIGNS : Int32 = 10_000

///|
/// The most links followed in all the designs together.
const MAX_TOTAL_LINKS : Int32 = 100_000

///|
/// A design that links the one asked about.
pub struct UsedBy {
  path : String
  /// 1 for a design that links it itself, 2 for one that links such a design, and so on.
  depth : Int32
  /// The files it links, of those listed and the one asked about.
  uses : Array[String]
  /// It is in or above designs that link each other in a circle.
  cycle : Bool
}

///|
pub struct WhereUsed {
  /// Nearest first, each design once.
  parents : Array[UsedBy]
  /// The same designs, children before parents, the ones in or above a circle last.
  order : Array[String]
  /// How many designs were read.
  scanned : Int32
  truncated : Bool
  /// The designs that could not be read, and why.
  unreadable : Array[(String, String)]
  warnings : Array[String]
}

///|
/// A design with the files its links name.
priv struct Linking {
  file : String
  links : Array[String]
}

///|
/// A path without `.` and `..`, its parts parted by `/`.
fn tidy(path : String) -> String {
  let path = path.replace_all(old="\\", new="/")
  let out : Array[String] = []
  for part in path.split("/") {
    match part.to_owned() {
      "" | "." => ()
      ".." =>
        match out.last() {
          Some(last) if last != ".." => out.pop() |> ignore
          _ => if !path.has_prefix("/") { out.push("..") }
        }
      part => out.push(part)
    }
  }
  (if path.has_prefix("/") { "/" } else { "" }) + out.join("/")
}

///|
/// The file that a link in the design `file` names.
fn beside(file : String, link : String) -> String {
  let link = link.replace_all(old="\\", new="/")
  if link.has_prefix("/") || link is ['A'..<='Z' | 'a'..<='z', ':', ..] {
    return tidy(link)
  }
  match file.rev_find("/") {
    Some(i) => tidy("\{file[:i]}/\{link}")
    None => tidy(link)
  }
}

///|
/// Which designs link `target` within `levels`, each once at its shortest depth, and an order that
/// puts every design after the ones it links: the places of the designs, how many of the last ones
/// wait on each other, and whether there are designs above `levels`.
fn analyse(
  designs : Array[Linking],
  target : String,
  levels : Int32,
) -> (Array[(Int32, Int32)], Array[Int32], Int32, Bool) {
  let linked_by : Map[String, Array[Int32]] = Map([])
  for i, design in designs {
    for link in design.links {
      match linked_by.get(link) {
        Some(list) => list.push(i)
        None => linked_by[link] = [i]
      }
    }
  }
  let depth_of : Map[Int32, Int32] = Map([])
  let mut cut = false
  let queue = [(target, 0)]
  let mut at = 0
  while at < queue.length() {
    let (key, depth) = queue[at]
    at += 1
    for i in linked_by.get(key).unwrap_or([]) {
      if designs[i].file == target || depth_of.contains(i) {
        continue
      }
      if depth >= levels {
        cut = true
        continue
      }
      depth_of[i] = depth + 1
      queue.push((designs[i].file, depth + 1))
    }
  }
  let place_of : Map[String, Int32] = Map([])
  for i, _ in depth_of {
    place_of[designs[i].file] = i
  }
  // A design waits for the ones it links.
  let waiting : Map[Int32, Int32] = Map([])
  let above : Map[Int32, Array[Int32]] = Map([])
  for i, _ in depth_of {
    let mut n = 0
    for link in designs[i].links {
      if place_of.get(link) is Some(child) {
        n += 1
        match above.get(child) {
          Some(list) => list.push(i)
          None => above[child] = [i]
        }
      }
    }
    waiting[i] = n
  }
  // The deepest first, then by name.
  let rank = Array::make(designs.length(), 0)
  let named = Array::makei(designs.length(), i => i)
  named.sort_by((a, b) => designs[a].file[:].lexical_compare(designs[b].file[:]))
  for k, i in named {
    rank[i] = k
  }
  let ready : @sorted_set.SortedSet[(Int32, Int32, Int32)] = @sorted_set.SortedSet([],
  )
  let item = (i : Int32) => (-depth_of[i], rank[i], i)
  for i, n in waiting {
    if n == 0 {
      ready.insert(item(i))
    }
  }
  let order = []
  while ready.iter().head() is Some(first) {
    ready.remove(first)
    order.push(first.2)
    for parent in above.get(first.2).unwrap_or([]) {
      waiting[parent] = waiting[parent] - 1
      if waiting[parent] == 0 {
        ready.insert(item(parent))
      }
    }
  }
  let done = Set::from_iter(order.iter())
  let all = depth_of.to_array().map(e => (e.1, rank[e.0], e.0))
  all.sort()
  let stuck = all.filter(e => !done.contains(e.2))
  order.append(stuck.map(e => e.2))
  (all.map(e => (e.2, e.0)), order, stuck.length(), cut)
}

///|
/// The files that the design's components are linked to.
fn links_in(file : String, bytes : Bytes) -> Array[String] raise {
  let root = @design.Design::open(bytes).root()
  guard root.get("links") is Some(Object(links)) else { return [] }
  let out : Set[String] = Set([])
  for _, link in links {
    if link is Object({ "path": String(path), .. }) && path != "" {
      out.insert(beside(file, path))
    }
  }
  out.iter().to_array()
}

///|
/// The designs among `files` that link `path`, directly or through others. `files` has the bytes of
/// each design by its path; a link's path counts from the folder of its design. No geometry is
/// built.
pub fn where_used(
  files : Map[String, Bytes],
  path : String,
  max_depth~ : Int32 = DEFAULT_LEVELS,
) -> WhereUsed raise @timeline.Refused {
  if max_depth < 1 || max_depth > MAX_LEVELS {
    refuse("`max_depth` must be a whole number from 1 to \{MAX_LEVELS}")
  }
  let target = tidy(path)
  let designs : Array[Linking] = []
  let shown : Map[String, String] = Map([(target, path)])
  let unreadable = []
  let warnings = []
  let mut truncated = false
  let mut followed = 0
  for file, bytes in files {
    if !(file.to_lower().has_suffix(".sc") ||
      file.to_lower().has_suffix(".solidcraft")) {
      continue
    }
    if designs.length() + unreadable.length() >= MAX_DESIGNS {
      truncated = true
      warnings.push(
        "more than \{MAX_DESIGNS} designs were given: the rest were not read",
      )
      break
    }
    let key = tidy(file)
    let links = links_in(key, bytes) catch {
      e => {
        unreadable.push((file, @timeline.said(e)))
        continue
      }
    }
    followed += links.length()
    if followed > MAX_TOTAL_LINKS {
      truncated = true
      warnings.push(
        "more than \{MAX_TOTAL_LINKS} links in the designs: the rest were not followed",
      )
      break
    }
    shown[key] = file
    designs.push({ file: key, links, })
  }
  let (parents, order, in_cycle, cut) = analyse(designs, target, max_depth)
  let listed = Set::from_iter(parents.iter().map(p => designs[p.0].file))
  let stuck = Set::from_iter(order[order.length() - in_cycle:].iter())
  if cut {
    warnings.push(
      "designs more than \{max_depth} level(s) above the design are not listed (max_depth)",
    )
  }
  if in_cycle > 0 {
    warnings.push(
      "\{in_cycle} design(s) link each other in a cycle, or sit above one: they come last in `order`",
    )
  }
  let name = (key : String) => shown.get(key).unwrap_or(key)
  {
    parents: parents.map(p => {
      let design = designs[p.0]
      let uses = design.links
        .filter(l => l == target || listed.contains(l))
        .map(name)
      uses.sort_by((a, b) => a[:].lexical_compare(b[:]))
      { path: name(design.file), depth: p.1, uses, cycle: stuck.contains(p.0), }
    }),
    order: order.map(i => name(designs[i].file)),
    scanned: designs.length(),
    truncated,
    unreadable,
    warnings,
  }
}

///|
/// What became of a design above the one that changed.
#derive(Eq, Debug)
pub(all) enum StepStatus {
  /// A dry run would update it, or found nothing to do.
  Planned
  Updated
  Unchanged
  Failed
  Skipped
}

///|
pub struct PropagateStep {
  path : String
  depth : Int32
  mut status : StepStatus
  /// The names of the linked components that follow their designs now, and of those that did.
  updated : Array[String]
  unchanged : Array[String]
  warnings : Array[String]
  /// Its new file is among the ones to write.
  mut saved : Bool
  mut error : String?
}

///|
pub struct Propagated {
  steps : Array[PropagateStep]
  /// The files to write, by their paths. Empty after a dry run.
  files : Map[String, Bytes]
  /// The designs that link the changed one themselves, and those that link it through others.
  direct : Int32
  transitive : Int32
  problems : Int32
  scanned : Int32
  truncated : Bool
  unreadable : Array[(String, String)]
  warnings : Array[String]
}

///|
fn PropagateStep::ends(
  self : PropagateStep,
  status : StepStatus,
  why : String,
) -> Unit {
  self.status = status
  self.error = Some(why)
}

///|
/// Updates the links of one design, and gives its new file when they changed it.
fn update_parent(
  bytes : Bytes,
  step : PropagateStep,
  read_file : (String) -> Bytes raise,
) -> Bytes? {
  let model = @build.Model::open(bytes) catch {
    e => {
      step.ends(Failed, "could not be opened: \{@timeline.said(e)}")
      return None
    }
  }
  if model.design.newer {
    step.ends(Skipped, "saved by a newer SolidCraft: open and update it there")
    return None
  }
  let before = failing(model)
  let mut unread = false
  let root = model.design.root() catch { _ => Map([]) }
  let linked = match root.get("links") {
    Some(Object(links)) => links.keys().filter_map(number).to_array()
    _ => []
  }
  linked.sort()
  for component in linked {
    let name = read(model).name(component) catch { _ => component.to_string() }
    try {
      let bytes = read_file(linked_file(model, component))
      let out = update_link(model, component, bytes)
      (if out.changed { step.updated } else { step.unchanged }).push(name)
      step.warnings.append(out.said)
    } catch {
      e => {
        unread = true
        step.warnings.push("link \{name} was not read: \{@timeline.said(e)}")
      }
    }
  }
  if unread {
    step.ends(
      Failed,
      "a link could not be read, so it was not saved: its other links are as they were on disk",
    )
    return None
  }
  let broken = failing(model)
    .keys()
    .filter(id => !before.contains(id))
    .to_array()
  if !broken.is_empty() {
    broken.sort()
    step.ends(
      Failed,
      "updating its links makes \{broken.length()} feature(s) fail that did not before (ids \{broken.map(id => id.to_string()).join(", ")}), so it was not saved",
    )
    return None
  }
  if step.updated.is_empty() {
    return None
  }
  let unknown = model
    .features()
    .filter(f => f.outcome is NotCovered(_))
    .map(f => f.name)
  if !unknown.is_empty() {
    step.ends(
      Failed,
      "\{unknown.join(", ")} can't be rebuilt here yet, so it can't be told whether the update breaks anything: it was not saved",
    )
    return None
  }
  Some(model.save()) catch {
    e => {
      step.ends(
        Failed,
        "its links were updated but it could not be saved: \{@timeline.said(e)}",
      )
      None
    }
  }
}

///|
/// Bring the designs of `files` above `path` up to date: each one's links are updated after the
/// designs it links, and `files` of the answer has the ones to write. A dry run, the default,
/// writes none and reads each design as it is given, so above the first level it can say less.
/// `open` is the path of the design the user has open: it is left alone. A design that can't be
/// updated whole is left as it is, and so are those above it.
pub fn propagate(
  files : Map[String, Bytes],
  path : String,
  dry_run~ : Bool = true,
  max_depth~ : Int32 = DEFAULT_LEVELS,
  open? : String,
) -> Propagated raise @timeline.Refused {
  let found = where_used(files, path, max_depth~)
  let now : Map[String, Bytes] = Map([])
  for file, bytes in files {
    now[tidy(file)] = bytes
  }
  let out : Map[String, Bytes] = Map([])
  let warnings = found.warnings.copy()
  let unsound : Set[String] = Set([])
  let held_back = []
  let steps = found.order.map(file => {
    guard! found.parents.iter().find_first(p => p.path == file) is Some(parent)
    let step : PropagateStep = {
      path: file,
      depth: parent.depth,
      status: Planned,
      updated: [],
      unchanged: [],
      warnings: [],
      saved: false,
      error: None,
    }
    let below = parent.uses.filter(used => unsound.contains(used))
    if !below.is_empty() {
      step.ends(
        Skipped,
        "not updated: it links \{below.join(", ")}, which failed or was not updated, so it would read it as it is on disk",
      )
      held_back.push(file)
    } else if open is Some(open) && tidy(open) == tidy(file) {
      step.ends(
        Skipped,
        "this is the design open in the session: update its links there (component.update_links)",
      )
    } else {
      let key = tidy(file)
      let made = update_parent(now[key], step, link => {
        guard now.get(beside(key, link)) is Some(bytes) else {
          refuse("the file \{link} is not among the ones given")
        }
        bytes
      })
      if step.status is Planned && !dry_run {
        match made {
          Some(bytes) => {
            now[key] = bytes
            out[file] = bytes
            step.saved = true
            step.status = Updated
          }
          None => step.status = Unchanged
        }
      }
    }
    if step.status is (Failed | Skipped) {
      unsound.insert(file)
    }
    step
  })
  let problems = steps
    .iter()
    .filter(s => s.status is (Failed | Skipped))
    .count()
  if !held_back.is_empty() {
    warnings.push(
      "\{held_back.length()} design(s) above a design that failed or was not updated were not updated: \{held_back.join(", ")}",
    )
  } else if problems > 0 {
    warnings.push(
      "a design that failed or was skipped was left as it is on disk",
    )
  }
  if !found.unreadable.is_empty() {
    warnings.push(
      "\{found.unreadable.length()} design(s) could not be read for their links: one of them may link \{path} and is not in `steps` (see `unreadable`)",
    )
  }
  let direct = found.parents.iter().filter(p => p.depth == 1).count()
  {
    steps,
    files: out,
    direct,
    transitive: found.parents.length() - direct,
    problems,
    scanned: found.scanned,
    truncated: found.truncated,
    unreadable: found.unreadable,
    warnings,
  }
}

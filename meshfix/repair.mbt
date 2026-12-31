// Ported from solidcore-faceted's faceted_exchange/repair.rs: a damaged triangle mesh made the
// closed boundary of a solid. The smallest change comes first, and each step only where it is
// needed: corners a hair apart become one, triangles given twice are there once, edges are split
// where another face meets them part way, each sheet is turned one way, edges of more than two
// triangles keep the two that go together, holes are filled, loose scraps go, slivers go, folds are
// laid flat, and each closed shell faces out of its material. No corner is moved further than
// `FOLD_MOVE`, and nothing is smoothed. Triangles that cross each other are left as they are.

///|
/// What a repair did.
#derive(Eq, @debug.Debug)
pub(all) struct Report {
  /// Triangles given more than once, or as a fin with two backs.
  mut doubled : Int32
  /// Edges split at the corners of another face.
  mut split : Int32
  /// Triangles taken from edges that had more than two.
  mut unhooked : Int32
  /// Holes filled, and the triangles they took.
  mut filled : Int32
  mut added : Int32
  /// Loose scraps taken out.
  mut scraps : Int32
  mut slivers : Int32
  mut folds : Int32
  /// Corners made one where the surface folded over itself.
  mut merged : Int32
  /// Holes left open as the rim of a part that is flat.
  mut sheets : Int32
}

///|
fn Report::none() -> Report {
  {
    doubled: 0,
    split: 0,
    unhooked: 0,
    filled: 0,
    added: 0,
    scraps: 0,
    slivers: 0,
    folds: 0,
    merged: 0,
    sheets: 0,
  }
}

///|
/// A repaired mesh: every edge has two triangles.
pub(all) struct Repaired {
  points : Array[Vec3]
  triangles : Array[(Int32, Int32, Int32)]
  report : Report
}

///|
/// The furthest corner.
const FARTHEST : Double = 1.0e9

///|
/// A mesh repaired, or why it can't be.
pub fn repair(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
) -> Repaired raise Refused {
  let mesh = attempts(points, triangles)
  let mut open = 0
  let mut crowded = 0
  for _, n in edge_counts(mesh.triangles) {
    if n == 1 {
      open += 1
    } else if n > 2 {
      crowded += 1
    }
  }
  // A closed surface that only touches itself is refused also where taking triangles from the edge
  // it does so along and filling the holes would close it: that cuts pieces off.
  guard open > 0 || crowded > 0 || mesh.report.unhooked > 0 else { return mesh }
  let begin = "the repair could not close the mesh: "
  if mesh.report.unhooked > 0 || crowded > 0 {
    let points = points.to_owned()
    let same = same_points(points)
    let exact = triangles.to_owned().map(t => renamed(t, c => same[c]))
    if share_edges(points, exact) {
      raise Refused(
        begin + "closed shells seem to share edges; take the shells apart first",
      )
    }
    if pinched(points, exact) is Some((n, a, b)) {
      let at = (p : Vec3) => "(\{p.x}, \{p.y}, \{p.z})"
      let edges = if n == 1 { "one edge" } else { "\{n} edges, the first" }
      raise Refused(
        begin +
        "it is one closed surface that touches itself along \{edges} from \{at(a)} to \{at(b)}, where four triangles meet; move the two parts apart there first",
      )
    }
  }
  guard open > 0 || crowded > 0 else { return mesh }
  let sheets = match mesh.report.sheets {
    0 => ""
    1 =>
      "; one of its holes is the rim of a part that is flat, which may be a sheet or a solid too thin to tell"
    n =>
      "; \{n} of its holes are the rims of parts that are flat, which may be sheets or solids too thin to tell"
  }
  raise Refused(
    begin +
    "\{count(open, "open edge", "open edges")} and \{count(crowded, "edge", "edges")} of more than two triangles are left\{sheets}",
  )
}

///|
fn count(n : Int32, one : String, more : String) -> String {
  "\{n} \{if n == 1 { one } else { more }}"
}

///|
/// What the repair did, in words; nothing where there was nothing to do.
pub fn Repaired::said(self : Repaired) -> String? {
  let r = self.report
  let list = []
  let say = (n : Int32, one : String, more : String) => {
    if n > 0 {
      list.push(count(n, one, more))
    }
  }
  if r.filled > 0 {
    list.push(
      "\{count(r.filled, "hole", "holes")} filled with \{count(r.added, "triangle", "triangles")}",
    )
  }
  say(
    r.split,
    "edge split where another face meets it",
    "edges split where other faces meet them",
  )
  say(
    r.doubled,
    "triangle that was there twice removed",
    "triangles that were there twice removed",
  )
  say(
    r.unhooked,
    "triangle taken from an edge of more than two",
    "triangles taken from edges of more than two",
  )
  say(r.scraps, "loose scrap removed", "loose scraps removed")
  say(r.slivers, "sliver removed", "slivers removed")
  say(r.folds, "fold laid flat", "folds laid flat")
  say(r.merged, "crowded corner joined", "crowded corners joined")
  if list.is_empty() {
    None
  } else {
    Some("The mesh was repaired: \{list.join(", ")}.")
  }
}

///|
priv enum Attempt {
  /// The mesh, its triangles as given over the corners it has, and what became of them.
  Done(Repaired, Array[Tri], Array[(Tri, Tri)])
  /// Closed pieces that would be gone, by the numbers of their triangles.
  Lost(Array[Int32])
}

///|
/// Closed pieces that the repair would erase are kept as given, beside the rest repaired without
/// them.
fn attempts(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
) -> Repaired raise Refused {
  guard triangles.length() <= MAX_TRIANGLES else {
    raise Refused(
      "the mesh has more than \{MAX_TRIANGLES} triangles, the most that are repaired",
    )
  }
  guard !triangles.is_empty() else {
    raise Refused("the mesh has no triangles")
  }
  let points = points.to_owned()
  for p in points {
    guard p.x.abs() < FARTHEST && p.y.abs() < FARTHEST && p.z.abs() < FARTHEST else {
      raise Refused("a corner of the mesh is no place, or too far away")
    }
  }
  for t in triangles {
    for c in corners(t) {
      guard c >= 0 && c < points.length() else {
        raise Refused("a triangle of the mesh names a corner that isn't there")
      }
    }
  }
  let work : Work = { spent: 0L, }
  let mut rest = Array::makei(triangles.length(), i => i)
  let held = []
  for ;; {
    if rest.is_empty() {
      let none : Repaired = {
        points: [],
        triangles: [],
        report: Report::none(),
      }
      return together(points, triangles, held, none, [], [], work)
    }
    let given = rest.map(i => triangles[i])
    let own = if held.is_empty() { points } else { own_points(points, given) }
    match attempt(own, given, work) {
      Done(mesh, given, made) =>
        return if held.is_empty() {
          mesh
        } else {
          together(points, triangles, held, mesh, given, made, work)
        }
      Lost(list) => {
        let gone = Array::make(rest.length(), false)
        for i in list {
          gone[i] = true
        }
        let left = []
        for i, t in rest {
          if gone[i] {
            held.push(t)
          } else {
            left.push(t)
          }
        }
        rest = left
      }
    }
  }
}

///|
/// Triangles over only the corners they name; the triangles are changed to name them so.
fn own_points(points : Array[Vec3], triangles : Array[Tri]) -> Array[Vec3] {
  let names : Map[Int32, Int32] = Map([])
  let own = []
  for i, t in triangles {
    for c in corners(t) {
      if !names.contains(c) {
        names[c] = own.length()
        own.push(points[c])
      }
    }
    triangles[i] = renamed(t, c => names[c])
  }
  own
}

///|
/// The pieces held put back as they were given beside the repaired mesh. Where the whole is closed
/// it is turned once more.
fn together(
  points : Array[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  held : Array[Int32],
  mesh : Repaired,
  given : Array[Tri],
  made : Array[(Tri, Tri)],
  work : Work,
) -> Repaired raise Refused {
  let same = same_points(points)
  let pieces = held.map(i => renamed(triangles[i], c => same[c]))
  let own = own_points(points, pieces)
  let base = mesh.points.length()
  let pieces = pieces.map(t => renamed(t, c => c + base))
  let points = [..mesh.points, ..own]
  let all = [..mesh.triangles, ..pieces]
  if edge_counts(all).values().all(n => n == 2) {
    by_nesting(points, all, [..given, ..pieces], made, work)
  }
  { points, triangles: all, report: mesh.report, }
}

///|
const MOST_PASSES : Int32 = 3

///|
fn attempt(
  given : Array[Vec3],
  triangles : Array[Tri],
  work : Work,
) -> Attempt raise Refused {
  // The pieces that are closed as given, corners in the very same place being one, as they are in
  // an STL file of a solid.
  let same = same_points(given)
  let exact = triangles.map(t => renamed(t, c => same[c]))
  let closed = closed_pieces(exact)
  let facing = exact.copy()
  orient(given, facing)
  let (points, became) = weld(given, SAME_CORNER)
  let gone = lost(given, points, exact, facing, closed, c => became[c])
  if !gone.is_empty() {
    return Lost(gone)
  }
  let mut list = triangles.map(t => renamed(t, c => became[c])).filter(whole)
  let first = list.copy()
  let reach = Array::make(points.length(), 0.0)
  for t in triangles {
    for c in corners(t) {
      let to = became[c]
      reach[to] = reach[to].fmax((given[c] - points[to]).len())
    }
  }
  let made = []
  let mut report = pass(points, list, Report::none(), work, reach, made)
  for _ in 1..<MOST_PASSES {
    if report.sheets > 0 {
      break
    }
    let names = crowded(points, list, reach)
    if names.is_empty() {
      break
    }
    // Joining corners must not erase a solid.
    let to = (c : Int32) => names.get_or_default(c, c)
    if !lost(points, points, list, list, closed_pieces(list), to).is_empty() {
      break
    }
    let next = list.copy()
    let known = made.length()
    rename(next, names, made)
    if !single(next).contains(true) {
      made.truncate(known)
      break
    }
    report = pass(
      points,
      next,
      { ..report, merged: report.merged + names.length(), },
      work,
      reach,
      made,
    )
    list = next
  }
  if edge_counts(list).values().all(n => n == 2) {
    by_nesting(points, list, first, made, work)
  }
  Done({ points, triangles: list, report, }, first, made)
}

///|
/// Every step once. Gives what was done with what had been before.
fn pass(
  points : Array[Vec3],
  triangles : Array[Tri],
  before : Report,
  work : Work,
  reach : Array[Double],
  made : Array[(Tri, Tri)],
) -> Report raise Refused {
  let report = { ..before, sheets: 0, }
  let stays = single(triangles)
  let given = triangles.length()
  keep(triangles, i => stays[i])
  report.doubled += given - triangles.length()
  if triangles.is_empty() {
    raise Refused(
      "nothing is left of the mesh: its triangles have no area or are there twice",
    )
  }
  report.split += split_at_corners(points, triangles, work, made)
  orient(points, triangles)
  let unhooked = untangle(points, triangles, work)
  if unhooked > 0 {
    report.unhooked += unhooked
    orient(points, triangles)
  }
  // Holes. A fill that makes a flat piece only gives a sheet a back: it is taken out again.
  let known = triangles.length()
  let fills = fill_holes(points, triangles, work)
  let uncertain : Map[Int32, Unit] = Map([])
  if !fills.is_empty() {
    for fill in fills {
      triangles.append(fill)
    }
    let flat = flat_pieces(points, triangles)
    let mut from = known
    for fill in fills {
      if flat[from] {
        report.sheets += 1
        for t in fill {
          for c in corners(t) {
            uncertain[c] = ()
          }
        }
      } else {
        report.filled += 1
        report.added += fill.length()
      }
      from += fill.length()
    }
    keep(triangles, i => i < known || !flat[i])
  }
  report.scraps += remove_debris(points, triangles, uncertain)
  if !uncertain.is_empty() {
    return report
  }
  report.slivers += remove_slivers(points, triangles, reach, made)
  let folds = unfold(points, triangles, made)
  if folds > 0 {
    report.folds += folds
    report.slivers += remove_slivers(points, triangles, reach, made)
  }
  report
}

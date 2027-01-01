// A board's outline: closed loops of curves, of which those inside others are cut out. Ported from
// `Outline` of `crates/engine/src/cmd/board_import.rs`.

///|
/// Ends nearer than this, in mm, are one point.
const JOIN : Double = 1.0e-3

///|
/// How much board a hole keeps to the outline, in mm: a sliver can't be built.
const CLEAR : Double = 1.0e-4

///|
/// Gaps up to this wide, in mm, are closed with a line, as board makers do.
const BRIDGE : Double = 0.05

///|
/// With more open ends the drawing isn't an outline.
const MAX_BRIDGED_ENDS : Int32 = 64

///|
/// End points by their numbers, those that are one point with one number.
priv struct Ends {
  cells : Map[(Double, Double), Array[Int32]]
  at : Array[Vec2]
}

///|
fn Ends::number(self : Ends, p : Vec2) -> Int32 {
  let (x, y) = ((p.x / JOIN).floor(), (p.y / JOIN).floor())
  for dx in [-1.0, 0.0, 1.0] {
    for dy in [-1.0, 0.0, 1.0] {
      if self.cells.get((x + dx, y + dy)) is Some(near) {
        for i in near {
          if self.at[i].dist(p) <= JOIN {
            return i
          }
        }
      }
    }
  }
  let i = self.at.length()
  self.at.push(p)
  match self.cells.get((x, y)) {
    Some(cell) => cell.push(i)
    None => self.cells[(x, y)] = [i]
  }
  i
}

///|
priv struct Outline {
  edges : Array[Edge]
  /// The numbers of each curve's ends. A circle has none.
  ends : Array[(Int32, Int32)?]
}

///|
fn Outline::new(
  geoms : Array[Geom],
  said : Array[String],
) -> Outline raise Refused {
  let points : Ends = { cells: Map([]), at: [], }
  let edges = []
  let ends = []
  let lines = Set([])
  // The arcs by their ends with their middles, and the circles by where their centres are.
  let arcs : Map[(Int32, Int32), Array[Vec2]] = Map([])
  let circles : Map[(Double, Double), Array[(Vec2, Double)]] = Map([])
  let mut repeated = 0
  let mut ignored = 0
  let odd = "the board outline has a curve with a coordinate that is not a number"
  for g in geoms {
    let edge : Edge = match g {
      Line(a, b) => {
        if !(a.is_finite() && b.is_finite()) {
          refuse(odd)
        }
        let (i, j) = (points.number(a), points.number(b))
        if i == j {
          continue
        }
        // A line drawn twice is one edge of the board.
        let key = (Int32::min(i, j), Int32::max(i, j))
        if lines.contains(key) {
          repeated += 1
          continue
        }
        lines.insert(key)
        edges.push(Line(a, b))
        ends.push(Some((i, j)))
        continue
      }
      Arc(c~, a~, b~) => {
        if !(c.is_finite() && a.is_finite() && b.is_finite()) {
          refuse(odd)
        }
        if c.dist(a) <= JOIN {
          continue
        }
        round_edge(c, a, b)
      }
      Circle(c, r) => {
        if !(c.is_finite() && r.is_finite()) {
          refuse(odd)
        }
        if r <= JOIN {
          continue
        }
        Circle(c, r)
      }
      Point(_) | Text(..) => {
        ignored += 1
        continue
      }
      _ => refuse("the board outline has a curve that is not a line or an arc")
    }
    let numbers = edge.ends().map(e => (points.number(e.0), points.number(e.1)))
    // So is an arc or circle: an outline drawn with each of two tools, one of them in steps.
    match (edge, numbers) {
      (Arc(c~, r~, from~, sweep~, ..), Some(key)) => {
        let middle = c + towards(from + sweep / 2.0).scale(r)
        match arcs.get(key) {
          Some(kept) => {
            if kept.any(m => m.dist(middle) <= TRACE) {
              repeated += 1
              continue
            }
            kept.push(middle)
          }
          None => arcs[key] = [middle]
        }
      }
      (Circle(c, r), _) => {
        let (x, y) = ((c.x / TRACE).floor(), (c.y / TRACE).floor())
        let mut seen = false
        for dx in [-1.0, 0.0, 1.0] {
          for dy in [-1.0, 0.0, 1.0] {
            if circles.get((x + dx, y + dy)) is Some(near) &&
              near.any(o => o.0.dist(c) <= TRACE && (o.1 - r).abs() <= TRACE) {
              seen = true
            }
          }
        }
        if seen {
          repeated += 1
          continue
        }
        match circles.get((x, y)) {
          Some(cell) => cell.push((c, r))
          None => circles[(x, y)] = [(c, r)]
        }
      }
      _ => ()
    }
    edges.push(edge)
    ends.push(numbers)
  }
  if repeated > 0 {
    said.push("\{repeated} outline curves drawn twice were used once")
  }
  if ignored > 0 {
    said.push("\{ignored} points or texts on the outline layer were left out")
  }
  if edges.is_empty() {
    refuse("the board outline draws nothing: the file has no lines or arcs")
  }
  // Every end meets another one.
  let degree = Array::make(points.at.length(), 0)
  for e in ends {
    if e is Some((i, j)) {
      degree[i] += 1
      degree[j] += 1
    }
  }
  let open = []
  for i, d in degree {
    if d % 2 == 1 {
      open.push(i)
    }
  }
  let bridged = []
  while open.length() >= 2 && open.length() <= MAX_BRIDGED_ENDS {
    let mut best : (Double, Int32, Int32)? = None
    for x in 0..<open.length() {
      for y in (x + 1)..<open.length() {
        let d = points.at[open[x]].dist(points.at[open[y]])
        if d <= BRIDGE && !(best is Some((least, _, _)) && d >= least) {
          best = Some((d, x, y))
        }
      }
    }
    guard best is Some((d, x, y)) else { break }
    let (i, j) = (open[x], open[y])
    edges.push(Line(points.at[i], points.at[j]))
    ends.push(Some((i, j)))
    bridged.push(d)
    open.remove(y) |> ignore
    open.remove(x) |> ignore
  }
  match bridged {
    [] => ()
    [one] => said.push("closed a gap of \{mm(one)} mm in the board outline")
    _ => {
      let widest = bridged.fold(init=0.0, (a, b) => Double::max(a, b))
      said.push(
        "closed \{bridged.length()} gaps in the board outline, the widest \{mm(widest)} mm",
      )
    }
  }
  if !open.is_empty() {
    let first = points.at[open[0]]
    if open.length() == 1 {
      refuse(
        "the board outline is not closed: it has an open end at \{place(first)}",
      )
    }
    let mut nearest = points.at[open[1]]
    for i in open[1:] {
      if points.at[i].dist(first) < nearest.dist(first) {
        nearest = points.at[i]
      }
    }
    let more = if open.length() > 2 {
      " (\{open.length()} open ends in all)"
    } else {
      ""
    }
    refuse(
      "the board outline is not closed: there is a gap of \{mm(first.dist(nearest))} mm between \{place(first)} and \{place(nearest)}\{more}",
    )
  }
  { edges, ends, }
}

///|
/// The closed loops by their curves, each with how many others are around it: an even number is
/// board, an odd one cut out.
fn Outline::loops(self : Outline) -> Array[(Array[Int32], Int32)] {
  // Curves with a common end are in one loop.
  let parent = Array::makei(self.edges.length(), i => i)
  let root = (i : Int32) => {
    let mut r = i
    while parent[r] != r {
      parent[r] = parent[parent[r]]
      r = parent[r]
    }
    r
  }
  let by_point : Map[Int32, Int32] = Map([])
  for e, ends in self.ends {
    guard ends is Some((i, j)) else { continue }
    for k in [i, j] {
      match by_point.get(k) {
        Some(other) => parent[root(e)] = root(other)
        None => by_point[k] = e
      }
    }
  }
  let index : Map[Int32, Int32] = Map([])
  let groups : Array[Array[Int32]] = []
  for e in 0..<self.edges.length() {
    let r = root(e)
    match index.get(r) {
      Some(g) => groups[g].push(e)
      None => {
        index[r] = groups.length()
        groups.push([e])
      }
    }
  }
  let boxes = groups.map(g => {
    @sketchfile.bounds_of(g.map(e => self.edges[e].geom()))
  })
  let around = (p : Vec2, j : Int32) => {
    guard boxes[j] is Some((low, high)) else { return false }
    // The ray misses the loop when it misses the box.
    if p.y < low.y || p.y > high.y || p.x > high.x {
      return false
    }
    let mut n = 0
    for e in groups[j] {
      n += self.edges[e].crossings(p)
    }
    n % 2 == 1
  }
  groups.mapi((i, group) => {
    let p = match self.edges[group[0]] {
      Line(a, _) | Arc(a~, ..) => a
      Circle(c, r) => c + vec2(r, 0.0)
    }
    let mut depth = 0
    for j in 0..<groups.length() {
      if j != i && around(p, j) {
        depth += 1
      }
    }
    (group, depth)
  })
}

///|
/// Whether `p` is in the board and in no cut-out.
fn Outline::inside(self : Outline, p : Vec2) -> Bool {
  let mut n = 0
  for e in self.edges {
    n += e.crossings(p)
  }
  n % 2 == 1
}

///|
fn Outline::fits_hole(self : Outline, c : Vec2, r : Double) -> Bool {
  self.inside(c) && self.edges.all(e => e.from_point(c) > r + CLEAR)
}

///|
fn Outline::fits_slot(self : Outline, a : Vec2, b : Vec2, r : Double) -> Bool {
  self.inside(a) && self.edges.all(e => e.from_segment(a, b) > r + CLEAR)
}

///|
/// Whether a slot along the arc or circle `path` is wholly in the board.
fn Outline::fits_arc(self : Outline, path : Edge, r : Double) -> Bool {
  let start = match path {
    Line(a, _) | Arc(a~, ..) => a
    Circle(c, radius) => c + vec2(radius, 0.0)
  }
  self.inside(start) &&
  self.edges.all(e => {
    let gap = match e {
      Line(a, b) => path.from_segment(a, b)
      _ => path.from_round(e)
    }
    gap > r + CLEAR
  })
}

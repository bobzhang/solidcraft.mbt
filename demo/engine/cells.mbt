// The cells bodies and planes close off, for Boundary Fill: found as SolidCraft's own dialog
// finds them (`fill_cells` of `crates/ui-egui/src/dialogs.rs`), by the points of a grid.

///|
/// Points along each side of the grid.
const GRID = 20

///|
/// The most bodies and the most planes told apart, and the most cells listed with planes.
const MOST_SIDES = 16

///|
const MOST_CELLS = 64

///|
/// Which of the points lie in a closed mesh: the majority of three skewed rays, as
/// `MeshGeom::contains` asks. The triangles are sorted by where a ray along `dir` meets them.
fn inside(
  mesh : @tess.BodyMesh,
  points : ArrayView[@values.Vec3],
) -> Array[Bool] {
  let votes = Array::make(points.length(), 0)
  let at = mesh.positions
  let triangles = mesh.triangles
  let dirs : Array[@values.Vec3] = [
    { x: 0.5773, y: 0.5774, z: 0.5776, },
    { x: -0.6123, y: 0.3141, z: 0.7254, },
    { x: 0.2718, y: -0.8414, z: 0.4673, },
  ]
  for dir in dirs {
    // Seen along the ray: two axes across it.
    let u = cross(dir, { x: 1.0, y: 0.0, z: 0.0, })
    let v = cross(dir, u)
    let seen = at.map(p => (dot(p, u), dot(p, v)))
    let mut least = (1.0 / 0.0, 1.0 / 0.0)
    let mut most = (-1.0 / 0.0, -1.0 / 0.0)
    for p in seen {
      least = (least_of(least.0, p.0), least_of(least.1, p.1))
      most = (most_of(most.0, p.0), most_of(most.1, p.1))
    }
    let n = 48
    let step = (
      (most.0 - least.0) / n.to_double(),
      (most.1 - least.1) / n.to_double(),
    )
    let slot = (x : Double, low : Double, step : Double) => {
      if step > 0.0 {
        ((x - low) / step).floor().to_int()
      } else {
        0
      }
    }
    let bins : Array[Array[Int32]] = Array::makei(n * n, _ => [])
    for k, t in triangles {
      let (a, b, c) = (seen[t.0], seen[t.1], seen[t.2])
      let low = (
        least_of(a.0, least_of(b.0, c.0)),
        least_of(a.1, least_of(b.1, c.1)),
      )
      let high = (
        most_of(a.0, most_of(b.0, c.0)),
        most_of(a.1, most_of(b.1, c.1)),
      )
      // One slot more on each side, for what rounding moves.
      let range = (low, high, from, step) => {
        (
          (slot(low, from, step) - 1).clamp(min=0, max=n - 1),
          (slot(high, from, step) + 1).clamp(min=0, max=n - 1),
        )
      }
      let (i0, i1) = range(low.0, high.0, least.0, step.0)
      let (j0, j1) = range(low.1, high.1, least.1, step.1)
      for i in i0..<=i1 {
        for j in j0..<=j1 {
          bins[i * n + j].push(k)
        }
      }
    }
    for k, p in points {
      let i = slot(dot(p, u), least.0, step.0)
      let j = slot(dot(p, v), least.1, step.1)
      if i < 0 || i > n || j < 0 || j > n {
        continue
      }
      let mut crossed = 0
      for t in bins[Int32::min(i, n - 1) * n + Int32::min(j, n - 1)] {
        let (a, b, c) = triangles[t]
        if crosses(at[a], at[b], at[c], p, dir) {
          crossed += 1
        }
      }
      if crossed % 2 == 1 {
        votes[k] += 1
      }
    }
  }
  votes.map(n => n >= 2)
}

///|
/// Whether the ray crosses the triangle in front of `o`. A ray through an edge two triangles
/// share crosses exactly one of them.
fn crosses(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
  o : @values.Vec3,
  dir : @values.Vec3,
) -> Bool {
  let before = (p : @values.Vec3, q : @values.Vec3) => {
    p.x < q.x || (p.x == q.x && (p.y < q.y || (p.y == q.y && p.z < q.z)))
  }
  let side = (p : @values.Vec3, q : @values.Vec3) => {
    let v = dot(dir, cross(p - o, q - o))
    if v != 0.0 {
      v > 0.0
    } else {
      before(p, q)
    }
  }
  let normal = cross(b - a, c - a)
  let along = dot(dir, normal)
  if along == 0.0 || along.is_nan() || along.is_inf() {
    return false
  }
  let s = side(a, b)
  side(b, c) == s && side(c, a) == s && dot(a - o, normal) / along > 0.0
}

///|
/// One cell: a point in it, and what it is inside of.
priv struct Cell {
  at : @values.Vec3
  label : String
}

///|
/// The point of the grid nearest the middle of those given, which may itself be outside.
fn middle(points : ArrayView[@values.Vec3]) -> @values.Vec3 {
  let mut sum : @values.Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  for p in points {
    sum = sum + p
  }
  let centre = sum.scale(1.0 / points.length().to_double())
  let mut best = points[0]
  for p in points {
    if apart(p, centre) < apart(best, centre) {
      best = p
    }
  }
  best
}

///|
/// The square of a distance.
fn apart(a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = a - b
  dot(d, d)
}

///|
fn fill_cells(
  tools : Array[(String, @tess.BodyMesh)],
  planes : Array[(String, @values.Plane)],
) -> Array[Cell] {
  let tools = tools[:Int32::min(tools.length(), MOST_SIDES)].to_owned()
  let whole = @geom.points_bounds(tools.map(t => t.1.positions).flatten())
  guard whole is Some((least, most)) else { return [] }
  let n = GRID
  // With planes the grid reaches past the tools, so that a hollow a plane closes at their edge
  // stays inside it, and only a region open to the outside reaches the grid's edge.
  let pad = if planes.is_empty() {
    0.0
  } else {
    most_of(
      most_of(most.x - least.x, most_of(most.y - least.y, most.z - least.z)) *
      0.25,
      1.0e-3,
    )
  }
  let along = (i : Int32, low : Double, high : Double) => {
    let (low, high) = if pad == 0.0 {
      (low, high)
    } else {
      (low - pad, high + pad)
    }
    low + (high - low) * (i.to_double() + 0.5) / n.to_double()
  }
  let points : Array[@values.Vec3] = Array::makei(n * n * n, c => {
    x: along(c / (n * n), least.x, most.x),
    y: along(c / n % n, least.y, most.y),
    z: along(c % n, least.z, most.z),
  })
  // Which tools hold a point (the low bits), and which side of each plane it is on (from 16).
  let signs = Array::make(points.length(), 0U)
  for t, tool in tools {
    for c, held in inside(tool.1, points) {
      if held {
        signs[c] = signs[c] | (1U << t)
      }
    }
  }
  for t, plane in planes {
    let (_, plane) = plane
    let normal = cross(plane.x, plane.y)
    for c, p in points {
      if dot(p - plane.origin, normal) > 0.0 {
        signs[c] = signs[c] | (1U << (MOST_SIDES + t))
      }
    }
  }
  let named = (sign : UInt32) => {
    let names = []
    for t, tool in tools {
      if (sign & (1U << t)) != 0U {
        names.push(tool.0)
      }
    }
    names.join(", ")
  }
  let cells = []
  if planes.is_empty() {
    let groups : Array[(UInt32, Array[@values.Vec3])] = []
    for c, sign in signs {
      if sign == 0U {
        continue
      }
      match groups.iter().find_first(g => g.0 == sign) {
        Some((_, list)) => list.push(points[c])
        None => groups.push((sign, [points[c]]))
      }
    }
    groups.sort_by_key(g => g.0)
    for g in groups {
      cells.push({ at: middle(g.1), label: "Inside \{named(g.0)}", })
    }
    return cells
  }
  // A plane cuts through everything: a cell is what hangs together of one sign.
  let seen = Array::make(points.length(), false)
  let labels : Array[String] = []
  for start in 0..<points.length() {
    if seen[start] {
      continue
    }
    let sign = signs[start]
    let stack = [start]
    let members = []
    let mut open = false
    seen[start] = true
    while stack.pop() is Some(c) {
      members.push(points[c])
      for step in [(n * n, c / (n * n)), (n, c / n % n), (1, c % n)] {
        let (step, i) = step
        if i == 0 || i + 1 == n {
          open = true
        }
        for next in [(i > 0, c - step), (i + 1 < n, c + step)] {
          if next.0 && signs[next.1] == sign && !seen[next.1] {
            seen[next.1] = true
            stack.push(next.1)
          }
        }
      }
    }
    let held = sign & 0xffffU
    if held == 0U && open {
      continue
    }
    let base = if held == 0U {
      "Enclosed by the tools and planes"
    } else {
      "Inside \{named(held)}"
    }
    let sides = planes.mapi((t, plane) => {
      let side = if (sign & (1U << (MOST_SIDES + t))) != 0U {
        "above"
      } else {
        "below"
      }
      "\{side} \{plane.0}"
    })
    let label = "\{base}, \{sides.join(", ")}"
    let same = labels.iter().filter(l => l == label).count()
    labels.push(label)
    cells.push({
      at: middle(members),
      label: if same > 0 {
        "\{label} #\{same + 1}"
      } else {
        label
      },
    })
    if cells.length() >= MOST_CELLS {
      break
    }
  }
  cells
}

///|
/// The bodies a Boundary Fill takes, as they are picked. Those of a component need a frame
/// that the engine does not rebuild yet.
fn fill_tools(
  s : Session,
  asked : Map[String, Json],
) -> Array[@build.Shown] raise Unfit {
  let tools = picked_shown(s, asked)
  if tools.is_empty() {
    raise Unfit("Click the bodies that close off the cells.")
  }
  for b in tools {
    if b.component != 0 {
      raise Unfit(
        "\{b.title} belongs to a component. This port can't fill between the bodies of components yet.",
      )
    }
  }
  tools
}

///|
fn named_planes(given : Map[String, Json]) -> Array[(String, @values.Plane)] {
  let planes = []
  if given.get("planes") is Some(Array(names)) {
    for name in names {
      if name is String(name) && @values.Plane::named(name) is Some(plane) {
        planes.push((name, plane))
      }
    }
  }
  planes
}

///|
/// The cells for the bodies and planes a Boundary Fill is set to, as `add` takes them:
/// `{"cells": [{"at", "label"}]}`, or why there are none as `error`.
#export_name("cells")
pub fn cells(text : String) -> String {
  untry()
  guard session.val is Some(s) &&
    (Some(@json.parse(text)) catch { _ => None })
    is Some(Object({ "fields": Object(given), .. } as asked)) else {
    return "{\"error\":\"No design is open.\"}"
  }
  let answer : Json = try {
    let tools = fill_tools(s, asked).map(b => {
      guard b.brep is Some(brep) && !b.sheet else {
        raise Unfit("\{b.title} is not a closed solid.")
      }
      let mesh = @tess.tessellate(brep, quality) catch {
        _ => raise Unfit("\{b.title} can't be drawn.")
      }
      (b.name, mesh)
    })
    let found = fill_cells(tools, named_planes(given))
    {
      "cells": Json::array(
        found.map(c => { "at": point(c.at), "label": Json::string(c.label) }),
      ),
    }
  } catch {
    Unfit(why) => { "error": Json::string(why) }
  }
  answer.stringify()
}

///|
fn least_of(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
fn most_of(a : Double, b : Double) -> Double {
  if b > a {
    b
  } else {
    a
  }
}

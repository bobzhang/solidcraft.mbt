// Curves that follow a body: what it leaves on the sketch, laid out as `layout` and
// `build_link` of `crates/sketch/src/link.rs` do.

///|
/// What an edge leaves on the sketch.
pub(all) enum Trace {
  Straight(@values.Vec2, @values.Vec2)
  Ring(@values.Vec2, Double)
  /// Counter-clockwise from the second place to the third, about the first.
  Bow(@values.Vec2, @values.Vec2, @values.Vec2)
  /// From the first place to the third, aimed at the second.
  Parabola(@values.Vec2, @values.Vec2, @values.Vec2)
  /// A point alone.
  Spot(@values.Vec2)
}

///|
/// Points nearer than this are one.
const ONE_POINT : Double = 1.0e-7

///|
/// Squares to a millimetre, a little wider than that.
const CELLS : Double = 8388608.0

///|
/// Add the `traces` of what `link` names, as files have a link: their points are fixed, and
/// shared where they meet. The link gets the `names` of the edges they come from. Nothing is
/// added where all of them are linked into the sketch already.
pub fn project(
  sk : @sketch.Sketch,
  link : Map[String, Json],
  traces : Array[Trace],
  names : Array[String],
) -> String raise {
  guard !traces.is_empty() else {
    raise Refused("That leaves nothing on this sketch.")
  }
  let near = (i : Int32, p : @values.Vec2) => {
    (sk.points[i].pos - p).len() <= ONE_POINT
  }
  let intersect = link.get("kind") is Some(String("intersect"))
  // A point alone is there when a link to the same body left it, and not as the end or the middle
  // of a linked curve: that is another reference's.
  let on_curves : Set[Int32] = Set([])
  let same : Array[String] = []
  if intersect && traces.any(t => t is Spot(_)) {
    for c in sk.curves {
      if c.link is Some(_) {
        for p in c.kind.point_ids() {
          on_curves.insert(p)
        }
      }
    }
    let body = body_of(link)
    if sk.to_json() is { "links": Array(links), .. } {
      for other in links {
        if other is Object({ "id": String(id), .. } as fields) &&
          (body is None || body_of(fields) == body) {
          same.push(id)
        }
      }
    }
  }
  let there = (trace : Trace) => {
    if trace is Spot(p) {
      for i, q in sk.points {
        if q.link is Some(id) &&
          same.contains(id) &&
          !on_curves.contains(i) &&
          near(i, p) {
          return true
        }
      }
      return false
    }
    sk.curves.any(c => {
      c.link is Some(_) &&
      (match (trace, c.kind) {
        (Trace::Straight(p, q), Line(a~, b~)) =>
          (near(a, p) && near(b, q)) || (near(a, q) && near(b, p))
        (Trace::Ring(p, r), Circle(c~, r=s)) =>
          near(c, p) && (r - s).abs() <= ONE_POINT
        (Trace::Bow(m, p, q), Arc(c~, a~, b~)) =>
          near(c, m) && near(a, p) && near(b, q)
        _ => false
      })
    })
  }
  if link.get("kind") is Some(String("project" | "intersect")) &&
    traces.all(there) {
    raise Refused("That is in this sketch already.")
  }
  let link = link.copy()
  if traces.length() == names.length() &&
    names.all(n => n != "") &&
    (intersect || Set::from_array(names).length() == names.length()) &&
    !(link.get("edge_name") is Some(_)) {
    link["curve_edges"] = Json::array(names.map(n => Json::string(n)))
  }
  let id = sk.add_link(link)
  // The points made so far, by the square of about 1e-7 they lie in, as `PointIndex` has them.
  let cells : Map[(Double, Double), Array[Int32]] = Map([])
  let cell = (p : @values.Vec2) => {
    ((p.x * CELLS).floor(), (p.y * CELLS).floor())
  }
  let point = (p : @values.Vec2) => {
    let (x, y) = cell(p)
    let mut found = -1
    for dx in [-1.0, 0.0, 1.0] {
      for dy in [-1.0, 0.0, 1.0] {
        for i in cells.get((x + dx, y + dy)).unwrap_or([]) {
          if near(i, p) && (found < 0 || i < found) {
            found = i
          }
        }
      }
    }
    if found >= 0 {
      return found
    }
    let i = sk.add_point(p)
    sk.points[i].fixed = true
    sk.points[i].link = Some(id)
    match cells.get((x, y)) {
      Some(there) => there.push(i)
      None => cells[(x, y)] = [i]
    }
    i
  }
  let lines : Set[(Int32, Int32)] = Set([])
  let mut made = 0
  for trace in traces {
    let kind : @sketch.CurveKind? = match trace {
      Trace::Spot(p) => {
        point(p) |> ignore
        made += 1
        None
      }
      Trace::Straight(p, q) => {
        let (a, b) = (point(p), point(q))
        // A line there already stands for this one too.
        if a == b || lines.contains((a, b)) || lines.contains((b, a)) {
          None
        } else {
          lines.insert((a, b))
          Some(Line(a~, b~))
        }
      }
      Trace::Ring(p, r) => Some(Circle(c=point(p), r~))
      Trace::Bow(m, p, q) => {
        let (c, a, b) = (point(m), point(p), point(q))
        if a != b && c != a {
          Some(Arc(c~, a~, b~))
        } else {
          None
        }
      }
      Trace::Parabola(p, m, q) => {
        let (a, b, apex) = (point(p), point(q), point(m))
        if a != b && apex != a && apex != b {
          Some(Conic(a~, b~, apex~, rho=0.5))
        } else {
          None
        }
      }
    }
    if kind is Some(kind) {
      sk.curves[sk.add_curve(kind)].link = Some(id)
      made += 1
    }
  }
  if made == 0 {
    raise Refused("That leaves nothing on this sketch.")
  }
  id
}

///|
/// The body that a link's source names.
fn body_of(link : Map[String, Json]) -> String? {
  match link.get("source") {
    Some({ "body": String(body), .. }) => Some(body)
    _ => None
  }
}

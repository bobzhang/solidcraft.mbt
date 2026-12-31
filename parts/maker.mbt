// The steps a standard part is made of: sketches held where they are drawn, and what is made from
// them. Ported from the drawing half of crates/engine/src/cmd/parts.rs, and from the commands it
// runs in crates/engine/src/cmd/sketch.rs, features.rs and features_more.rs.

///|
/// A place in the half plane that is turned round z: the distance from the axis, and the height.
priv struct At {
  r : Double
  z : Double
}

///|
fn at(r : Double, z : Double) -> At {
  { r, z, }
}

///|
fn At::same(self : At, other : At) -> Bool {
  (self.r - other.r).abs() <= 1.0e-9 && (self.z - other.z).abs() <= 1.0e-9
}

///|
/// A piece of an outline: lines through points, or an arc from the last point.
priv enum Piece {
  Lines(Array[At])
  Arc(through~ : At, to~ : At)
}

///|
/// A round wall: the name of the face, its radius, and its two ends.
priv struct Wall {
  name : String
  r : Double
  from : Double
  to : Double
}

///|
/// Adds the steps of one part to a design.
priv struct Maker {
  design : @design.Design
  component : UInt64
  walls : Array[Wall]
  /// What its body is called; none: the next number.
  body : String?
}

///|
fn Maker::step(
  self : Maker,
  kind : String,
  title : String,
  fields : Map[String, Json],
  inputs~ : Int32,
  operation? : String,
) -> UInt64 raise {
  fields["component"] = Json::number(self.component.to_double())
  if operation is Some(operation) {
    fields["operation"] = Json::string(operation)
    if operation == "cut" {
      fields["name_kept_by"] = []
    }
  }
  if operation is Some("new_body") && self.body is Some(body) {
    fields["body_names"] = [Json::string(body)]
    fields["requested_body_names"] = [Json::string(body)]
  }
  self.design.add_feature({
    kind,
    title,
    fields,
    inputs,
    bodies: if operation is Some("new_body") {
      1
    } else {
      0
    },
  })
}

///|
/// What one drawing command does: the new points that lie on older ones join them, and the sketch
/// is solved.
fn draw(
  sketch : @sketch.Sketch,
  f : (@sketch.Sketch) -> Unit raise @sketchedit.Refused,
) -> Unit raise {
  let _ = @sketchedit.edit(sketch, sketch => {
    let first = sketch.points.length()
    f(sketch)
    let _ = @sketchedit.connect_new(sketch, first)
  })
}

///|
fn refused(e : @sketch.SketchError) -> @sketchedit.Refused {
  Refused(@timeline.said(e))
}

///|
/// Lines through `points`, and back to the first when `closed`. Their numbers among the curves.
fn draw_lines(
  sketch : @sketch.Sketch,
  points : Array[@values.Vec2],
  closed~ : Bool = false,
) -> Array[Int32] raise {
  let made = []
  draw(sketch, sketch => {
    let n = points.length()
    let ends : Array[Int32?] = Array::make(n, None)
    for i in 0..<(if closed { n } else { n - 1 }) {
      let j = (i + 1) % n
      let (dx, dy) = (points[i].x - points[j].x, points[i].y - points[j].y)
      if (dx * dx + dy * dy).sqrt() < 1.0e-6 {
        raise @sketchedit.Refused::Refused("zero-length line")
      }
      let line = sketch.add_line(points[i], points[j], a?=ends[i], b?=ends[j]) catch {
        e => raise refused(e)
      }
      if sketch.curves[line].kind is Line(a~, b~) {
        ends[i] = Some(a)
        ends[j] = Some(b)
      }
      made.push(line)
    }
  })
  made
}

///|
/// The centre of the circle through three points.
fn centre_through(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
) -> @values.Vec2? {
  let d = 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y))
  if d.abs() < 1.0e-12 {
    return None
  }
  let a2 = a.x * a.x + a.y * a.y
  let b2 = b.x * b.x + b.y * b.y
  let c2 = c.x * c.x + c.y * c.y
  Some(
    @values.vec2(
      (a2 * (b.y - c.y) + b2 * (c.y - a.y) + c2 * (a.y - b.y)) / d,
      (a2 * (c.x - b.x) + b2 * (a.x - c.x) + c2 * (b.x - a.x)) / d,
    ),
  )
}

///|
fn draw_arc(
  sketch : @sketch.Sketch,
  from : @values.Vec2,
  through : @values.Vec2,
  to : @values.Vec2,
) -> Unit raise {
  guard centre_through(from, through, to) is Some(centre) else {
    refuse("the points are collinear")
  }
  let angle = (p : @values.Vec2) => @det.atan2(p.y - centre.y, p.x - centre.x)
  let turn = 2.0 * PI
  let past = (a : Double) => {
    let a = a % turn
    if a < 0.0 {
      a + turn
    } else {
      a
    }
  }
  // An arc is kept anticlockwise; one drawn the other way says so.
  let forward = past(angle(through) - angle(from)) <
    past(angle(to) - angle(from))
  draw(sketch, sketch => {
    let arc = try {
      if forward {
        sketch.add_arc(centre, from, to)
      } else {
        sketch.add_arc(centre, to, from)
      }
    } catch {
      e => raise refused(e)
    }
    sketch.curves[arc].reversed = !forward
  })
}

///|
const PI = 3.14159265358979323846

///|
/// Hold every point and curve where it is.
fn hold(sketch : @sketch.Sketch) -> Unit raise {
  let _ = @sketchedit.edit(sketch, sketch => {
    for p in 1..<sketch.points.length() {
      if !sketch.points[p].fixed {
        let _ = sketch.add_constraint(Fix(p~)) catch { e => raise refused(e) }
      }
    }
    for curve in sketch.curves {
      curve.fixed = true
    }
  })
}

///|
/// A finished sketch on the plane XY, moved up to `z`, or on XZ.
fn Maker::sketched(
  self : Maker,
  sketch : @sketch.Sketch,
  z? : Double,
) -> UInt64 raise {
  hold(sketch)
  let (plane, inputs) : (Json, Int32) = match z {
    None => ({ "type": "origin", "name": "XZ" }, 0)
    Some(z) =>
      (
        {
          "type": "offset",
          "base": { "type": "origin", "name": "XY" },
          "distance": Json::string("\{z} mm"),
        },
        1,
      )
  }
  self.step(
    "sketch",
    "Sketch",
    { "plane": plane, "sketch": sketch.to_json() },
    inputs~,
  )
}

///|
/// Everything drawn in the sketch, pushed up or down by `height`.
fn Maker::extrude(
  self : Maker,
  sketch : UInt64,
  height : Double,
  operation : String,
) -> Unit raise {
  let (distance, direction) = if height >= 0.0 {
    (height, "positive")
  } else {
    (-height, "negative")
  }
  let _ = self.step(
    "extrude",
    "Extrude",
    {
      "sketch": Json::number(sketch.to_double()),
      "profiles": { "type": "all" },
      "extent": {
        "distance": Json::string("\{distance} mm"),
        "convention": "total_distance",
        "direction": Json::string(direction),
      },
    },
    inputs=1,
    operation~,
  )
}

///|
/// A hex prism `across` its flats from `from` to `to`.
fn Maker::hex(
  self : Maker,
  across : Double,
  from : Double,
  to : Double,
  operation : String,
) -> Unit raise {
  let sketch = @sketch.Sketch::new()
  draw(sketch, sketch => {
    let _ = @sketchedit.polygon(
      sketch,
      @values.vec2(0, 0),
      across / 2.0,
      PI / 2.0,
      6,
      outside=true,
    )
  })
  self.extrude(self.sketched(sketch, z=from), to - from, operation)
}

///|
/// A round hole along z.
fn Maker::bore(
  self : Maker,
  d : Double,
  from : Double,
  to : Double,
) -> Unit raise {
  let id = self.step(
    "cylinder",
    "Cylinder",
    {
      "base": [0, 0, Json::number(from)],
      "axis": [0, 0, 1],
      "radius": Json::string("(\{d} mm) / 2"),
      "height": Json::string("\{to - from} mm"),
    },
    inputs=2,
    operation="cut",
  )
  self.walls.push({ name: "F\{id}:side", r: d / 2.0, from, to, })
}

///|
/// Closed outlines turned round z, as one step.
fn Maker::turned(
  self : Maker,
  loops : Array[Array[Piece]],
  operation : String,
) -> Unit raise {
  let sketch = @sketch.Sketch::new()
  // The sketch is on XZ, where y is down.
  let flat = (p : At) => @values.vec2(p.r, -p.z)
  let walls = []
  let lines = (points : Array[At]) => {
    let made = draw_lines(sketch, points.map(flat))
    for i, line in made {
      let (a, b) = (points[i], points[i + 1])
      if a.r == b.r && a.r > 0.0 {
        walls.push((sketch.curves[line].id, a.r, a.z, b.z))
      }
    }
  }
  for pieces in loops {
    let mut first = None
    let mut last = None
    for piece in pieces {
      match piece {
        Lines(points) => {
          lines(points)
          if first is None {
            first = points.get(0)
          }
          last = points.last()
        }
        Arc(through~, to~) => {
          guard last is Some(from) else {
            refuse("an outline starts with a line")
          }
          draw_arc(sketch, flat(from), flat(through), flat(to))
          last = Some(to)
        }
      }
    }
    if first is Some(first) && last is Some(last) && !first.same(last) {
      lines([last, first])
    }
  }
  self.revolve(self.sketched(sketch), walls, operation)
}

///|
/// One outline of straight lines, closed at once as SolidCraft closes it, or by an arc through
/// `through` back to the first point.
fn Maker::turned_points(
  self : Maker,
  points : Array[At],
  operation : String,
  through? : At,
) -> Unit raise {
  let sketch = @sketch.Sketch::new()
  let flat = (p : At) => @values.vec2(p.r, -p.z)
  let made = draw_lines(sketch, points.map(flat), closed=through is None)
  let walls = []
  for i, line in made {
    let (a, b) = (points[i], points[(i + 1) % points.length()])
    if a.r == b.r && a.r > 0.0 {
      walls.push((sketch.curves[line].id, a.r, a.z, b.z))
    }
  }
  if through is Some(through) {
    draw_arc(
      sketch,
      flat(points[points.length() - 1]),
      flat(through),
      flat(points[0]),
    )
  }
  self.revolve(self.sketched(sketch), walls, operation)
}

///|
fn Maker::revolve(
  self : Maker,
  sketch : UInt64,
  walls : Array[(String, Double, Double, Double)],
  operation : String,
) -> Unit raise {
  let id = self.step(
    "revolve",
    "Revolve",
    {
      "sketch": Json::number(sketch.to_double()),
      "profiles": { "type": "all" },
      "axis": { "type": "sketch_axis", "axis": "y" },
      "angle": "360 deg",
      "convention": "sketch_normal",
      "join_profile_arcs": true,
      "join_profile_curves": true,
    },
    inputs=1,
    operation~,
  )
  for wall in walls {
    let (line, r, a, b) = wall
    let (from, to) = if a < b { (a, b) } else { (b, a) }
    self.walls.push({ name: "F\{id}:side:\{line}", r, from, to, })
  }
}

///|
/// The points of an outline without those that a small part puts on one spot.
fn apart(points : Array[At]) -> Array[At] {
  let kept : Array[At] = []
  for p in points {
    if !(kept.last() is Some(q) && q.same(p)) {
      kept.push(p)
    }
  }
  kept
}

///|
/// The name of the round wall of radius `r` at height `z`.
fn Maker::wall(self : Maker, r : Double, z : Double) -> String? {
  self.walls
  .rev()
  .iter()
  .find_first(w => {
    (w.r - r).abs() < 1.0e-9 && z > w.from - 1.0e-9 && z < w.to + 1.0e-9
  })
  .map(w => w.name)
}

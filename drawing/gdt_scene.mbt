// Ported from crates/engine/src/drawing_scene_gdt.rs and crates/feature-drawing/src/gdt_leader.rs:
// tolerance frames and datum features on a sheet, with their leaders.

///|
/// A datum triangle's height and half its base.
const TRIANGLE_MM : Double = 2.5

///|
/// How wide the leader of a frame or a datum is.
const GDT_LEADER_MM : Double = 0.25

///|
/// A tolerance frame or a datum that is drawn: its view, the box round it, what it says ("⌖ | ⌀0.1 | A",
/// or a datum's letters), and why it needs a look, "" when it doesn't.
pub struct ShownGdt {
  id : UInt64
  view : UInt64
  datum : Bool
  box : Aabb2
  text : String
  attention : String
}

///|
/// One that is drawn, round its view's middle.
priv struct DrawnGdt {
  view : UInt64
  group : Group
  text : String
  attention : String
}

///|
/// Where a leader from `toward` meets the straight piece from `a` to `b` square to it, kept off its
/// ends. None when the piece has no length or its `middle` isn't on it: it is curved then.
fn foot_on_line(a : Vec2, b : Vec2, middle : Vec2, toward : Vec2) -> Vec2? {
  let run = b - a
  let length = run.len()
  if !(length > 1.0e-9) {
    return None
  }
  if (cross2(middle - a, run) / length).abs() > 1.0e-6 * fmax(length, 1.0) {
    return None
  }
  let t = (toward - a).dot(run) / (length * length)
  Some(a + run.scale(fmin(fmax(t, 0.05), 0.95)))
}

///|
/// The point of the lines nearest `to`.
fn foot_on_lines(lines : Array[Array[Vec2]], to : Vec2) -> Vec2? {
  let mut best : (Double, Vec2)? = None
  for line in lines {
    for i in 1..<line.length() {
      let (a, b) = (line[i - 1], line[i])
      let run = b - a
      let along = run.dot(run)
      if !(along >= 1.0e-24) {
        continue
      }
      let foot = a + run.scale(fmin(fmax((to - a).dot(run) / along, 0.0), 1.0))
      let away = foot.dist(to)
      if finite(away) && !(best is Some((least, _)) && away >= least) {
        best = Some((away, foot))
      }
    }
  }
  best.map(b => b.1)
}

///|
/// Where a leader to `to` leaves the box from `min` to `max`.
fn nearest_side(min : Vec2, max : Vec2, to : Vec2) -> Vec2 {
  let middle = (min.y + max.y) / 2.0
  if to.x < min.x {
    vec2(min.x, middle)
  } else if to.x > max.x {
    vec2(max.x, middle)
  } else {
    vec2(
      fmin(fmax(to.x, min.x), max.x),
      if to.y < min.y {
        min.y
      } else {
        max.y
      },
    )
  }
}

///|
/// A datum's filled triangle on what it marks at `at`, and its line to `from`; nothing when they
/// are at one place.
fn datum_triangle(at : Vec2, from : Vec2) -> Array[Item] {
  guard (from - at).normalized() is Some(along) else { return [] }
  let room = at.dist(from)
  let height = fmin(TRIANGLE_MM, room)
  let across = along.perp().scale(TRIANGLE_MM)
  let apex = at + along.scale(height)
  let (a, b) = (at - across, at + across)
  let items : Array[Item] = [
    Fill([[Line(a~, b=apex), Line(a=apex, b~), Line(a=b, b=a)]]),
  ]
  if room - height > 1.0e-9 {
    items.push(
      Stroke(
        path=[Line(a=apex, b=from)],
        closed=false,
        width=GDT_LEADER_MM,
        pattern=None,
      ),
    )
  }
  items
}

///|
/// Where the leader to what is controlled ends on paper, for a box round `toward`; none for a frame
/// on a size, whose datum's triangle goes on the dimension's `lines`.
fn MarkedView::leader_end(
  self : MarkedView,
  controls : Controls,
  toward : Vec2,
  lines : Array[Array[Vec2]],
) -> Vec2? raise DrawingError {
  match controls {
    Face(end) => Some(end)
    Size(_) => foot_on_lines(lines, toward)
    Edge(edge, along) => {
      let on = (t : Double?) => {
        self.bodies.settled(
          () => self.bodies.note_end(NoteEnd::Edge(edge, t)),
          near_points,
        )
      }
      let middle = self.frame.to_paper(on(along))
      if along is Some(_) {
        return Some(middle)
      }
      let ends = self.bodies.settled(
        () => {
          let found = self.bodies.edges(edge)
          let line = found.part.shape
            .edge_lines(found.part.name)
            .get(found.pieces[0])
            .unwrap_or([])
          guard line is [a, .., b] else {
            raise Invalid("edge `\{edge.name}` has no length")
          }
          (found.part.place.point(a), found.part.place.point(b))
        },
        (a, b) => near_points(a.0, b.0) && near_points(a.1, b.1),
      )
      match
        foot_on_line(
          self.frame.to_paper(ends.0),
          self.frame.to_paper(ends.1),
          middle,
          toward,
        ) {
        None => Some(middle)
        foot => foot
      }
    }
  }
}

///|
/// Frames and datums round their views' middles, with what each says. Why one isn't drawn, or is
/// drawn without its leader, goes to `gaps`; one that needs a look to `to_check`. `lines` are the dimension lines of the dimensions drawn.
fn Drawing::gdt_groups(
  self : Drawing,
  sheet : Sheet,
  on_view : (UInt64) -> MarkedView? raise DrawingError,
  lines : Map[UInt64, Array[Array[Vec2]]],
  bodies : () -> Result[Bodies, DrawingError],
  gaps : Omitted,
  to_check : Array[String],
) -> Array[DrawnGdt] {
  let out : Array[DrawnGdt] = []
  let (frames, datums) = (
    self.stored("feature_frames"),
    self.stored("datum_features"),
  )
  if frames.is_empty() && datums.is_empty() {
    return out
  }
  // Nothing is on a view that isn't drawn, and only then are there no bodies.
  guard bodies() is Ok(all) else { return out }
  let (_, mm) = self.length_unit(all.unit)
  let per_mm = 1.0 / mm
  let asme = self.is_asme()
  // Records that can't be read are told below, each for itself.
  let findings = self.gdt_findings() catch { _ => [] }
  let add = (
    id : UInt64,
    view : UInt64,
    controls : Controls,
    kind : ObjectKind,
    name : String,
    text : () -> String raise DrawingError,
    corner : (Vec2) -> Vec2,
    box : () -> (Array[Item], Vec2) raise DrawingError,
    leader : (Vec2, Vec2, Vec2) -> Array[Item],
  ) => {
    // One on a view that isn't drawn goes with it.
    guard self.view(view) is Some(v) && v.sheet == sheet.id else { return }
    try {
      guard on_view(view) is Some(on) else { return }
      let (strokes, size) = box()
      let corner = corner(size)
      let items = strokes.filter_map(item => moved(item, corner))
      let why = findings.filter(f => f.0 == id).map(f => f.1)
      let doubted = !why.is_empty()
      let own = match controls {
        Size(dimension) => lines.get(dimension).unwrap_or([])
        _ => []
      }
      let end = on.leader_end(controls, corner + size.scale(0.5), own) catch {
        Invalid(gone) => {
          gaps.left_out.push("the leader of a \{name} (\{gone})")
          gaps.loose.push({ kind, id, why: Invalid(gone), })
          why.push(gone)
          None
        }
        e => raise e
      }
      if end is None && kind is DatumFeature && controls is Size(_) {
        gaps.left_out.push(
          "the leader of a \{name} (the dimension it is on isn't drawn)",
        )
      }
      if end is Some(end) && !(kind is FeatureFrame && controls is Size(_)) {
        items.append(leader(corner, corner + size, end))
      }
      let text = text()
      let why = why.join("; ")
      if doubted {
        to_check.push("the \{name} \{text}: \{why}")
      }
      out.push({
        view,
        group: { object: id, kind, items, },
        text,
        attention: why,
      })
    } catch {
      e => gaps.add(e, "a \{name}", kind, id)
    } noraise {
      _ => ()
    }
  }
  for one in frames {
    let f = FeatureFrame::read(one) catch {
      e => {
        gaps.add(
          e,
          "a tolerance frame",
          FeatureFrame,
          stored_id(one).unwrap_or(0UL),
        )
        continue
      }
    }
    let frame = { ..f.frame, asme, }
    add(
      f.id,
      f.view,
      f.controls,
      FeatureFrame,
      "tolerance frame",
      () => frame.cells(per_mm).join(" | "),
      _ => f.at,
      () => frame.layout(TEXT_MM, per_mm),
      (min, max, end) => {
        let start = nearest_side(min, max, end)
        // A frame on top of what it controls has no leader.
        match EndStyle::FilledArrow.place(end, start, GDT_LEADER_MM) {
          Some((mark, stop)) if end.dist(stop) < end.dist(start) =>
            [
              Stroke(
                path=[Line(a=stop, b=start)],
                closed=false,
                width=GDT_LEADER_MM,
                pattern=None,
              ),
              ..mark,
            ]
          _ => []
        }
      },
    )
  }
  for one in datums {
    let d = DatumFeature::read(one) catch {
      e => {
        gaps.add(e, "a datum", DatumFeature, stored_id(one).unwrap_or(0UL))
        continue
      }
    }
    add(
      d.id,
      d.view,
      d.controls,
      DatumFeature,
      "datum",
      () => d.letters,
      size => d.at - vec2(size.x / 2.0, 0.0),
      () => datum_box(d.letters, TEXT_MM, asme),
      (min, max, end) => {
        let side = nearest_side(min, max, end)
        let start = if side.dist(end) > 2.0 * TRIANGLE_MM {
          side
        } else {
          // Too near for a leader: the triangle points square at the box.
          vec2(fmin(fmax(end.x, min.x), max.x), fmin(fmax(end.y, min.y), max.y))
        }
        datum_triangle(end, start)
      },
    )
  }
  out
}

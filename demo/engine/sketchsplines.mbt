// Splines, conics and blends of the sketch, and what changes a chosen line or spline, from
// `crates/engine/src/cmd/sketch_create.rs`.

///|
/// Draw or change what `what` names; false when it is none of these.
fn splined(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> Bool raise {
  let sk = k.sketch
  let session = () => {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    s
  }
  let lines = () => {
    let lines = indexes(asked.get("curves"), sk.curves.length())
    if lines.is_empty() || lines.any(c => !(sk.curves[c].kind is Line(..))) {
      raise Unfit("Pick lines.")
    }
    lines
  }
  // The one spline that was picked.
  let spline = () => {
    guard indexes(asked.get("curves"), sk.curves.length()) is [c] &&
      sk.curves[c].kind is Spline(..) else {
      raise Unfit("Pick one spline.")
    }
    free_curve(sk, c)
    c
  }
  match what {
    "control" => {
      guard asked.get("points") is Some(Array(points)) &&
        points.length() is (2..<=200) else {
        raise Unfit("A spline needs two points or more.")
      }
      let degree = typed_number(session(), typed(asked, "degree"))
      if degree != degree.floor() || degree < 1.0 || degree > 9.0 {
        raise Unfit("The degree is a whole number from 1 to 9.")
      }
      let through = []
      for p in points {
        let next = place(k, Some(p))
        if through.last() is Some(before) &&
          size(where_is(k, before) - where_is(k, next)) < 1.0e-6 {
          raise Unfit("Two of the points are in one place.")
        }
        through.push(next)
      }
      let closed = asked.get("closed") is Some(True)
      if closed &&
        through.length() > 1 &&
        through.last() is Some(last) &&
        size(where_is(k, last) - where_is(k, through[0])) < 1.0e-6 {
        through.pop() |> ignore
      }
      let c = sk.add_curve(
        @sketch.CurveKind::spline(
          through,
          control=true,
          degree=degree.to_int(),
          periodic=closed,
        ),
      )
      if asked.get("hull") is Some(True) {
        sk.add_spline_control_polygon(c) |> ignore
      }
    }
    "conic" => {
      let rho = typed_number(session(), typed(asked, "rho"))
      if !(rho > 1.0e-6 && rho < 1.0 - 1.0e-6) {
        raise Unfit("The fullness is between 0 and 1.")
      }
      let a = place(k, asked.get("a"))
      let b = place(k, asked.get("b"))
      let apex = place(k, asked.get("over"))
      let at = [a, b, apex].map(p => where_is(k, p))
      if size(at[0] - at[1]) < 1.0e-6 ||
        size(at[1] - at[2]) < 1.0e-6 ||
        size(at[0] - at[2]) < 1.0e-6 {
        raise Unfit("The three points must be apart.")
      }
      sk.add_curve(Conic(a~, b~, apex~, rho~)) |> ignore
    }
    "blend" => {
      guard indexes(asked.get("points"), sk.points.length()) is [a, b] else {
        raise Unfit("Pick the ends of two curves.")
      }
      let order = if asked.get("bend") is Some(True) { 2 } else { 1 }
      @sketchedit.blend(sk, a, b, order~) |> ignore
    }
    "spline_point" => {
      let c = index_in(asked.get("c"), sk.curves.length())
      guard sk.curves[c].kind is Spline(..) else {
        raise Unfit("That is not a spline.")
      }
      free_curve(sk, c)
      guard asked.get("at")
        is Some(Object({ "x": Number(x, ..), "y": Number(y, ..), .. })) else {
        raise Unfit("That is not a place on the sketch.")
      }
      sk.insert_spline_point(c, @values.vec2(x, y)) |> ignore
    }
    "spline_less" => {
      let p = index_in(asked.get("p"), sk.points.length())
      let mut on = None
      for i, c in sk.curves {
        if c.kind is Spline(pts~, ..) && pts.contains(p) {
          on = Some(i)
        }
      }
      guard on is Some(c) else {
        raise Unfit("That is not a point of a spline.")
      }
      free_curve(sk, c)
      sk.remove_spline_point(c, p) |> ignore
    }
    "handles" => {
      let c = spline()
      guard sk.curves[c].kind is Spline(handles~, ..) else { return true }
      if handles.is_empty() {
        sk.add_spline_handles(c)
      } else {
        // The handle points belong to no curve then, and go with the lines and what held them.
        let id = sk.curves[c].id
        let guides = []
        for i, x in sk.curves {
          if x.spline_handle_of == Some(id) {
            guides.push(i)
          }
        }
        sk.remove_curves(guides)
        guard sk.curve_index(id) is Some(c) &&
          sk.curves[c].kind is Spline(handles=[], ..) else {
          raise Unfit("The handles can't be taken away.")
        }
      }
    }
    "hull" => sk.add_spline_control_polygon(spline()) |> ignore
    "reverse" => sk.reverse_spline(spline())
    "merge" => {
      let ids = lines().map(c => sk.curves[c].id)
      if session().model.features().any(f => f.kind == "frame_member") {
        raise Unfit(
          "This design has frame members, which this port can't keep on a merged line yet.",
        )
      }
      @sketchedit.merge_lines(sk, ids) |> ignore
    }
    "endless" => {
      let lines = lines()
      let all = lines.all(c => sk.curves[c].infinite)
      for c in lines {
        if sk.is_control_polygon_segment(c) {
          raise Unfit("The lines of a control polygon keep their ends.")
        }
        sk.curves[c].infinite = !all
        sk.curves[c].construction = !all
        sk.curves[c].centerline = false
      }
    }
    _ => return false
  }
  true
}

///|
/// Refuse to change a curve that a group holds.
fn free_curve(sk : @sketch.Sketch, c : Int32) -> Unit raise Unfit {
  if sk.group_refusal(sk.curves[c].id) is Some(why) {
    raise Unfit(sentence(why))
  }
}

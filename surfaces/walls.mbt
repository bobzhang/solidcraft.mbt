// New in this port, not ported: SMLib's wall over a boundary curve
// (crates/kernel-solidcore/src/surfaces.rs calls it through `thicken`).

///|
/// The wall edge `low` sweeps along `h` up to `high`, the straight edges `first` and `last`
/// joining their starts and their ends. Seen along the surface's own normal the loop runs
/// counter-clockwise; a round wall is written with that normal away from its axis. The face
/// is made to face `low`'s direction crossed with `h`, or against it when `against`.
fn Net::wall(
  self : Net,
  edges : (Int32, Int32, Int32, Int32),
  h : @values.Vec3,
  against : Bool,
  from : @brep.FaceHistory,
) -> Unit raise SurfacesError {
  let (low, high, first, last) = edges
  let e = at(self.edges, low)
  let side = at(self.edges, first).interval
  let other = at(self.edges, last).interval
  let form = e.form()
  let (a, b) = e.interval
  let tall = h.len()
  let zv = unit_of(h)
  if e.curve is Line(start~, end~) {
    let d = end - start
    let speed = d.len()
    let x = unit_of(d)
    guard x.dot(zv).abs() <= 1.0e-9 else {
      raise NotCovered("a wall that leans along its own edge")
    }
    let length = speed * (b - a)
    self.faces.push({
      surface: Plane(origin=start + d.scale(a), u_axis=x, v_axis=zv),
      nurbs: None,
      domain: ((0.0, length), (0.0, tall)),
      loops: [
        [
          {
            edge: first,
            forward: false,
            pcurve: uv_line(v2(0.0, 0.0), v2(0.0, tall), side),
          },
          {
            edge: low,
            forward: true,
            pcurve: uv_line(v2(0.0, 0.0), v2(length, 0.0), e.interval),
          },
          {
            edge: last,
            forward: true,
            pcurve: uv_line(v2(length, 0.0), v2(length, tall), other),
          },
          {
            edge: high,
            forward: false,
            pcurve: uv_line(v2(0.0, tall), v2(length, tall), e.interval),
          },
        ],
      ],
      forward: !against,
      from,
    })
    return
  }
  let top = form.moved(h)
  let round = form.round()
  // a round wall's own normal leaves the axis: its second parameter runs down where the arc
  // turns the other way about `h`
  let down = match round {
    Some((frame, _)) => frame.x_axis.cross(frame.y_axis).dot(h) < 0.0
    None => false
  }
  let rows = if down { (top, form) } else { (form, top) }
  let homogeneous = []
  for i, p in rows.0.points {
    homogeneous.push([p, at(rows.1.points, i)])
  }
  let v_knots = [0.0, 0.0, 1.0, 1.0]
  let net : @brep.Surface = if form.is_plain() {
    Spline(
      u_knots=form.knots,
      v_knots~,
      points=homogeneous.map(r => r.map(plain)),
    )
  } else {
    RationalSpline(u_knots=form.knots, v_knots~, homogeneous~)
  }
  let (surface, nurbs) : (@brep.Surface, @brep.Surface?) = match round {
    Some((frame, radius)) => {
      let frame : @brep.Frame = if down {
        { ..frame, origin: frame.origin + h, y_axis: -frame.y_axis, }
      } else {
        frame
      }
      (Cylinder(frame~, radius~), Some(net))
    }
    None => (net, None)
  }
  let v_low = if down { 1.0 } else { 0.0 }
  let v_high = 1.0 - v_low
  let u_low : NUse = {
    edge: low,
    forward: !down,
    pcurve: uv_line(v2(a, v_low), v2(b, v_low), e.interval),
  }
  let u_high : NUse = {
    edge: high,
    forward: down,
    pcurve: uv_line(v2(a, v_high), v2(b, v_high), e.interval),
  }
  let start : NUse = {
    edge: first,
    forward: down,
    pcurve: uv_line(v2(a, v_low), v2(a, v_high), side),
  }
  let end : NUse = {
    edge: last,
    forward: !down,
    pcurve: uv_line(v2(b, v_low), v2(b, v_high), other),
  }
  self.faces.push({
    surface,
    nurbs,
    domain: ((a, b), (0.0, 1.0)),
    loops: [
      if down {
        [start, u_high, end, u_low]
      } else {
        [start, u_low, end, u_high]
      },
    ],
    forward: down == against,
    from,
  })
}

///|
fn found(map : Map[Int32, Int32], k : Int32) -> Int32 raise SurfacesError {
  match map.get(k) {
    Some(v) => v
    None => raise Broken("a copy that was not made")
  }
}

// Surface from Net: `eval_from_net` of `crates/doc/src/eval_net_edit.rs`.

///|
/// One number for each direction of a saved net.
fn net_pair(
  net : Map[String, Json],
  key : String,
) -> (Json, Json) raise Failure {
  match field(net, key) {
    Some(Object({ "u": u, "v": v, .. })) => (u, v)
    _ => raise Invalid("damaged design: a net's `\{key}`")
  }
}

///|
fn net_numbers(json : Json, what : String) -> Array[Double] raise Failure {
  guard json is Array(items) else {
    raise Invalid("damaged design: a net's `\{what}`")
  }
  items.map(x => {
    guard x is Number(n, ..) else {
      raise Failure::Invalid("damaged design: a net's `\{what}`")
    }
    n
  })
}

///|
/// A new sheet body of one face on the saved net's surface, its face named by its place.
fn Run::surface_from_net_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("Surface from Net", ["net"])
  guard field(f.fields, "net") is Some(Object(net)) else {
    raise Invalid("damaged design: `net` is missing")
  }
  let whole = (json : Json) => {
    guard json is Number(n, ..) &&
      n >= 0.0 &&
      n <= 4294967295.0 &&
      n == n.floor() else {
      raise Failure::Invalid("damaged design: a net's `degree`")
    }
    // Any degree past the limit is refused with its own number.
    if n > 2147483647.0 {
      raise Failure::NotCovered("a net of degree \{n}")
    }
    n.to_int()
  }
  let (du, dv) = net_pair(net, "degree")
  let degree = (whole(du), whole(dv))
  let points = list_in(net, "control_points").map(row => {
    guard points_in(Some(row)) is Some(points) else {
      raise Failure::Invalid("damaged design: a net's `control_points`")
    }
    points
  })
  let knots = match field(net, "knots") {
    None | Some(Null) => None
    Some(_) => {
      let (u, v) = net_pair(net, "knots")
      Some((net_numbers(u, "knots"), net_numbers(v, "knots")))
    }
  }
  let weights = match field(net, "weights") {
    None | Some(Null) => None
    Some(_) =>
      Some(list_in(net, "weights").map(row => net_numbers(row, "weights")))
  }
  let total = points.fold(init=0L, (n, r) => n + r.length().to_int64())
  let longest = points.fold(init=0, (n, r) => Int32::max(n, r.length()))
  let most = @surfaces.MAX_NET_POINTS
  let line = @nurbs.CLAMPED_MAX_CONTROLS
  if total > most.to_int64() || points.length() > line || longest > line {
    raise Invalid(
      "Surface from Net: a net of \{total} control points, more than \{most} in all or \{line} along u or v (too_many_points)",
    )
  }
  let key = "net|\{f.id}|\{degree.0},\{degree.1}|" +
    [
      ..match knots {
        None => ["-"]
        Some((u, v)) => [u.map(bits).join(","), v.map(bits).join(",")]
      },
      points
      .map(r => r.map(p => "\{bits(p.x)},\{bits(p.y)},\{bits(p.z)}").join(";"))
      .join("/"),
      match weights {
        None => "-"
        Some(w) => w.map(r => r.map(bits).join(",")).join("/")
      },
    ].join("|")
  let kept = self.keep(key, () => {
    let made = @surfaces.sheet_from_net(degree, points, knots?, weights?) catch {
      e => raise sheet_failure(e, "a surface from a net")
    }
    match made {
      Refusal(why) =>
        raise Failure::Invalid("Surface from Net: \{why.words} (\{why.code})")
      Sheet(made) =>
        Tools([{ brep: made.body, roles: [["face:0"]], prism: None, }])
    }
  })
  if kept is Tools(tools) {
    self.add_sheets(f, key, tools)
  }
}

// Picking places on a flat pattern view, and the dimensions made of them: `flat_place` and
// `outside_the_flat` of crates/engine/src/cmd/drawing_dimension.rs.

///|
/// The numbered bends' panel keys that read as the original's: features, a line of a side, a far
/// edge.
fn plain_key(key : String) -> Bool {
  key
  .split("/")
  .all(part => {
    part == "?" ||
    part == "far" ||
    (part.strip_prefix("side.l") is Some(n) && all_digits(n)) ||
    (part.strip_prefix("l") is Some(n) && all_digits(n)) ||
    (part.strip_prefix("F") is Some(n) && all_digits(n))
  })
}

///|
fn all_digits(s : StringView) -> Bool {
  s.length() > 0 && s.iter().all(c => c is ('0'..<='9'))
}

///|
/// Every place of the flat a dimension can name, with its kind and its points on the flat: a line's
/// two ends, a corner, or a cut-out's centre and a point of its circle.
fn FlatFeatures::places(
  self : FlatFeatures,
) -> Array[(String, FlatRef, Array[Vec2])] {
  let out = []
  for c in self.corners {
    out.push(("corner", FlatCorner(c.0, c.1), [c.0]))
  }
  for e in self.edges {
    out.push(("edge", FlatEdge(e.a.lerp(e.b, 0.5), e.away), [e.a, e.b]))
  }
  for b in self.bends {
    let (_, s, e, made) = b
    guard reading_way(s, e) is Some(along) else { continue }
    out.push(
      (
        "bend",
        FlatBendLine(
          s.lerp(e, 0.5),
          along,
          apart=self.bend_gap((s, e)),
          made=made.filter(plain_key),
        ),
        [s, e],
      ),
    )
  }
  for h in self.holes {
    let (centre, radius, _) = h
    out.push(
      (
        "circle",
        // What cut it isn't saved: the original knows that of few cut-outs.
        FlatHole(centre, apart=self.hole_gap(centre), made=None),
        [centre, centre + vec2(radius, 0.0)],
      ),
    )
  }
  out
}

///|
/// What is picked at `at` on a flat pattern view: a corner before a line or a round cut-out there.
fn Bodies::pick_flat(
  self : Bodies,
  body : String,
  frame : ViewFrame,
  at : Vec2,
) -> Picked? raise DrawingError {
  let mut best : (Double, Picked)? = None
  for place in self.flat_features(body).places() {
    let (kind, r, points) = place
    let on = points.map(p => frame.to_paper(vec3(p.x, p.y, 0.0)))
    let (rank, gap, line) = match kind {
      "corner" => (0.0, on[0].dist(at), on)
      "circle" => {
        let radius = on[0].dist(on[1])
        let circle = Seg2::Arc(center=on[0], radius~, start=0.0, sweep=2.0 * PI)
        let gap = fmin((on[0].dist(at) - radius).abs(), on[0].dist(at))
        (1.0, gap, circle.polyline(0.05))
      }
      _ => (1.0, distance_to_line(at, on), on)
    }
    if gap > PICK_MM {
      continue
    }
    let score = rank * 1.0e6 + gap
    if !(best is Some((least, _)) && score >= least) {
      best = Some((score, { what: OnFlat(body, r), line, kind, }))
    }
  }
  best.map(found => found.1)
}

///|
/// What a dimension of `picks` on a flat pattern view measures.
fn flat_measures(
  picks : Array[(String, FlatRef)],
  way : Way,
) -> Measures raise DrawingError {
  match picks {
    [(body, FlatHole(_, ..) as hole)] => FlatRadial(body, hole, diameter=true)
    [(_, FlatCorner(_, _))] =>
      raise Invalid("pick what the distance goes to as well")
    [(body, line)] => FlatLength(body, line, way)
    [(body, a), (_, b)] => FlatDistance(body, a, b, way)
    _ => raise Invalid("a dimension is of one or two things")
  }
}

///|
/// The offset that puts a new dimension's line the drawing's spacing past the flat's outline, on
/// the side what it measures is nearer to.
fn Drawing::outside_the_flat(
  self : Drawing,
  view : ResolvedView,
  body : String,
  way : Way,
  found : Measured,
  bodies : Bodies,
) -> Double? raise DrawingError {
  guard found.points is [first, .., last] else { return None }
  let on = (p : Vec3) => vec2(p.dot(view.basis.x), p.dot(view.basis.y))
  let (a, b) = (on(first), on(last))
  guard LineCoords::forward(way, b - a) is Some(coords) else { return None }
  let middle = (a + b).scale(0.5)
  let mut low = 0.0
  let mut high = 0.0
  for e in bodies.flat_features(body).edges {
    for p in [e.a, e.b] {
      let d = (on(vec3(p.x, p.y, 0.0)) - middle).dot(coords.normal)
      low = fmin(low, d)
      high = fmax(high, d)
    }
  }
  let factor = view.scale.factor()
  let spacing = match self.record.get("dimension_spacing") {
    Some({ "offset_mm": Number(mm, ..), .. }) => mm
    _ => 10.0
  }
  Some(
    if high <= -low {
      high * factor + spacing
    } else {
      low * factor - spacing
    },
  )
}

///|
fn dist(a : Point, b : Point) -> Double {
  @det.hypot(a.x - b.x, a.y - b.y)
}

///|
fn shaft_of(modul : Double, teeth : Int32, shift : Double) -> External {
  {
    modul,
    teeth,
    pressure_angle: 20.0,
    addendum: 1.0,
    dedendum: 1.25,
    shift,
    tool_tip_radius: 0.3,
    thinning: 0.0,
  }
}

///|
fn splined_shaft() -> External {
  {
    modul: 1.5,
    teeth: 20,
    pressure_angle: 30.0,
    addendum: 0.5,
    dedendum: 0.85,
    shift: 0.0,
    tool_tip_radius: 0.4,
    thinning: 0.0,
  }
}

///|
/// Plain teeth, shifted ones, few (undercut), steep flanks, a sharp tool, thinned.
fn cases() -> Array[(String, External)] {
  [
    ("20", shaft_of(2.0, 20, 0.0)),
    ("7, undercut", shaft_of(3.0, 7, 0.0)),
    ("9, undercut", shaft_of(1.0, 9, -0.1)),
    ("10, shifted", shaft_of(3.0, 10, 0.5)),
    ("120", shaft_of(0.5, 120, 0.2)),
    ("splined shaft", splined_shaft()),
    ("sharp tool", { ..shaft_of(2.0, 30, 0.0), tool_tip_radius: 0.0, }),
    ("sharp, undercut", { ..shaft_of(2.0, 8, 0.0), tool_tip_radius: 0.0, }),
    ("thinned", { ..shaft_of(2.5, 17, 0.1), thinning: 0.12, }),
    ("full round", { ..shaft_of(2.0, 24, 0.0), tool_tip_radius: 0.47, }),
  ]
}

///|
fn involute_fit_of(side : Double) -> InvoluteFit {
  {
    side_clearance: side,
    hub_addendum: 0.5,
    tip_clearance: 0.2,
    hub_fillet_radius: 0.3,
    form_clearance: 0.05,
  }
}

///|
fn straight_teeth_of(tip : TipCorner, root_round : Double) -> StraightTeeth {
  {
    teeth: 6,
    major_diameter: 28.0,
    minor_diameter: 23.0,
    tooth_width: 6.0,
    root_round,
    tip,
  }
}

///|
fn straight_fit_of(
  side : Double,
  major : Double,
  minor : Double,
) -> StraightFit {
  {
    side_clearance: side,
    major_clearance: major,
    minor_clearance: minor,
    hub_root_round: 0.2,
    hub_tip_round: 0.3,
  }
}

///|
fn serration_of(tip : TipCorner, root_round : Double) -> Serration {
  {
    teeth: 36,
    major_diameter: 20.0,
    minor_diameter: 18.8,
    flank_angle: 90.0,
    tip,
    root_round,
  }
}

///|
fn twice_area(points : Array[Point]) -> Double {
  let mut sum = 0.0
  for i, a in points {
    let b = points[(i + 1) % points.length()]
    sum += a.x * b.y - b.x * a.y
  }
  sum
}

///|
/// The pieces join, a tooth closes onto the next, and the whole runs counter-clockwise.
fn check_outline(name : String, outline : Outline) -> Unit raise {
  let tooth = outline.tooth
  for i in 1..<tooth.length() {
    guard (tooth[i - 1].end(), tooth[i].start()) is (Some(a), Some(b)) else {
      fail("\{name}: no ends")
    }
    assert_true(dist(a, b) < 1.0e-9)
  }
  guard (tooth[0].start(), tooth[tooth.length() - 1].end())
    is (Some(first), Some(last)) else {
    fail("\{name}: no ends")
  }
  assert_true(dist(last, rotated(first, outline.pitch_angle())) < 1.0e-9)
  let points = outline.points()
  assert_true(points.length() >= 3)
  assert_true(points.iter().all(p => is_finite(p.x) && is_finite(p.y)))
  assert_true(twice_area(points) > 0.0)
}

///|
fn why_not(f : () -> Unit raise Failure) -> String {
  try f() catch {
    Invalid(why) => why.words()
    OutOfRange(what~, ..) => what
    NotProved(what~, ..) => "not proved: \{what}"
    Refused(r) => r.words()
  } noraise {
    _ => "made"
  }
}

///|
fn inside(points : Array[Point], q : Point) -> Bool {
  let mut inside = false
  for i, a in points {
    let b = points[(i + 1) % points.length()]
    if (a.y > q.y) != (b.y > q.y) &&
      a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x) > q.x {
      inside = !inside
    }
  }
  inside
}

///|
fn to_chord(p : Point, a : Point, b : Point) -> Double {
  let e = b - a
  let long = dot(e, e)
  let t = if long > 0.0 { clamped(dot(p - a, e) / long, 0.0, 1.0) } else { 0.0 }
  dist(p, a + e.scale(t))
}

///|
/// The least distance between a shaft and its hub turned by `turn` and moved along x, negative
/// where the shaft is in the hub's material. Corners against chords; of a hub that isn't moved
/// only those near the x axis, as every tooth is like the next.
fn gap(
  shaft : Outline,
  hub : Outline,
  turn : Double,
  moved~ : Double = 0.0,
) -> Double {
  let a = shaft.points()
  let b = hub.points().map(p => rotated(p, turn) + pt(moved, 0.0))
  let pitch = TAU / @cmp.maximum(shaft.teeth, 3).to_double()
  let near = (p : Point) => {
    moved != 0.0 || (p.x > 0.0 && angle_of(p).abs() < 0.75 * pitch)
  }
  let mut apart = @double.infinity
  let mut within = 0.0
  let look = (corners : Array[Point], chords : Array[Point], wanted : Bool) => {
    for p in corners {
      if !near(p) {
        continue
      }
      let mut least = @double.infinity
      for i, u in chords {
        let v = chords[(i + 1) % chords.length()]
        if near(u) || near(v) {
          least = smaller(least, to_chord(p, u, v))
        }
      }
      if inside(chords, p) == wanted {
        apart = smaller(apart, least)
      } else {
        within = larger(within, least)
      }
    }
  }
  look(a, b, true)
  look(b, a, false)
  if within > 1.0e-9 {
    -within
  } else {
    apart
  }
}

///|
test "the circles of a plain shaft and one with a shift" {
  let g = shaft_of(2.0, 20, 0.0).radii()
  let (sin, cos) = @det.sin_cos(radians(20.0))
  let near = (a : Double, b : Double) => assert_true((a - b).abs() < 1.0e-12)
  near(g.pitch, 20.0)
  near(g.base, 20.0 * cos)
  near(g.tip, 22.0)
  near(g.root, 17.5)
  near(g.thickness, PI)
  let shifted = shaft_of(2.0, 20, 0.5).radii()
  near(shifted.tip, 23.0)
  near(shifted.root, 18.5)
  near(shifted.thickness, PI + 2.0 * (sin / cos))
  assert_true((inv(radians(20.0)) - 0.014904).abs() < 1.0e-6)
  assert_eq(inv(0.0), 0.0)
}

///|
test "an involute tooth is a closed chain between root and tip" {
  for entry in cases() {
    let (name, e) = entry
    let outline = e.outline(1.0e-6)
    check_outline(name, outline)
    debug_inspect(
      outline.tooth[:5].map(p => p.role()),
      content="[Fillet, Flank, Tip, Flank, Fillet]",
    )
    let radii = e.radii()
    assert_true((outline.radii.0 - radii.root).abs() < 1.0e-9)
    assert_true((outline.radii.1 - radii.tip).abs() < 1.0e-9)
    assert_eq(outline.teeth, e.teeth)
  }
}

///|
test "a flank is the involute of the base circle" {
  for entry in cases() {
    let (_, e) = entry
    let radii = e.radii()
    let at_pitch = radii.thickness / (2.0 * radii.pitch)
    for piece in e.outline(1.0e-3).tooth {
      guard piece is Curve(points~, role=Flank) else { continue }
      for p in points {
        let radius = radius_of(p)
        assert_true(radius >= radii.base * (1.0 - 1.0e-12))
        let expected = at_pitch +
          inv(radians(e.pressure_angle)) -
          inv(@det.acos(smaller(radii.base / radius, 1.0)))
        assert_true((angle_of(p).abs() - expected).abs() < 1.0e-11)
        assert_true((e.half_angle_at(radius) - expected).abs() < 1.0e-11)
      }
    }
  }
}

///|
/// The tool: a rack whose teeth have rounded corners, rolling on the pitch circle.
priv struct Rack {
  r : Double
  pitch : Double
  sin : Double
  cos : Double
  rho : Double
  left : Point
  right : Point
}

///|
fn Rack::of(e : External) -> Rack {
  let (sin, cos) = @det.sin_cos(radians(e.pressure_angle))
  let (m, pitch) = (e.modul, PI * e.modul)
  let thickness = pitch / 2.0 + 2.0 * e.shift * m * sin / cos - e.thinning
  let rho = e.tool_tip_radius * m
  let across = rho - (e.dedendum - e.shift) * m
  let along = thickness / 2.0 + (rho - across * sin) / cos
  {
    r: m * e.teeth.to_double() / 2.0,
    pitch,
    sin,
    cos,
    rho,
    left: pt(along, across),
    right: pt(pitch - along, across),
  }
}

///|
/// From a point to the surface of one tooth of the rack, negative inside.
fn Rack::one_tooth(self : Rack, u : Double, v : Double) -> Double {
  let ray = (c : Point, x : Double) => {
    let t = larger((u - c.x) * x + (v - c.y) * self.cos, 0.0)
    @det.hypot(u - c.x - t * x, v - c.y - t * self.cos)
  }
  let across = @det.hypot(
    u - clamped(u, self.left.x, larger(self.right.x, self.left.x)),
    v - self.left.y,
  )
  let near = smaller(
    smaller(ray(self.left, -self.sin), ray(self.right, self.sin)),
    across,
  )
  let within = (u - self.left.x) * self.cos + (v - self.left.y) * self.sin >=
    0.0 &&
    (self.right.x - u) * self.cos + (v - self.right.y) * self.sin >= 0.0 &&
    v >= self.left.y
  if within {
    -near - self.rho
  } else {
    near - self.rho
  }
}

///|
fn Rack::distance(self : Rack, g : Point, phi : Double) -> Double {
  let (sn, cs) = @det.sin_cos(phi)
  let along = self.r * phi - g.x * sn + g.y * cs
  let v = g.x * cs + g.y * sn - self.r
  let u = along - self.pitch * (along / self.pitch).floor()
  smaller(
    self.one_tooth(u, v),
    smaller(
      self.one_tooth(u - self.pitch, v),
      self.one_tooth(u + self.pitch, v),
    ),
  )
}

///|
/// The nearest the rack comes to a point of the shaft while it rolls past.
fn Rack::closest(self : Rack, g : Point, window : Double) -> Double {
  let steps = 2000
  let middle = angle_of(g)
  let at = (i : Int32) => {
    middle - window + 2.0 * window * i.to_double() / steps.to_double()
  }
  let mut best = @double.infinity
  let mut best_i = 0
  for i in 0..<=steps {
    let d = self.distance(g, at(i))
    if d < best {
      best = d
      best_i = i
    }
  }
  let mut lo = at(@cmp.maximum(best_i - 1, 0))
  let mut hi = at(@cmp.minimum(best_i + 1, steps))
  for _ in 0..<100 {
    let (a, b) = (lo + (hi - lo) / 3.0, hi - (hi - lo) / 3.0)
    if self.distance(g, a) < self.distance(g, b) {
      hi = b
    } else {
      lo = a
    }
  }
  smaller(best, self.distance(g, 0.5 * (lo + hi)))
}

///|
test "an involute tooth is what the rack leaves, and its splines stay by it" {
  for entry in cases() {
    let (_, e) = entry
    let rack = Rack::of(e)
    let radii = e.radii()
    let window = @det.acos(radii.root / radii.tip) + 0.2
    for piece in e.outline(2.0e-3).tooth {
      match piece {
        Curve(points~, ..) =>
          for i, p in points {
            if i % 3 == 0 {
              assert_true(rack.closest(p, window).abs() < 2.0e-8 * e.modul)
            }
          }
        Arc(role=Tip, ..) =>
          if piece.start() is Some(p) {
            assert_true(rack.closest(p, window) > -2.0e-8 * e.modul)
          }
        _ => ()
      }
    }
    let tolerance = 1.0e-4
    for piece in e.outline(tolerance * SOURCE_SHARE).fitted(tolerance).tooth {
      guard piece is Spline(degree~, knots~, control~, ..) else { continue }
      let spline = checked_spline(degree, knots, control)
      for i in 0..<=12 {
        let p = spline.at(i.to_double() / 12.0)
        assert_true(rack.closest(p, window).abs() < tolerance + 1.0e-7)
      }
    }
  }
}

///|
test "teeth that can't be cut are refused" {
  let ok = shaft_of(2.0, 20, 0.0)
  let nan = @double.not_a_number
  let said = [
    { ..ok, modul: 0.0, },
    { ..ok, modul: nan, },
    { ..ok, teeth: 2, },
    { ..ok, pressure_angle: 0.0, },
    { ..ok, pressure_angle: 89.0, },
    { ..ok, tool_tip_radius: 0.6, },
    { ..ok, tool_tip_radius: 1.3, },
    { ..ok, addendum: 4.0, },
    { ..ok, dedendum: 4.9, teeth: 5, },
    { ..ok, thinning: 10.0, },
    { ..ok, shift: @double.infinity, },
    { ..ok, teeth: 6, pressure_angle: 14.5, shift: -0.6, },
  ].map(e => why_not(() => ignore(e.outline(1.0e-3))))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "module",
      #|  "module",
      #|  "teeth",
      #|  "pressure angle",
      #|  "pressure angle",
      #|  "the tool's tip radius is too large: its two rounds would overlap",
      #|  "the root must lie below the pitch circle by more than the tool's tip radius",
      #|  "the teeth would come to a point below the tip circle",
      #|  "the root circle would be inside the axis",
      #|  "the tooth would be thinner than nothing or as wide as the pitch",
      #|  "profile shift",
      #|  "the undercut would cut the tooth through at its root: its two root fillets would meet",
      #|]
    ),
  )
  for tolerance in [0.0, -1.0, nan, 1.0e-13] {
    assert_not_eq(why_not(() => ignore(ok.outline(tolerance))), "made")
  }
  assert_not_eq(why_not(() => ignore(ok.half_angle_at(5.0))), "made")
}

///|
test "a tooth the rack would cut through at its root is refused exactly there" {
  let families : Array[External] = [
    { ..shaft_of(2.0, 6, 0.0), pressure_angle: 14.5, tool_tip_radius: 0.0, },
    { ..shaft_of(2.0, 6, 0.0), pressure_angle: 14.5, },
    { ..shaft_of(1.5, 9, 0.0), thinning: 0.3, dedendum: 1.6, },
    { ..shaft_of(3.0, 5, 0.0), pressure_angle: 17.5, tool_tip_radius: 0.1, },
  ]
  for family in families {
    let at = (shift : Double) => { ..family, shift, }
    let through = (shift : Double) => {
      why_not(() => ignore(at(shift).outline(1.0e-3))) ==
      Why::CutThrough.words()
    }
    let mut lost = 0.0
    while !through(lost) {
      lost -= 0.05
      assert_true(lost > -2.0)
    }
    let mut kept = lost + 0.05
    for _ in 0..<40 {
      let mid = 0.5 * (lost + kept)
      if through(mid) {
        lost = mid
      } else {
        kept = mid
      }
    }
    let deepest = (e : External) => {
      let rack = Rack::of(e)
      let mut least = @double.infinity
      let r = e.modul * e.teeth.to_double() / 2.0
      let root = r - (e.dedendum - e.shift) * e.modul
      for i in 0..<=60 {
        let along = root + (r - root) * i.to_double() / 60.0
        least = smaller(least, rack.closest(pt(along, 0.0), 1.2))
      }
      least
    }
    assert_true(deepest(at(kept + 3.0e-2)) > 0.0)
    assert_true(deepest(at(kept - 3.0e-2)) < 0.0)
  }
}

///|
test "the space of a hub is a closed chain with rounds that touch" {
  for rho in [0.3, 0.0, 0.05] {
    let hub = splined_shaft().hub({
      ..involute_fit_of(0.06),
      hub_fillet_radius: rho,
    })
    let outline = hub.outline(1.0e-7)
    check_outline("hub", outline)
    assert_true((outline.radii.0 - hub.minor_radius).abs() < 1.0e-9)
    assert_true((outline.radii.1 - hub.major_radius).abs() < 1.0e-7)
    for piece in outline.tooth {
      if piece is Arc(centre~, radius~, role=Fillet, ..) {
        let out = radius_of(centre) + radius
        assert_true((out - hub.major_radius).abs() < 1.0e-9)
      }
    }
  }
  let shaft = splined_shaft()
  let hub = shaft.hub(involute_fit_of(0.06))
  let radii = shaft.radii()
  assert_true((hub.space_width - (radii.thickness + 0.06)).abs() < 1.0e-12)
  assert_true((hub.major_radius - (radii.tip + 0.2)).abs() < 1.0e-12)
  assert_true((hub.minor_radius - (radii.pitch - 0.75)).abs() < 1.0e-12)
  let fit = involute_fit_of(0.06)
  let said = [
    { ..fit, hub_addendum: 0.7, },
    { ..fit, side_clearance: -0.1, },
    { ..fit, hub_fillet_radius: 5.0, },
    { ..fit, tip_clearance: 0.05, hub_fillet_radius: 0.9, },
  ].map(fit => why_not(() => ignore(shaft.hub(fit))))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "the hub's teeth would reach into the shaft's root fillet",
      #|  "side clearance",
      #|  "the roots must lie outside the tips by more than the fillet radius",
      #|  "the hub's root rounds would reach the shaft's tip corners: the rounds are too large for the tip clearance",
      #|]
    ),
  )
  let said = [
    { ..hub, space_width: 0.0, },
    { ..hub, space_width: 100.0, },
    { ..hub, minor_radius: 10.0, },
    { ..hub, major_radius: hub.minor_radius, },
    { ..hub, fillet_radius: 1.6, },
    { ..hub, fillet_radius: 1.8, },
    { ..hub, teeth: 0, },
  ].map(hub => why_not(() => ignore(hub.outline(1.0e-3))))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "space width",
      #|  "the spaces would be as wide as the pitch: no tooth is left",
      #|  "the tips of the teeth would be below the base circle",
      #|  "the roots must lie outside the tips by more than the fillet radius",
      #|  "the root rounds are too large: they would overlap",
      #|  "the roots must lie outside the tips by more than the fillet radius",
      #|  "teeth",
      #|]
    ),
  )
}

///|
test "a shaft sits in its hub with the clearance asked for and turns by half of it" {
  let shaft = splined_shaft()
  for side in [0.06, 0.02, 0.2] {
    let pair = shaft.pair(involute_fit_of(side), 1.0e-5)
    let each = side * @det.cos(radians(30.0)) / 2.0
    assert_true((gap(pair.shaft, pair.hub, 0.0) - each).abs() < 5.0e-5)
    let turn = side / 2.0 / shaft.radii().pitch
    assert_true(gap(pair.shaft, pair.hub, turn).abs() < 5.0e-5)
    assert_true(gap(pair.shaft, pair.hub, 1.5 * turn) < -0.2 * each)
  }
}

///|
test "the splines of a tooth stay within the tolerance, keep its joins and are mirrored" {
  let shaft = splined_shaft()
  let shapes : Array[(Double) -> Outline raise Failure] = [
    t => shaft_of(2.0, 20, 0.0).outline(t),
    t => shaft.outline(t),
    t => shaft_of(3.0, 7, 0.0).outline(t),
    t => shaft.hub(involute_fit_of(0.06)).outline(t),
  ]
  let counts = []
  for make in shapes {
    let source = make(1.0e-7)
    for tolerance in [1.0e-2, 1.0e-3, 1.0e-4, 1.0e-5] {
      let (outline, within) = source.fitted_with_bounds(tolerance, FIT_DEGREE)
      check_outline("fitted", outline)
      let splines = []
      for i, was in source.tooth {
        guard was is Curve(points~, ..) else {
          assert_true(outline.tooth[i] == was)
          assert_true(within[i] is None)
          continue
        }
        guard outline.tooth[i] is Spline(degree~, knots~, control~, ..) &&
          within[i] is Some(claimed) else {
          fail("a spline")
        }
        assert_true(control[0] == points[0])
        assert_true(
          control[control.length() - 1] == points[points.length() - 1],
        )
        assert_true(claimed > 0.0 && claimed <= tolerance)
        let spline = checked_spline(degree, knots, control)
        for k in 0..<=40 {
          let p = spline.at(k.to_double() / 40.0)
          let mut least = @double.infinity
          for j in 1..<points.length() {
            least = smaller(least, to_chord(p, points[j - 1], points[j]))
          }
          assert_true(least <= claimed + 1.0e-7)
        }
        splines.push((knots, control))
      }
      let n = splines.length()
      for k in 0..<(n / 2) {
        let (knots, control) = mirrored_spline(
          FIT_DEGREE,
          splines[k].0,
          splines[k].1,
        )
        assert_true(knots == splines[n - 1 - k].0)
        assert_true(control == splines[n - 1 - k].1)
      }
      counts.push(splines.map(s => s.1.length()))
    }
  }
  debug_inspect(
    counts,
    content=(
      #|[
      #|  [4, 6, 6, 4],
      #|  [6, 8, 8, 6],
      #|  [8, 9, 9, 8],
      #|  [12, 14, 14, 12],
      #|  [4, 4, 4, 4],
      #|  [4, 4, 4, 4],
      #|  [6, 5, 5, 6],
      #|  [8, 7, 7, 8],
      #|  [5, 4, 4, 5],
      #|  [7, 6, 6, 7],
      #|  [11, 8, 8, 11],
      #|  [16, 13, 13, 16],
      #|  [4, 4],
      #|  [4, 4],
      #|  [5, 5],
      #|  [7, 7],
      #|]
    ),
  )
}

///|
test "straight teeth and serrations are lines and arcs where they belong" {
  let straight : Array[StraightTeeth] = [
    straight_teeth_of(Plain, 0.0),
    straight_teeth_of(Chamfer(0.3), 0.3),
    straight_teeth_of(Round(0.4), 0.3),
    {
      teeth: 10,
      major_diameter: 52.0,
      minor_diameter: 46.0,
      tooth_width: 5.0,
      root_round: 0.4,
      tip: Chamfer(0.4),
    },
  ]
  let exact = (outline : Outline) => {
    outline.tooth.iter().all(p => p is Line(..) || p is Arc(..))
  }
  for shaft in straight {
    let outline = shaft.outline(1.0e-3)
    check_outline("straight", outline)
    assert_true(exact(outline))
    assert_true((outline.radii.0 - shaft.minor_diameter / 2.0).abs() < 1.0e-12)
    assert_true((outline.radii.1 - shaft.major_diameter / 2.0).abs() < 1.0e-12)
    for piece in outline.tooth {
      if piece is Line(from~, to~, role=Flank) {
        assert_true((from.y.abs() - shaft.tooth_width / 2.0).abs() < 1.0e-9)
        assert_true((to.y.abs() - shaft.tooth_width / 2.0).abs() < 1.0e-9)
      }
    }
    let pair = shaft.pair(straight_fit_of(0.05, 0.3, 0.2), 1.0e-3)
    check_outline("hub", pair.hub)
    assert_true(exact(pair.hub))
    assert_true((pair.hub.radii.1 - outline.radii.1 - 0.3).abs() < 1.0e-9)
    assert_true((pair.hub.radii.0 - outline.radii.0 - 0.2).abs() < 1.0e-9)
  }
  assert_eq(straight[0].outline(1.0e-3).tooth.length(), 4)
  assert_eq(straight[1].outline(1.0e-3).tooth.length(), 8)
  let serrated = serration_of(Plain, 0.0)
  let mean = (serrated.major_diameter + serrated.minor_diameter) / 4.0
  let quarter = PI / (2.0 * serrated.teeth.to_double())
  let half = radians(45.0)
  let level = mean * @det.sin(half + quarter)
  let apex = serrated.sharp_tip_radius()
  assert_true((apex * @det.sin(half) - level).abs() < 1.0e-12)
  assert_true(apex > serrated.major_diameter / 2.0)
}

///|
/// The turn at which a hub touches its shaft, found by turning it.
fn tried(pair : Pair, most : Double) -> Double {
  let mut free = 0.0
  let mut stuck = most
  for _ in 0..<24 {
    let mid = 0.5 * (free + stuck)
    if gap(pair.shaft, pair.hub, mid) > 0.0 {
      free = mid
    } else {
      stuck = mid
    }
  }
  0.5 * (free + stuck)
}

///|
test "a straight hub keeps the smallest clearance and turns by its play" {
  for tip in [TipCorner::Chamfer(0.3), Round(0.4)] {
    let shaft = straight_teeth_of(tip, 0.3)
    for sides in [(0.05, 0.3, 0.2), (0.2, 0.08, 0.3), (0.1, 0.25, 0.03)] {
      let (side, major, minor) = sides
      let fit = straight_fit_of(side, major, minor)
      let pair = shaft.pair(fit, 1.0e-6)
      let least = smaller(side, smaller(major, minor))
      assert_true((gap(pair.shaft, pair.hub, 0.0) - least).abs() < 1.0e-5)
      assert_true(gap(pair.shaft, pair.hub, 0.0, moved=least + 0.02) < 0.0)
      let play = shaft.turning_play(fit)
      assert_true((tried(pair, 4.0 * play) - play).abs() < 2.0e-6)
    }
  }
  let sharp = straight_teeth_of(Plain, 0.0)
  assert_true(
    sharp.turning_play(straight_fit_of(0.0, 0.3, 0.2)).abs() < 1.0e-12,
  )
  let fit : StraightFit = {
    side_clearance: 0.02,
    major_clearance: 0.05,
    minor_clearance: 0.05,
    hub_root_round: 0.03,
    hub_tip_round: 0.05,
  }
  let serrated = serration_of(Round(0.1), 0.03)
  let pair = serrated.pair(fit, 1.0e-6)
  assert_true((gap(pair.shaft, pair.hub, 0.0) - 0.02).abs() < 1.0e-5)
  let play = serrated.turning_play(fit)
  assert_true((tried(pair, 4.0 * play) - play).abs() < 2.0e-6)
}

///|
test "straight teeth that can't be made are refused" {
  let good = straight_teeth_of(Chamfer(0.3), 0.3)
  let said = [
    { ..good, teeth: 12, tooth_width: 6.5, },
    { ..good, tooth_width: 24.0, },
    { ..good, tip: Round(3.5), },
    { ..good, tip: Chamfer(4.0), },
    { ..good, root_round: 5.0, },
    { ..good, minor_diameter: 28.0, },
    { ..good, teeth: 1, },
  ].map(shaft => why_not(() => ignore(shaft.outline(1.0e-3))))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "neighbouring teeth would meet at the root: no space is left between them",
      #|  "the flank does not cross both circles: the teeth are too wide",
      #|  "the corners of a tooth would meet: no tip is left on the major circle",
      #|  "the corners of a tooth would meet: no tip is left on the major circle",
      #|  "the corners leave no straight flank between them",
      #|  "the minor diameter must be smaller than the major diameter",
      #|  "teeth",
      #|]
    ),
  )
  let fit = straight_fit_of(0.05, 0.3, 0.2)
  let said = [
    fit,
    { ..fit, hub_root_round: 1.0, },
    { ..fit, hub_tip_round: 0.0, },
    { ..fit, minor_clearance: 3.0, },
  ].map(fit => why_not(() => ignore(good.pair(fit, 1.0e-3))))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "made",
      #|  "the hub's root rounds would come closer to the shaft's tips than the smallest clearance",
      #|  "the tips of the hub's teeth would come closer to the shaft's root rounds than the smallest clearance",
      #|  "the minor clearance would take the hub's teeth out beyond the shaft's tips: nothing would drive",
      #|]
    ),
  )
  let s = serration_of(Plain, 0.0)
  let said = [{ ..s, flank_angle: 150.0, }, { ..s, teeth: 200, }].map(shaft => {
    why_not(() => ignore(shaft.outline(1.0e-3)))
  })
  debug_inspect(
    said,
    content=(
      #|[
      #|  "the flank does not cross both circles: the teeth are too wide",
      #|  "the corners of a tooth would meet: no tip is left on the major circle",
      #|]
    ),
  )
}

///|
test "a master spline sits at its angle and the whole spline turns to put it there" {
  let at = (teeth : Int32, form : Form, angle : Double, want) => {
    let p = Placement::new(teeth, form, angle)
    let (tooth, middle, turn) = want
    assert_eq((p.tooth, p.middle), (tooth, middle))
    assert_true((degrees(p.turn) - turn).abs() < 1.0e-9)
  }
  at(20, ToothLeftOut, 0.0, (0, 0.0, 0.0))
  at(20, ToothLeftOut, 100.0, (6, 6.0, -8.0))
  at(20, WideTooth, 0.0, (0, 0.5, -9.0))
  at(20, WideTooth, 180.0, (10, 10.5, -9.0))
  at(4, ToothLeftOut, -90.0, (3, -1.0, 0.0))
  at(4, ToothLeftOut, 45.0, (1, 1.0, -45.0))
  for teeth in [3, 4, 5, 7, 20, 36] {
    let z = teeth.to_double()
    at(teeth, ToothLeftOut, -360.0, (0, -z, 0.0))
    at(teeth, ToothLeftOut, 360.0, (0, z, 0.0))
    at(teeth, WideTooth, -360.0, (0, -z + 0.5, -180.0 / z))
    at(teeth, WideTooth, 360.0, (0, z + 0.5, -180.0 / z))
  }
  for teeth in [3, 5, 7] {
    let (z, half) = (teeth.to_double(), 180.0 / teeth.to_double())
    at(teeth, ToothLeftOut, -180.0, ((teeth + 1) / 2, -(z - 1.0) / 2.0, -half))
    at(teeth, WideTooth, -180.0, ((teeth - 1) / 2, -z / 2.0, 0.0))
    at(teeth, ToothLeftOut, 180.0, ((teeth + 1) / 2, (z + 1.0) / 2.0, -half))
    at(teeth, WideTooth, 180.0, ((teeth - 1) / 2, z / 2.0, 0.0))
  }
  for angle in [361.0, -361.0, @double.not_a_number, @double.infinity] {
    assert_eq(
      why_not(() => ignore(Placement::new(20, ToothLeftOut, angle))),
      Why::MasterAngleRange.words(),
    )
  }
}

///|
test "with a master spline the rest is the spline turned, and the hub goes on one way only" {
  let serrated = serration_of(Round(0.1), 0.03)
  let pairs = [
    splined_shaft().pair(involute_fit_of(0.06), 1.0e-3),
    straight_teeth_of(Chamfer(0.3), 0.3).pair(
      straight_fit_of(0.05, 0.3, 0.2),
      1.0e-3,
    ),
    serrated.pair(
      {
        side_clearance: 0.02,
        major_clearance: 0.05,
        minor_clearance: 0.05,
        hub_root_round: 0.03,
        hub_tip_round: 0.05,
      },
      1.0e-3,
    ),
  ]
  for pair in pairs {
    let teeth = pair.shaft.teeth
    let pitch = pair.shaft.pitch_angle()
    for form in [ToothLeftOut, WideTooth] {
      for angle in [0.0, 100.0, -135.0, 271.3, 360.0] {
        let made = pair.with_master_spline(form, angle)
        let turn = made.placement.turn
        for sides in [(made.pair.shaft, pair.shaft), (made.pair.hub, pair.hub)] {
          let (keyed, plain) = sides
          check_outline("keyed", keyed)
          assert_eq(keyed.teeth, 1)
          let radius = (plain.radii.0 + plain.radii.1) / 2.0
          let keyed = keyed.points()
          let plain = plain.points()
          let samples = 12 * teeth
          for i in 0..<samples {
            let off = (i.to_double() + 0.37) / samples.to_double() * TAU
            let p = on_circle(pt(0.0, 0.0), radius, radians(angle) + off)
            let expected = if near_zero(off).abs() < pitch / 2.0 {
              form == WideTooth
            } else {
              inside(plain, rotated(p, -turn))
            }
            assert_eq(inside(keyed, p), expected)
          }
        }
      }
      // Round the whole circle now: a pitch on, the mark is in the way.
      let made = pair.with_master_spline(form, 0.0).pair
      let shaft = made.shaft.points()
      let hub = made.hub.points()
      let clear = (turn : Double) => {
        let hub = hub.map(p => rotated(p, turn))
        shaft.iter().all(p => inside(hub, p)) &&
        hub.iter().all(p => !inside(shaft, p))
      }
      assert_true(clear(0.0))
      assert_false(clear(pitch))
    }
  }
}

///|
fn asked(kind : Kind) -> Numbers {
  let n = Numbers::new(kind, Both, 6, 20.0)
  match kind {
    Straight =>
      {
        ..n,
        major_diameter: Some(28.0),
        minor_diameter: Some(23.0),
        tooth_width: Some(6.0),
        tip_size: Some(0.3),
        side_clearance: Some(0.05),
        major_clearance: Some(0.3),
        minor_clearance: Some(0.2),
        hub_diameter: Some(40.0),
      }
    Serration =>
      {
        ..n,
        teeth: 36,
        major_diameter: Some(20.0),
        minor_diameter: Some(18.8),
        flank_angle: Some(90.0),
        side_clearance: Some(0.02),
        major_clearance: Some(0.05),
        minor_clearance: Some(0.05),
        hub_diameter: Some(30.0),
      }
    Involute =>
      {
        ..n,
        teeth: 20,
        modul: Some(1.5),
        side_clearance: Some(0.06),
        tip_clearance: Some(0.2),
        hub_diameter: Some(45.0),
      }
  }
}

///|
test "a plan has its numbers, its seams and the teeth with a space" {
  let made = asked(Straight).plan()
  assert_eq(made.spaced_teeth.map(t => t.tooth), [0, 1, 2, 3, 4, 5])
  assert_eq(made.shaft_seam, TAU / 6.0 * 0.5)
  assert_eq(made.hub_seam, 0.0)
  debug_inspect(
    made.made,
    content=(
      #|{
      #|  teeth: 6,
      #|  shaft_major_diameter: 28,
      #|  shaft_minor_diameter: 23,
      #|  hub_major_diameter: 28.6,
      #|  hub_minor_diameter: 23.4,
      #|  pitch_diameter: None,
      #|  base_diameter: None,
      #|  form_diameter: None,
      #|  undercut: None,
      #|  sharp_tip_diameter: None,
      #|  side_clearance_each: 0.05,
      #|  tip_gap: 0.3000000000000007,
      #|  root_gap: 0.1999999999999993,
      #|  form_gap: None,
      #|  turning_play: 0.20957867468758273,
      #|  positions: 6,
      #|  master_tooth: None,
      #|  master_turn: None,
      #|  flank_tolerance: None,
      #|}
    ),
  )
  debug_inspect(
    asked(Involute).plan().made,
    content=(
      #|{
      #|  teeth: 20,
      #|  shaft_major_diameter: 31.5,
      #|  shaft_minor_diameter: 27.45,
      #|  hub_major_diameter: 31.9,
      #|  hub_minor_diameter: 28.5,
      #|  pitch_diameter: Some(30),
      #|  base_diameter: Some(25.98076211353316),
      #|  form_diameter: Some(28.25261049885479),
      #|  undercut: Some(false),
      #|  sharp_tip_diameter: None,
      #|  side_clearance_each: 0.03,
      #|  tip_gap: 0.1999999999999993,
      #|  root_gap: 0.5250000000000004,
      #|  form_gap: Some(0.12369475057260537),
      #|  turning_play: 0.11459155902616465,
      #|  positions: 20,
      #|  master_tooth: None,
      #|  master_turn: None,
      #|  flank_tolerance: Some(0.00075),
      #|}
    ),
  )
  debug_inspect(
    asked(Serration).plan().made,
    content=(
      #|{
      #|  teeth: 36,
      #|  shaft_major_diameter: 20,
      #|  shaft_minor_diameter: 18.8,
      #|  hub_major_diameter: 20.1,
      #|  hub_minor_diameter: 18.900000000000002,
      #|  pitch_diameter: None,
      #|  base_diameter: None,
      #|  form_diameter: None,
      #|  undercut: None,
      #|  sharp_tip_diameter: Some(20.22775161357556),
      #|  side_clearance_each: 0.02,
      #|  tip_gap: 0.05000000000000071,
      #|  root_gap: 0.05000000000000071,
      #|  form_gap: None,
      #|  turning_play: 0.1641863058584793,
      #|  positions: 36,
      #|  master_tooth: None,
      #|  master_turn: None,
      #|  flank_tolerance: None,
      #|}
    ),
  )
  for form in [ToothLeftOut, WideTooth] {
    for angle in [0.0, 30.0, -359.0, 360.0] {
      let made = {
        ..asked(Straight),
        master: Some(form),
        master_angle: Some(angle),
      }.plan()
      guard made.master is Some({ placement, .. }) else { fail("a mark") }
      assert_eq(made.spaced_teeth.length(), 5)
      assert_true(made.spaced_teeth.iter().all(t => t.tooth != placement.tooth))
      assert_eq(made.hub_seam, made.spaced_teeth[0].angle)
      let half = made.tooth_pitch * 0.5
      assert_true((made.shaft_seam - made.hub_seam - half).abs() < 1.0e-12)
    }
  }
}

///|
test "a plan's chamfers are as their numbers say" {
  let base = asked(Straight)
  let plain = { ..base, end_chamfer: Some(0.5), }.plan()
  assert_eq(plain.end_chamfer, Some({ axial: 0.5, radial: 0.5, }))
  assert_eq(plain.entry_chamfer, None)
  let two = {
    ..base,
    entry_chamfer: Some(0.4),
    entry_chamfer_distance2: Some(0.2),
  }.plan()
  assert_eq(two.entry_chamfer, Some({ axial: 0.4, radial: 0.2, }))
  let angled = {
    ..base,
    end_chamfer: Some(0.5),
    end_chamfer_angle: Some(60.0),
  }.plan()
  guard angled.end_chamfer is Some(end) else { fail("a chamfer") }
  assert_true((end.radial - 0.5 * 3.0.sqrt()).abs() < 1.0e-12)
  let none = { ..base, end_chamfer: Some(0.0), end_chamfer_angle: Some(30.0), }.plan()
  assert_eq(none.end_chamfer, None)
}

///|
test "a plan that can't be made says which number is at fault" {
  let s = asked(Straight)
  let i = asked(Involute)
  let nan = @double.not_a_number
  let said = [
    { ..s, length: nan, },
    { ..s, length: 0.0, },
    { ..s, length: 2.0e5, },
    { ..s, make: Shaft, },
    { ..s, hub_diameter: None, },
    { ..s, hub_diameter: Some(nan), },
    { ..s, hub_diameter: Some(28.7), },
    { ..s, hub_diameter: Some(1.0e9), },
    { ..s, master_angle: Some(3.0), },
    { ..s, master: Some(WideTooth), master_angle: Some(400.0), },
    { ..s, cutter_diameter: Some(2.0), },
    { ..s, cutter_diameter: Some(@double.infinity), },
    { ..s, end_chamfer: Some(-1.0), },
    { ..s, end_chamfer_distance2: Some(1.0), },
    { ..s, entry_chamfer_angle: Some(1.0), },
    {
      ..s,
      end_chamfer: Some(1.0),
      end_chamfer_angle: Some(1.0),
      end_chamfer_distance2: Some(1.0),
    },
    { ..s, end_chamfer: Some(1.0), end_chamfer_angle: Some(90.0), },
    { ..s, entry_chamfer: Some(1.0), entry_chamfer_distance2: Some(0.0), },
    { ..s, major_diameter: None, },
    { ..s, minor_diameter: None, },
    { ..s, tooth_width: None, },
    { ..s, tooth_width: Some(-1.0), },
    { ..s, tooth_width: Some(30.0), },
    { ..s, tip_corner: Rounded, tip_size: None, },
    { ..s, tip_corner: Rounded, tip_size: Some(9.0), },
    { ..s, tip_corner: Chamfered, tip_size: Some(4.0), },
    { ..s, side_clearance: None, },
    { ..s, side_clearance: Some(20.0), },
    { ..s, major_clearance: None, },
    { ..s, minor_clearance: Some(8.0), },
    { ..s, hub_root_round: Some(3.0), },
    { ..s, minor_diameter: Some(29.0), },
    { ..s, teeth: 1, },
    { ..s, teeth: 2001, },
    { ..i, modul: None, },
    { ..i, modul: Some(0.0), },
    { ..i, teeth: 2, },
    { ..i, addendum: Some(4.0), },
    { ..i, thinning: Some(9.0), },
    { ..i, root_fillet: Some(1.3), },
    { ..i, side_clearance: None, },
    { ..i, tip_clearance: None, },
    { ..i, hub_addendum: Some(0.9), },
    { ..i, hub_root_round: Some(3.0), },
  ].map(n => why_not(() => ignore(n.plan())))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`length` must be a number",
      #|  "`length` must be from 0.001 to 100000 mm, not 0",
      #|  "`length` must be from 0.001 to 100000 mm, not 200000",
      #|  "`hub_diameter` is the hub's outside diameter: give it only when `make` is hub or both",
      #|  "`hub_diameter` is required to make the hub (mm, its outside diameter)",
      #|  "`hub_diameter` must be a number",
      #|  "`hub_diameter` leaves no rim around the hub's teeth: it must be more than 31.4 mm",
      #|  "`hub_diameter` must be at most 100000 mm, not 1000000000",
      #|  "`master_angle` is where the master spline sits: give it only with `master_spline` tooth_out or wide_tooth",
      #|  "`master_angle` must be from -360 to 360 (degrees), not 400",
      #|  "`cutter_diameter` must be more than 6 mm: the cutter's radius must reach past the depth of the teeth",
      #|  "`cutter_diameter` must be a number",
      #|  "`end_chamfer` must be from 0 to 100000 mm, not -1",
      #|  "`end_chamfer_distance2` shapes the chamfer `end_chamfer` sets: give it only with `end_chamfer`",
      #|  "`entry_chamfer_angle` shapes the chamfer `entry_chamfer` sets: give it only with `entry_chamfer`",
      #|  "`end_chamfer_distance2` and `end_chamfer_angle` both set how far the chamfer `end_chamfer` reaches across the end: give one of them, not both",
      #|  "`end_chamfer_angle` must be more than 0 and less than 90 (degrees), not 90",
      #|  "`entry_chamfer_distance2` must be more than 0 and at most 100000 mm, not 0",
      #|  "`major_diameter` is required (mm)",
      #|  "`minor_diameter` is required (mm)",
      #|  "`tooth_width` is required (mm)",
      #|  "`tooth_width` cannot be negative, not -1",
      #|  "`tooth_width`: the flank does not cross both circles: the teeth are too wide",
      #|  "`tip_size` is required (mm, the round's radius)",
      #|  "`tip_size`: the round at the major circle is too large for the tooth",
      #|  "`tip_size`: the corners of a tooth would meet: no tip is left on the major circle",
      #|  "`side_clearance` is required (mm on each side, square to the flanks)",
      #|  "`side_clearance`: the flank does not cross both circles: the teeth are too wide",
      #|  "`major_clearance` is required (mm)",
      #|  "`minor_clearance`: the minor clearance would take the hub's teeth out beyond the shaft's tips: nothing would drive",
      #|  "`hub_root_round`: the hub's root rounds would come closer to the shaft's tips than the smallest clearance",
      #|  "`minor_diameter`: the minor diameter must be smaller than the major diameter",
      #|  "`teeth` must be more than 1, not 1",
      #|  "`teeth` must be at most 2000, not 2001",
      #|  "`module` is required (mm)",
      #|  "`module` must be more than 0, not 0",
      #|  "`teeth` must be more than 2, not 2",
      #|  "`addendum`: the teeth would come to a point below the tip circle",
      #|  "`thinning`: the tooth would be thinner than nothing or as wide as the pitch",
      #|  "`root_fillet`: the root must lie below the pitch circle by more than the root fillet",
      #|  "`side_clearance` is required (mm, both sides together on the pitch circle)",
      #|  "`tip_clearance` is required (mm)",
      #|  "`hub_addendum`: the hub's teeth would reach into the shaft's root fillet",
      #|  "`hub_root_round`: the roots must lie outside the tips by more than the fillet radius",
      #|]
    ),
  )
}

///|
test "odd numbers are refused or make sound teeth" {
  let mut state = 7UL
  let pick = (from : Array[Double]) => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    from[(state >> 33).to_int() % from.length()]
  }
  let odd = [
    @double.not_a_number, @double.infinity, @double.neg_infinity, 1.7976931348623157e308,
    0.0, -0.0, 1.0e-300, 1.0e-12, 1.0e-6, 0.01, 0.25, 0.5, 1.0, 2.0, 7.0, 20.0, 1.0e3,
    1.0e9, -1.0,
  ]
  let sound = (outline : () -> Outline raise Failure) => {
    let made = outline() catch { _ => return }
    assert_true(made.points().iter().all(p => is_finite(p.x) && is_finite(p.y)))
  }
  for _ in 0..<400 {
    let teeth = pick([0.0, 1.0, 2.0, 3.0, 5.0, 20.0, 2000.0, 2001.0]).to_int()
    let tip : TipCorner = if pick([0.0, 1.0]) == 0.0 {
      Chamfer(pick(odd))
    } else {
      Round(pick(odd))
    }
    let tolerance = pick([@double.not_a_number, 0.0, 1.0e-300, 1.0e-3, 0.1])
    let shaft : StraightTeeth = {
      teeth,
      major_diameter: pick(odd),
      minor_diameter: pick(odd),
      tooth_width: pick(odd),
      root_round: pick(odd),
      tip,
    }
    sound(() => shaft.outline(tolerance))
    let e : External = {
      modul: pick(odd),
      teeth,
      pressure_angle: pick(odd),
      addendum: pick(odd),
      dedendum: pick(odd),
      shift: pick(odd),
      tool_tip_radius: pick(odd),
      thinning: pick(odd),
    }
    sound(() => e.outline(tolerance))
  }
  let mut made = 0
  for _ in 0..<300 {
    let major = pick([8.0, 16.0, 28.0, 50.0, 120.0])
    let shaft : StraightTeeth = {
      teeth: pick([2.0, 3.0, 4.0, 6.0, 8.0, 10.0, 16.0, 24.0]).to_int(),
      major_diameter: major,
      minor_diameter: major * pick([0.6, 0.8, 0.9, 0.97]),
      tooth_width: major * pick([0.05, 0.1, 0.2, 0.3, 0.5]),
      root_round: major * pick([0.0, 0.005, 0.01, 0.05]),
      tip: Chamfer(major * pick([0.0, 0.002, 0.01, 0.05])),
    }
    let fit : StraightFit = {
      side_clearance: pick([0.0, 0.01, 0.05, 0.2]),
      major_clearance: pick([0.0, 0.05, 0.3]),
      minor_clearance: pick([0.0, 0.05, 0.3]),
      hub_root_round: major * pick([0.0, 0.005, 0.02]),
      hub_tip_round: major * pick([0.0, 0.005, 0.02]),
    }
    let pair = shaft.pair(fit, 1.0e-3) catch { _ => continue }
    check_outline("shaft", pair.shaft)
    check_outline("hub", pair.hub)
    let play = shaft.turning_play(fit)
    assert_true(play >= 0.0 && play < TAU / shaft.teeth.to_double())
    made += 1
  }
  assert_true(made > 30)
}

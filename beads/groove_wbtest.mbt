// The original's tests of grooves, with their numbers
// (`crates/feature-weld/src/weld_groove_tests.rs`).

///|
let deg30 : Double = PI / 6.0

///|
let along_z : Plane = {
  origin: vec3(0.0, 0.0, 0.0),
  x: vec3(1.0, 0.0, 0.0),
  y: vec3(0.0, 1.0, 0.0),
}

///|
/// The outline (y, z) of a plate drawn at x = 0.5 and swept along x.
let along_x : Plane = {
  origin: vec3(0.5, 0.0, 0.0),
  x: vec3(0.0, 1.0, 0.0),
  y: vec3(0.0, 0.0, 1.0),
}

///|
fn swept_by(
  plane : Plane,
  corners : Array[(Double, Double)],
  length : Double,
) -> Part raise {
  extruded(
    plane,
    polygon(corners.map(p => ({ x: p.0, y: p.1, } : Vec2))),
    0.0,
    length,
  )
}

///|
/// A plate: the outline (x, y) swept 120 along z.
fn plate(corners : Array[(Double, Double)]) -> Part raise {
  swept_by(along_z, corners, 120.0)
}

///|
fn facing(body : Part, x : Double, y : Double) -> Array[Int32] raise {
  let n = unit(vec3(x, y, 0.0)).unwrap()
  let out = []
  for f in 0..<body.brep.faces.length() {
    if body.flat(f) && length(body.normal(f, body.points_of(f)[0]) - n) < 1.0e-9 {
      out.push(f)
    }
  }
  out
}

///|
priv struct Grooves {
  parts : (Part, Part)
  faces : (Array[Int32], Array[Int32])
}

///|
fn Grooves::fill(
  self : Grooves,
  face~ : @channel.Contour = Flat,
  second_face? : @channel.Contour,
  depth? : Double,
  swap~ : Bool = false,
) -> Grooved raise {
  let side = (part : Part, faces, called) => {
    let outer = facing(part, 0.0, 1.0)[0]
    ({ part, faces, outer, called, } : GroovePart)
  }
  let (l, r) = if swap {
    (
      side(self.parts.1, self.faces.1, "left"),
      side(self.parts.0, self.faces.0, "right"),
    )
  } else {
    (
      side(self.parts.0, self.faces.0, "left"),
      side(self.parts.1, self.faces.1, "right"),
    )
  }
  fill_groove(l, r, { face, second_face, depth, run_out: None, }, None)
}

///|
fn Grooves::refused(self : Grooves, face~ : @channel.Contour = Flat) -> String {
  try self.fill(face~) catch {
    Refused(text) => text
    e => "other: \{e}"
  } noraise {
    _ => "built"
  }
}

///|
fn filled(made : Grooved) -> (Part, Array[Notice]) raise {
  guard made is Filled(bead, notes, _) else { fail("only marks") }
  (bead, notes)
}

///|
fn volume(body : Part) -> Double raise {
  body.volume()
}

///|
fn close(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-6
}

///|
fn text_of(notes : Array[Notice]) -> String {
  notes.filter_map(n => n.text()).join(" | ")
}

///|
/// A 60° V with a root face 1 and a gap 1 on 8 mm plates, the right one `length` long and `drop`
/// lower.
fn y_groove(length~ : Double = 120.0, drop~ : Double = 0.0) -> Grooves raise {
  let t = @det.tan(deg30)
  let top = 0.5 + 7.0 * t
  let left = plate([
    (-40.0, 0.0),
    (-40.0, -8.0),
    (-0.5, -8.0),
    (-0.5, -7.0),
    (-top, 0.0),
  ])
  let right = swept_by(
    along_z,
    [
      (top, -drop),
      (0.5, -7.0 - drop),
      (0.5, -8.0 - drop),
      (40.0, -8.0 - drop),
      (40.0, -drop),
    ],
    length,
  )
  {
    parts: (left, right),
    faces: (
      [..facing(left, 1.0, t), ..facing(left, 1.0, 0.0)],
      [..facing(right, -1.0, t), ..facing(right, -1.0, 0.0)],
    ),
  }
}

///|
fn ends(left : Part, right : Part) -> Grooves raise {
  {
    parts: (left, right),
    faces: (facing(left, 1.0, 0.0), facing(right, -1.0, 0.0)),
  }
}

///|
/// The plate left of a gap of 1 between plates 8 thick.
fn i_left() -> Part raise {
  plate([(-40.0, 0.0), (-40.0, -8.0), (-0.5, -8.0), (-0.5, 0.0)])
}

///|
/// The area of the Y groove: the V down to the root face, then the gap between the root faces.
let y_area : Double = 8.0 + 49.0 * @det.tan(PI / 6.0)

///|
test "a groove's faces are one chain from the toe" {
  let g = y_groove()
  let left : GroovePart = {
    part: g.parts.0,
    faces: g.faces.0,
    outer: facing(g.parts.0, 0.0, 1.0)[0],
    called: "left",
  }
  guard left.chain([g.faces.0[1], g.faces.0[0]]) is Ok((order, toe)) else {
    fail("no chain")
  }
  assert_eq(order, g.faces.0)
  assert_eq(toe.length(), 1)
  // the bottom shares no edge with the bevel
  let bottom = facing(g.parts.0, 0.0, -1.0)[0]
  let off = { ..g, faces: ([g.faces.0[0], bottom], g.faces.1), }
  assert_eq(
    off.refused(),
    "the left part's groove faces are not one chain: face \{bottom} is off it",
  )
  let no_toe = { ..g, faces: ([g.faces.0[1]], g.faces.1), }
  assert_true(
    no_toe.refused().contains("does not meet its groove faces at a toe"),
  )
}

///|
test "a y groove is filled flat along the whole joint" {
  let g = y_groove()
  for swap in [false, true] {
    let (bead, _) = filled(g.fill(swap~))
    assert_true(close(volume(bead), 120.0 * y_area))
    let (lo, hi) = bead.bounds()
    assert_true(close(lo.z, 0.0) && close(hi.z, 120.0))
    assert_true(close(lo.y, -8.0) && close(hi.y, 0.0))
  }
}

///|
test "a v groove's fill is g h plus h squared tan beta" {
  let t = @det.tan(deg30)
  let top = 1.0 + 6.0 * t
  let left = plate([(-40.0, 0.0), (-40.0, -6.0), (-1.0, -6.0), (-top, 0.0)])
  let right = plate([(top, 0.0), (1.0, -6.0), (40.0, -6.0), (40.0, 0.0)])
  let g = {
    parts: (left, right),
    faces: (facing(left, 1.0, t), facing(right, -1.0, t)),
  }
  let (bead, _) = filled(g.fill())
  assert_true(close(volume(bead), 120.0 * (12.0 + 36.0 * t)))
  let (lo, hi) = bead.bounds()
  assert_true(close(lo.x, -top) && close(hi.x, top))
}

///|
test "a fill the groove can't take is refused with the size that builds" {
  let g = y_groove()
  let text = g.refused(face=Concave(50.0))
  assert_true(
    text.has_prefix(
      "the groove cannot be filled as asked: a concave weld face 50.00 mm deep",
    ),
  )
  assert_true(text.has_suffix("mm builds"))
}

///|
test "parts of different length are welded up to the shorter one's end" {
  let g = y_groove(length=100.0)
  for swap in [false, true] {
    let (bead, notes) = filled(g.fill(swap~))
    assert_true(close(volume(bead), 100.0 * y_area))
    let (lo, hi) = bead.bounds()
    assert_true(close(lo.z, 0.0) && close(hi.z, 100.0))
    assert_true(
      notes is [Groove(text, warning=false)] &&
      text.contains("100.00 mm of the joint's 120.00 mm"),
    )
  }
  assert_false(text_of(filled(y_groove().fill()).1).contains("ends before"))
}

///|
test "a gap that steps along the joint is refused with its stretches" {
  let above : Plane = {
    origin: vec3(0.0, 0.0, 0.0),
    x: vec3(1.0, 0.0, 0.0),
    y: vec3(0.0, 0.0, 1.0),
  }
  let left = swept_by(
    above,
    [
      (-40.0, 0.0),
      (-0.5, 0.0),
      (-0.5, 60.0),
      (-1.5, 60.0),
      (-1.5, 120.0),
      (-40.0, 120.0),
    ],
    8.0,
  )
  let right = swept_by(
    above,
    [(0.5, 0.0), (40.0, 0.0), (40.0, 120.0), (0.5, 120.0)],
    8.0,
  )
  let g = ends(left, right)
  assert_eq(g.faces.0.length(), 2)
  assert_true(
    g.refused().contains("weld 0.00 to 60.00 mm, 60.00 to 120.00 mm along it"),
  )
  // one of the two walls picked: the plate goes on past it, so it is no part's end
  for f in g.faces.0 {
    let one = { ..g, faces: ([f], g.faces.1), }
    assert_true(one.refused().contains("does not keep one section"))
  }
}

///|
test "plate ends not square to the joint give the stretch where the groove is whole" {
  let lean = 8.0 * @det.tan(deg30)
  let both = swept_by(
    along_x,
    [(-8.0, lean), (0.0, 0.0), (0.0, 120.0), (-8.0, 120.0 - lean)],
    39.5,
  )
  assert_true(ends(i_left(), both).refused().contains("weld 4.62 to 115.38 mm"))
  let one = swept_by(
    along_x,
    [(-8.0, lean), (0.0, 0.0), (0.0, 120.0), (-8.0, 120.0)],
    39.5,
  )
  assert_true(ends(i_left(), one).refused().contains("weld 4.62 to 120.00 mm"))
}

///|
test "a wall whose edges never overlap is refused as never whole" {
  let right = swept_by(
    along_x,
    [(-8.0, 12.0), (0.0, 0.0), (0.0, 10.0), (-8.0, 22.0)],
    39.5,
  )
  let g = ends(i_left(), right)
  assert_true(g.refused().contains("face \{g.faces.1[0]} of the right part"))
}

///|
test "a round groove is filled flat along its arc walls" {
  // each plate ends in a quarter circle about (∓1, 0), 8 across, its bottom corner at (∓1, -8)
  let quarter = (x : Double, start : Double, sweep : Double) => {
    Seg2::Arc(center={ x, y: 0.0, }, radius=8.0, start~, sweep~)
  }
  let at = (x : Double, y : Double) => ({ x, y, } : Vec2)
  let body = (segs : Array[Seg2]) => {
    extruded(along_z, { outer: { segs, }, holes: [], }, 0.0, 120.0)
  }
  let left = body([
    line(at(-9.0, 0.0), at(-40.0, 0.0)),
    line(at(-40.0, 0.0), at(-40.0, -8.0)),
    line(at(-40.0, -8.0), at(-1.0, -8.0)),
    quarter(-1.0, -PI / 2.0, -PI / 2.0),
  ])
  let right = body([
    line(at(1.0, -8.0), at(40.0, -8.0)),
    line(at(40.0, -8.0), at(40.0, 0.0)),
    line(at(40.0, 0.0), at(9.0, 0.0)),
    quarter(1.0, 0.0, -PI / 2.0),
  ])
  let round = (part : Part) => {
    let out = []
    for f in 0..<part.brep.faces.length() {
      if !part.flat(f) {
        out.push(f)
      }
    }
    out
  }
  let g = { parts: (left, right), faces: (round(left), round(right)), }
  let (bead, _) = filled(g.fill())
  let want = 120.0 * (16.0 + 32.0 * PI)
  assert_true((volume(bead) - want).abs() < 2.0e-3 * want)
  let (lo, hi) = bead.bounds()
  assert_true(close(lo.y, -8.0) && close(hi.y, 0.0))
}

///|
test "what a fill has to tell is said in weld words" {
  let g = y_groove()
  let (_, notes) = filled(g.fill(face=Concave(0.5)))
  assert_true(
    notes
    .iter()
    .any(n => {
      n is Groove(text, warning=true) &&
      text.contains("ISO 6520-1 no. 511") &&
      text.contains("ISO 5817") &&
      text.contains("0.50 mm below the left plate's surface")
    }),
  )
  let (_, notes) = filled(g.fill(depth=20.0))
  assert_true(
    notes
    .iter()
    .any(n => {
      n is Groove(text, warning=false) && text.contains("full penetration")
    }),
  )
  let (_, notes) = filled(g.fill(second_face=Concave(0.3), depth=20.0))
  assert_true(
    notes
    .iter()
    .any(n => {
      n is Groove(text, warning=true) &&
      text.contains("root-side weld face dips") &&
      text.contains("root concavity (ISO 6520-1 no. 515)")
    }),
  )
  let all = text_of(notes)
  assert_false(all.contains("no. 511") || all.contains("no quality level"))
}

///|
test "a wall with a hole or a notch is refused as interrupted" {
  let plain : Array[(Double, Double)] = [
    (-8.0, 0.0),
    (0.0, 0.0),
    (0.0, 120.0),
    (-8.0, 120.0),
  ]
  let hole = swept_by(
    along_x,
    [(-5.0, 50.0), (-3.0, 50.0), (-3.0, 70.0), (-5.0, 70.0)],
    39.5,
  )
  let holed = combined(swept_by(along_x, plain, 39.5), hole, Difference).unwrap()
  let g = ends(i_left(), holed)
  assert_true(
    g
    .refused()
    .contains(
      "face \{g.faces.1[0]} of the right part has a hole, cut-out or notch",
    ),
  )
  let notched = swept_by(
    along_x,
    [
      (-8.0, 0.0),
      (0.0, 0.0),
      (0.0, 40.0),
      (-2.0, 40.0),
      (-2.0, 60.0),
      (0.0, 60.0),
      (0.0, 120.0),
      (-8.0, 120.0),
    ],
    39.5,
  )
  let g = ends(i_left(), notched)
  assert_true(
    g
    .refused()
    .contains(
      "face \{g.faces.1[0]} of the right part has a hole, cut-out or notch",
    ),
  )
}

///|
test "a square end in two pieces still gives the wall its section" {
  let right = swept_by(
    along_x,
    [(-8.0, 0.0), (-4.0, 0.0), (0.0, 0.0), (0.0, 120.0), (-8.0, 120.0)],
    39.5,
  )
  assert_true(close(volume(filled(ends(i_left(), right).fill()).0), 960.0))
}

///|
test "two halves of one circle are not one section" {
  let half = (start : Double) => {
    Seg2::Arc(center={ x: 0.0, y: 0.0, }, radius=8.0, start~, sweep=PI)
  }
  let (upper, lower) = (half(0.0), half(PI))
  assert_false(same_seg(upper, lower, 1.0e-9))
  assert_true(same_seg(upper, upper, 1.0e-9))
  assert_true(same_seg(upper, reversed(upper), 1.0e-9))
}

///|
/// Plates 6 thick with their square ends `gap` apart, the right one's top at `step`.
fn square_butt(gap : Double, step~ : Double = 0.0) -> Grooves raise {
  ends(
    plate([(-40.0, 0.0), (-40.0, -6.0), (0.0, -6.0), (0.0, 0.0)]),
    plate([(gap, step), (gap, step - 6.0), (40.0, step - 6.0), (40.0, step)]),
  )
}

///|
test "plates edge to edge have a mark on each side" {
  guard square_butt(0.0).fill()
    is Closed(frame~, along~, arrow~, other=Some(under), ..) else {
    fail("no two marks")
  }
  assert_true(near2(arrow.at, { x: 0.0, y: 0.0, }, 1.0e-9) && arrow.up)
  assert_true(near2(under.at, { x: 0.0, y: -6.0, }, 1.0e-9) && !under.up)
  assert_true(close(arrow.thickness, 6.0) && close(under.thickness, 6.0))
  for one in [(arrow, 0.0, 0.2), (under, -6.2, -6.0)] {
    let mark = seam_mark(frame, along, one.0)
    assert_true(close(volume(mark), 6.0 * 0.2 * 120.0))
    let (lo, hi) = mark.bounds()
    assert_true(close(lo.x, -3.0) && close(hi.x, 3.0))
    assert_true(close(lo.y, one.1) && close(hi.y, one.2))
    assert_true(close(lo.z, 0.0) && close(hi.z, 120.0))
  }
  assert_eq({ ..arrow, thickness: 12.0, }.width(), 5.0)
}

///|
test "plates just apart are a sliver" {
  assert_true(
    square_butt(1.5 * @channel.ZONE)
    .refused()
    .contains("the groove is a sliver"),
  )
}

///|
test "nothing goes under the root where a part is in the mark's way" {
  let lying = plate([(-40.0, 0.0), (-40.0, -6.0), (0.0, -6.0), (0.0, 0.0)])
  let right = plate([(0.0, 0.0), (0.0, -6.0), (40.0, -6.0), (40.0, 0.0)])
  let rib = (deep : Double) => {
    plate([
      (-40.0, 0.0),
      (-40.0, -6.0),
      (-2.0, -6.0),
      (-1.5, -6.0 - deep),
      (-1.0, -6.0),
      (0.0, -6.0),
      (0.0, 0.0),
    ])
  }
  let late : Plane = { ..along_z, origin: vec3(0.0, 0.0, 119.96), }
  let short = swept_by(late, [(-2.0, -6.0), (-1.5, -7.0), (-1.0, -6.0)], 0.04)
  let cases = [
    ends(plate([(-40.0, 0.0), (-40.0, -12.0), (0.0, -12.0), (0.0, 0.0)]), right),
    ends(lying, plate([(0.0, -48.0), (8.0, -48.0), (8.0, 0.0), (0.0, 0.0)])),
    ends(rib(1.0), right),
    ends(rib(0.04), right),
    ends(combined(lying, short, Union).unwrap(), right),
  ]
  for i, g in cases {
    for swap in [false, true] {
      guard g.fill(swap~) is Closed(arrow~, other~, ..) else {
        fail("case \{i}: filled")
      }
      assert_true(other is None)
      assert_true(near2(arrow.at, { x: 0.0, y: 0.0, }, 1.0e-9))
      assert_true(close(arrow.thickness, 6.0))
    }
  }
}

///|
test "how far two walls stand apart" {
  let tol = @channel.ZONE * ALLOWANCE
  let at = (x : Double, y : Double) => ({ x, y, } : Vec2)
  let whole = [line(at(0.0, 0.0), at(0.0, -6.0))]
  let split = [
    line(at(0.0, 0.0), at(0.0, -2.0)),
    line(at(0.0, -2.0), at(0.0, -6.0)),
  ]
  assert_eq(walls_apart(whole, split, tol), Some(0.0))
  let turned = [
    line(at(0.0, 0.0), at(0.0, -2.0)),
    line(at(0.0, -2.0), at(1.0, -6.0)),
  ]
  assert_true(
    match walls_apart(whole, turned, tol) {
      Some(gap) => gap > 0.5
      None => true
    },
  )
  let arc = (sweep : Double) => {
    Seg2::Arc(center=at(0.0, -3.0), radius=3.0, start=PI / 2.0, sweep~)
  }
  assert_eq(walls_apart([arc(PI)], [arc(-PI)], tol), None)
  assert_eq(walls_apart([arc(PI)], [arc(PI)], tol), Some(0.0))
}

///|
test "plates not level are filled from toe to toe" {
  for one in [(0.6, false), (2.0, true), (-2.0, true)] {
    let (drop, told) = one
    let (bead, notes) = filled(y_groove(drop~).fill())
    let (lo, hi) = bead.bounds()
    assert_true(close(hi.y, (-drop).max(0.0)))
    assert_true(close(lo.y, -8.0 + (-drop).min(0.0)))
    assert_eq(
      notes
      .iter()
      .any(n => {
        n is Groove(text, warning=false) &&
        text.contains("ISO 6520-1 no. 507") &&
        text.contains("offset by 2.00 mm") &&
        text.contains("0.80 mm for plates 8.00 mm thick")
      }),
      told,
    )
    assert_eq(text_of(notes).contains("no. 507"), told)
  }
  let g = y_groove(drop=2.0)
  // 4 deep from the lower plate's surface
  let (partial, _) = filled(g.fill(depth=4.0))
  assert_true(close(partial.bounds().0.y, -6.0))
  let (blended, _) = filled(g.fill(face=ConvexBlended(height=1.0, overlap=2.0)))
  assert_true(volume(blended) > volume(filled(g.fill()).0))
  assert_true(blended.bounds().1.y > 1.0e-6)
}

///|
test "plates of different thickness are not told to be out of line" {
  let right = plate([(0.5, -1.0), (0.5, -11.0), (40.0, -11.0), (40.0, -1.0)])
  let (_, notes) = filled(ends(i_left(), right).fill())
  assert_false(text_of(notes).contains("no. 507"))
}

///|
test "the marks of square ends follow a step between them" {
  for one in [(-0.4, false), (0.4, false), (-1.0, true)] {
    let (step, told) = one
    guard square_butt(0.0, step~).fill()
      is Closed(frame~, along~, arrow~, other=Some(under), notes~) else {
      fail("\{step}: no two marks")
    }
    assert_true(close(arrow.step, step) && close(arrow.thickness, 6.0))
    assert_true(close(under.step, -step) && close(under.at.y, -6.0))
    let want = 120.0 * (6.0 * MARK_HEIGHT + step * step / 2.0)
    let mark = seam_mark(frame, along, arrow)
    let below = seam_mark(frame, along, under)
    assert_true(close(volume(mark), want) && close(volume(below), want))
    let (lo, hi) = mark.bounds()
    assert_true(close(lo.x, -3.0) && close(hi.x, 3.0))
    assert_true(close(lo.y, step.min(0.0)))
    assert_true(close(hi.y, step.max(0.0) + MARK_HEIGHT))
    let (lo, hi) = below.bounds()
    assert_true(close(lo.y, step.min(0.0) - 6.0 - MARK_HEIGHT))
    assert_true(close(hi.y, step.max(0.0) - 6.0))
    assert_eq(text_of(notes).contains("no. 507"), told)
    if told {
      assert_true(
        text_of(notes).contains("offset by 1.00 mm") &&
        text_of(notes).contains("0.60 mm for plates 6.00 mm thick"),
      )
    }
  }
}

///|
test "square ends on one line that don't touch are no step" {
  let marks = (square_butt(0.0, step=7.0).fill() is Closed(..)) catch {
    _ => false
  }
  assert_false(marks)
}

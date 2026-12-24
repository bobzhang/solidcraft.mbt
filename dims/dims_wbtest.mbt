// The tests of `crates/sketch/src/dims.rs`, with their numbers.

///|
const PI : Double = 3.141592653589793

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
const FRAC_PI_4 : Double = 0.7853981633974483

///|
let inf : Double = @double.infinity

///|
let nan : Double = @double.not_a_number

///|
let ex : @values.Vec2 = @values.vec2_x

///|
let origin : @values.Vec2 = @values.vec2_zero

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn at_angle(a : Double) -> @values.Vec2 {
  @geom.from_angle(a)
}

///|
fn close(a : @values.Vec2, b : @values.Vec2) -> Bool {
  a.dist(b) < 1.0e-9
}

///|
fn[T : @debug.Debug] show(x : T) -> String {
  @debug.to_string(x)
}

///|
let nothing : DimReach = (None, None)

///|
fn linear(p0 : @values.Vec2, p1 : @values.Vec2, dir : @values.Vec2) -> DimFrame {
  Linear(p0~, p1~, dir~)
}

///|
fn radial(
  radius : Double,
  diameter : Bool,
  arc : (Double, Double)?,
) -> DimFrame {
  Radial(center=origin, radius~, diameter~, arc~)
}

///|
/// Every point a layout draws at, its text's centre included.
fn drawn_finite(l : DimLayout) -> Bool {
  l.text.is_finite() &&
  l.lines.all(line => line.all(p => p.is_finite())) &&
  l.arrows.all(a => a.0.is_finite())
}

///|
test "linear dimension has extension lines and inward arrows" {
  let f = linear(v(0.0, 0.0), v(100.0, 0.0), ex)
  let l = dim_layout(f, Some(v(0.0, 10.0)), 0.1, v(2.0, 1.0))
  assert_true(close(l.text, v(50.0, 10.0)))
  assert_eq(l.arrows.length(), 2)
  // Arrows at the dimension line ends, pointing outwards.
  assert_true(close(l.arrows[0].0, v(0.0, 10.0)) && close(l.arrows[0].1, -ex))
  assert_true(close(l.arrows[1].0, v(100.0, 10.0)) && close(l.arrows[1].1, ex))
  // Two extension lines going up from the points, then the line broken around the text.
  assert_eq(l.lines.length(), 4)
  assert_true(l.lines[0][0].y > 0.0 && l.lines[0][1].y > 10.0)
  assert_true(l.lines[2][1].x < 48.0 && l.lines[3][0].x > 52.0)
}

///|
test "short linear dimension flips arrows outside" {
  let f = linear(v(0.0, 0.0), v(2.0, 0.0), ex)
  let l = dim_layout(f, None, 0.1, v(2.0, 1.0))
  assert_true(close(l.arrows[0].1, ex) && close(l.arrows[1].1, -ex))
}

///|
test "unplaced linear text sits beside the line it measures" {
  // #12482: the value is drawn level on screen, so on a vertical line a wide value
  // reached back over the line from the fixed 22 px default place. One pixel is 0.1 here
  // and the text box is 60 x 16 px.
  let px = 0.1
  let half = v(3.0, 0.8)
  // How far the text box stays from the measured line, along `n`.
  let clear = (f : DimFrame, text : @values.Vec2?, n : @values.Vec2) => {
    guard f is Linear(p0~, ..) else { return nan }
    let at = dim_layout(f, text, px, half).text
    let across = half.x * n.x.abs() + half.y * n.y.abs()
    (at - p0).dot(n).abs() - across
  }
  let tall = linear(v(0.0, 0.0), v(0.0, 10.0), @values.vec2_y)
  // The shape is to the right of the line: the text goes left, clear of the line.
  let t = default_text(tall, v(5.0, 5.0), px, half)
  assert_true(dim_layout(tall, t, px, half).text.x < 0.0, msg=show(t))
  assert_true(clear(tall, t, ex) >= 8.0 * px - 1.0e-9)
  assert_true(clear(tall, None, ex) >= 8.0 * px - 1.0e-9)
  // A slanted line too.
  let d = v(1.0, 2.0).normalized().unwrap_or(ex)
  let slant = linear(origin, d.scale(10.0), d)
  let t = default_text(slant, v(5.0, 0.0), px, half)
  assert_true(clear(slant, t, d.perp()) >= 8.0 * px - 1.0e-9)
  // A short value over a level line keeps the 22 px place it always had.
  let wide = linear(origin, v(10.0, 0.0), ex)
  let t = default_text(wide, v(5.0, 5.0), px, half)
  assert_true(t is Some(t) && close(t, v(0.0, -2.2)), msg=show(t))
  // A box of no finite size still gets a finite place.
  assert_true(
    default_text(tall, origin, px, v(inf, nan)) is Some(t) && t.is_finite(),
  )
}

///|
test "text position round trips through the frame" {
  let f = linear(v(1.0, 2.0), v(31.0, 42.0), v(0.6, 0.8))
  let at = v(7.0, 30.0)
  let enc = encode_text(f, at)
  assert_true(close(dim_layout(f, Some(enc), 0.1, origin).text, at))
  let r = Radial(center=v(5.0, 5.0), radius=3.0, diameter=true, arc=None)
  assert_true(
    close(dim_layout(r, Some(encode_text(r, at)), 0.1, origin).text, at),
  )
}

///|
test "an ellipse's minor radius is drawn as the distance to its axis end" {
  // A turned ellipse whose minor axis line was deleted: its minor radius is drawn as the
  // distance from the centre to the minor axis end would be, on whichever side the text
  // is.
  let sk = @sketch.Sketch::new()
  let major = v(1.0, 1.0).scale(20.0 * FRAC_1_SQRT_2)
  let c = sk.add_point(origin)
  let m = sk.add_point(major)
  let e = sk.add_curve(Ellipse(c~, m~, r=8.0))
  guard! dim_frame(sk, Radius(c=e, value=8.0)) is Some(f)
  assert_true(f is HalfAxis(..), msg=show(f))
  // Its text is stored from the centre, as it was while it was drawn as a radius, so a
  // design saved then keeps the text where it was placed.
  let at = v(3.0, 17.0)
  let as_radius = radial(8.0, false, None)
  assert_true(close(encode_text(f, at), encode_text(as_radius, at)))
  assert_true(
    close(dim_layout(f, Some(encode_text(as_radius, at)), 0.1, origin).text, at),
  )
  let minor = v(-1.0, 1.0).scale(8.0 * FRAC_1_SQRT_2)
  let same = (a : Array[@values.Vec2], b : Array[@values.Vec2]) => {
    a.length() == b.length() && a.iter().zip(b.iter()).all(p => close(p.0, p.1))
  }
  for end in [minor, minor.scale(-1.0)] {
    let to_end = linear(origin, end, end.scale(1.0 / 8.0))
    for
      at in [
        end.scale(1.6) + major.scale(0.2),
        end.scale(0.5) - major.scale(0.9),
      ] {
      let half = dim_layout(f, Some(encode_text(f, at)), 0.1, v(2.0, 1.0))
      let axis = dim_layout(
        to_end,
        Some(encode_text(to_end, at)),
        0.1,
        v(2.0, 1.0),
      )
      assert_true(
        close(half.text, at) && close(half.text, axis.text),
        msg=show(at),
      )
      assert_true(
        half.lines.length() == axis.lines.length() &&
        half.lines.iter().zip(axis.lines.iter()).all(l => same(l.0, l.1)),
        msg=show((at, half, axis)),
      )
      let tips = (l : DimLayout) => l.arrows.map(a => a.0)
      assert_true(same(tips(half), tips(axis)), msg=show(at))
    }
  }
}

///|
test "diameter has arrows on both sides" {
  let l = dim_layout(
    radial(10.0, true, None),
    Some(v(20.0, 0.0)),
    0.1,
    v(2.0, 1.0),
  )
  assert_eq(l.arrows.length(), 2)
  assert_true(
    close(l.arrows[0].0, v(10.0, 0.0)) && close(l.arrows[1].0, v(-10.0, 0.0)),
  )
  let r = radial(10.0, false, None)
  assert_eq(dim_layout(r, None, 0.1, origin).arrows.length(), 1)
}

///|
test "an arrow past the end of an arc points at its extension" {
  // #3393: a quarter arc from 0° to 90°; a radius dimension dragged to 135° gets the arc
  // continued from its 90° end round to the arrow, and a little past it.
  let sk = @sketch.Sketch::new()
  let c = sk.add_arc(origin, v(10.0, 0.0), v(0.0, 10.0))
  guard! dim_frame(sk, Radius(c~, value=10.0)) is Some(f)
  guard! f is Radial(center~, radius~, arc=Some((start, sweep)) as arc, ..)
  assert_true(start.abs() < 1.0e-9 && (sweep - FRAC_PI_2).abs() < 1.0e-9)
  let on_circle = (line : Array[@values.Vec2]) => {
    line.length() > 2 && line.all(p => (p.len() - 10.0).abs() < 1.0e-9)
  }
  let half = v(2.0, 1.0)
  let out = (turn : Double) => Some(at_angle(turn * PI).scale(20.0))
  let lay = dim_layout(f, out(0.75), 0.1, half)
  let ext = lay.lines.filter(on_circle)
  assert_eq(ext.length(), 1, msg=show(lay.lines))
  let first = ext[0][0]
  let last = ext[0][ext[0].length() - 1]
  assert_true(first.dist(v(0.0, 10.0)) < 1.0e-9, msg="starts at the arc's end")
  assert_true(
    (last.angle() - (0.75 * PI + 0.4 / 10.0)).abs() < 1.0e-9,
    msg="ends just past the arrow",
  )
  // Dragged before the start (at -45°) the extension runs from the arrow to the start.
  let ext = dim_layout(f, out(-0.25), 0.1, half).lines.filter(on_circle)
  assert_eq(ext.length(), 1)
  assert_true(ext[0][ext[0].length() - 1].dist(v(10.0, 0.0)) < 1.0e-9)
  // On the arc, or on a full circle, nothing is added.
  let on_arc = dim_layout(f, out(0.25), 0.1, half)
  assert_true(!on_arc.lines.any(on_circle))
  let circle = radial(10.0, false, None)
  assert_true(
    !dim_layout(circle, Some(v(-20.0, 0.0)), 0.1, origin).lines.any(on_circle),
  )
  // A diameter of the arc extends towards both arrows.
  let dia = Radial(center~, radius~, diameter=true, arc~)
  let lay = dim_layout(dia, out(0.75), 0.1, half)
  assert_eq(lay.lines.filter(on_circle).length(), 2)
}

///|
test "angle frame uses the rays toward the lines" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  let b = sk.add_line(v(0.0, 0.0), v(0.0, 10.0), a=1)
  let k = @sketch.ConstraintKind::Angle(a~, b~, value=FRAC_PI_2, flip=false)
  guard! dim_frame(sk, k) is Some(Angular(vertex~, d0~, sweep~) as f)
  assert_true(close(vertex, origin) && close(d0, ex), msg=show(f))
  assert_true((sweep - FRAC_PI_2).abs() < 1.0e-12)
  let l = dim_layout(f, None, 0.1, origin)
  assert_eq(l.arrows.length(), 2)
  assert_true(l.text.x > 0.0 && l.text.y > 0.0)
}

///|
test "an angle dimension reaches the lines it measures" {
  // #15610: two lines joined by an arc do not meet, so the angle's vertex is where their
  // extensions cross, far from the geometry; its rays have to reach the lines it measures.
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(100.0, 0.0))
  let b = sk.add_line(v(0.0, 10.0), v(100.0, 20.0))
  let k = @sketch.ConstraintKind::Angle(a~, b~, value=0.1, flip=false)
  guard! dim_frame(sk, k) is Some(Angular(vertex~, ..) as f)
  assert_true(vertex.dist(v(-100.0, 0.0)) < 1.0e-6, msg=show(vertex))
  let reach = dim_reach(sk, k)
  assert_true(reach is (Some(_), Some(_)), msg=show(reach))
  let ray_ends = (lay : DimLayout) => {
    lay.lines.filter(l => l.length() == 2).map(l => l[l.length() - 1])
  }
  let half = v(2.0, 1.0)
  let ends = ray_ends(dim_layout_reaching(f, None, 0.1, half, reach))
  assert_true(
    ends.any(p => p.dist(v(0.0, 0.0)) < 1.0e-6),
    msg="the first ray reaches the lower line: \{show(ends)}",
  )
  assert_true(
    ends.any(p => p.dist(v(0.0, 10.0)) < 1.0e-6),
    msg="the second ray reaches the upper line: \{show(ends)}",
  )
  // Without the lines the rays stop at the arc, short of the lines.
  let plain = ray_ends(dim_layout(f, None, 0.1, half))
  assert_true(plain.all(p => p.dist(vertex) < 20.0), msg=show(plain))
  // Two lines that meet keep their rays at the arc: there is nothing to reach.
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  let b = sk.add_line(v(0.0, 0.0), v(0.0, 10.0), a=1)
  let k = @sketch.ConstraintKind::Angle(a~, b~, value=FRAC_PI_2, flip=false)
  guard! dim_frame(sk, k) is Some(f)
  let ends = ray_ends(dim_layout_reaching(f, None, 0.1, half, dim_reach(sk, k)))
  assert_true(ends.all(p => p.dist(origin) < 20.0), msg=show(ends))
}

///|
test "angle frame follows its text into the opposite sector" {
  // #11800: a long base running left to the corner, a short line up and right from it. The
  // 45° between the base's direction and the slanted one is drawn below left, past the
  // slanted line, unless the text sits above right, past the base.
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(-100.0, 0.0), v(0.0, 0.0))
  let b = sk.add_line(v(0.0, 0.0), v(30.0, 30.0), a=2)
  let k = @sketch.ConstraintKind::Angle(a~, b~, value=FRAC_PI_4, flip=false)
  let d0 = (text : @values.Vec2?) => {
    guard dim_frame_at(sk, k, text) is Some(Angular(d0~, sweep~, ..)) &&
      (sweep - FRAC_PI_4).abs() < 1.0e-12 else {
      return v(nan, nan)
    }
    d0
  }
  assert_true(close(d0(None), -ex))
  assert_true(close(d0(Some(v(20.0, 5.0))), ex))
  assert_true(close(d0(Some(v(-20.0, -5.0))), -ex))
  // Text in a sector of the other angle, at the vertex or not finite: as without text.
  for t in [v(-5.0, 20.0), origin, v(nan, 1.0)] {
    assert_true(close(d0(Some(t)), -ex), msg=show(t))
  }
  // Other dimensions do not change with their text.
  let len = @sketch.ConstraintKind::Length(l=a, value=100.0)
  assert_true(dim_frame(sk, len) is Some(_))
  assert_eq(dim_frame_at(sk, len, Some(v(0.0, -30.0))), dim_frame(sk, len))
}

///|
test "extension lines reach the nearest part of the lines measured" {
  // #1361: two parallel lines dimensioned from the low end of one; the dimension placed
  // across their middles needs no extension lines, one placed above them reaches their top
  // ends, not the low end.
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, -100.0), v(0.0, 100.0))
  let m = sk.add_line(v(30.0, -80.0), v(30.0, 90.0))
  let p = sk.curves[m].kind.point_ids()[0]
  let k = @sketch.ConstraintKind::PointLineDistance(p~, l~, value=30.0)
  guard! dim_frame(sk, k) is Some(f)
  let reach = dim_reach(sk, k)
  assert_true(reach is (Some(_), Some(_)))
  let half = v(2.0, 1.0)
  let extension_ys = (at : @values.Vec2) => {
    let lay = dim_layout_reaching(f, Some(encode_text(f, at)), 0.1, half, reach)
    lay.lines
    .filter(line => line.length() == 2 && (line[0].x - line[1].x).abs() < 1.0e-9)
    .map(line => (line[0].y, line[1].y))
  }
  let across = extension_ys(v(15.0, 50.0))
  assert_true(across.is_empty(), msg=show(across))
  let above = extension_ys(v(15.0, 120.0))
  assert_eq(above.length(), 2)
  assert_true(
    (above[0].0 - 100.3).abs() < 1.0e-9 && (above[1].0 - 90.3).abs() < 1.0e-9,
    msg=show(above),
  )
  // Without the lines' reach the extension lines start at the measured point's height.
  let lay = dim_layout(f, Some(encode_text(f, v(15.0, 120.0))), 0.1, half)
  assert_true(lay.lines.any(line => (line[0].y + 79.7).abs() < 1.0e-9))
  // A point that is not the end of a parallel line keeps its own extension line.
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, -100.0), v(0.0, 100.0))
  let q = sk.add_point(v(30.0, -80.0))
  assert_true(
    dim_reach(sk, PointLineDistance(p=q, l~, value=30.0)) is (_, None),
  )
}

///|
/// Example paper sizes in millimetres, round numbers rather than any standard's.
let paper : DimSizes = {
  arrow: 3.0,
  gap: 1.0,
  overshoot: 2.0,
  offset: 10.0,
  above: false,
}

///|
/// One frame of each kind.
fn each_kind() -> Array[DimFrame] {
  [
    linear(v(1.0, 2.0), v(31.0, 42.0), v(0.6, 0.8)),
    Radial(center=v(5.0, 5.0), radius=3.0, diameter=true, arc=Some((0.2, 1.0))),
    Angular(vertex=origin, d0=ex, sweep=1.0),
    ArcLength(center=origin, radius=10.0, start=0.5, sweep=2.0),
  ]
}

///|
fn same_layout(a : DimLayout, b : DimLayout, tol : Double) -> Bool {
  let near = (p : @values.Vec2, q : @values.Vec2) => p.dist(q) <= tol
  let same_lines = a.lines.length() == b.lines.length() &&
    a.lines
    .iter()
    .zip(b.lines.iter())
    .all(l => {
      l.0.length() == l.1.length() &&
      l.0.iter().zip(l.1.iter()).all(p => near(p.0, p.1))
    })
  let same_arrows = a.arrows.length() == b.arrows.length() &&
    a.arrows
    .iter()
    .zip(b.arrows.iter())
    .all(p => near(p.0.0, p.1.0) && near(p.0.1, p.1.1))
  same_lines &&
  same_arrows &&
  near(a.text, b.text) &&
  near(a.text_dir, b.text_dir)
}

///|
test "screen sizes keep every default place" {
  let px = 0.1
  let s = DimSizes::screen(px)
  assert_eq(s, {
    arrow: 9.0 * px,
    gap: 3.0 * px,
    overshoot: 4.0 * px,
    offset: 22.0 * px,
    above: false,
  })
  // The default places as they were written before the sizes were a parameter.
  let kinds = each_kind()
  let places = [
    v(0.0, 22.0 * px),
    v(1.0, 1.0).scale((3.0 + 18.0 * px) * FRAC_1_SQRT_2),
    at_angle(0.5).scale(48.0 * px),
    at_angle(1.5).scale(10.0 + 20.0 * px),
  ]
  // A 10 x 5 px text box: across the slanted linear one it reaches 5.5 px, short of the
  // 14 px past which an unplaced text moves further out to stay 8 px clear (#12482).
  let half = v(0.5, 0.25)
  for i, f in kinds {
    let lay = dim_layout(f, None, px, half)
    assert_true(
      same_layout(lay, dim_layout(f, Some(places[i]), px, half), 1.0e-12),
      msg="\{show(f)}: \{show(lay)}",
    )
    assert_eq(lay, dim_layout_sized(f, Default, s, half, nothing))
    assert_eq(lay.text_dir, ex)
  }
  let linear = kinds[0]
  assert_eq(default_text(linear, origin, px, half), Some(v(0.0, 22.0 * px)))
  assert_eq(
    default_text(linear, v(0.0, 100.0), px, half),
    Some(v(0.0, -22.0 * px)),
  )
  // A pixel size that isn't a finite number above 0 counts as 1, there as in the layout.
  assert_eq(default_text(linear, origin, nan, half), Some(v(0.0, 22.0)))
}

///|
test "paper sizes are the same length at every scale" {
  // A 100 mm edge at 1:2 is 50 mm on paper; its dimension line sits 10 mm from it by
  // default.
  let edge = (scale : Double) => linear(origin, v(100.0 * scale, 0.0), ex)
  let half = v(4.0, 1.75)
  let laid = (scale : Double) => {
    dim_layout_sized(edge(scale), Default, paper, half, nothing)
  }
  let lay = laid(0.5)
  assert_true(
    close(lay.arrows[0].0, v(0.0, 10.0)) &&
    close(lay.arrows[1].0, v(50.0, 10.0)),
    msg=show(lay),
  )
  for scale in [1.0, 0.5, 0.2] {
    let lay = laid(scale)
    let end = 100.0 * scale
    // Extension lines `gap` clear of the edge and `overshoot` past the dimension line.
    assert_true(
      close(lay.lines[0][0], v(0.0, 1.0)) &&
      close(lay.lines[0][1], v(0.0, 12.0)),
      msg=show((scale, lay)),
    )
    assert_true(
      close(lay.lines[1][0], v(end, 1.0)) &&
      close(lay.lines[1][1], v(end, 12.0)),
      msg=show((scale, lay)),
    )
    // The line broken round the text, `gap` clear of it on each side.
    let mid = end / 2.0
    assert_true(
      close(lay.lines[2][1], v(mid - 5.0, 10.0)) &&
      close(lay.lines[3][0], v(mid + 5.0, 10.0)),
      msg=show((scale, lay)),
    )
  }
  // A 5 mm span is too tight: the arrows go outside, pointing in, with tails of 1.8
  // arrows.
  let lay = laid(0.05)
  assert_true(
    close(lay.arrows[0].1, ex) && close(lay.arrows[1].1, -ex),
    msg=show(lay),
  )
  assert_true(
    close(lay.lines[2][0], v(-5.4, 10.0)) &&
    close(lay.lines[2][1], v(10.4, 10.0)),
    msg=show(lay),
  )
}

///|
test "text above runs along an unbroken line" {
  let above = { ..paper, above: true, }
  let half = v(8.0, 1.75)
  let up = v(0.0, 1.0)
  let laid = (f : DimFrame, at : @values.Vec2) => {
    dim_layout_sized(f, At(at), above, half, nothing)
  }
  let lay = laid(linear(origin, v(100.0, 0.0), ex), v(0.0, 10.0))
  // Two extension lines and one stroke from arrow to arrow.
  assert_eq(lay.lines.length(), 3, msg=show(lay))
  assert_true(
    close(lay.lines[2][0], v(0.0, 10.0)) &&
    close(lay.lines[2][1], v(100.0, 10.0)),
    msg=show(lay),
  )
  // The text `gap` and half its height above the line, running along it.
  assert_true(
    close(lay.text, v(50.0, 12.75)) && close(lay.text_dir, ex),
    msg=show(lay),
  )
  // A vertical line's text is on its left, read from the right.
  let lay = laid(linear(origin, v(0.0, 100.0), up), v(0.0, 10.0))
  assert_true(
    close(lay.text, v(-12.75, 50.0)) && close(lay.text_dir, up),
    msg=show(lay),
  )
  // Along a vertical line it is the text's length that has to fit: 16 mm of it doesn't fit
  // between the arrows of a 20 mm span, so they go outside, pointing in.
  let lay = laid(linear(origin, v(0.0, 20.0), up), v(0.0, 10.0))
  assert_true(close(lay.arrows[0].1, up), msg=show(lay))
  // At any angle and either way round, the text runs along the line pointing right (up
  // when vertical), on its upper side.
  for deg in [0.0, 45.0, 90.0, 135.0] {
    let d = at_angle(deg * (PI / 180.0))
    let a = v(3.0, 4.0)
    let b = v(3.0, 4.0) + d.scale(50.0)
    for ends in [(a, b, d), (b, a, d), (a, b, -d), (b, a, -d)] {
      let (p0, p1, dir) = ends
      let lay = laid(linear(p0, p1, dir), v(0.0, 10.0))
      let t = lay.text_dir
      assert_true(t.x > 1.0e-9 || close(t, up), msg=show((deg, t)))
      assert_true((t.dot(d).abs() - 1.0).abs() < 1.0e-9, msg=show((deg, t)))
      let on_line = (p0 + p1).scale(0.5) + dir.perp().scale(10.0)
      assert_true(
        close(lay.text, on_line + t.perp().scale(2.75)),
        msg=show((deg, lay)),
      )
    }
  }
  // Too tight, with the text pulled out to the right: the leader runs on under the whole
  // text.
  let lay = laid(linear(origin, v(5.0, 0.0), ex), v(20.0, 10.0))
  assert_true(
    close(lay.arrows[0].1, ex) && close(lay.text, v(22.5, 12.75)),
    msg=show(lay),
  )
  assert_true(
    lay.lines.last() is Some(l) &&
    close(l[0], v(10.4, 10.0)) &&
    close(l[1], v(31.5, 10.0)),
    msg=show(lay),
  )
}

///|
/// A text with no place of its own that doesn't fit between the arrows goes beyond the
/// arrow at the line's `dir` end, a gap past its tail, and the line runs on under it
/// (#13393, ISO 129-1). It moves exactly where the arrows go outside.
test "an unplaced text that does not fit goes beyond an arrow" {
  let above = { ..paper, above: true, }
  let up = v(0.0, 1.0)
  // "10.00" in 3.5 mm text over a 10 mm span: 5 to the middle, a 5.4 tail, a 1 gap and
  // half the text.
  let half = v(6.5, 1.75)
  let f = linear(origin, v(10.0, 0.0), ex)
  let lay = dim_layout_sized(f, Across(10.0), above, half, nothing)
  // 17.9 along from the middle, 1.75 above the line and a gap.
  assert_true(
    close(lay.arrows[0].1, ex) && close(lay.text, v(22.9, 12.75)),
    msg=show(lay),
  )
  assert_true(
    lay.lines.last() is Some(l) &&
    close(l[0], v(15.4, 10.0)) &&
    close(l[1], v(30.4, 10.0)),
    msg=show(lay),
  )
  // Upright, it goes beyond the top arrow; reversed points change nothing.
  let upright = linear(v(0.0, 10.0), origin, up)
  let lay = dim_layout_sized(upright, Across(10.0), above, half, nothing)
  assert_true(close(lay.text, v(-12.75, 22.9)), msg=show(lay))
  // At the length the arrows flip: inside it fits and stays in the middle, just short of
  // it it moves.
  for sizes in [above, paper] {
    for d in [ex, up, v(0.6, 0.8)] {
      let flip = 2.0 * sizes.arrow + 2.0 * half_along(sizes, d, half)
      for ask in [(flip + 0.01, false), (flip - 0.01, true)] {
        let (span, moves) = ask
        let f = linear(origin, d.scale(span), d)
        let middle = dim_layout_sized(f, At(v(0.0, 10.0)), sizes, half, nothing)
        let free = dim_layout_sized(f, Across(10.0), sizes, half, nothing)
        let inside = middle.arrows[0].1.dot(d) < 0.0
        assert_eq(
          (free != middle, inside),
          (moves, !moves),
          msg=show((span, d, sizes.above)),
        )
      }
    }
  }
  // Radii and arc lengths take their default place (an angle's is the next test), and a
  // text that has no finite place stays in the middle.
  let others = [
    radial(1.0, true, None),
    ArcLength(center=origin, radius=1.0, start=0.0, sweep=0.1),
  ]
  for o in others {
    assert_eq(
      dim_layout_sized(o, Across(10.0), above, half, nothing),
      dim_layout_sized(o, Default, above, half, nothing),
    )
  }
  for bad in [v(inf, 1.0), v(nan, 1.0)] {
    let middle = dim_layout_sized(f, At(v(0.0, 10.0)), above, bad, nothing)
    assert_eq(
      dim_layout_sized(f, Across(10.0), above, bad, nothing),
      middle,
      msg=show(bad),
    )
  }
  // A place across the line so far out that one point's extension line overflows: the span
  // is NaN, so the text doesn't fit, and its place beyond an arrow isn't finite. The text
  // keeps a finite place.
  let far = linear(origin, v(0.0, @double.max_value), ex)
  for sizes in [above, paper] {
    let lay = dim_layout_sized(far, Across(-1.0e308), sizes, half, nothing)
    assert_true(lay.text.is_finite(), msg=show(lay))
  }
}

///|
/// Whether any line of `lay`, or a ray from `vertex` along `rays`, comes into the level
/// text box of half size `half` at `lay.text`. Each piece is checked at 200 points along
/// it.
fn crosses_text(
  lay : DimLayout,
  half : @values.Vec2,
  vertex : @values.Vec2,
  rays : Array[@values.Vec2],
) -> Bool {
  let inside = (p : @values.Vec2) => {
    (p.x - lay.text.x).abs() < half.x && (p.y - lay.text.y).abs() < half.y
  }
  let pieces = lay.lines + rays.map(u => [vertex, vertex + u.scale(100.0)])
  for line in pieces {
    for j in 1..<line.length() {
      let a = line[j - 1]
      let b = line[j]
      for i in 0..<=200 {
        if inside(a + (b - a).scale(i.to_double() / 200.0)) {
          return true
        }
      }
    }
  }
  for arrow in lay.arrows {
    let (tip, dir) = arrow
    for i in 0..<=20 {
      if inside(tip - dir.scale(paper.arrow * i.to_double() / 20.0)) {
        return true
      }
    }
  }
  false
}

///|
/// An angle's text with no place of its own that doesn't fit on its arc between the arrows
/// goes beyond the arrow at the counter-clockwise end, along the arc's tangent there, a gap
/// past the arrow's tail, as a linear one does (#13937, #13393). It is level, and nothing
/// of the angle reaches into it.
test "an unplaced angle text that does not fit goes beyond its arc" {
  let deg = PI / 180.0
  // The issue's wedge: "10.00°" in 3.5 mm text, 10 mm out from the corner of a 10° angle.
  let vertex = v(3.0, -2.0)
  let half = v(7.0, 1.75)
  let narrow = Angular(vertex~, d0=ex, sweep=10.0 * deg)
  let end = at_angle(10.0 * deg)
  let out = end.perp()
  // The tip at 10°, then along the tangent there: a tail of 2 arrows, a gap and the box's
  // half reach.
  let want = vertex +
    end.scale(10.0) +
    out.scale(6.0 + 1.0 + 7.0 * out.x.abs() + 1.75 * out.y.abs())
  for sizes in [paper, { ..paper, above: true, }] {
    let lay = dim_layout_sized(narrow, Across(10.0), sizes, half, nothing)
    assert_true(close(lay.text, want) && lay.text_dir == ex, msg=show(lay))
    assert_true(
      lay.arrows[0].1.dot(v(0.0, 1.0)) > 0.0 && lay.arrows[1].1.dot(out) < 0.0,
      msg="outside, pointing in: \{show(lay)}",
    )
    assert_true(!crosses_text(lay, half, vertex, [ex, end]), msg=show(lay))
    // Its two rays and its arc with a tail past each arrow: nothing reaches round to the
    // text.
    assert_eq(lay.lines.length(), 3, msg=show(lay))
  }
  // It moves exactly where it stops fitting: at a radius 0.01 either side of the arrows,
  // the gaps and the box's reach along the arc's middle.
  for sweep in [10.0 * deg, 45.0 * deg, 90.0 * deg] {
    let f = Angular(vertex~, d0=ex, sweep~)
    let middle = at_angle(sweep * 0.5)
    let tangent = middle.perp()
    let need = 2.0 * paper.arrow +
      2.0 * (half.x * tangent.x.abs() + half.y * tangent.y.abs() + paper.gap)
    for ask in [((need + 0.01) / sweep, false), ((need - 0.01) / sweep, true)] {
      let (r, moves) = ask
      let lay = dim_layout_sized(f, Across(r), paper, half, nothing)
      let msg = show((sweep / deg, r, lay))
      assert_eq(!close(lay.text, vertex + middle.scale(r)), moves, msg~)
      let rays = [ex, at_angle(sweep)]
      assert_true(!moves || !crosses_text(lay, half, vertex, rays), msg~)
      // Arc lengths here are all over 2.5 arrows, so the arrows go outside only because
      // the text does.
      let out_dir = at_angle(sweep).perp()
      assert_eq(lay.arrows[1].1.dot(out_dir) < 0.0, moves, msg~)
    }
  }
  // A negative place out lays out as its size does: the arc doesn't reach round to the
  // middle's far side.
  let laid = (h : Double) => {
    show(dim_layout_sized(narrow, Across(h), paper, half, nothing))
  }
  assert_eq(laid(-10.0), laid(10.0))
  // A placed text keeps its place, however narrow the angle.
  let at = at_angle(5.0 * deg).scale(10.0)
  assert_true(
    close(
      dim_layout_sized(narrow, At(at), paper, half, nothing).text,
      vertex + at,
    ),
  )
  // An angle of no sweep goes beyond its arrow too.
  let zero = Angular(vertex=origin, d0=ex, sweep=0.0)
  let lay = dim_layout_sized(zero, Across(10.0), paper, half, nothing)
  assert_true(close(lay.text, v(10.0, 6.0 + 1.0 + 1.75)), msg=show(lay))
  // A box of no finite size, or a place as far out as a number goes: a finite layout. An
  // infinite place lays out as a placed text there would; one that isn't a number takes the
  // arrow's length, as a placed one does, and goes beyond.
  for ask in [(10.0, v(inf, nan)), (1.0e308, half), (nan, half)] {
    let (h, half) = ask
    let lay = dim_layout_sized(narrow, Across(h), paper, half, nothing)
    assert_true(drawn_finite(lay), msg=show((h, half, lay)))
  }
  for h in [inf, -inf] {
    let placed = dim_layout_sized(
      narrow,
      At(at_angle(5.0 * deg).scale(h)),
      paper,
      half,
      nothing,
    )
    assert_eq(laid(h), show(placed), msg=show(h))
  }
}

///|
test "bad sizes lay out as on a one pixel screen" {
  let one = DimSizes::screen(1.0)
  let half = v(2.0, 1.0)
  let finite = (l : DimLayout) => {
    drawn_finite(l) &&
    l.arrows.all(a => a.1.is_finite()) &&
    l.text_dir.is_finite()
  }
  for bad in [nan, 0.0, -1.0, 1.0e308, inf, -inf] {
    let cases : Array[(DimSizes, DimSizes)] = [
      ({ ..paper, arrow: bad, }, { ..paper, arrow: one.arrow, }),
      ({ ..paper, gap: bad, }, { ..paper, gap: one.gap, }),
      ({ ..paper, overshoot: bad, }, { ..paper, overshoot: one.overshoot, }),
      (
        { ..paper, offset: bad, above: true, },
        { ..paper, offset: one.offset, above: true, },
      ),
    ]
    for f in each_kind() {
      for case in cases {
        let (sizes, fallback) = case
        let lay = dim_layout_sized(f, Default, sizes, half, nothing)
        let msg = show((bad, sizes, f, lay))
        assert_true(finite(lay), msg~)
        assert_true(lay.extensions <= lay.lines.length(), msg~)
        assert_eq(
          lay,
          dim_layout_sized(f, Default, fallback, half, nothing),
          msg~,
        )
      }
      // A screen pixel that big makes every size too big: all fall back together.
      assert_eq(
        dim_layout(f, None, bad, half),
        dim_layout(f, None, 1.0, half),
        msg=show((bad, f)),
      )
    }
  }
}

///|
/// Where a line from the centre of an upright text box of half size `half` leaves it, along
/// `u`.
fn exit(half : @values.Vec2, u : @values.Vec2) -> Double {
  (half.x / u.x.abs()).fmin(half.y / u.y.abs())
}

///|
test "a line through its text stops at the text box" {
  // A leader or a dimension line at an angle stops the gap past the text box's edge, not
  // where the box's farthest corner reaches along it.
  let px = 0.1
  let half = v(2.5, 0.8)
  let gap = 3.0 * px
  let deg = PI / 180.0
  for
    a in [
      0.0,
      1.0e-9,
      30.0 * deg,
      45.0 * deg,
      90.0 * deg - 1.0e-9,
      90.0 * deg,
      135.0 * deg,
      270.0 * deg,
    ] {
    let u = at_angle(a)
    let want = exit(half, u) + gap
    let off = (p : @values.Vec2, lay : DimLayout) => {
      (p.dist(lay.text) - want).abs()
    }
    for diameter in [false, true] {
      let msg = show((a, diameter, want))
      let circle = Radial(center=v(5.0, -3.0), radius=10.0, diameter~, arc=None)
      // Text outside: the leader ends `want` short of the text.
      let lay = dim_layout(circle, Some(u.scale(30.0)), px, half)
      let end = lay.lines[0][lay.lines[0].length() - 1]
      assert_true(off(end, lay) < 1.0e-9, msg~)
      // Text inside: the line breaks `want` either side of it.
      let lay = dim_layout(circle, Some(u.scale(4.0)), px, half)
      assert_eq(lay.lines.length(), 2, msg~)
      assert_true(
        off(lay.lines[0][1], lay) < 1.0e-9 && off(lay.lines[1][0], lay) < 1.0e-9,
        msg~,
      )
    }
  }
  // An aligned linear dimension at 0°, 45° and 90°: the line breaks `want` either side of
  // its text.
  for a in [0.0, 45.0 * deg, 90.0 * deg] {
    let dir = at_angle(a)
    let f = linear(origin, dir.scale(100.0), dir)
    let lay = dim_layout(f, Some(v(0.0, 10.0)), px, half)
    let want = exit(half, dir) + gap
    let msg = show((a, want))
    assert_eq(lay.lines.length(), 4, msg~)
    assert_true((lay.lines[2][1].dist(lay.text) - want).abs() < 1.0e-9, msg~)
    assert_true((lay.lines[3][0].dist(lay.text) - want).abs() < 1.0e-9, msg~)
    // Pulled out past the extension lines: the leader along the line reaches it too.
    let lay = dim_layout(f, Some(v(80.0, 10.0)), px, half)
    assert_eq(lay.lines.length(), 4, msg~)
    assert_true((lay.lines[3][1].dist(lay.text) - want).abs() < 1.0e-9, msg~)
  }
  // Whether the text fits between the arrows still goes by the whole box: at 45° a 6 long
  // dimension fits the line's crossing of the box (2.86 with the gaps) but not its corners.
  let dir = at_angle(45.0 * deg)
  let l = dim_layout(
    linear(origin, dir.scale(6.0), dir),
    Some(v(0.0, 10.0)),
    px,
    half,
  )
  assert_true(
    close(l.arrows[0].1, dir) && close(l.arrows[1].1, -dir),
    msg="arrows outside: \{show(l.arrows)}",
  )
}

///|
test "hostile text boxes lay out finite" {
  let frames = [
    radial(10.0, false, None),
    radial(10.0, true, Some((0.0, 1.0))),
    linear(origin, v(70.0, 70.0), v(1.0, 1.0).scale(FRAC_1_SQRT_2)),
    linear(origin, v(100.0, 0.0), ex),
  ]
  let sizes = [0.0, -1.0, nan, inf, -inf, 1.0e300, 1.0e-300, @double.max_value]
  let texts = [
    v(20.0, 20.0),
    v(3.0, 0.0),
    v(0.0, 1.0e-9),
    v(300.0, 10.0),
    v(-300.0, -10.0),
  ]
  for f in frames {
    for hx in sizes {
      for hy in sizes {
        for text in texts {
          let lay = dim_layout(f, Some(text), 0.1, v(hx, hy))
          let msg = show((f, hx, hy, text))
          assert_true(drawn_finite(lay), msg~)
          assert_true(lay.extensions <= lay.lines.length(), msg~)
        }
      }
    }
  }
}

///|
/// Each kind lays out its extension lines (ISO 129-1) first and counts them, so a reader
/// can tell them from its dimension lines: a linear one's two, none when both would have no
/// length; a radius's extension of its arc when its arrow is past the arc's end, none on
/// the arc or on a whole circle; an angle's two rays; an arc length's two; a half axis's as
/// the linear dimension it is drawn as. Each starts at what it measures, out by the gap (an
/// angle's ray by its own rule).
test "each kind counts its extension lines first" {
  // On a screen of one pixel: a 9 arrowhead, a 3 gap, a 4 overshoot and 22 across.
  let px = 1.0
  let half = v(2.0, 1.0)
  let starts = (l : DimLayout) => Array::makei(l.extensions, i => l.lines[i][0])
  // 10 above an 80 long line: from the gap above each end (3) to the overshoot past the
  // line (14).
  let level = linear(origin, v(80.0, 0.0), ex)
  let lay = dim_layout(level, Some(v(0.0, 10.0)), px, half)
  assert_eq(lay.extensions, 2, msg=show(lay))
  assert_true(
    close(lay.lines[0][0], v(0.0, 3.0)) && close(lay.lines[0][1], v(0.0, 14.0)),
    msg=show(lay),
  )
  assert_true(
    close(lay.lines[1][0], v(80.0, 3.0)) &&
    close(lay.lines[1][1], v(80.0, 14.0)),
    msg=show(lay),
  )
  // On the line it measures, both have no length and neither is laid out; the line still
  // is.
  let flat = dim_layout(level, Some(origin), px, half)
  assert_true(flat.extensions == 0 && !flat.lines.is_empty(), msg=show(flat))

  // A quarter arc of radius 10 from 0° to 90°, its radius's text 20 out at 135°: the arc
  // continued from its 90° end, (0, 10). At 45° the arrow is on the arc, and a whole circle
  // has no ends.
  let arc = radial(10.0, false, Some((0.0, FRAC_PI_2)))
  let past = dim_layout(arc, Some(at_angle(0.75 * PI).scale(20.0)), px, half)
  assert_eq(past.extensions, 1, msg=show(past))
  assert_true(close(starts(past)[0], v(0.0, 10.0)), msg=show(past))
  assert_eq(
    dim_layout(arc, Some(at_angle(0.25 * PI).scale(20.0)), px, half).extensions,
    0,
  )
  let circle = radial(10.0, false, None)
  assert_eq(dim_layout(circle, Some(v(-20.0, 0.0)), px, half).extensions, 0)

  // An angle of 1 radian from +x, its text 48 out by default: each ray from 0.15 of 48 out
  // (7.2, short of three gaps, 9).
  let angle = Angular(vertex=origin, d0=ex, sweep=1.0)
  let lay = dim_layout(angle, None, px, half)
  assert_eq(lay.extensions, 2, msg=show(lay))
  assert_true(
    close(starts(lay)[0], ex.scale(7.2)) &&
    close(starts(lay)[1], at_angle(1.0).scale(7.2)),
    msg=show(lay),
  )

  // An arc of radius 10 from 0.5 by 2 radians, its text 10 + 20 out by default: each end's
  // line from the gap past the arc (13).
  let arc_length = ArcLength(center=origin, radius=10.0, start=0.5, sweep=2.0)
  let lay = dim_layout(arc_length, None, px, half)
  assert_eq(lay.extensions, 2, msg=show(lay))
  assert_true(
    close(starts(lay)[0], at_angle(0.5).scale(13.0)) &&
    close(starts(lay)[1], at_angle(2.5).scale(13.0)),
    msg=show(lay),
  )

  // A half axis 8 long up +y, its text at (10, 4): the linear dimension from the centre to
  // (0, 8), 10 to its right, its extension lines from the gap right of each end (x 3).
  let half_axis = HalfAxis(center=origin, dir=@values.vec2_y, len=8.0)
  let to_end = linear(origin, v(0.0, 8.0), @values.vec2_y)
  let lay = dim_layout(half_axis, Some(v(10.0, 4.0)), px, half)
  assert_eq(
    lay,
    dim_layout(to_end, Some(encode_text(to_end, v(10.0, 4.0))), px, half),
  )
  assert_eq(lay.extensions, 2, msg=show(lay))
  assert_true(
    close(starts(lay)[0], v(3.0, 0.0)) && close(starts(lay)[1], v(3.0, 8.0)),
    msg=show(lay),
  )
}

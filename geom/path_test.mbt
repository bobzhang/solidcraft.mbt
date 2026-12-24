// The tests of `path.rs`.

///|
/// A circle and a line on XY run square to Z; a line that rises does not; nothing runs
/// square to a zero normal, and an empty path runs nowhere.
test "a path in a plane runs square to its normal" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let circle : @geom.PathSpan = Arc(
    a=v(30.0, 0.0, 0.0),
    center=o,
    axis=v(0.0, 0.0, 1.0),
    angle=2.0 * pi,
  )
  let flat : @geom.PathSpan = Line(a=o, b=v(10.0, 5.0, 0.0))
  let rising : @geom.PathSpan = Line(a=o, b=v(10.0, 0.0, 1.0))
  let z = v(0.0, 0.0, 2.0)
  let square = (path : Array[@geom.PathSpan], normal) => {
    @geom.runs_square_to(path, normal, 16, 1.0e-6)
  }
  assert_true(square([circle, flat], z))
  assert_false(square([circle, rising], z))
  assert_false(square([circle], v(1.0, 0.0, 0.0)))
  assert_false(square([circle], o))
  assert_false(square([], z))
}

///|
/// An arc of negative angle runs the other way round its axis, and its tangents say so:
/// a quarter turn clockwise from (0, 3.5) about Z starts along +x and ends along -y, as
/// the same arc reversed (axis flipped, angle kept) does backwards; so it meets a line
/// on along -y smoothly, not turning back.
test "an arc of negative angle has its tangents the way it runs" {
  let v = @values.vec3
  let arc : @geom.PathSpan = Arc(
    a=v(0.0, 3.5, 0.0),
    center=@values.vec3_zero,
    axis=v(0.0, 0.0, 1.0),
    angle=-pi / 2.0,
  )
  let near = (p : @values.Vec3, q : @values.Vec3) => {
    (p.x - q.x).abs() + (p.y - q.y).abs() + (p.z - q.z).abs() < 1.0e-12
  }
  let (t0, t1) = arc.tangents().unwrap()
  assert_true(near(t0, v(1.0, 0.0, 0.0)) && near(t1, v(0.0, -1.0, 0.0)))
  let (r0, r1) = arc.reversed().tangents().unwrap()
  assert_true(near(r0, v(0.0, 1.0, 0.0)) && near(r1, v(-1.0, 0.0, 0.0)))
}

///|
fn path_spans() -> Array[@geom.PathSpan] {
  let v = @values.vec3
  let p = @values.vec2
  let plane : @values.Plane = {
    origin: v(1.0, 2.0, 3.0),
    x: v(0.6, 0.8, 0.0),
    y: v(0.0, 0.0, 1.0),
  }
  let on = seg => @geom.PathSpan::Curve(plane~, seg~)
  [
    Line(a=v(0.5, -1.0, 2.0), b=v(3.0, 4.0, -1.5)),
    Arc(
      a=v(5.0, 0.0, 1.0),
      center=v(0.0, 0.0, 1.0),
      axis=v(0.0, 0.3, 1.0),
      angle=2.1,
    ),
    on(Cubic(p0=p(0.0, 0.0), p1=p(1.0, 3.0), p2=p(4.0, -1.0), p3=p(6.0, 2.0))),
    on(Conic(a=p(0.0, 0.0), apex=p(2.0, 3.0), b=p(5.0, 0.5), w=0.6)),
    on(Arc(center=p(1.0, 1.0), radius=3.0, start=0.4, sweep=-1.9)),
    on(Line(a=p(1.0, 1.0), b=p(-2.0, 5.0))),
    Bezier(space_spans()[2]),
  ]
}

///|
priv struct PathPin {
  start : (UInt64, UInt64, UInt64)
  end : (UInt64, UInt64, UInt64)
  tangents : ((UInt64, UInt64, UInt64), (UInt64, UInt64, UInt64))
  length : UInt64
  along : ((UInt64, UInt64, UInt64), (UInt64, UInt64, UInt64))
  points : (Int32, (UInt64, UInt64, UInt64))
  reversed_start : (UInt64, UInt64, UInt64)
  mapped_end : (UInt64, UInt64, UInt64)
  mapped_along : (UInt64, UInt64, UInt64)
}

///|
/// The results the original's adapter gave before its `PathSeg` moved, to the bit: a
/// line, an arc, a sketch cubic, conic, arc and line on a tilted plane, and a rational
/// quintic span (ends, end directions, length, the point and direction 0.37 of the way
/// along, the points after the start within 0.01, the reversed segment's start, and the
/// placed segment's end and direction 0.81 along).
test "path results are the adapters to the bit" {
  let pins : Array[PathPin] = [
    {
      start: (0x3fe0000000000000, 0xbff0000000000000, 0x4000000000000000),
      end: (0x4008000000000000, 0x4010000000000000, 0xbff8000000000000),
      tangents: (
        (0x3fd84256d40aa7b7, 0x3fe84256d40aa7b7, 0xbfe0fb3cc7a10f00),
        (0x3fd84256d40aa7b7, 0x3fe84256d40aa7b7, 0xbfe0fb3cc7a10f00),
      ),
      length: 0x401a61be6cfec997,
      along: (
        (0x3ff6cccccccccccd, 0x3feb333333333334, 0x3fe68f5c28f5c290),
        (0x3fd84256d40aa7b7, 0x3fe84256d40aa7b7, 0xbfe0fb3cc7a10f00),
      ),
      points: (1, (0x4008000000000000, 0x4010000000000000, 0xbff8000000000000)),
      reversed_start: (
        0x4008000000000000, 0x4010000000000000, 0xbff8000000000000,
      ),
      mapped_end: (0xc008000000000000, 0x4008000000000000, 0x3fe0000000000000),
      mapped_along: (0xbfe84256d40aa7b7, 0x3fd84256d40aa7b7, 0xbfe0fb3cc7a10f00),
    },
    {
      start: (0x4014000000000000, 0x0000000000000000, 0x3ff0000000000000),
      end: (0xc004319fc5bec67c, 0x4010893d5a55b6fc, 0xbfcebf19c99d4308),
      tangents: (
        (0x0000000000000000, 0x3feea6834f48c4b8, 0xbfd263e862c542d5),
        (0xbfeb9f693feb72fb, 0xbfdef2901f050bf8, 0x3fc29189ac363a62),
      ),
      length: 0x4025000000000000,
      along: (
        (0x400c85539adc252d, 0x400adcea227fdb56, 0xbf7e2614b31d3400),
        (0xbfe66fc4876e5860, 0x3fe5dab8d5e196d3, 0xbfca39aa9a41e830),
      ),
      points: (17, (0x403f2203c97dcac0, 0x404e2ace57cd42da, 0xbff19af017b281ba)),
      reversed_start: (
        0xc004319fc5bec67c, 0x4010893d5a55b6fc, 0xbfcebf19c99d4308,
      ),
      mapped_end: (0xc009127ab4ab6df8, 0xc004319fc5bec67c, 0x3ffc281cc6cc579f),
      mapped_along: (0x3fbfd615b26d5d8d, 0xbfefbaa8982368fd, 0x3fa31a0d04a804ee),
    },
    {
      start: (0x3ff0000000000000, 0x4000000000000000, 0x4008000000000000),
      end: (0x4012666666666666, 0x401b333333333334, 0x4014000000000000),
      tangents: (
        (0x3fc8494a75f057ac, 0x3fd030dc4ea03a74, 0x3fee5b9d136c6d97),
        (0x3fd54cecc047e3e7, 0x3fdc6691005fda8a, 0x3feaa027f059dce1),
      ),
      length: 0x401c3455c80a55dc,
      along: (
        (0x4001af54ab03d9c6, 0x400ce9c6395a77b2, 0x401082653a560a00),
        (0x3fe2e694d0c35b5d, 0x3fe933711659cf29, 0xbfc6832f8505b6fc),
      ),
      points: (24, (0x40505a0000000000, 0x4059cd5555555555, 0x4058400000000000)),
      reversed_start: (
        0x4012666666666666, 0x401b333333333334, 0x4014000000000000,
      ),
      mapped_end: (0xc017333333333334, 0x4012666666666666, 0x401c000000000000),
      mapped_along: (0xbfe675890cf39c9c, 0x3fe0d826c9b6b573, 0x3fdeb717b831f7d4),
    },
    {
      start: (0x3ff0000000000000, 0x4000000000000000, 0x4008000000000000),
      end: (0x4010000000000000, 0x4018000000000000, 0x400c000000000000),
      tangents: (
        (0x3fd54cecc047e3e7, 0x3fdc6691005fda8a, 0x3feaa027f059dce1),
        (0x3fdd7fec26cb5742, 0x3fe3aa9d6f323a2c, 0xbfe47c63fe7efc99),
      ),
      length: 0x4016682ec6a02860,
      along: (
        (0x4000011f24ffa909, 0x400aac2986aa36b9, 0x4010a23052a739ba),
        (0x3fe2758955556644, 0x3fe89cb71c71ddb1, 0x3fd19b658bb391ff),
      ),
      points: (12, (0x403ea55091529569, 0x40486e35b6370e46, 0x40478a4ebb457de0)),
      reversed_start: (
        0x4010000000000000, 0x4018000000000000, 0x400c000000000000,
      ),
      mapped_end: (0xc014000000000000, 0x4010000000000000, 0x4016000000000000),
      mapped_along: (0xbfe7cdbe9c8afdf6, 0x3fe1da4ef5683e79, 0xbfd78d11f8c63528),
    },
    {
      start: (0x400a103301efa2ef, 0x40140accabf5174a, 0x4014ac4b0bb82364),
      end: (0x3ffba32198f978e2, 0x4007c21665fba5ec, 0x3ff01ec8173d5bb0),
      tangents: (
        (0x3fcde846b16748e6, 0x3fd3f02f20ef85f0, 0xbfed7954e7dba2f8),
        (0xbfe326e329e774ed, 0xbfe9892ee289f13c, 0xbfb21bd54fc5f9a7),
      ),
      length: 0x4016cccccccccccc,
      along: (
        (0x400a8b44b41fb2b4, 0x40145cd8781521ce, 0x4008d6b92935983e),
        (0xbfc6ea7c48ee18d3, 0xbfce8dfb0be8211b, 0xbfee8ad1904670af),
      ),
      points: (12, (0x4041159a43faf5b9, 0x404ac7785aa3f24e, 0x403dd7870e9edd11)),
      reversed_start: (
        0x3ffba32198f978e2, 0x4007c21665fba5ec, 0x3ff01ec8173d5bb0,
      ),
      mapped_end: (0xbfff842ccbf74bd9, 0x3ffba32198f978e2, 0x40080f640b9eadd8),
      mapped_along: (0x3fe74014ac6a56e5, 0xbfe1700f814fc12c, 0xbfdac8c081cd9be3),
    },
    {
      start: (0x3ff999999999999a, 0x4006666666666666, 0x4010000000000000),
      end: (0xbfc9999999999998, 0x3fd9999999999998, 0x4020000000000000),
      tangents: (
        (0xbfd70a3d70a3d70a, 0xbfdeb851eb851eb8, 0x3fe999999999999a),
        (0xbfd70a3d70a3d70a, 0xbfdeb851eb851eb8, 0x3fe999999999999a),
      ),
      length: 0x4014000000000000,
      along: (
        (0x3fede353f7ced917, 0x3ffe978d4fdf3b64, 0x4015eb851eb851ec),
        (0xbfd70a3d70a3d70a, 0xbfdeb851eb851eb8, 0x3fe999999999999a),
      ),
      points: (1, (0xbfc9999999999998, 0x3fd9999999999998, 0x4020000000000000)),
      reversed_start: (
        0xbfc9999999999998, 0x3fd9999999999998, 0x4020000000000000,
      ),
      mapped_end: (0x3fe3333333333334, 0xbfc9999999999998, 0x4024000000000000),
      mapped_along: (0x3fdeb851eb851eba, 0xbfd70a3d70a3d70a, 0x3fe999999999999a),
    },
    {
      start: (0x0000000000000000, 0x0000000000000000, 0x0000000000000000),
      end: (0x401c000000000000, 0x3ff0000000000000, 0x0000000000000000),
      tangents: (
        (0x3fd43d136248490e, 0x3fee5b9d136c6d96, 0x0000000000000000),
        (0x3febee9056fb9c38, 0x3fcbee9056fb9c38, 0x3fdbee9056fb9c38),
      ),
      length: 0x402193487af59ec3,
      along: (
        (0x3ffc507a1535aad0, 0x4000201ddc5ed18f, 0x3fe31777490034bd),
        (0x3fedf2dae44d6c98, 0xbfd0ec2083d2e2c2, 0x3fcdcbb42d123f8d),
      ),
      points: (
        101,
        (0x4073257a94e9b557, 0x40632a1d05e37a7b, 0x403b56b9feae3faf),
      ),
      reversed_start: (
        0x401c000000000000, 0x3ff0000000000000, 0x0000000000000000,
      ),
      mapped_end: (0x0000000000000000, 0x401c000000000000, 0x4000000000000000),
      mapped_along: (0x3fc54428458676f3, 0x3fee97bf591936fe, 0xbfceefc3f30977eb),
    },
  ]
  let spans = path_spans()
  assert_eq(spans.length(), pins.length())
  for i, s in spans {
    let pin = pins[i]
    let (t0, t1) = s.tangents().unwrap()
    let (ap, ad) = s.along(0.37).unwrap()
    let pts = s.points_after_start(0.01)
    let sum = pts.iter().fold(init=@values.vec3_zero, (a, p) => a + p)
    let m = s
      .mapped(p => @values.vec3(-p.y + 1.0, p.x, p.z + 2.0), v => {
        @values.vec3(-v.y, v.x, v.z)
      })
      .unwrap()
    assert_eq(bits3(s.start()), pin.start)
    assert_eq(bits3(s.end()), pin.end)
    assert_eq((bits3(t0), bits3(t1)), pin.tangents)
    assert_eq(s.length().unwrap().reinterpret_as_uint64(), pin.length)
    assert_eq((bits3(ap), bits3(ad)), pin.along)
    assert_eq((pts.length(), bits3(sum)), pin.points)
    assert_eq(bits3(s.reversed().start()), pin.reversed_start)
    assert_eq(bits3(m.end()), pin.mapped_end)
    assert_eq(bits3(m.along(0.81).unwrap().1), pin.mapped_along)
  }
}

///|
test "dash phase tracks lengths and resets independent runs" {
  let phase = @geom.DashPhase::new()
  let p = @values.vec2
  let (a, b, c) = (p(0.0, 0.0), p(4.0, 0.0), p(5.0, 0.0))
  let advance = (from, to, closed, lengths : Array[Double]) => {
    phase.advance(from, to, closed, lengths.iter(), [3.0, 0.75], 1.0e-9, false)
  }
  assert_eq(advance(a, b, false, [1.0, 3.0]), Some(0.0))
  assert_eq(advance(b, c, false, [1.0]), Some(0.25))
  assert_eq(
    advance(b, c, false, [1.0]),
    Some(0.0),
    msg="a physical gap starts again",
  )
  phase.reset()
  assert_eq(advance(c, a, false, [5.0]), Some(0.0))
  assert_eq(advance(a, a, true, [2.0]), Some(0.0))
  assert_eq(phase.end(), None, msg="a closed piece finishes its run")
}

///|
test "dash phase accepts tolerant and canonical joins without moving points" {
  let p = @values.vec2
  let o = @values.vec2_zero
  let one = p(1.0, 0.0)
  let advance = (
    phase : @geom.DashPhase,
    from,
    to,
    length : Double,
    pattern : Array[Double],
    same_cell,
  ) => {
    phase.advance(
      from,
      to,
      false,
      Iter::singleton(length),
      pattern,
      1.0e-9,
      same_cell,
    )
  }
  let pattern = [3.0, 0.75]
  for
    c in [
      (1.0 + 5.0e-10, false, 1.0),
      (1.0 + 5.0e-7, true, 1.0),
      (1.0 + 5.0e-7, false, 0.0),
    ] {
    let (next, same_cell, expected) = c
    let phase = @geom.DashPhase::new()
    assert_eq(advance(phase, o, one, 1.0, pattern, false), Some(0.0))
    let end = p(2.0, 0.0)
    assert_eq(
      advance(phase, p(next, 0.0), end, 1.0, pattern, same_cell),
      Some(expected),
    )
    assert_eq(phase.end(), Some(end))
  }
  let phase = @geom.DashPhase::new()
  for length in [nan, inf, -1.0] {
    assert_eq(advance(phase, o, one, length, pattern, false), None)
    assert_eq(phase.end(), None)
  }
  assert_eq(advance(phase, o, o, 1.0, [0.0], false), None)
  let bad = p(nan, 0.0)
  assert_eq(advance(phase, bad, bad, 1.0, pattern, false), None)
}

///|
/// A cubic, a conic (its weights scaled, which keeps the curve) and a quintic drawn on a
/// tilted plane and carried into space come back as a sketch curve that is the same
/// curve there; a cubic that leaves its plane by a thousandth, a straight one and a line
/// do not.
test "a span in one plane is its sketch curve" {
  let v = @values.vec3
  let q = @values.vec2
  let plane = @geom.plane_new(
    v(3.0, -4.0, 5.0),
    v(1.0, 2.0, 2.0),
    v(-2.0, 1.0, 0.5),
  ).unwrap()
  let segs : Array[@values.Seg2] = [
    Cubic(p0=q(0.0, 0.0), p1=q(10.0, 10.0), p2=q(20.0, -10.0), p3=q(30.0, 0.0)),
    Conic(a=q(50.0, 0.0), apex=q(50.0, 50.0), b=q(0.0, 50.0), w=0.6),
    Bezier([
      q(0.0, 0.0),
      q(5.0, 9.0),
      q(14.0, -8.0),
      q(20.0, 3.0),
      q(33.0, 1.0),
      q(40.0, 12.0),
    ]),
  ]
  for seg in segs {
    let span = @geom.PathSpan::Curve(plane~, seg~).space_bezier().unwrap()
    let scaled = span.ctrl().map(h => h.scale(3.0))
    let span : @geom.PathSpan = Bezier(@geom.SpaceBezier::new(scaled).unwrap())
    let flat = span.flat().unwrap()
    assert_true(flat is Curve(..))
    for f in [0.0, 0.2, 0.5, 0.9, 1.0] {
      let (a, _) = span.along(f).unwrap()
      let (b, _) = flat.along(f).unwrap()
      assert_true(a.dist(b) < 1.0e-9)
    }
  }
  let o = @values.vec3_zero
  let lifted = @geom.SpaceBezier::cubic(
    o,
    v(10.0, 10.0, 0.0),
    v(20.0, -10.0, 1.0e-3),
    v(30.0, 0.0, 0.0),
  )
  let at = s => v(s, 2.0 * s, -s)
  let straight = @geom.SpaceBezier::cubic(at(0.0), at(4.0), at(7.0), at(9.0))
  for span in [lifted, straight] {
    assert_eq(@geom.PathSpan::Bezier(span.unwrap()).flat(), None)
  }
  assert_eq(@geom.PathSpan::Line(a=o, b=v(1.0, 0.0, 0.0)).flat(), None)
}

///|
/// New: a flattened path keeps its lines and arcs and cuts its curves into lines, end to
/// end; a Bézier segment of a sketch with too many or too few controls is no span.
test "a flattened path runs end to end" {
  let spans = path_spans()
  let flat = @geom.PathSpan::flattened(spans)
  assert_eq(flat[0], spans[0])
  assert_eq(flat[1], spans[1])
  assert_eq(flat.last(), spans.last())
  assert_eq(@geom.PathSpan::flattened([spans[5]]).length(), 1)
  let cubic = @geom.PathSpan::flattened([spans[2]])
  assert_eq(cubic.length(), spans[2].points_after_start(0.01).length())
  assert_eq(cubic[0].start(), spans[2].start())
  assert_eq(cubic.last().unwrap().end(), spans[2].end())
  for i in 1..<cubic.length() {
    assert_eq(cubic[i - 1].end(), cubic[i].start())
  }
  for n in [0, 1, 11] {
    let seg : @values.Seg2 = Bezier(Array::make(n, @values.vec2_x))
    let span = @geom.PathSpan::Curve(plane=@values.plane_xy, seg~)
    assert_eq(span.space_bezier(), None)
    assert_eq(span.length(), None)
    assert_eq(span.along(0.5), None)
  }
}

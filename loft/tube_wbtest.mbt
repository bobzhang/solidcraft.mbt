// New in this port: pipes along curves in space, against SolidCraft's bodies.

///|
/// Cubic spans through `at_` at `n` even places of [0, 1], with its slopes there.
fn spline_through(
  n : Int32,
  at_ : (Double) -> @values.Vec3,
) -> Array[@geom.PathSpan] {
  let slope = (t : Double) => {
    let h = 1.0e-4
    (at_(t - 2.0 * h) - at_(t + 2.0 * h) + (at_(t + h) - at_(t - h)).scale(8.0)).scale(
      1.0 / (12.0 * h),
    )
  }
  let out = []
  let third = 1.0 / (3.0 * n.to_double())
  for i in 0..<n {
    let a = i.to_double() / n.to_double()
    let b = (i + 1).to_double() / n.to_double()
    let (p, q) = (at_(a), at_(b))
    guard! @geom.SpaceBezier::cubic(
        p,
        p + slope(a).scale(third),
        q - slope(b).scale(third),
        q,
      )
      is Some(s)
    out.push(@geom.PathSpan::Bezier(s))
  }
  out
}

///|
/// The path of project-to-surface-inside-body-0.65.0.sc: a circle of radius 3 projected on a
/// drum of radius 20, as the design keeps it (its knots are all double, the first and the last
/// fourfold).
fn projected_circle() -> @brep.Curve {
  let ends = [
    0.0, 0.538990415408534, 1.0754602283494272, 1.6096091209502172, 2.1416125651518905,
    2.67160465240095, 3.199659365327766, 3.7257830873455204, 4.2499222428968615,
    4.5994503204096215, 4.7036052836093765, 4.808360564016881, 5.347141817406916,
    5.883373735486073, 6.41722921024688, 6.948862112554647, 7.478395301717898, 8.005905601833506,
    8.5314165952061, 9.054902880130243, 9.404127459416653, 9.508716116913087, 10.04730999493961,
    10.583409415952424, 11.11718833618084, 11.648783748797767, 12.178288504210323,
    12.705744391361835, 13.231144628197177, 13.75444697813316, 14.103566526388775,
    14.208001117736337, 14.746303278193157, 15.282086160308502, 15.815572020223414,
    16.34694539552364, 16.876337719854195, 17.403813949520107, 17.929371137288033,
    18.452951555490777, 18.853073230191722,
  ]
  let last = ends[ends.length() - 1]
  let knots = [0.0, 0.0]
  for k in ends {
    knots.push(k)
    knots.push(k)
  }
  knots.push(last)
  knots.push(last)
  let points = [
    (3.000000000000002, -19.773719933285175, 20.0),
    (3.000000000000002, -19.773719933285175, 20.179663471802844),
    (2.983724494186367, -19.776209033416738, 20.360061266217834),
    (2.9196065776828073, -19.785776284296894, 20.712637648360918),
    (2.8716573757372323, -19.792867320246767, 20.88627451954365),
    (2.746490510142308, -19.810622606873185, 21.22000535963311),
    (2.6689084427295198, -19.821334998672814, 21.381481064290973),
    (2.487570949322852, -19.84490657290473, 21.686208748667312),
    (2.3832180608564726, -19.85784113824657, 21.830722428480446),
    (2.152066428364629, -19.884217122442212, 22.097533552084126),
    (2.0244653854633174, -19.897750172825447, 22.220941590075885),
    (1.751079130952777, -19.92366697746497, 22.442240158404882),
    (1.6043159026972005, -19.9361465379557, 22.541068255093187),
    (1.2973508134559877, -19.95846877020586, 22.71062963044891),
    (1.1360256755878348, -19.96839982637506, 22.782110184202462),
    (0.8051022979374064, -19.984472693411675, 22.895215121527947),
    (0.6342700011773502, -19.990685422520414, 22.93738154402877),
    (0.34659169829626923, -19.997328004083606, 22.982187378947177),
    (0.23023137241637914, -19.999013685958005, 22.993420703311873),
    (0.07911499296370858, -19.999873610727768, 22.999157571841295),
    (0.04439349803189167, -19.999980864156157, 22.99987242709887),
    (-0.02524287952786224, -20.00001455201673, 23.000097013977737),
    (-0.06016857158173671, -19.999939945287064, 22.999599808641385),
    (-0.2745705921422169, -19.99892078377107, 22.992802061166085),
    (-0.4542768539630161, -19.995611177802598, 22.97083420630708),
    (-0.8044635551101433, -19.984578582538617, 22.895644576063756),
    (-0.9763947329658391, -19.976836342927072, 22.842272627174477),
    (-1.305801950027497, -19.958005322428743, 22.706743405049917),
    (-1.4646443879223208, -19.94686334055039, 22.624183077232434),
    (-1.7633102954694218, -19.922677777358782, 22.433514927620553),
    (-1.904374526555447, -19.909555571513103, 22.32477634336815),
    (-2.1636233661875988, -19.883049186287405, 22.085597068459435),
    (-2.282893449292644, -19.869572073687817, 21.954325859594036),
    (-2.4953980535709306, -19.844001556513657, 21.674438498414066),
    (-2.5895412596763183, -19.83181290977734, 21.524820755750007),
    (-2.749374338473771, -19.81028567656878, 21.213058109047214),
    (-2.8157786896424795, -19.800861003033422, 21.04977111679839),
    (-2.9185458107459183, -19.785974214806515, 20.715879748722294),
    (-2.9554139176318492, -19.780444999385807, 20.5440282052835),
    (-2.9913732209646713, -19.775032187132446, 20.255406399258714),
    (-2.9990449745891437, -19.773864822450957, 20.13885276500413),
    (-3.0001768801696613, -19.77369309859218, 19.987586018425123),
    (-2.999829901814038, -19.773745762808236, 19.952714060897865),
    (-2.993960164555997, -19.77463595741871, 19.738402097825226),
    (-2.9727804380634697, -19.777865615801467, 19.558663439159048),
    (-2.8991446474467715, -19.7887932754925, 19.20825242710076),
    (-2.846541679132121, -19.796509817744376, 19.036130068981574),
    (-2.712494798906558, -19.815320656522168, 18.7061910272593),
    (-2.6306509844165684, -19.82646765123951, 18.547007855909474),
    (-2.4413325978018903, -19.85066660382882, 18.247530700087232),
    (-2.3332309693184192, -19.86379689980879, 18.105994680197426),
    (-2.0952243941781172, -19.890307080989786, 17.84569905959445),
    (-1.9644934933298333, -19.90377986750008, 17.72585087660793),
    (-1.6855788971361538, -19.929334143823745, 17.51211468332943),
    (-1.5363989037725403, -19.9415111895316, 17.41731256695634),
    (-1.225404489578936, -19.963030436540706, 17.256108560611906),
    (-1.062453530991156, -19.972459451572796, 17.188984491365566),
    (-0.7291261267602672, -19.98739844076029, 17.0847389856177),
    (-0.557507660460983, -19.992976584735256, 17.047102879234995),
    (-0.26915174249107465, -19.99852188600804, 17.009833594452243),
    (-0.15267084483214013, -19.9997558071923, 17.001628060733445),
    (-0.0014974524530269595, -20.00003023554715, 16.999798407390525),
    (0.0333243615670744, -20.000002517615954, 16.999983114126774),
    (0.24751345375974487, -19.999272913442535, 17.00484836838433),
    (0.4272535123360718, -19.99620843044947, 17.0251684191805),
    (0.777823200926541, -19.98563483361084, 17.09709470173619),
    (0.9501013249019801, -19.97810811865443, 17.148839213310993),
    (1.280516666275185, -19.959647750733517, 17.281210700546325),
    (1.4400198165551599, -19.948662070686318, 17.362231640867),
    (1.740299194269403, -19.92470712915058, 17.549981857817038),
    (1.882316991596667, -19.911660043928972, 17.657334790935344),
    (2.143725160771991, -19.885211501811135, 17.89395921507326),
    (2.264203136124264, -19.871717614493043, 18.024055138983158),
    (2.4793231781319185, -19.846023487693103, 18.301851978177663),
    (2.574877889740067, -19.833728167290683, 18.45054880369065),
    (2.7376731267101513, -19.811912220868116, 18.760759369444205),
    (2.805634535963866, -19.80230519106808, 18.92340995204681),
    (2.9115908291558226, -19.787003140413493, 19.256333319417163),
    (2.9501001292389386, -19.781240117006604, 19.42784910378931),
    (2.9910643637640075, -19.775081692808925, 19.7329504720344),
    (3.000000000000002, -19.773719933285175, 19.866626108433017),
    (3.000000000000002, -19.773719933285175, 20.0),
  ]
  RationalSpline(knots~, homogeneous=points.map(p => hp(p.0, p.1, p.2, 1.0)))
}

///|
test "pipes along closed curves on a drum" {
  // projected-ring-pipe-0.69.0.sc: a ring at z = 10 about the drum (its own path is fitted, and
  // 6e-7 shorter)
  let ring = spline_through(62, t => {
    v3(20.0 * @det.cos(TAU * t), 20.0 * @det.sin(TAU * t), 10.0)
  })
  let s = pipe_along(ring, 2.0)
  let m = sound(s)
  close_to(m.volume, 394.783938353, 1.0e-6)
  close_to(m.area, 789.567874858, 1.0e-6)
  assert_eq(shown(s), (1, 1, 1))
  assert_eq(counted(s), (1, 2, 1))
  // project-to-surface-inside-body-0.65.0.sc
  let path = curve_path(projected_circle(), (0.0, 18.853073230191722))
  assert_eq(path.length(), 40)
  let s = pipe_along(path, 2.0)
  let m = sound(s)
  close_to(m.volume, 59.3015390154, 1.0e-7)
  close_to(m.area, 118.603075086, 1.0e-7)
  assert_eq(shown(s), (1, 1, 1))
  // the bore is a hollow all round: a shell of its own
  let s = pipe_along(path, 2.0, wall=0.25)
  let m = sound(s)
  close_to(m.volume, 59.3015390154 * (1.0 - 0.5625), 1.0e-7)
  close_to(m.area, 118.603075086 * 1.75, 1.0e-7)
  assert_eq(counted(s), (2, 4, 2))
  assert_eq(s.brep.shells.length(), 2)
  assert_eq(s.brep.regions.length(), 3)
  let whole = pipe(stadium(), 4.0, wall=0.5)
  assert_eq(whole.brep.shells.length(), 2)
  assert_eq(pipe(bent(), 4.0, wall=0.5).brep.shells.length(), 1)
}

///|
/// A turn of a helix whose radius and pitch change, its axes far from closing up.
fn winding(n : Int32) -> Array[@geom.PathSpan] {
  spline_through(n, t => {
    let r = 20.0 + 5.0 * t
    v3(r * @det.cos(5.0 * t), r * @det.sin(5.0 * t), 30.0 * t * t)
  })
}

///|
/// A closed curve that leaves every plane, so that axes led round it come back turned.
fn wavy(n : Int32) -> Array[@geom.PathSpan] {
  spline_through(n, t => {
    let a = TAU * t
    v3(
      30.0 * @det.cos(a),
      20.0 * @det.sin(a),
      6.0 * @det.sin(2.0 * a) + 4.0 * @det.cos(3.0 * a),
    )
  })
}

///|
fn whole_length(path : Array[@geom.PathSpan]) -> Double {
  sum_of(path.map(s => s.length().unwrap_or(0.0)))
}

///|
test "pipes along curves in space" {
  let path = winding(24)
  let l = whole_length(path)
  let s = pipe_along(path, 3.0)
  let m = sound(s)
  close_to(m.volume, PI * 2.25 * l, 1.0e-8)
  close_to(m.area, PI * 3.0 * l + PI * 4.5, 1.0e-8)
  assert_eq(shown(s), (3, 3, 2))
  assert_eq(s.origins.iter().filter(o => o is StartCap).count(), 1)
  let s = pipe_along(path, 3.0, wall=0.5)
  let m = sound(s)
  close_to(m.volume, PI * 1.25 * l, 1.0e-8)
  close_to(m.area, PI * 5.0 * l + PI * 2.5, 1.0e-8)
  assert_eq(shown(s), (4, 6, 4))
  assert_eq(s.brep.shells.length(), 1)
  let path = wavy(48)
  let l = whole_length(path)
  let s = pipe_along(path, 3.0, wall=0.5)
  let m = sound(s)
  close_to(m.volume, PI * 1.25 * l, 1.0e-8)
  close_to(m.area, PI * 5.0 * l, 1.0e-8)
  assert_eq(shown(s), (2, 2, 2))
  // the same as a sweep of a circle drawn at its start
  guard! path[0].tangents() is Some((d, _)) && unit3(d) is Some(n)
  let plane = square_to(path[0].start(), n)
  let round : @values.Region2 = {
    outer: {
      segs: [Arc(center=v2(0.0, 0.0), radius=1.5, start=0.7, sweep=TAU)],
    },
    holes: [],
  }
  let s = sweep_along(plane, round, path)
  close_to(sound(s).volume, PI * 2.25 * l, 1.0e-8)
  let far = { ..plane, origin: plane.origin + plane.x, }
  assert_true(why_not(() => sweep_along(far, round, path)) is Unsupported(_))
  let square = region_of(sq(1.0))
  assert_true(why_not(() => sweep_along(plane, square, path)) is Unsupported(_))
}

///|
test "pipes along curves in space that can't be" {
  let path = wavy(48)
  // wider than its tightest bend, and nearer to itself than its width
  assert_true(why_not(() => pipe_along(path, 40.0)) is Unsupported(_))
  let coil = spline_through(60, t => {
    v3(20.0 * @det.cos(12.0 * t), 20.0 * @det.sin(12.0 * t), 5.0 * t)
  })
  assert_true(why_not(() => pipe_along(coil, 3.0)) is Unsupported(_))
  ignore(sound(pipe_along(coil, 2.0)))
  // a corner, a gap, and curves out of order
  let bent = [..path[0:6], ..path[7:9]]
  assert_true(why_not(() => pipe_along(bent, 1.0)) is Invalid(_))
  let drop : @geom.PathSpan = Line(
    a=path[5].end(),
    b=path[5].end() + v3(0.0, 0.0, 10.0),
  )
  assert_true(
    why_not(() => pipe_along([..path[0:6], drop], 1.0)) is Unsupported(_),
  )
  assert_true(why_not(() => pipe_along([], 1.0)) is Invalid(_))
}

///|
test "body edges and picked curves as paths" {
  let frame : @brep.Frame = {
    origin: v3(1.0, 2.0, 3.0),
    x_axis: v3(1.0, 0.0, 0.0),
    y_axis: v3(0.0, 1.0, 0.0),
  }
  // round a cylinder's rim, and along a box's edges
  let rim = curve_path(Circle(frame~, radius=10.0), (0.0, TAU))
  let s = pipe_along(rim, 2.0)
  close_to(sound(s).volume, 20.0 * PI * PI, 1.0e-9)
  assert_eq(shown(s), (1, 1, 1))
  let l = curve_path(
    Polyline(points=[v3(0.0, 0.0, 0.0), v3(30.0, 0.0, 0.0), v3(30.0, 40.0, 0.0)]),
    (0.0, 2.0),
  )
  assert_eq(l.length(), 2)
  let s = pipe_along(l, 2.0)
  close_to(sound(s).volume, 70.0 * PI, 1.0e-9)
  let e = curve_path(Ellipse(frame~, radii=(3.0, 2.0)), (0.25, 5.0))
  assert_eq(e.length(), 4)
  for i, s in e {
    let t = 0.25 + 4.75 * (i + 1).to_double() / 4.0
    let p = v3(1.0 + 3.0 * @det.cos(t), 2.0 + 2.0 * @det.sin(t), 3.0)
    assert_true(distance(s.end(), p) < 1.0e-12)
  }
  let half = curve_path(
    Line(start=v3(0.0, 0.0, 0.0), end=v3(8.0, 0.0, 0.0)),
    (0.0, 0.5),
  )
  assert_true(distance(half[0].end(), v3(4.0, 0.0, 0.0)) < 1.0e-15)
  let nan = @double.not_a_number
  assert_true(
    why_not(() => curve_path(Circle(frame~, radius=nan), (0.0, 1.0)))
    is Invalid(_),
  )
  // three picks out of order, one against the way
  let path = winding(24)
  let part = (a : Int32, b : Int32) => path[a:b].to_owned()
  let back = part(8, 16).rev().map(s => s.reversed())
  let chained = chain_along([back, part(16, 24), part(0, 8)], path[0].start())
  assert_eq(chained.length(), 24)
  assert_true(distance(chained[23].end(), path[23].end()) < 1.0e-12)
  assert_eq(shown(pipe_along(chained, 3.0)), (3, 3, 2))
  assert_true(
    why_not(() => chain_along([part(0, 8), part(9, 24)], path[0].start()))
    is Invalid(_),
  )
}

///|
/// The spline a 3D sketch draws through points: centripetal Catmull-Rom spans, whose curvature
/// jumps where they meet (crates/geom/src/catmull_rom.rs, `beziers`).
fn drawn_through(pts : Array[@values.Vec3]) -> Array[@geom.PathSpan] raise {
  let n = pts.length()
  let closed = distance(pts[0], pts[n - 1]) < 1.0e-9
  let point = (i : Int32) => {
    if i < 0 {
      if closed {
        pts[n - 2]
      } else {
        pts[0].scale(2.0) - pts[1]
      }
    } else if i >= n {
      if closed {
        pts[1]
      } else {
        pts[n - 1].scale(2.0) - pts[n - 2]
      }
    } else {
      pts[i]
    }
  }
  let out : Array[@geom.PathSpan] = []
  for k in 0..<(n - 1) {
    let (a, b, c, d) = (point(k - 1), point(k), point(k + 1), point(k + 2))
    let (e, h, g) = (
      distance(a, b).sqrt(),
      distance(b, c).sqrt(),
      distance(c, d).sqrt(),
    )
    let from = (b - a).scale(1.0 / e) -
      (c - a).scale(1.0 / (e + h)) +
      (c - b).scale(1.0 / h)
    let to = (c - b).scale(1.0 / h) -
      (d - b).scale(1.0 / (h + g)) +
      (d - c).scale(1.0 / g)
    guard @geom.SpaceBezier::cubic(
        b,
        b + from.scale(h / 3.0),
        c - to.scale(h / 3.0),
        c,
      )
      is Some(s) else {
      fail("no span")
    }
    out.push(Bezier(s))
  }
  out
}

///|
test "pipes along splines drawn in space" {
  let path = drawn_through([
    v3(0.0, 0.0, 0.0),
    v3(40.0, 5.0, 8.0),
    v3(80.0, 0.0, 14.0),
    v3(120.0, 10.0, 16.0),
  ])
  let length = whole_length(path)
  let m = sound(pipe_along(path, 4.0))
  close_to(m.volume, 4.0 * PI * length, 1.0e-8)
  close_to(m.area, 4.0 * PI * length + 8.0 * PI, 1.0e-8)
  let s = pipe_along(path, 4.0, wall=0.5)
  let m = sound(s)
  close_to(m.volume, 1.75 * PI * length, 1.0e-8)
  assert_eq(shown(s), (4, 6, 4))
  let ring = drawn_through([
    v3(30.0, 0.0, 0.0),
    v3(0.0, 25.0, 6.0),
    v3(-30.0, 0.0, 0.0),
    v3(0.0, -25.0, 5.0),
    v3(30.0, 0.0, 0.0),
  ])
  let length = whole_length(ring)
  let s = pipe_along(ring, 6.0)
  let m = sound(s)
  close_to(m.volume, 9.0 * PI * length, 1.0e-8)
  close_to(m.area, 6.0 * PI * length, 1.0e-8)
  assert_eq(shown(s), (1, 1, 1))
}

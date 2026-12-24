// New in this port: bodies of every kind the project makes, for the tests of the files.

///|
fn v3(x : Double, y : Double, z : Double) -> Vec3 {
  @values.vec3(x, y, z)
}

///|
fn v2(x : Double, y : Double) -> Vec2 {
  @values.vec2(x, y)
}

///|
fn flat(z : Double) -> @values.Plane {
  { origin: v3(0.0, 0.0, z), x: @values.vec3_x, y: @values.vec3_y, }
}

///|
let tilted : @values.Plane = {
  origin: { x: 12.0, y: -7.0, z: 3.0, },
  x: { x: 2.0 / 7.0, y: 3.0 / 7.0, z: 6.0 / 7.0, },
  y: { x: 3.0 / 7.0, y: -6.0 / 7.0, z: 2.0 / 7.0, },
}

///|
fn rectangle(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> @values.Loop2 {
  @values.Loop2::polygon([v2(x0, y0), v2(x1, y0), v2(x1, y1), v2(x0, y1)])
}

///|
fn region(
  outer : @values.Loop2,
  holes~ : Array[@values.Loop2] = [],
) -> @values.Region2 {
  { outer, holes, }
}

///|
/// A circle run clockwise: a hole.
fn bore(c : Vec2, r : Double) -> @values.Loop2 {
  { segs: [Arc(center=c, radius=r, start=0.0, sweep=-TAU)], }
}

///|
fn combine(
  a : @brep.Brep,
  b : @brep.Brep,
  op : @boolean.Op,
) -> @brep.Brep raise {
  guard! @boolean.boolean(a, b, op).body is Some(body)
  body
}

///|
fn cube(a : Vec3, size : Vec3) -> @brep.Brep raise {
  @primitives.make_box(a, size).brep
}

///|
fn rod(
  base : Vec3,
  axis : Vec3,
  radius : Double,
  height : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(base, axis, radius, height).brep
}

///|
/// A pocket with straight, round and free-form sides.
let mixed : @values.Loop2 = {
  segs: [
    Line(a={ x: 0.0, y: 0.0, }, b={ x: 20.0, y: 0.0, }),
    Arc(
      center={ x: 20.0, y: 6.0, },
      radius=6.0,
      start=-1.5707963267948966,
      sweep=3.141592653589793,
    ),
    Cubic(
      p0={ x: 20.0, y: 12.0, },
      p1={ x: 14.0, y: 18.0, },
      p2={ x: 8.0, y: 8.0, },
      p3={ x: 0.0, y: 12.0, },
    ),
    Line(a={ x: 0.0, y: 12.0, }, b={ x: 0.0, y: 0.0, }),
  ],
}

///|
let path : Array[@dress.PathPiece] = {
  let plane : @values.Plane = {
    origin: @values.vec3_zero,
    x: @values.vec3_x,
    y: @values.vec3_z,
  }
  [
    { plane, seg: Line(a=@values.vec2_zero, b={ x: 30.0, y: 0.0, }), },
    {
      plane,
      seg: Arc(
        center={ x: 30.0, y: 10.0, },
        radius=10.0,
        start=-1.5707963267948966,
        sweep=1.5707963267948966,
      ),
    },
    { plane, seg: Line(a={ x: 40.0, y: 10.0, }, b={ x: 40.0, y: 40.0, }), },
  ]
}

///|
/// Every body, by name.
fn every_body() -> Array[(String, @brep.Brep)] raise {
  let out : Array[(String, @brep.Brep)] = []
  let add = (name : String, b : @brep.Brep) => out.push((name, b))
  let o = @values.vec3_zero
  let block = cube(o, v3(30.0, 20.0, 10.0))
  add("box", block)
  add("cylinder", rod(o, @values.vec3_z, 2.0, 8.0))
  add(
    "cylinder far and tilted",
    rod(v3(900.0, -300.0, 55.0), tilted.x, 7.5, 31.0),
  )
  add("cone", @primitives.make_cone(o, tilted.x, 5.0, 2.0, 8.0).brep)
  add(
    "cone to a point",
    @primitives.make_cone(o, @values.vec3_z, 5.0, 0.0, 8.0).brep,
  )
  add(
    "cone from a point",
    @primitives.make_cone(o, @values.vec3_y, 0.0, 4.0, 8.0).brep,
  )
  let ball = @primitives.make_sphere(v3(1.0, 2.0, 3.0), 12.5).brep
  add("ball", ball)
  add("torus", @primitives.make_torus(v3(5.0, 0.0, 0.0), 12.0, 2.0).brep)
  add(
    "extrusion",
    @extrude.extrude_region(tilted, region(mixed), -3.0, 14.0).brep,
  )
  add(
    "plate with holes",
    @extrude.extrude_region(
      flat(0.0),
      region(rectangle(0.0, 0.0, 60.0, 40.0), holes=[
        bore(v2(15.0, 20.0), 5.0),
        bore(v2(40.0, 20.0), 9.0),
      ]),
      0.0,
      6.0,
    ).brep,
  )
  // A cup with a round inside: planes, cylinders and a quarter of a torus.
  let cup : @values.Loop2 = {
    segs: [
      Line(a=v2(0.0, 0.0), b=v2(10.0, 0.0)),
      Line(a=v2(10.0, 0.0), b=v2(12.0, 15.0)),
      Line(a=v2(12.0, 15.0), b=v2(9.0, 15.0)),
      Line(a=v2(9.0, 15.0), b=v2(9.0, 5.0)),
      Arc(center=v2(6.0, 5.0), radius=3.0, start=0.0, sweep=-FRAC_PI_2),
      Line(a=v2(6.0, 2.0), b=v2(0.0, 2.0)),
      Line(a=v2(0.0, 2.0), b=v2(0.0, 0.0)),
    ],
  }
  for turn in [TAU, 2.0] {
    add(
      "cup turned \{turn}",
      @primitives.revolve_region(
        { origin: v3(3.0, 0.0, 0.0), x: @values.vec3_x, y: @values.vec3_z, },
        region(cup),
        v2(0.0, 0.0),
        v2(0.0, 1.0),
        turn,
      ).brep,
    )
  }
  add(
    "block with a cross bore",
    combine(
      block,
      rod(v3(12.0, -5.0, 5.0), @values.vec3_y, 3.0, 40.0),
      Difference,
    ),
  )
  add(
    "crossed rods",
    combine(
      rod(v3(0.0, 0.0, -20.0), @values.vec3_z, 6.0, 40.0),
      rod(v3(-20.0, 0.0, 0.0), @values.vec3_x, 4.0, 40.0),
      Union,
    ),
  )
  add(
    "rod with a slanted bore",
    combine(
      rod(v3(0.0, 0.0, -20.0), @values.vec3_z, 6.0, 40.0),
      rod(v3(-10.0, 0.0, -10.0), v3(0.6, 0.0, 0.8), 2.0, 40.0),
      Difference,
    ),
  )
  add(
    "ball drilled",
    combine(
      ball,
      rod(v3(1.0, -20.0, 3.0), @values.vec3_y, 3.0, 40.0),
      Difference,
    ),
  )
  add(
    "block with a ball in it",
    combine(
      cube(v3(-20.0, -20.0, -20.0), v3(40.0, 40.0, 40.0)),
      @primitives.make_sphere(o, 10.0).brep,
      Difference,
    ),
  )
  add(
    "hollow block",
    combine(
      cube(v3(-20.0, -20.0, -20.0), v3(40.0, 40.0, 40.0)),
      cube(v3(-5.0, -5.0, -5.0), v3(10.0, 10.0, 10.0)),
      Difference,
    ),
  )
  let at = @dress.EdgePicks::at
  let edges = [
    v3(15.0, 0.0, 10.0),
    v3(30.0, 10.0, 10.0),
    v3(15.0, 20.0, 10.0),
    v3(0.0, 10.0, 10.0),
  ]
  let upright = [
    v3(0.0, 0.0, 5.0),
    v3(30.0, 0.0, 5.0),
    v3(30.0, 20.0, 5.0),
    v3(0.0, 20.0, 5.0),
  ]
  add("one round", @dress.fillet(block, at([edges[0]]), 2.5).body)
  add(
    "rounds with corners",
    @dress.fillet(block, at([..edges, ..upright]), 2.0).body,
  )
  add("chamfers", @dress.chamfer(block, at(edges), 2.0).body)
  let pin = rod(o, @values.vec3_z, 10.0, 12.0)
  add("rounded rim", @dress.fillet(pin, at([v3(10.0, 0.0, 12.0)]), 2.0).body)
  add("bevelled rim", @dress.chamfer(pin, at([v3(10.0, 0.0, 12.0)]), 2.0).body)
  add(
    "bosses foot rounded",
    @dress.fillet(
      combine(
        cube(v3(-20.0, -20.0, -5.0), v3(40.0, 40.0, 5.0)),
        rod(v3(0.0, 0.0, -1.0), @values.vec3_z, 8.0, 13.0),
        Union,
      ),
      at([v3(8.0, 0.0, 0.0)]),
      3.0,
    ).body,
  )
  let drill = (kind : @dress.HoleKind) => {
    @dress.hole(block, {
      position: v3(12.0, 9.0, 10.0),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 5.0,
      depth: Some(6.0),
      kind,
    }).body
  }
  add("drilled", drill(Drilled(tip_angle=118.0 / 180.0 * PI)))
  add("counterbored", drill(Counterbore(diameter=9.0, depth=3.0)))
  add("countersunk", drill(Countersink(diameter=9.0, angle=FRAC_PI_2)))
  add(
    "shell",
    @dress.shell(block, @dress.FacePicks::at([v3(15.0, 10.0, 10.0)]), 2.0).body,
  )
  let spring : @dress.CoilSpec = {
    base: o,
    axis: @values.vec3_z,
    reversed: false,
    diameter: 10.0,
    pitch: 2.8,
    turns: 5.0,
    section_size: 1.2,
    section: Circular,
    position: 0,
    start_angle: 0.0,
    clockwise: false,
    square_ends: false,
  }
  add("spring", @dress.coil(spring).body)
  add(
    "square spring",
    @dress.coil({
      ..spring,
      pitch: 4.0,
      turns: 3.0,
      section_size: 2.0,
      section: Square,
    }).body,
  )
  let circle = (z : Double, r : Double) => {
    @loft.Profile::new(flat(z), region(@values.Loop2::circle(v2(0.0, 0.0), r)))
  }
  add(
    "round loft",
    @loft.loft([circle(0.0, 10.0), circle(12.0, 5.0), circle(30.0, 8.0)]).brep,
  )
  let square = (z : Double, r : Double) => {
    @loft.Profile::new(flat(z), region(rectangle(-r, -r, r, r)))
  }
  add(
    "square loft",
    @loft.loft([square(0.0, 10.0), square(12.0, 5.0), square(30.0, 8.0)]).brep,
  )
  add(
    "loft to a point",
    @loft.loft_to_point([square(0.0, 10.0)], v3(1.0, 2.0, 15.0)).brep,
  )
  add("pipe", @loft.pipe(path, 4.0).brep)
  add("hollow pipe", @loft.pipe(path, 4.0, wall=0.5).brep)
  add(
    "swept bar",
    @loft.sweep(
      { origin: o, x: @values.vec3_y, y: @values.vec3_z, },
      region(rectangle(-2.0, -1.0, 2.0, 1.0)),
      path,
    ).brep,
  )
  out
}

///|
/// The evaluator kept here gives the very bits of `@nurbs.nurbs_derivs`.
test "the kept evaluator is the shared one" {
  let form = (knots : (Array[Double], Array[Double]), nu : Int32, nv : Int32) => {
    let rows = Array::makei(nu, i => {
      Array::makei(nv, j => {
        let x = i.to_double()
        let y = j.to_double()
        let w = 1.0 + 0.1 * @det.sin(3.0 * x + y)
        @geom.HPoint::{
          x: x * w,
          y: (y + 0.3 * @det.sin(x)) * w,
          z: x * y * 0.21 * w,
          w,
        }
      })
    })
    NurbsForm::of(knots.0, knots.1, rows).unwrap()
  }
  let line = [0.0, 0.0, 0.7, 0.7]
  let bend = [0.0, 0.0, 0.0, 0.4, 0.4, 1.0, 1.0, 1.0]
  let uneven = [0.0, 0.0, 0.0, 0.25, 0.4, 1.0, 1.0, 1.0]
  let cubic = [0.0, 0.0, 0.0, 0.0, 0.35, 1.0, 1.0, 1.0, 1.0]
  let forms = [
    form((bend, line), 5, 2),
    form((line, uneven), 2, 5),
    form((uneven, bend), 5, 5),
    form((cubic, bend), 5, 5),
    form(
      ([0.0, 0.0, 0.0, 0.4, 0.4, 1.0, 1.0, 1.0], [0.0, 0.0, 0.5, 1.0, 1.0]),
      5,
      3,
    ),
  ]
  for f in forms {
    let (u0, u1) = f.interval(0)
    let (v0, v1) = f.interval(1)
    for i in -1..<14 {
      for j in -1..<14 {
        let u = u0 + (u1 - u0) * i.to_double() / 12.0
        let v = v0 + (v1 - v0) * j.to_double() / 12.0
        let want = @nurbs.nurbs_derivs(
          f.degree,
          (f.knots.0, f.knots.1),
          f.count,
          f.ctrl,
          (u, v),
        )
        assert_eq(f.derivs(u, v), want)
      }
    }
  }
}

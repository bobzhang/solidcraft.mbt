// What links weigh, ported from crates/io/src/urdf.rs and crates/geom/src/inertia.rs.

///|
/// Mass in kg, centre in mm and inertia in kg·mm² of a body, in its component's coordinates.
priv struct Weight {
  mass : Double
  centre : Vec3
  inertia : Array[Array[Double]]
}

///|
/// What the design says a component's bodies weigh: kg, mm and kg·m² (xx, yy, zz, xy, xz, yz).
priv struct Override {
  mass : Double
  centre : Vec3?
  inertia : Array[Double]?
}

///|
/// Mass (kg) and inertia (kg·m²) of a link that has none: simulators drop massless links.
const TOKEN_MASS : Double = 1.0e-6

///|
const TOKEN_INERTIA : Double = 1.0e-12

///|
fn token() -> Inertial {
  let t = TOKEN_INERTIA
  {
    mass: TOKEN_MASS,
    centre: vec3_zero,
    inertia: [[t, 0.0, 0.0], [0.0, t, 0.0], [0.0, 0.0, t]],
  }
}

///|
/// `R · I · Rᵀ` for the turn of `m`.
fn turned(inertia : Array[Array[Double]], m : Mat) -> Array[Array[Double]] {
  let axes = [m.axis(0), m.axis(1), m.axis(2)]
  let r = (i : Int32, j : Int32) => {
    match i {
      0 => axes[j].x
      1 => axes[j].y
      _ => axes[j].z
    }
  }
  Array::makei(3, i => {
    Array::makei(3, j => {
      let mut sum = 0.0
      for a in 0..<3 {
        for b in 0..<3 {
          sum += r(i, a) * inertia[a][b] * r(j, b)
        }
      }
      sum
    })
  })
}

///|
/// Bodies together in the frame that `to` leads to.
fn together(weights : Array[Weight], to : Mat) -> Inertial? {
  let mass = weights.fold(init=0.0, (sum, w) => sum + w.mass)
  if !(mass > 0.0) || mass.is_inf() {
    return None
  }
  let centre = weights
    .fold(init=vec3_zero, (sum, w) => sum + to.point(w.centre).scale(w.mass))
    .scale(1.0 / mass)
  let total = Array::makei(3, _ => [0.0, 0.0, 0.0])
  for w in weights {
    let own = turned(w.inertia, to)
    let d = to.point(w.centre) - centre
    let along = [d.x, d.y, d.z]
    for i in 0..<3 {
      for j in 0..<3 {
        let far = if i == j { d.dot(d) } else { 0.0 }
        total[i][j] += own[i][j] + w.mass * (far - along[i] * along[j])
      }
    }
  }
  let inertia = total.map(row => row.map(x => x * 1.0e-6))
  if centre.is_finite() &&
    inertia.all(row => row.all(x => @values.is_finite(x))) {
    Some({ mass, centre, inertia, })
  } else {
    None
  }
}

///|
/// What a link weighs with its component's coordinates at `to`: its bodies, or what the design
/// says in their place.
fn weigh_link(weights : Array[Weight], said : Override?, to : Mat) -> Inertial? {
  let own = together(weights, to)
  guard said is Some(said) else { return own }
  let centre = match (said.centre, own) {
    (Some(c), _) => to.point(c)
    (None, Some(own)) => own.centre
    (None, None) => to.point(vec3_zero)
  }
  match (said.inertia, own) {
    (Some([xx, yy, zz, xy, xz, yz]), _) =>
      Some({
        mass: said.mass,
        centre,
        inertia: turned([[xx, xy, xz], [xy, yy, yz], [xz, yz, zz]], to),
      })
    (_, Some(own)) =>
      Some({
        mass: said.mass,
        centre,
        inertia: own.inertia.map(row => row.map(x => x * said.mass / own.mass)),
      })
    _ => None
  }
}

///|
/// The principal moments of a symmetric tensor, the smallest first (Jacobi's method).
fn principal(inertia : Array[Array[Double]]) -> (Double, Double, Double) {
  let a = Array::makei(3, i => {
    Array::makei(3, j => 0.5 * (inertia[i][j] + inertia[j][i]))
  })
  let scale = a.fold(init=0.0, (most, row) => {
    row.fold(init=most, (most, x) => Double::max(most, x.abs()))
  })
  for _ in 0..<64 {
    if a[0][1].abs() + a[0][2].abs() + a[1][2].abs() <= scale * 1.0e-15 {
      break
    }
    for pair in [(0, 1), (0, 2), (1, 2)] {
      let (p, q) = pair
      if a[p][q] == 0.0 {
        continue
      }
      let theta = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
      let sign = if theta < 0.0 { -1.0 } else { 1.0 }
      let t = sign / (theta.abs() + (theta * theta + 1.0).sqrt())
      let c = 1.0 / (t * t + 1.0).sqrt()
      let s = t * c
      for k in 0..<3 {
        let (x, y) = (a[k][p], a[k][q])
        a[k][p] = c * x - s * y
        a[k][q] = s * x + c * y
      }
      for k in 0..<3 {
        let (x, y) = (a[p][k], a[q][k])
        a[p][k] = c * x - s * y
        a[q][k] = s * x + c * y
      }
    }
  }
  let moments = [a[0][0], a[1][1], a[2][2]]
  moments.sort()
  (moments[0], moments[1], moments[2])
}

///|
/// Whether a body can have this inertia.
fn possible(inertia : Array[Array[Double]]) -> Bool {
  let (a, b, c) = principal(inertia)
  a > 0.0 && c <= (a + b) * (1.0 + 1.0e-6)
}

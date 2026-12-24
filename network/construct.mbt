// The Gordon surface through a placed network: `construct`, `skinned` and `collapse_sides` of
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs. The surface through the curves along
// u, plus that through those along v, less the one through their crossings; sides with
// conditions give derivatives across them to the operators.

///|
/// A surface as made: its spaces, its net, and the sides whose strength may fold it.
priv struct Made {
  su : @nurbs.Space
  sv : @nurbs.Space
  net : Array[Array[@values.Vec3]]
  checks : Array[FoldCheck]
}

///|
fn ends_on(ts : Array[Track]) -> (Double, Double) {
  let of = (t : Track?) => {
    match t {
      Some(t) => t.strength
      None => 1.0
    }
  }
  (of(ts.get(0)), if ts.length() >= 2 { of(ts.last()) } else { 1.0 })
}

///|
fn both_ends(ends : (EndCondition?, EndCondition?)) -> Array[EndCondition] {
  let out = []
  for c in [ends.0, ends.1] {
    if c is Some(c) {
      out.push(c)
    }
  }
  out
}

///|
/// How the `k`-th curve across leans off the faces at its ends.
fn leans(
  ends : (EndCondition?, EndCondition?),
  ids : Array[CurveId],
  k : Int32,
) -> (Lean?, Lean?) {
  let one = (c : EndCondition?) => {
    if c is Some(c) &&
      c.lean.get(k) is Some((slope, degrees)) &&
      ids.get(c.curve) is Some(boundary) {
      Some(Lean::{ boundary, slope, degrees, strength: c.strength, })
    } else {
      None
    }
  }
  (one(ends.0), one(ends.1))
}

///|
fn construct(
  us : Array[Track],
  vs : Array[Track],
  network : Network,
  tol : Tolerances,
) -> Made raise {
  let { x, ubar, vbar, size, end_order, end_order_v, both, meet, closed, } = network
  let nu = us.length()
  let nv = vs.length()
  let ends_u = ends_on(vs)
  let ends_across = ends_on(us)
  let up = us.mapi((i, t) => {
    let cross = Array::makei(nv, j => (ubar[j], x[i][j].s, x[i][j].at))
    let count = if closed && cross.get(0) is Some((_, _, at)) {
      cross.push((1.0, 1.0, at))
      nv + 1
    } else {
      nv
    }
    placement(t, place_nodes(cross, count), cross, ends_u, closed)
  })
  let vp = vs.mapi((j, t) => {
    let cross = Array::makei(nu, i => (vbar[i], x[i][j].r, x[i][j].at))
    placement(t, place_nodes(cross, nu), cross, ends_across, false)
  })
  let across_v = Across::new(vbar, end_order)
  let across_u = if nv == 0 {
    None
  } else if closed {
    Some(Across::periodic(ubar))
  } else {
    Some(Across::new(ubar, end_order_v))
  }
  let plain_u = if nv == 0 {
    None
  } else if closed {
    across_u
  } else {
    Some(Across::new(ubar, (0, 0)))
  }
  let plain_v = if end_order_v == (0, 0) {
    None
  } else {
    Some(Across::new(vbar, (0, 0)))
  }
  // two faces that meet at a corner must share their tangent plane there
  for eu in 0..<2 {
    for ev in 0..<2 {
      if of_end(end_order, eu) == 0 || of_end(end_order_v, ev) == 0 {
        continue
      }
      let i = if eu == 0 { 0 } else { nu - 1 }
      let j = if ev == 0 { 0 } else { nv - 1 }
      let fu = end_frame(us, up, i, at(ubar, j, "a parameter index"))
      let fv = end_frame(vs, vp, j, at(vbar, i, "a parameter index"))
      let sin = clamp(fu.n.cross(fv.n).len(), 0.0, 1.0)
      if sin > @det.sin(TANGENT_TOL) {
        refuse(
          CreasedCorner(
            u=us[i].id,
            v=vs[j].id,
            degrees=degrees_of(@det.asin(sin)),
          ),
        )
      }
    }
  }
  let ends = end_conditions(
    us, up, vbar, vs, vp, ubar, end_order, size, plain_u,
  )
  let ends_v = if end_order_v == (0, 0) {
    (None, None)
  } else {
    end_conditions(vs, vp, ubar, us, up, vbar, end_order_v, size, plain_v)
  }
  let conds_u = both_ends(ends)
  let conds_v = both_ends(ends_v)
  // the slopes the conditions along v give each curve along u at its ends
  let cross_ders_v = Array::makei(nu, _ => [nought, nought])
  for cond in conds_v {
    for i in 0..<nu {
      let (d1, _, _) = cond.derivatives(vs, vp, plain_v, vbar[i])
      cross_ders_v[i][cond.end] = d1
    }
  }
  let mut tol_der = @double.infinity
  let tol_u = [0.0, 0.0]
  let tol_v = [0.0, 0.0]
  let u_ids = us.map(t => t.id)
  let v_ids = vs.map(t => t.id)
  // Along u: every curve, and the fields across the conditioned sides.
  let base_u = [0.0, 1.0, ..ubar]
  for a in [across_u, plain_u] {
    if a is Some(a) {
      base_u.append(a.knots())
    }
  }
  let u_joints = joint_breaks(us, up, tol.cross)
  for j in u_joints {
    base_u.append(j)
  }
  let targets : Array[Target] = us.mapi((i, t) => {
    let place = up[i]
    let cd = cross_ders_v[i]
    let take = (e : Int32) => {
      if of_end(end_order_v, e) >= 1 {
        [cd[e]]
      } else {
        []
      }
    }
    {
      what: Curve(t.id),
      value: s => place.point(t, s),
      ders: (take(0), take(1)),
      tol: tol.fit,
      joint: t.joint,
      joints: u_joints[i],
      lean: leans(ends_v, v_ids, i),
    }
  })
  // where each condition's fields come among the targets
  let der_index : Array[Array[Int32?]] = [[None, None], [None, None]]
  for cond in conds_u {
    let scale = cond.scale(us, up, plain_u)
    for order in 1..<=cond.order {
      let tolerance = (if order == 1 { scale.0 } else { scale.1 }) * 1.0e-4
      if order == 1 {
        tol_der = fmin(tol_der, tolerance)
        tol_u[cond.end] = tolerance
      }
      der_index[cond.end][order - 1] = Some(targets.length())
      targets.push({
        what: CrossTangent(us[cond.curve].id),
        value: s => {
          let (d1, d2, _) = cond.derivatives(us, up, plain_u, s)
          if order == 1 {
            d1
          } else {
            d2
          }
        },
        ders: ([], []),
        tol: tolerance,
        joint: None,
        joints: u_joints[cond.curve],
        lean: (None, None),
      })
    }
  }
  let (u_space, u_ctrl) = fit_direction(
    sorted_breaks(base_u),
    end_order_v,
    targets,
    closed,
  )
  let cross_ders = Array::makei(nv, _ => [[nought, nought], [nought, nought]])
  for cond in conds_u {
    for j in 0..<nv {
      let (d1, d2, _) = cond.derivatives(us, up, plain_u, ubar[j])
      cross_ders[j][cond.end] = [d1, d2]
    }
  }
  let checks : Array[FoldCheck] = []
  for cond in conds_u {
    if cond.strength > 1.0 {
      checks.push({
        curve: us[cond.curve].id,
        strength: cond.strength,
        along_u: true,
        end: cond.end,
        tol: tol_u[cond.end],
      })
    }
  }
  let v_op_space = across_v.space()
  guard across_u is Some(across_u) else {
    let net = skinned(
      across_v,
      u_ctrl,
      der_index,
      [None, None],
      u_space.count(),
    )
    collapse_sides(net, meet)
    return { su: u_space, sv: v_op_space, net, checks, }
  }
  // Along v: the same.
  let base_v = [0.0, 1.0, ..vbar, ..across_v.knots()]
  if plain_v is Some(av) {
    base_v.append(av.knots())
  }
  let v_joints = joint_breaks(vs, vp, tol.cross)
  for j in v_joints {
    base_v.append(j)
  }
  let targets : Array[Target] = vs.mapi((j, t) => {
    let place = vp[j]
    let cd = cross_ders[j]
    let take = (e : Int32) => cd[e].iter().take(of_end(end_order, e)).to_array()
    {
      what: Curve(t.id),
      value: s => place.point(t, s),
      ders: (take(0), take(1)),
      tol: tol.fit,
      joint: t.joint,
      joints: v_joints[j],
      lean: leans(ends, u_ids, j),
    }
  })
  let der_index_v : Array[Int32?] = [None, None]
  for cond in conds_v {
    let tolerance = cond.scale(vs, vp, plain_v).0 * 1.0e-4
    tol_der = fmin(tol_der, tolerance)
    tol_v[cond.end] = tolerance
    der_index_v[cond.end] = Some(targets.length())
    targets.push({
      what: CrossTangent(vs[cond.curve].id),
      value: s => cond.derivatives(vs, vp, plain_v, s).0,
      ders: ([], []),
      tol: tolerance,
      joint: None,
      joints: v_joints[cond.curve],
      lean: (None, None),
    })
  }
  let (v_space, v_ctrl) = fit_direction(
    sorted_breaks(base_v),
    end_order,
    targets,
    false,
  )
  for cond in conds_v {
    if cond.strength > 1.0 {
      checks.push({
        curve: vs[cond.curve].id,
        strength: cond.strength,
        along_u: false,
        end: cond.end,
        tol: tol_v[cond.end],
      })
    }
  }
  let field_u = (end : Int32) => {
    guard der_index[end][0] is Some(k) else { raise internal("a u-field") }
    at(u_ctrl, k, "a u-field")
  }
  let field_v = (end : Int32) => {
    guard der_index_v[end] is Some(k) else { raise internal("a v-field") }
    at(v_ctrl, k, "a v-field")
  }
  // the mixed derivative at each corner of two conditioned sides, midway between the fields'
  let twist = [[nought, nought], [nought, nought]]
  if both {
    for cu in conds_u {
      for cv in conds_v {
        let du = eval_points(u_space, field_u(cu.end), cv.end.to_double(), 1)
        let dv = eval_points(v_space, field_v(cv.end), cu.end.to_double(), 1)
        twist[cu.end][cv.end] = (du + dv).scale(0.5)
      }
    }
  }
  let coarse_u : Array[Array[@values.Vec3]?] = [None, None]
  if both {
    for cond in conds_u {
      let c = across_u.fit(d => {
        match d {
          OfCurve(j) => cross_ders[j][cond.end][0]
          Der(end~, order=1) => twist[cond.end][end]
          _ => nought
        }
      })
      coarse_u[cond.end] = Some(embed_points(across_u.space(), c, u_space))
    }
  }
  let nu_ctrl = u_space.count()
  let pu = skinned(across_v, u_ctrl, der_index, coarse_u, nu_ctrl)
  let cols_v : Array[Array[@values.Vec3]?] = [None, None]
  let coarse_v : Array[Array[@values.Vec3]?] = [None, None]
  for cond in conds_v {
    let col = across_v.fit(d => {
      match d {
        OfCurve(i) => cross_ders_v[i][cond.end]
        Der(end~, order=1) => twist[end][cond.end]
        _ => nought
      }
    })
    if both {
      coarse_v[cond.end] = Some(embed_points(v_op_space, col, v_space))
    }
    cols_v[cond.end] = Some(col)
  }
  let nv_ctrl = v_space.count()
  let of = (c : Array[@values.Vec3], b : Int32) => c.get(b).unwrap_or(nought)
  let pv_rows = Array::makei(nv_ctrl, b => {
    across_u.fit(d => {
      match d {
        OfCurve(j) => at(at(v_ctrl, j, "a v-curve"), b, "a v-curve")
        Der(end~, order=1) =>
          match (coarse_v[end], der_index_v[end]) {
            (Some(c), _) => of(c, b)
            (None, Some(k)) => of(at(v_ctrl, k, "a v-field"), b)
            _ => nought
          }
        _ => nought
      }
    })
  })
  let cols = Array::makei(nv, j => {
    across_v.fit(d => {
      match d {
        OfCurve(i) => x[i][j].at
        Der(end~, order~) => cross_ders[j][end].get(order - 1).unwrap_or(nought)
        Zero => nought
      }
    })
  })
  let puv_rows = Array::makei(v_op_space.count(), b => {
    across_u.fit(d => {
      match d {
        OfCurve(j) => at(cols[j], b, "a crossing")
        Der(end~, order=1) =>
          if cols_v[end] is Some(c) {
            of(c, b)
          } else {
            nought
          }
        _ => nought
      }
    })
  })
  let u_op_space = across_u.space()
  let pu_full = pu.map(col => embed_points(v_op_space, col, v_space))
  let pv_cols = transpose(
    pv_rows.map(row => embed_points(u_op_space, row, u_space)),
  )
  let puv_cols = transpose(
    puv_rows.map(row => embed_points(u_op_space, row, u_space)),
  ).map(col => embed_points(v_op_space, col, v_space))
  let net = Array::makei(nu_ctrl, a => {
    let get = (m : Array[Array[@values.Vec3]], b : Int32) => {
      match m.get(a) {
        Some(c) => of(c, b)
        None => nought
      }
    }
    Array::makei(nv_ctrl, b => {
      get(pu_full, b) + get(pv_cols, b) - get(puv_cols, b)
    })
  })
  collapse_sides(net, meet)
  if !both {
    return { su: u_space, sv: v_space, net, checks, }
  }
  // What the coarse operators leave of the fields, weighted into the corners.
  let flag = (order : (Int32, Int32)) => (order.0 >= 1, order.1 >= 1)
  let terms : Array[Weighted] = []
  let rho_u : Array[Array[@values.Vec3]?] = [None, None]
  let rho_v : Array[Array[@values.Vec3]?] = [None, None]
  let less = (field : Array[@values.Vec3], coarse : Array[@values.Vec3]?) => {
    guard coarse is Some(coarse) else { raise internal("a coarse field") }
    field.mapi((i, f) => f - of(coarse, i))
  }
  let unit_at = (end : Int32, d : Datum) => {
    if d is Der(end=e, order=1) && e == end {
      1.0
    } else {
      0.0
    }
  }
  for cond in conds_u {
    let rho = less(field_u(cond.end), coarse_u[cond.end])
    terms.push({
      along_u: true,
      beta_space: v_op_space,
      beta: across_v.fit_numbers(d => unit_at(cond.end, d)),
      rho_space: u_space,
      rho,
      family: flag(end_order),
      crossing: flag(end_order_v),
    })
    rho_u[cond.end] = Some(rho)
  }
  for cond in conds_v {
    let rho = less(field_v(cond.end), coarse_v[cond.end])
    terms.push({
      along_u: false,
      beta_space: u_op_space,
      beta: across_u.fit_numbers(d => unit_at(cond.end, d)),
      rho_space: v_space,
      rho,
      family: flag(end_order_v),
      crossing: flag(end_order),
    })
    rho_v[cond.end] = Some(rho)
  }
  let corners : Array[Corner] = []
  for cu in conds_u {
    for cv in conds_v {
      let place = (cv.end.to_double(), cu.end.to_double())
      let slope = (rho : Array[@values.Vec3]?, space : @nurbs.Space, t : Double) => {
        match rho {
          Some(r) => eval_points(space, r, t, 1).len()
          None => 0.0
        }
      }
      let steep = fmax(
        slope(rho_u[cu.end], u_space, place.0),
        slope(rho_v[cv.end], v_space, place.1),
      )
      corners.push({
        u: us[cu.curve].id,
        v: vs[cv.curve].id,
        at: place,
        cell: if gt(steep, 0.0) {
          tol_der / (CORNER_PEAK * steep)
        } else {
          @double.infinity
        },
      })
    }
  }
  let (fu, fv, weighted) = fit_weighted(
    terms,
    corners,
    u_space,
    v_space,
    tol.fit,
    tol_der,
  )
  let net = embed_net(net, u_space, v_space, fu, fv).mapi((a, col) => {
    col.mapi((b, p) => {
      match weighted.get(a) {
        Some(add) => p + of(add, b)
        None => p
      }
    })
  })
  collapse_sides(net, meet)
  { su: fu, sv: fv, net, checks, }
}

///|
fn collapse_sides(
  net : Array[Array[@values.Vec3]],
  meet : (@values.Vec3?, @values.Vec3?),
) -> Unit {
  let n = net.length()
  if n == 0 {
    return
  }
  for end in [(meet.0, 0), (meet.1, n - 1)] {
    if end.0 is Some(point) {
      net[end.1] = net[end.1].map(_ => point)
    }
  }
}

///|
/// The surface through the curves along u: for each control of theirs, the spline across.
fn skinned(
  across_v : Across,
  u_ctrl : Array[Array[@values.Vec3]],
  der_index : Array[Array[Int32?]],
  coarse_u : Array[Array[@values.Vec3]?],
  count : Int32,
) -> Array[Array[@values.Vec3]] raise {
  Array::makei(count, a => {
    across_v.fit(d => {
      let k = match d {
        OfCurve(i) => Some(i)
        Der(end~, order~) => {
          if order == 1 && coarse_u[end] is Some(c) {
            return c.get(a).unwrap_or(nought)
          }
          der_index[end].get(order - 1).unwrap_or(None)
        }
        Zero => None
      }
      match k {
        Some(k) =>
          match u_ctrl.get(k) {
            Some(c) => c.get(a).unwrap_or(nought)
            None => nought
          }
        None => nought
      }
    })
  })
}

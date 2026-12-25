// New in this port, not ported: blends round a post's foot that a smaller post beside it interrupts,
// so large that their two ends meet beyond that, or nearly. Volumes, areas and counts are those of
// SolidCraft's app (pack 459000).

///|
/// A plate with a post, as (radius, height), and a second one off its middle.
fn posts(
  post : (Double, Double),
  small : (Double, Double),
  at_ : (Double, Double),
) -> @brep.Brep raise {
  let plate = a_box((-40.0, -40.0, 0.0), (80.0, 80.0, 20.0))
  let body = combined(plate, pin(post.0, post.1, 0.0, 0.0, 20.0), Union).0
  combined(body, pin(small.0, small.1, at_.0, at_.1, 20.0), Union).0
}

///|
test "rounds round a post whose ends just meet" {
  for
    c in [
      (
        "f459036",
        posts((6.52, 11.9), (2.44, 7.2), (-5.39, 0.0)),
        (6.52, -7.984697130440742e-16, 20.0),
        1.31,
        129636.79306478806,
        19677.58145491137,
        (12, 25, 16),
      ),
      (
        "f459060",
        posts((12.89, 6.6), (1.79, 8.9), (12.55, 0.0)),
        (-12.89, -0.0, 20.0),
        1.45,
        131530.36215740987,
        19722.92724251748,
        (12, 26, 17),
      ),
      (
        "f459024",
        posts((7.08, 10.8), (4.94, 7.3), (-4.415884947368, 0.0)),
        (7.08, -8.670499337963261e-16, 20.0),
        2.27,
        129875.4534952985,
        19670.5083515277,
        (12, 26, 17),
      ),
    ] {
    let (name, body, edge, radius, volume, area, counts) = c
    let made = fillet(body, at_points([edge]), radius, tangent_chain=true)
    measures(name, made.body, volume, area, 1.0e-8)
    assert_true(counted(made.body) == counts)
  }
}

///|
test "chamfers round a post whose ends just meet" {
  for
    c in [
      (
        "f459044",
        posts((11.64, 11.1), (2.89, 11.5), (-11.57, 0.0)),
        (11.64, -1.4254888742075192e-15, 20.0),
        2.82,
        133176.86682326815,
        19952.563389585233,
        (11, 23, 15),
      ),
      (
        "f459050",
        posts((10.51, 7.9), (6.09, 7.7), (0.0, -6.23)),
        (-6.435518929519341e-16, 10.51, 20.0),
        1.81,
        130952.85499123068,
        19677.589525473864,
        (11, 23, 15),
      ),
    ] {
    let (name, body, edge, distance, volume, area, counts) = c
    let made = chamfer(body, at_points([edge]), distance, tangent_chain=true)
    measures(name, made.body, volume, area, 1.0e-8)
    assert_true(counted(made.body) == counts)
  }
}

///|
/// A radius made to fit: that at which the ends meet beside a small boss, one step less beside a
/// large one; between the two the app does now the one and now the other.
test "a radius reduced to where a round's ends meet" {
  for
    c in [
      (
        "f459026",
        posts((7.55, 10.2), (1.94, 10.3), (6.45, 0.0)),
        (-7.55, -0.0, 20.0),
        1.484248229,
        129855.96763405272,
        19676.849277076013,
        (12, 26, 17),
      ),
      (
        "f459011",
        posts((10.64, 9.2), (6.88, 11.3), (-2.962169468656, 5.594144442089)),
        (4.979065268010256, -9.403111668851645, 20.0),
        4.392419947,
        131908.28136560204,
        19876.326419296405,
        (12, 27, 18),
      ),
      (
        "f459045",
        posts((12.39, 10.1), (7.9, 9.5), (6.15, 0.0)),
        (-12.39, -0.0, 20.0),
        3.274492852,
        133063.9991429612,
        19955.707719582137,
        (11, 24, 16),
      ),
    ] {
    let (name, body, edge, radius, volume, area, counts) = c
    let made = fillet_to_fit(
      body,
      at_points([edge]),
      radius,
      tangent_chain=true,
    )
    measures(name, made.body, volume, area, 1.0e-8)
    assert_true(counted(made.body) == counts)
    let size = match name {
      "f459026" => "0.84"
      "f459011" => "2.569"
      _ => "1.659"
    }
    assert_eq(
      made.warning,
      "the radius is reduced to \{size} mm, the largest that fits these edges",
    )
  }
  let body = posts((7.29, 8.0), (3.23, 9.0), (0.0, 5.32))
  let made : Result[Dressed, DressError] = Ok(
    fillet_to_fit(
      body,
      at_points([(0.0, -7.29, 20.0)]),
      1.5,
      tangent_chain=true,
    ),
  ) catch {
    e => Err(e)
  }
  assert_true(made is Err(NotCovered(_)))
}

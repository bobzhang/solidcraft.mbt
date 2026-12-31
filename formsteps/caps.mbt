// New faces over the openings of a refined Form. Ported from `crates/doc/src/forms/quad_cap.rs`.

///|
/// The patches over the openings, in the Form's own coordinates, and the faces that they are.
fn cap_patches(
  definition : @forms.Definition,
  fit : @forms.Fit,
  caps : Array[(@forms.QuadCap, Bool)],
  trimmed~ : Bool,
) -> Array[(@nurbs.NurbsSurface, Int32)] raise @forms.FormError {
  let remaining : Ref[Int64] = Ref(2000000)
  caps.map(entry => {
    let (cap, _) = entry
    if fit.patch_roots.contains(cap.face) {
      no("quad cap face slot collides with the retained skin")
    }
    let rim = definition.rim_pieces(fit, cap, trimmed~)
    let sides = rim.mapi((i, pieces) => {
      let (a, b) = cap.sides[i].edge
      let side = pieces.map(piece => {
        let (knots, points) = fit.patches[piece.patch].parameter_line_bounded(
          piece.uv.0,
          piece.uv.1,
          remaining,
        ) catch {
          e => no(e.to_string())
        }
        (
          {
            range: piece.range,
            degree: knots.length() - points.length() - 1,
            knots,
            points,
          } : @capface.Piece)
      })
      if a > b {
        side.rev().map(piece => piece.reversed())
      } else {
        side
      }
    })
    let patch = @capface.quad_cap(sides, plane=patch => {
      match plane_of(patch) {
        Some((origin, u, v)) =>
          Some(p => ((p - origin).dot(u), (p - origin).dot(v)))
        None => None
      }
    }) catch {
      CapError(why) => no(why)
    }
    (patch, cap.face)
  })
}

///|
/// Refuses a body where a new face isn't sewn to the four faces beside its opening, and only there.
fn check_caps(
  body : @brep.Brep,
  roots : Array[Int32],
  caps : Array[(@forms.QuadCap, Bool)],
  closed : Bool,
) -> Unit raise @forms.FormError {
  for entry in caps {
    let (cap, closes) = entry
    if closes != closed {
      no("quad cap opening count disagrees with the logical surface")
    }
    let missing = cap.sides.map(side => side.owner)
    let expected = missing.copy()
    for edge in body.edges {
      let owners = edge.uses.map(use_ => roots[use_.face])
      guard owners.contains(cap.face) else { continue }
      if owners.length() != 2 {
        no("quad cap sewing did not retain one rim")
      }
      for owner in owners {
        if owner != cap.face && !expected.contains(owner) {
          no("quad cap sewn edge has the wrong retained owner")
        }
        missing.retain(m => m != owner)
      }
    }
    if !missing.is_empty() {
      no("quad cap sewing lost a rim side")
    }
  }
}

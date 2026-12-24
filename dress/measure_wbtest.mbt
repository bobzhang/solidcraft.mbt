// New in this port: this package's measure and join check against bodies SolidCraft made and
// measured.

///|
/// Name, record, and the volume and area SolidCraft measured.
fn references() -> Array[(String, String, Double, Double)] {
  [
    ("f_one", f_one_out, 5980.6858347057705, 2183.261056745001),
    ("f_v4", f_v4_out, 5922.743338823082, 2133.0442269800037),
    ("f_two", f_two_out, 5884.115008234621, 2115.01767270539),
    ("f_top1", f_top1_out, 5959.762155637021, 2165.1272015520854),
    ("f_corner2", f_corner2_out, 5906.0176727053895, 2130.4822820780805),
    ("f_corner3", f_corner3_out, 5888.634923940584, 2115.6747553525042),
    ("f_top4", f_top4_out, 5817.212343763855, 2066.1415625092363),
    ("f_all", f_all_out, 5804.696111127534, 1989.4512719466766),
    ("f_v4top", f_v4top_out, 5785.118479755821, 2022.1332421787242),
    ("f_Linner", f_Linner_out, 4535.176998353076, 2060.411500823462),
    ("f_cylrim", f_cylrim_out, 5043.2477914201145, 1589.5902675737357),
    ("f_hole", f_hole_out, 5484.193226216314, 2335.616709583411),
    ("f_bossfoot", f_bossfoot_out, 6415.2758088688115, 2385.882192040848),
    ("c_one", c_one_out, 5955.0, 2173.4264068711927),
    ("c_v4", c_v4_out, 5820.0, 2093.705627484771),
    ("c_top4", c_top4_out, 5810.666666666666, 2076.2152954766493),
    ("c_two", c_two_out, 5880.0, 2146.1640786499875),
    ("c_cyl", c_cyl_out, 4984.660343695805, 1568.4553187508336),
    ("c_hole", c_hole_out, 5483.731607260077, 2337.3753187047087),
    ("s_box", s_box_out, 2672.0, 2872.0),
    ("s_two", s_two_out, 2416.0, 2648.0),
    ("s_closed", s_closed_out, 3504.0, 3536.0),
    ("s_cyl", s_cyl_out, 2318.495378349267, 2431.5927138785),
    ("s_out", s_out_out, 3792.000000000002, 4024.0),
    ("s_L", s_L_out, 2792.0, 3012.0),
    ("s_round", s_round_out, 2562.123859659494, 2748.38934211693),
    ("k_coil", k_coil_out, 177.65287921960447, 595.6167543748661),
    ("k_sq", k_sq_out, 376.99111843077515, 765.0665458950891),
    ("w_arc", w_arc_out, 394.78417604357423, 419.9169172722926),
    ("w_line", w_line_out, 251.32741228718348, 276.4601535159018),
    ("w_spl", w_spl_out, 270.9951717146821, 382.59997716616465),
    ("h_simple", h_simple_out, 5882.190275490383, 2294.2477796076937),
    ("h_thru", h_thru_out, 5803.650459150638, 2317.8097245096174),
    ("h_cb", h_cb_out, 5710.973475869739, 2363.362817986669),
  ]
}

///|
test "the measure reads SolidCraft's bodies as SolidCraft does" {
  for c in references() {
    let (name, text, volume, area) = c
    let (v, a) = measure(record(text))
    guard close(v, volume, 1.0e-9) && close(a, area, 1.0e-9) else {
      fail("\{name} volume \{v} want \{volume}; area \{a} want \{area}")
    }
    Draft::reading(record(text)).check_joined()
  }
}

///|
/// The quick measure of whole walls against the one that runs round the loops.
test "the tensor measure agrees with the loop measure" {
  for text in [w_spl_out, w_arc_out, k_coil_out, c_cyl_out] {
    let draft = Draft::reading(record(text))
    let about = draft.vertices[0].point
    for f in draft.faces {
      guard f.surface is (Spline(..) | RationalSpline(..)) || f.nurbs is Some(_) else {
        continue
      }
      let (v, a) = face_measure(f, draft, about, false)
      let (w, _) = face_measure(f, draft, about, true)
      // the same loop with a side cut in two isn't a plain rectangle to the quick way
      let loops = f.loops.map(l => {
        l.map(q => {
          match q.pcurve {
            Spline(knots=[a, _, _, b], points=[p, r]) => {
              let m = (a + b) / 2.0
              let half = v2((p.x + r.x) / 2.0, (p.y + r.y) / 2.0)
              {
                ..q,
                pcurve: Spline(knots=[a, a, m, b, b], points=[p, half, r]),
              }
            }
            _ => q
          }
        })
      })
      let slow = { ..f, loops, }
      assert_true(whole_rectangle(slow.loops[0], draft) is None)
      let (x, b) = face_measure(slow, draft, about, false)
      assert_true(close(v, x, 1.0e-9) && close(a, b, 1.0e-9))
      assert_true(close(w, x, 1.0e-5))
    }
  }
}

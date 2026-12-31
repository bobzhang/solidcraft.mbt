// How each form of a standard part is made, step by step as SolidCraft makes it. Ported from
// `build_shape` of crates/engine/src/cmd/parts.rs.

///|
/// The rise of a button head's rim, as a share of the head's height.
const BUTTON_FLANK = 0.15

///|
/// The width of a cross recess's arms, as a share of the cross.
const CROSS_ARM : Double = 1.0 / 3.0

///|
/// The gap between the ends of a spring washer, in degrees.
const SPRING_GAP = 7.0

///|
/// How deep the shields of a bearing lie in.
const BEARING_RECESS = 0.2

///|
const SQRT1_2 = 0.70710678118654752440

///|
fn least(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
fn most(a : Double, b : Double) -> Double {
  if b > a {
    b
  } else {
    a
  }
}

///|
/// Halfway along the crown of a button head: on the circle about the axis that runs from the rim
/// (a, c) to the edge of the flat top (b, k).
fn crown(a : Double, c : Double, b : Double, k : Double) -> At {
  let zc = (b * b + k * k - a * a - c * c) / (2.0 * (k - c))
  let r = (b * b + (k - zc) * (k - zc)).sqrt()
  let (x, z) = ((a + b) / r, (c - zc + k - zc) / r)
  let n = @det.hypot(x, z)
  if @values.is_finite(n) && n > 0.0 {
    at(r * x / n, zc + r * z / n)
  } else {
    at((a + b) / 2.0, (c + k) / 2.0)
  }
}

///|
/// Halfway along the crown of a pan head: on the circle of radius `rf` about the axis under the
/// top (0, k), between the rim (a, c) and the top.
fn pan_crown(a : Double, c : Double, k : Double, rf : Double) -> At {
  let zc = k - rf
  let (x, z) = (a, c - zc + rf)
  let n = @det.hypot(x, z)
  if @values.is_finite(n) && n > 0.0 {
    at(rf * x / n, zc + rf * z / n)
  } else {
    at(a / 2.0, (c + k) / 2.0)
  }
}

///|
/// The chamfer of a rod's ends, which together can't take more than its length.
fn rod_chamfer(chamfer : Double, d : Double, len : Double) -> Double {
  least(most(least(chamfer, d / 4.0), 0.0), most(len / 4.0, 0.0))
}

///|
/// Cut a cross into the top of a head, from `top` down by `depth`.
fn Maker::cross(
  self : Maker,
  across : Double,
  top : Double,
  bottom : Double,
) -> Unit raise {
  let (e, w) = (across / 2.0, CROSS_ARM * across / 2.0)
  if !(e > w && w > 0.0 && top > bottom) {
    return
  }
  let sketch = @sketch.Sketch::new()
  let corners = [
    (e, -w),
    (e, w),
    (w, w),
    (w, e),
    (-w, e),
    (-w, w),
    (-e, w),
    (-e, -w),
    (-w, -w),
    (-w, -e),
    (w, -e),
    (w, -w),
  ]
  let _ = draw_lines(
    sketch,
    corners.map(p => @values.vec2(p.0, p.1)),
    closed=true,
  )
  self.extrude(self.sketched(sketch, z=top), bottom - top, "cut")
}

///|
/// A thread on the wall of radius d / 2 at height `z`. A cut one starts at the height `start` and
/// runs for `length`, or over the whole wall.
priv struct Threading {
  d : Double
  pitch : Double
  z : Double
  start : Double
  length : Double?
  external : Bool
}

///|
/// Make a part's body, and give the thread it gets: that is a step of its own, which SolidCraft
/// leaves off where it can't be noted.
fn Maker::shape(
  self : Maker,
  family : String,
  shape : Shape,
  modeled : Bool,
) -> Threading? raise {
  match shape {
    Screw(d~, pitch~, len~, head~, socket~, tip~) => {
      let r = d / 2.0
      let shank = [at(0, -len), at(r - tip, -len), at(r, -len + tip)]
      let top = match head {
        Round(dk~, k~, round~) => {
          let c = least(most(round, 0.0), least(k / 2.0, dk / 4.0))
          let a = dk / 2.0
          shank.append([at(r, 0), at(a, 0), at(a, k - c)])
          let pieces = if c > 0.0 {
            let over = c * SQRT1_2
            [
              Lines(shank),
              Arc(through=at(a - c + over, k - c + over), to=at(a - c, k)),
              Lines([at(a - c, k), at(0, k)]),
            ]
          } else {
            shank.append([at(a, k), at(0, k)])
            [Lines(shank)]
          }
          self.turned([pieces], "new_body")
          k
        }
        Dome(dk~, k~, flat~) => {
          let (a, c) = (dk / 2.0, BUTTON_FLANK * k)
          self.turned_points(
            [at(flat, k), at(0, k), ..shank, at(r, 0), at(a, 0), at(a, c)],
            "new_body",
            through=crown(a, c, flat, k),
          )
          k
        }
        Pan(dk~, k~, rf~, cross=(across, depth)) => {
          let a = dk / 2.0
          let rise = rf * rf - a * a
          let points = apart([at(0, k), ..shank, at(r, 0), at(a, 0)])
          if rf > a && rise > 0.0 {
            let c = k - rf + rise.sqrt()
            points.push(at(a, c))
            self.turned_points(
              points,
              "new_body",
              through=pan_crown(a, c, k, rf),
            )
          } else {
            points.push(at(a, k))
            self.turned_points(points, "new_body")
          }
          self.cross(across, k, k - depth)
          k
        }
        Countersunk(dk~, k~, rim~) => {
          let points = if rim > 0.0 && !(tip > 0.0) {
            [at(0, -len), at(r - tip, -len)]
          } else {
            shank
          }
          points.push(at(r, -k))
          if rim > 0.0 {
            points.push(at(dk / 2.0, -rim))
          }
          points.append([at(dk / 2.0, 0), at(0, 0)])
          self.turned_points(points, "new_body")
          0.0
        }
        Hex(s~, k~) => {
          self.hex(s, 0, k, "new_body")
          self.turned_points([..shank, at(r, k / 2.0), at(0, k / 2.0)], "join")
          k
        }
      }
      if socket is Some((across, depth)) {
        self.hex(across, top, top - depth, "cut")
      }
      pitch.map(pitch => {
        let shank = if head is Countersunk(k~, ..) { len - k } else { len }
        {
          d,
          pitch,
          z: shank / 2.0 - len,
          start: -len + 0.1 * shank,
          length: if modeled {
            thread_length(family, d, pitch, shank)
          } else {
            None
          },
          external: true,
        }
      })
    }
    Nut(d~, pitch~, s~, m~, chamfer~) => {
      self.hex(s, 0, m, "new_body")
      self.bore(d, -1, m + 1.0)
      if chamfer > 0.0 {
        let corner = s / 3.0.sqrt()
        let drop = chamfer * @det.tan(20.0 * (PI / 180.0))
        self.turned(
          [
            [
              Lines([
                at(corner - chamfer, m),
                at(corner, m - drop),
                at(corner, m),
              ]),
            ],
            [Lines([at(corner, drop), at(corner, 0), at(corner - chamfer, 0)])],
          ],
          "cut",
        )
      }
      pitch.map(pitch => {
        d,
        pitch,
        z: m / 2.0,
        start: 0.1 * m,
        length: None,
        external: false,
      })
    }
    Shoulder(row~, len~) => {
      let (r, t) = (row.shoulder / 2.0, row.thread / 2.0)
      let (a, k) = (row.head_diameter / 2.0, row.head_height)
      let bottom = len + row.thread_length
      let c = least(
        most(row.head_chamfer, 0.0),
        least(k / 2.0, row.head_diameter / 2.0 / 4.0),
      )
      let (neck, relief) = (
        row.thread_relief_dia / 2.0,
        row.head_relief_dia / 2.0,
      )
      let over = c * SQRT1_2
      self.turned(
        [
          [
            Lines([
              at(0, -bottom),
              at(t - row.thread_chamfer, -bottom),
              at(t, -bottom + row.thread_chamfer),
              at(t, -(len + row.thread_relief_width)),
              at(neck, -(len + row.thread_relief_width)),
              at(neck, -len),
              at(r, -len),
              at(r, -row.head_relief_width),
              at(relief, -row.head_relief_width),
              at(relief, 0),
              at(a, 0),
              at(a, k - c),
            ]),
            Arc(through=at(a - c + over, k - c + over), to=at(a - c, k)),
            Lines([at(a - c, k), at(0, k)]),
          ],
        ],
        "new_body",
      )
      self.hex(row.socket, k, k - row.socket_depth, "cut")
      metric("M\{row.thread}").map(thread => {
        d: thread.major,
        pitch: thread.pitch,
        z: -len - row.thread_length / 2.0,
        start: -bottom,
        length: Some(row.thread_length),
        external: true,
      })
    }
    SpringWasher(inner~, outer~, width~, thickness~, free_height~) => {
      let middle = (inner + outer) / 4.0
      let sketch = @sketch.Sketch::new()
      let _ = draw_lines(
        sketch,
        [
          @values.vec2(middle - width / 2.0, -thickness),
          @values.vec2(middle + width / 2.0, -thickness),
          @values.vec2(middle + width / 2.0, 0),
          @values.vec2(middle - width / 2.0, 0),
        ],
        closed=true,
      )
      let turns = 1.0 - SPRING_GAP / 360.0
      let _ = self.step(
        "coil",
        "Coil",
        {
          "base": [0, 0, 0],
          "axis": [0, 0, 1],
          "sketch": Json::number(self.sketched(sketch).to_double()),
          "pitch": Json::string(
            "(\{most(free_height - thickness, 0.0)} mm) / (\{turns})",
          ),
          "turns": Json::string(turns.to_string()),
          "section": "circular",
        },
        inputs=2,
        operation="new_body",
      )
      None
    }
    Ring(d_in~, d_out~, h~) => {
      let (a, b) = (d_in / 2.0, d_out / 2.0)
      self.turned_points([at(a, 0), at(b, 0), at(b, h), at(a, h)], "new_body")
      None
    }
    TeeNut(d~, pitch~, barrel~, flange~, c~, h~) => {
      let (r, foot) = (d / 2.0, c - h)
      self.turned_points(
        [
          at(r, foot),
          at(barrel / 2.0, foot),
          at(barrel / 2.0, 0),
          at(flange / 2.0, 0),
          at(flange / 2.0, c),
          at(r, c),
        ],
        "new_body",
      )
      Some({
        d,
        pitch,
        z: (foot + c) / 2.0,
        start: foot + 0.1 * h,
        length: None,
        external: false,
      })
    }
    Bearing(bore~, outer~, width=w, outer_chamfer~, inner_chamfer~, land~) => {
      let (a, b) = (bore / 2.0, outer / 2.0)
      let (ci, co) = (most(inner_chamfer, 0.0), most(outer_chamfer, 0.0))
      let land = most(land, 0.0)
      let deep = least(BEARING_RECESS, w / 2.0)
      self.turned(
        [
          [
            Lines([
              at(a + ci, 0),
              at(a + land, 0),
              at(a + land, deep),
              at(b - land, deep),
              at(b - land, 0),
              at(b - co, 0),
              at(b, co),
              at(b, w - co),
              at(b - co, w),
              at(b - land, w),
              at(b - land, w - deep),
              at(a + land, w - deep),
              at(a + land, w),
              at(a + ci, w),
              at(a, w - ci),
              at(a, ci),
            ]),
          ],
        ],
        "new_body",
      )
      None
    }
    Rod(d~, pitch~, len~, socket~, foot~) => {
      let r = d / 2.0
      match foot {
        Crowned(crown~) if crown > 0.0 && crown < r && 2.0 * crown <= len => {
          // An end is a piece of the sphere that touches the end's plane on the axis.
          let radius = (r * r + crown * crown) / (2.0 * crown)
          let half = @det.asin(r / radius) / 2.0
          let out = radius * @det.sin(half)
          let down = radius * (1.0 - @det.cos(half))
          self.turned(
            [
              [
                Lines([at(0, -len), at(0, 0)]),
                Arc(through=at(out, -down), to=at(r, -crown)),
                Lines([at(r, -crown), at(r, -len + crown)]),
                Arc(through=at(out, -len + down), to=at(0, -len)),
              ],
            ],
            "new_body",
          )
        }
        Crowned(..) =>
          self.turned_points(
            apart([at(0, -len), at(r, -len), at(r, 0), at(0, 0)]),
            "new_body",
          )
        Cone(flat~, chamfer~) => {
          let c = rod_chamfer(chamfer, d, len)
          let flat = least(most(flat / 2.0, 0.0), r)
          let cone = least(r - flat, most(len - c, 0.0))
          self.turned_points(
            apart([
              at(0, -len),
              at(flat, -len),
              at(r, -len + cone),
              at(r, -c),
              at(r - c, 0),
              at(0, 0),
            ]),
            "new_body",
          )
        }
        Dog(diameter~, length~, chamfer~) => {
          // The chamfer, the dog and the cone it rises from all have to fit in the length.
          let c = rod_chamfer(chamfer, d, len)
          let room = most(len - c, 0.0)
          let want = least(most(diameter / 2.0, 0.0), r)
          let need = most(r - want, 0.0)
          let (dog, long) = if need >= room {
            (r, room)
          } else {
            (want, least(most(length, 0.0), room - need))
          }
          let points = [at(0, -len), at(dog, -len)]
          if long > 0.0 {
            points.push(at(dog, -len + long))
          }
          if dog < r {
            points.push(at(r, -len + long + (r - dog)))
          }
          points.append([at(r, -c), at(r - c, 0), at(0, 0)])
          self.turned_points(apart(points), "new_body")
        }
        Flat(chamfer~) => {
          let c = rod_chamfer(chamfer, d, len)
          self.turned_points(
            apart([
              at(0, -len),
              at(r - c, -len),
              at(r, -len + c),
              at(r, -c),
              at(r - c, 0),
              at(0, 0),
            ]),
            "new_body",
          )
        }
      }
      if socket is Some((across, depth)) {
        self.hex(across, 0, -depth, "cut")
      }
      pitch.map(pitch => {
        d,
        pitch,
        z: -len / 2.0,
        start: -0.9 * len,
        length: None,
        external: true,
      })
    }
  }
}

///|
/// The step that notes a part's thread, or cuts it.
fn Maker::thread(
  self : Maker,
  thread : Threading,
  modeled : Bool,
) -> Unit raise {
  let r = thread.d / 2.0
  guard metric("M\{thread.d}") is Some(size) && size.pitch == thread.pitch else {
    refuse(
      "no ISO metric coarse thread is \{thread.d} mm with a pitch of \{thread.pitch} mm",
    )
  }
  guard self.wall(r, thread.z) is Some(wall) else {
    refuse("no cylindrical face there")
  }
  let fields : Map[String, Json] = {
    "face": [Json::number(r), 0, Json::number(thread.z)],
    "face_names": [Json::string(wall)],
    "designation": Json::string(size.designation),
    "continuous_flanks": true,
    "cone_tip": true,
    "start_on_face": true,
  }
  let mut inputs = 0
  if modeled {
    fields["modeled"] = true
    fields["from"] = [Json::number(r), 0, Json::number(thread.start)]
    if thread.external {
      fields["tip"] = "start"
    }
    if thread.length is Some(length) {
      fields["length"] = Json::string("\{length} mm")
      inputs = 1
    }
  }
  let _ = self.step("thread", "Thread", fields, inputs~)
}

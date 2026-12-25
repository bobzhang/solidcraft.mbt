// The drawing of a scene in `solidcore-hlr/src/hlr.rs`: every edge and silhouette split where they cross on
// screen, each piece classified by rays toward the viewer. On one thread.

///|
/// The silhouettes of a set of faces on one surface.
priv struct SilhouetteSet {
  /// The set's first face.
  face : Int32
  /// The size of its largest face.
  size : Double
  /// Its faces' largest bound.
  bound : Double
  curves : Array[Sil]
}

///|
/// A body's supported curved faces in sets on one surface, keyed and ordered by the set's first face.
fn silhouette_sets(
  def : Prepared,
  opts : Options,
) -> Array[(Int32, Array[Int32])] {
  let supported = def.faces.map(f => {
    !(f.freeform && !opts.freeform) && f.trim.unsupported is None
  })
  let sets : Array[Array[Int32]] = def.faces.map(_ => [])
  for fi, f in def.faces {
    if !supported[fi] || f.analytic is Plane {
      continue
    }
    // The set's silhouette is traced on its first face's surface, so a face joins only when its recognised
    // surface is that one to rounding.
    let first = f.group.iter().find_first(j => supported[j]).unwrap_or(fi)
    let fits = same_analytic(def.faces[first].analytic, f.analytic, 1.0e-13)
    sets[if fits { first } else { fi }].push(fi)
  }
  let out = []
  for fi, members in sets {
    if !members.is_empty() {
      out.push((fi, members))
    }
  }
  out
}

///|
/// A body's silhouettes seen along `dl`, the direction of sight in its own frame.
fn body_silhouettes(
  def : Prepared,
  dl : Vec3,
  opts : Options,
) -> Array[SilhouetteSet] {
  silhouette_sets(def, opts).map(set => {
    let members = set.1.map(j => def.faces[j])
    let mut size = 0.0
    let mut bound = 0.0
    for m in members {
      size = size.fmax((m.hi - m.lo).len())
      bound = bound.fmax(m.bound)
    }
    let curves = silhouettes(
      members.map(m => (m.surface, m.trim)),
      def.faces[set.0].analytic,
      dl,
    )
    {
      face: set.0,
      size,
      bound,
      curves: curves.map(sil => {
        guard sil.curve is Line(a~, b~) && !def.outline_clips.is_empty() else {
          return sil
        }
        let ranges = def.outline_clips.fold(init=sil.ranges, (ranges, clip) => {
          clip.remaining(a, b, ranges)
        })
        { ..sil, ranges, }
      }),
    }
  })
}

///|
/// The hidden-line drawing of the bodies `defs` placed as in `scene`, seen in `view`.
pub fn hidden_lines(
  defs : Array[Prepared],
  scene : Array[Placement],
  view : View,
  opts : Options,
) -> Drawing raise HlrError {
  hidden_lines_of(defs, scene, [], view, opts)
}

///|
/// The same for the lines of only the placements `lines_of` marks (one flag per placement; empty marks every
/// one): the others hide what lies behind them, and their lines come back with no pieces.
pub fn hidden_lines_of(
  defs : Array[Prepared],
  scene : Array[Placement],
  lines_of : Array[Bool],
  view : View,
  opts : Options,
) -> Drawing raise HlrError {
  if scene.length() > MAX_ITEMS {
    raise Budget("placement")
  }
  if !lines_of.is_empty() && lines_of.length() != scene.length() {
    raise Invalid("lines wanted (one flag per placement)")
  }
  // A frame centred on the scene: coordinates stay small, so rounding does not grow with the distance from
  // the origin.
  let origin = scene_centre(defs, scene)
  let scene = scene.map(p => {
    ..p,
    translation: p.apply(defs[p.body].offset) - origin,
  })
  let shift = view.screen(origin)
  let ctx = context(defs, scene, view, opts)
  let scale = ctx.scale
  let stats = Stats::new()
  let unsupported : Array[Unsupported] = []
  let tracks = scene_tracks(ctx, opts, stats, unsupported)
  for t in tracks {
    let (samples, sags) = screen_samples(t, ctx)
    t.samples = samples
    t.sags = sags
  }
  stats.crossings = crossings(tracks, ctx)
  // A silhouette ends on an edge of its own faces where the face turns from facing the eye to facing away.
  contact_splits(tracks, ctx)
  // Faces left out draw no silhouettes to cut at, so the curves are cut where they cross each such face's
  // screen box instead; a piece inside a box and behind its nearest point is uncertain.
  let shadows = ShadowIndex::new(shadow_boxes(ctx, unsupported))
  for t in tracks {
    if !shadows.list.is_empty() {
      t.splits.append(shadow_cuts(t, ctx, shadows))
    }
    // An arc seen edge-on turns back on screen: cut there, so each half is classified on its own.
    t.splits.append(fold_cuts(t.curve, t.range, scene[t.placement], view))
  }
  let lines : Array[Line] = []
  for t in tracks {
    let pieces = classify_track(t, ctx, shadows)
    stats.pieces += pieces.length()
    stats.uncertain_pieces += pieces
      .filter(p => p.visibility == Uncertain)
      .length()
    lines.push({ placement: t.placement, source: t.source, pieces, })
  }
  // Coverage is checked every 1e-4 of the scene.
  let tol = 1.0e-7 + 1.0e-9 * scale
  cover(lines, tol, clamp_to(1.0e-4 * scale, 0.005, 0.5))
  for i, l in lines {
    if lines_of.get(l.placement) is Some(false) {
      l.pieces = []
    }
    let t = tracks[i]
    let p = scene[l.placement]
    for piece in l.pieces {
      if piece.covered {
        stats.covered_pieces += 1
      } else if piece.visibility == Uncertain {
        stats.uncertain_uncovered += 1
      }
      // Back in the caller's frame.
      let (geometry, accuracy) = piece_geometry(t, piece, p, view)
      piece.accuracy = widened(accuracy, t.bound)
      piece.geometry = geometry.map(g => shift_seg(g, shift))
      piece.points = piece.points.map(q => (q.0 + shift.0, q.1 + shift.1))
    }
    // An exact circle or ellipse seen edge-on: one line on paper, drawn once.
    if t.acc is Analytic && !(t.curve is Line(..)) {
      join_edge_on(l, tol)
    }
  }
  stats.rays = ctx.rays
  stats.unexpected_transitions = ctx.transitions
  { lines, unsupported, stats, }
}

///|
/// The drawable edges and trimmed silhouettes of every placement.
fn scene_tracks(
  ctx : Ctx,
  opts : Options,
  stats : Stats,
  unsupported : Array[Unsupported],
) -> Array[Track] raise HlrError {
  let drawable = (e : EdgeData) => {
    match e.kind {
      Seam => false
      Tangent => opts.tangent_edges
      Sharp => true
    }
  }
  let tracks : Array[Track] = []
  // Silhouettes depend on the body and the direction of sight in its own frame, not on where it stands:
  // placements that share both share one tracing.
  let traced : Map[String, Array[SilhouetteSet]] = Map([])
  for pi, p in ctx.scene {
    let def = ctx.defs[p.body]
    // A body's records were rounded where it was modelled.
    let far = 1.0e-14 *
      def.offset.x.abs().fmax(def.offset.y.abs()).fmax(def.offset.z.abs())
    for ei, e in def.edges {
      if !drawable(e) {
        continue
      }
      // The ray's own start on its faces is skipped: rounding grows with the coordinates, the margin with
      // the faces themselves, never with the whole scene.
      let size = e.faces.fold(init=0.0, (m, f) => {
        let f = def.faces[f]
        m.fmax((f.hi - f.lo).len())
      })
      let base = (1.0e-9 * ctx.scale).fmax(1.0e-6 * size).fmax(far)
      let own_eps = if e.acc is Bounded(tol) {
        base.fmax(10.0 * tol)
      } else {
        base
      }
      for range in e.ranges.unwrap_or([e.curve.domain()]) {
        tracks.push({
          placement: pi,
          curve: e.curve,
          range,
          source: Edge(edge=ei, tangent=e.kind == Tangent),
          acc: e.acc,
          own: e.faces,
          bound: 0.0,
          own_eps,
          samples: [],
          sags: [],
          splits: [],
        })
      }
    }
    for fi, f in def.faces {
      if f.freeform && !opts.freeform {
        unsupported.push({ placement: pi, face: fi, reason: "freeform face", })
      } else if f.trim.unsupported is Some(reason) {
        unsupported.push({ placement: pi, face: fi, reason, })
      }
    }
    let dl = p.local_dir(ctx.view.d)
    let bits = (x : Double) => {
      if x == 0.0 {
        0L
      } else {
        x.reinterpret_as_int64()
      }
    }
    let key = "\{p.body} \{bits(dl.x)} \{bits(dl.y)} \{bits(dl.z)}"
    let sets = traced.get_or_init(key, () => body_silhouettes(def, dl, opts))
    for set in sets {
      for s in set.curves {
        let base = (1.0e-9 * ctx.scale).fmax(1.0e-6 * set.size).fmax(far)
        let own_eps = if s.acc is Sampled(dev) {
          base.fmax(2.0 * (2.0 * set.size * dev).sqrt())
        } else {
          base
        }
        for range in s.ranges {
          stats.silhouettes += 1
          tracks.push({
            placement: pi,
            curve: s.curve,
            range,
            source: Silhouette(face=set.face),
            acc: s.acc,
            own: def.faces[set.face].group,
            bound: set.bound,
            own_eps,
            samples: [],
            sags: [],
            splits: [],
          })
        }
      }
    }
    if tracks.length() > opts.max_tracks {
      raise Budget("curve")
    }
  }
  stats.tracks = tracks.length()
  tracks
}

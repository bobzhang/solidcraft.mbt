///|
/// A design with a fillet that reduces its radius, of which the digest is known.
let reduced : String =
  #|{"format":"solidcraft/98","name":"D","features":[{"id":3,"type":"fillet","name":"Fillet1","fit":"reduce","radius":"8","edges":[[-30.0,-10.0,0.0],[-30.0,10.0,0.0]]}]}

///|
/// Its digest.
let reduced_digest : String = "0d719a47542b116028a2ace14605d0c12cf7adcd08510751cffe8a92ecc39f27"

///|
/// A model cache as SolidCraft 0.69.0 writes it.
let cache : String =
  #|{"app":"0.69.0","format":"solidcraft-model-cache/10","producer":"solidcraft-truck-adapter/4","kernel":"solidcore","document":"DIGEST","model":{"features":[{"id":2,"state":0},{"id":3,"state":1},7],"states":[{},{"fitted":{"3":[5.018,5.018]},"blend_edges":{"3":[[-30.0,-10.0,0.0],[-30.0,10.0,0.0]]}}]}}

///|
/// The rounds of the design with this cache, and with more files.
fn kept_with(
  cache : Bytes,
  more~ : Array[(String, Bytes)] = [],
  document~ : String = reduced,
  marker~ : Bytes = marker,
) -> Map[UInt64, @design.KeptRound] raise {
  @design.Design::open(
    package_of(
      [
        ("container.json", marker),
        ("document.json", @utf8.encode(document)),
        ("cache/model.json", cache),
        ..more,
      ],
    ),
  ).kept_rounds()
}

///|
/// The cache with `old` put as `new`.
fn cache_with(old : String, new : String) -> Bytes raise {
  let whole = cache.replace(old="DIGEST", new=reduced_digest)
  assert_true(whole.contains(old))
  @utf8.encode(whole.replace_all(old~, new~))
}

///|
test "the radii a reduced fillet was saved with" {
  let bytes = package_of([
    ("container.json", marker),
    ("document.json", @utf8.encode(reduced)),
    ("cache/model.json", cache_with("5.018", "5.018")),
  ])
  let design = @design.Design::open(bytes)
  let rounds = design.kept_rounds()
  assert_eq(rounds.length(), 1)
  guard! rounds.get(3) is Some(round)
  assert_eq(round.by, "0.69.0")
  assert_eq(round.edges, [((-30, -10, 0), 5.018), ((-30, 10, 0), 5.018)])
  // reading them changes nothing
  assert_eq(design.save(), bytes)
  // after an edit there are none, nor in the file saved then: its cache was of the old design
  design.rename_feature(3, "Round")
  assert_true(design.kept_rounds().is_empty())
  let saved = design.save()
  assert_false(parts(saved).any(p => p.0.has_prefix("cache/")))
  assert_true(@design.Design::open(saved).kept_rounds().is_empty())
}

///|
test "a cache that doesn't hold them is as none" {
  let none = (cache : Bytes) => assert_true(kept_with(cache).is_empty())
  // damaged
  none(b"")
  none(b"{")
  none(b"\xFF\xFE")
  none(b"[]")
  none(@utf8.encode("[".repeat(100000)))
  none(cache_with("\"model\":{", "\"model\":[{"))
  none(cache_with("\"states\":[{},", "\"states\":{},\"x\":[{},"))
  none(cache_with("\"features\":[", "\"features\":3,\"x\":["))
  // of another design, format or kernel
  none(cache_with(reduced_digest, "00"))
  none(cache_with("cache/10", "cache/11"))
  none(cache_with("cache/10", "cache/10+rib-draft"))
  none(cache_with("adapter/4", "adapter/5"))
  none(cache_with("solidcore", "other"))
  // of other features, or no such state
  none(cache_with("{\"id\":3,\"state\":1}", "{\"id\":4,\"state\":1}"))
  none(cache_with("\"state\":1", "\"state\":2"))
  none(cache_with("\"state\":1", "\"state\":-1"))
  none(cache_with("\"state\":1", "\"state\":0.5"))
  none(cache_with("\"state\":1", "\"state\":1e30"))
  none(cache_with("\"fitted\":{\"3\"", "\"fitted\":{\"2\""))
  none(cache_with("\"blend_edges\"", "\"other_edges\""))
  // lists of two lengths, or empty
  none(cache_with("[5.018,5.018]", "[5.018]"))
  none(cache_with("[5.018,5.018]", "[5.018,5.018,5.018]"))
  none(cache_with("[[-30.0,-10.0,0.0],[-30.0,10.0,0.0]]", "[]"))
  // radii that are none
  for r in ["0", "-1", "1e999", "null", "\"5\"", "[5]"] {
    none(cache_with("5.018,5.018", "5.018,\{r}"))
  }
  // points that are none
  for p in ["[-30.0,10.0]", "[-30.0,10.0,1e999]", "[-30.0,10.0,null]", "3"] {
    none(cache_with("[-30.0,10.0,0.0]", p))
  }
}

///|
test "a cache that isn't read" {
  let good = cache_with("5.018", "5.018")
  assert_eq(kept_with(good).length(), 1)
  // a signature doesn't cover it
  assert_true(
    kept_with(good, more=[("provenance/log.cbor", b"\xA0")]).is_empty(),
  )
  assert_true(
    kept_with(good, marker=b"{\"format\":\"solvecraft-container/1\"}").is_empty(),
  )
  // larger than any the original reads
  let large = Bytes::make((32 << 20) + 1, b' ')
  assert_true(kept_with(large).is_empty())
  // no cache, and no package
  let document = @utf8.encode(reduced)
  assert_true(@design.Design::open(document).kept_rounds().is_empty())
  let bare = package_of([
    ("container.json", marker),
    ("document.json", document),
  ])
  assert_true(@design.Design::open(bare).kept_rounds().is_empty())
}

///|
/// What fillets are to keep goes into a changed design, onto those that may reduce their radius.
test "saved sizes in the design" {
  let document = @utf8.encode(reduced)
  let sizes : Json = [{ "asked": 8, "edges": [] }]
  let saved : Map[UInt64, Json] = { 3: sizes, 4: sizes }
  let design = @design.Design::open(document)
  // an unchanged file stays as it is
  assert_eq(design.save(saved_radii=saved), document)
  design.rename_feature(3, "Round")
  let bytes = design.save(saved_radii=saved)
  let text = @utf8.decode(bytes)
  assert_true(text.contains("\"saved_radii\":[{\"asked\":8,\"edges\":[]}]"))
  guard! @json.parse(text)
    is Object({ "features": Array([Object({ "saved_radii": kept, .. })]), .. })
  assert_eq(kept, sizes)
  // once, however often it is saved, and replaced by another
  let again = @design.Design::open(bytes)
  again.rename_feature(3, "Round 2")
  let other : Json = []
  let text = @utf8.decode(again.save(saved_radii={ 3: other }))
  assert_true(text.contains("\"saved_radii\":[]"))
  assert_false(text.contains("asked"))
  // not onto one that takes its radius as it is
  let exact = @design.Design::open(
    @utf8.encode(reduced.replace(old="\"reduce\"", new="\"exact\"")),
  )
  exact.rename_feature(3, "Round")
  assert_false(
    @utf8.decode(exact.save(saved_radii=saved)).contains("saved_radii"),
  )
}

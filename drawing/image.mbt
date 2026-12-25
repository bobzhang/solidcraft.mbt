// A drawing's images: crates/doc/src/drawing/image.rs. A PNG or JPEG is kept once, however many
// places it sits: placed on a sheet, or in a title block's cell in place of its text (a logo). A
// file goes with the last thing that uses it. Its bytes are a part of the design's package, which
// the record names.

///|
/// The most image files a drawing may have, and the most places of them.
const MAX_IMAGES : Int32 = 1000

///|
/// The finest a picture is drawn, in dots per inch.
const MAX_PICTURE_DPI : Double = 1200.0

///|
/// The largest file an image may be.
const MAX_IMAGE_BYTES : Int32 = 4 << 20

///|
/// The most a drawing's image files may be between them.
const MAX_IMAGES_BYTES : Int32 = 9 << 20

///|
/// An image file of a drawing.
priv struct ImageFile {
  id : UInt64
  /// `png` or `jpeg`.
  format : String
  /// Its width and height in pixels, as the file stores them.
  pixels : (Int32, Int32)
  /// The part of the package that holds it.
  part : String
  /// Its bytes and what their header says; none when the drawing was read without its files.
  data : (Bytes, @pixels.Header)?
}

///|
/// A place on a sheet where an image sits.
priv struct SheetImage {
  id : UInt64
  sheet : UInt64
  rect : Aabb2
  image : UInt64
}

///|
/// What an image file's header says, when it isn't too large. Nothing is decoded.
fn image_header(bytes : Bytes) -> @pixels.Header raise DrawingError {
  require(
    bytes.length() <= MAX_IMAGE_BYTES,
    "the file is over \{MAX_IMAGE_BYTES >> 20} MiB",
  )
  guard @pixels.header(bytes) is Some(header) else {
    raise Invalid("the file isn't a PNG or JPEG")
  }
  require(
    pixels_of((header.width, header.height)) <= @pixels.MAX_IMAGE_PIXELS,
    "the file has \{header.width} by \{header.height} pixels, over \{@pixels.MAX_IMAGE_PIXELS}",
  )
  header
}

///|
/// The part of a package that holds these bytes.
fn part_name(bytes : Bytes, format : String) -> String {
  "blobs/\{@design.file_digest(bytes)}.\{format}"
}

///|
fn pixels_of(size : (Int32, Int32)) -> Int64 {
  size.0.to_int64() * size.1.to_int64()
}

///|
/// The fields a package keeps images in, which an older SolidCraft sets aside: the files, the
/// places and the logos.
let set_aside : (String, String, String) = (
  "image_files", "placed_images", "logo_cells",
)

///|
/// The text of cell `cell` of sheet `sheet` in a list of sheets, to change.
fn change_cell(
  sheets : Array[Json],
  sheet : String,
  cell : String,
  change : (Map[String, Json]) -> Unit,
) -> Bool {
  for i, one in sheets {
    guard one
      is Object(
        {
          "id": String(id),
          "title_block": Object({ "cells": Array(cells), .. } as block),
          ..
        } as fields,
      ) &&
      id == sheet else {
      continue
    }
    for k, own in cells {
      guard own
        is Object(
          {
            "name": String(name),
            "kind": Object({ "text": Object(text), .. }),
            ..
          } as inner,
        ) &&
        name == cell else {
        continue
      }
      let text = text.copy()
      change(text)
      let inner = inner.copy()
      inner["kind"] = { "text": Json::object(text) }
      let cells = cells.copy()
      cells[k] = Json::object(inner)
      let block = block.copy()
      block["cells"] = Json::array(cells)
      let fields = fields.copy()
      fields["title_block"] = Json::object(block)
      sheets[i] = Json::object(fields)
      return true
    }
    return false
  }
  false
}

///|
/// Puts the images a record has set aside back where they are used. A place on a sheet that is
/// gone, a logo of a cell that is gone or holds no text now, and a file nothing then uses are left
/// out: an older SolidCraft may have changed the drawing round them.
fn take_back(record : Map[String, Json]) -> Unit raise DrawingError {
  let (files, places, logos) = set_aside
  guard given(record, files) is Some(own) else {
    for key in [places, logos] {
      if given(record, key) is Some(_) {
        damaged("unknown field `\{key}`")
      }
    }
    return
  }
  let list = (json : Json?) => {
    match json {
      Some(Array(items)) => items
      _ => []
    }
  }
  let sheets = list(record.get("sheets")).copy()
  let used : Set[String] = Set([])
  let placed = list(record.get(places)).filter(place => {
    guard place is Object({ "sheet": String(on), .. } as fields) &&
      sheets.any(s => s is Object({ "id": String(id), .. }) && id == on) else {
      return false
    }
    if fields.get("image") is Some(String(image)) {
      used.insert(image)
    }
    true
  })
  for logo in list(record.get(logos)) {
    guard logo
      is Object(
        {
          "sheet": String(sheet),
          "cell": String(cell),
          "image": String(image),
          ..
        },
      ) else {
      continue
    }
    if change_cell(sheets, sheet, cell, text => {
        text["image"] = Json::string(image)
      }) {
      used.insert(image)
    }
  }
  let kept = list(Some(own)).filter(file => {
    file is Object({ "id": String(id), .. }) && used.contains(id)
  })
  for key in [files, places, logos] {
    record.remove(key)
  }
  record["sheets"] = Json::array(sheets)
  if !kept.is_empty() {
    record["images"] = Json::array(kept)
  }
  if !placed.is_empty() {
    record["sheet_images"] = Json::array(placed)
  }
}

///|
/// Moves a record's images to the fields a package keeps them in.
fn put_aside(record : Map[String, Json]) -> Unit {
  let files = record.get("images")
  let placed = record.get("sheet_images")
  record.remove("images")
  record.remove("sheet_images")
  guard files is Some(Array([_, ..])) else { return }
  let logos = []
  if record.get("sheets") is Some(Array(sheets)) {
    let sheets = sheets.copy()
    for sheet in sheets.copy() {
      guard sheet
        is Object(
          {
            "id": String(id),
            "title_block": Object({ "cells": Array(cells), .. }),
            ..
          },
        ) else {
        continue
      }
      for cell in cells {
        guard cell
          is Object(
            {
              "name": String(name),
              "kind": Object(
                { "text": Object({ "image": String(image), .. }), .. },
              ),
              ..
            },
          ) else {
          continue
        }
        ignore(change_cell(sheets, id, name, text => text.remove("image")))
        logos.push(
          Json::object(
            Map([
              ("sheet", Json::string(id)),
              ("cell", Json::string(name)),
              ("image", Json::string(image)),
            ]),
          ),
        )
      }
    }
    record["sheets"] = Json::array(sheets)
  }
  if files is Some(files) {
    record[set_aside.0] = files
  }
  if placed is Some(Array([_, ..]) as placed) {
    record[set_aside.1] = placed
  }
  if !logos.is_empty() {
    record[set_aside.2] = Json::array(logos)
  }
}

///|
/// The image files of a record, which it then names by their parts. `files` has the bytes of a part;
/// with `whole` every part must be there.
fn read_images(
  record : Map[String, Json],
  files : (String) -> Bytes? raise DrawingError,
  whole : Bool,
) -> Array[ImageFile] raise DrawingError {
  guard given(record, "images") is Some(list) else { return [] }
  let items = as_list(list, "the images")
  require(
    items.length() <= MAX_IMAGES,
    "a drawing has at most \{MAX_IMAGES} images",
  )
  let read = items.map(item => {
    let item = fields_of(item, "an image", [
      "id", "format", "pixels", "data", "part",
    ])
    let id = as_id(needed(item, "id"))
    let format = as_text(needed(item, "format"), "an image's format")
    let side = (json : Json) => {
      let n = as_number(json, "an image's side")
      if n >= 0.0 && n <= 4294967295.0 && n == n.floor() {
        n
      } else {
        damaged("an image's side is a whole number")
      }
    }
    guard needed(item, "pixels") is Array([w, h]) else {
      damaged("an image has a width and a height")
    }
    let (w, h) = (side(w), side(h))
    let who = "image \{encode_id(id)}"
    let (part, bytes) = match given(item, "part") {
      Some(part) => {
        let part = as_text(part, "an image's part")
        let bytes = files(part)
        if whole && bytes is None {
          damaged("\{who}: its file `\{part}` is missing")
        }
        (part, bytes)
      }
      None => {
        let text = match given(item, "data") {
          Some(text) => as_text(text, "an image's data")
          None => ""
        }
        let bytes = @base64.decode(text) catch {
          _ => damaged("\{who}: its file isn't base64")
        }
        (part_name(bytes, format), Some(bytes))
      }
    }
    require(format is ("png" | "jpeg"), "\{who}: it is a PNG or a JPEG")
    require(
      w > 0.0 && h > 0.0 && w * h <= @pixels.MAX_IMAGE_PIXELS.to_double(),
      "\{who}: it has 1 to \{@pixels.MAX_IMAGE_PIXELS} pixels",
    )
    let pixels = (w.to_int(), h.to_int())
    let data = match bytes {
      Some(bytes) => {
        let header = image_header(bytes) catch {
          Invalid(why) => raise Invalid("\{who}: \{why}")
          e => raise e
        }
        require(
          header.format == format && (header.width, header.height) == pixels,
          "\{who}: its record and its file disagree",
        )
        Some((bytes, header))
      }
      None => None
    }
    ({ id, format, pixels, part, data, } : ImageFile)
  })
  let read = by_id(read, file => file.id)
  if !read.is_empty() {
    record["images"] = Json::array(read.map(image_record))
  }
  read
}

///|
fn image_record(file : ImageFile) -> Json {
  {
    "id": id_json(file.id),
    "format": Json::string(file.format),
    "pixels": [
      number(file.pixels.0.to_double()),
      number(file.pixels.1.to_double()),
    ],
    "data": "",
    "part": Json::string(file.part),
  }
}

///|
/// The images placed on a drawing's sheets.
fn read_sheet_images(
  record : Map[String, Json],
) -> Array[SheetImage] raise DrawingError {
  guard given(record, "sheet_images") is Some(list) else { return [] }
  let items = as_list(list, "the placed images")
  require(
    items.length() <= MAX_IMAGES,
    "a drawing has at most \{MAX_IMAGES} placed images",
  )
  let read = items.map(item => {
    let item = fields_of(item, "a placed image", [
      "id", "sheet", "rect_mm", "image",
    ])
    guard needed(item, "rect_mm") is Array([x0, y0, x1, y1]) else {
      damaged("a placed image's rectangle has four numbers")
    }
    let side = (json : Json) => as_number(json, "a placed image's side")
    (
      {
        id: as_id(needed(item, "id")),
        sheet: as_id(needed(item, "sheet")),
        rect: { min: vec2(side(x0), side(y0)), max: vec2(side(x1), side(y1)), },
        image: as_id(needed(item, "image")),
      } : SheetImage)
  })
  by_id(read, place => place.id)
}

///|
/// The files the title blocks show, once for each cell that shows one.
fn Drawing::logos(self : Drawing) -> Array[UInt64] {
  let out = []
  for sheet in self.sheets {
    guard sheet.title_block is Some(block) else { continue }
    for cell in block.cells {
      if cell.kind is Value({ image: Some(image), .. }) {
        out.push(image)
      }
    }
  }
  out
}

///|
fn Drawing::image(self : Drawing, id : UInt64) -> ImageFile? {
  self.images.iter().find_first(file => file.id == id)
}

///|
fn Drawing::check_images(self : Drawing) -> Unit raise DrawingError {
  for place in self.sheet_images {
    let who = "placed image \{encode_id(place.id)}"
    require(
      self.image(place.image) is Some(_),
      "\{who}: it shows image \{encode_id(place.image)}, which the drawing doesn't have",
    )
    require(
      self.sheet(place.sheet) is Some(_),
      "\{who}: it is on sheet \{encode_id(place.sheet)}, which the drawing doesn't have",
    )
    let { min, max, } = place.rect
    require(
      [min.x, min.y, max.x, max.y].iter().all(is_paper_coordinate) &&
      min.x < max.x &&
      min.y < max.y,
      "\{who}: its rectangle has a size and is at most \{MAX_SIDE_MM} mm on paper",
    )
  }
  let logos = self.logos()
  for logo in logos {
    require(
      self.image(logo) is Some(_),
      "a title block shows image \{encode_id(logo)}, which the drawing doesn't have",
    )
  }
  let mut total = 0L
  for file in self.images {
    require(
      logos.contains(file.id) ||
      self.sheet_images.any(place => place.image == file.id),
      "image \{encode_id(file.id)}: nothing uses it",
    )
    if file.data is Some((bytes, _)) {
      total += bytes.length().to_int64()
    }
  }
  require(
    total <= MAX_IMAGES_BYTES.to_int64(),
    "a drawing's images are at most \{MAX_IMAGES_BYTES >> 20} MiB between them",
  )
}

///|
/// The files of the drawing's images by the parts of a package that hold them, for what writes the
/// package.
pub fn Drawing::files(self : Drawing) -> Array[(String, Bytes)] {
  self.images.filter_map(file => {
    match file.data {
      Some((bytes, _)) => Some((file.part, bytes))
      None => None
    }
  })
}

///|
/// The bytes of a part, when the drawing has them.
fn Drawing::file(self : Drawing, part : String) -> Bytes? {
  for file in self.images {
    if file.part == part && file.data is Some((bytes, _)) {
      return Some(bytes)
    }
  }
  None
}

///|
/// The files nothing in a record uses are taken out of it.
fn drop_unused(record : Map[String, Json]) -> Unit {
  guard record.get("images") is Some(Array(files)) else { return }
  let used : Set[String] = Set([])
  if record.get("sheet_images") is Some(Array(places)) {
    for place in places {
      if place is Object({ "image": String(image), .. }) {
        used.insert(image)
      }
    }
  }
  if record.get("sheets") is Some(Array(sheets)) {
    for sheet in sheets {
      guard sheet
        is Object({ "title_block": Object({ "cells": Array(cells), .. }), .. }) else {
        continue
      }
      for cell in cells {
        if cell
          is Object(
            {
              "kind": Object(
                { "text": Object({ "image": String(image), .. }), .. },
              ),
              ..
            },
          ) {
          used.insert(image)
        }
      }
    }
  }
  record["images"] = Json::array(
    files.filter(file => {
      !(file is Object({ "id": String(id), .. }) && !used.contains(id))
    }),
  )
}

///|
/// The file `bytes` for the drawing: the id of the one it has with these bytes, or `id` and a new one.
fn Drawing::keep_file(
  self : Drawing,
  bytes : Bytes,
  id : UInt64,
) -> (UInt64, Array[ImageFile]) raise DrawingError {
  let header = image_header(bytes)
  for file in self.images {
    if file.data is Some((own, _)) && own == bytes {
      return (file.id, [])
    }
  }
  let file : ImageFile = {
    id,
    format: header.format,
    pixels: (header.width, header.height),
    part: part_name(bytes, header.format),
    data: Some((bytes, header)),
  }
  (id, [file])
}

///|
/// The list of the drawing's image files with new ones.
fn Drawing::images_with(
  self : Drawing,
  new : ArrayView[ImageFile],
) -> (String, Json) {
  ("images", sorted_records([..self.stored("images"), ..new.map(image_record)]))
}

///|
/// The drawing with a PNG or JPEG over the rectangle from (x0, y0) to (x1, y1) of sheet `sheet`, in
/// millimetres from its lower left corner, and the id of its place.
pub fn Drawing::add_image(
  self : Drawing,
  sheet : UInt64,
  bytes : Bytes,
  rect : Aabb2,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.sheet(sheet) is Some(_) else {
    raise Invalid("no sheet \{encode_id(sheet)}")
  }
  let id = self.new_id(ids)
  let mut other = self.new_id(ids)
  while other == id {
    other = self.new_id(ids)
  }
  let (image, new) = self.keep_file(bytes, other)
  let place : Json = {
    "id": id_json(id),
    "sheet": id_json(sheet),
    "rect_mm": [
      number(rect.min.x),
      number(rect.min.y),
      number(rect.max.x),
      number(rect.max.y),
    ],
    "image": id_json(image),
  }
  let changes = [
    ("sheet_images", sorted_records([..self.stored("sheet_images"), place])),
  ]
  if !new.is_empty() {
    changes.push(self.images_with(new))
  }
  (self.with_fields(changes, new~), id)
}

///|
/// The drawing without the image placed as `id`; its file goes with the last that shows it.
pub fn Drawing::remove_image(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  require(
    self.sheet_images.any(place => place.id == id),
    "no image \{encode_id(id)}",
  )
  let kept = self
    .stored("sheet_images")
    .filter(place => stored_id(place) != Some(id))
  self.with_fields([("sheet_images", Json::array(kept))])
}

///|
/// Text cell `cell` of the title blocks of `sheets`, or of every sheet whose block has it, shows the
/// PNG or JPEG `file` in place of its text; without one, its text again. Gives the sheets it set.
pub fn Drawing::set_logo(
  self : Drawing,
  cell : String,
  file : Bytes?,
  ids : IdSource,
  sheets? : Array[UInt64],
) -> (Drawing, Array[UInt64]) raise DrawingError {
  let named = (sheet : Sheet) => {
    match sheet.title_block {
      Some(block) => block.cells.iter().find_first(c => c.name == cell)
      None => None
    }
  }
  let chosen = match sheets {
    Some(sheets) => {
      require(!sheets.is_empty(), "the list of sheets names no sheet")
      let out = []
      for id in sheets {
        if !out.contains(id) {
          out.push(id)
        }
      }
      out
    }
    None => {
      let out = self.sheets.filter(s => named(s) is Some(_)).map(s => s.id)
      require(
        !out.is_empty(),
        "no sheet's title block has a cell named `\{cell}`",
      )
      out
    }
  }
  for id in chosen {
    guard self.sheet(id) is Some(sheet) else {
      raise Invalid("no sheet \{encode_id(id)}")
    }
    match named(sheet) {
      Some({ kind: Value(_), .. }) => ()
      Some(_) => raise Invalid("`\{cell}` isn't a text cell")
      None =>
        raise Invalid(
          "sheet \{encode_id(id)} has no title block cell named `\{cell}`",
        )
    }
  }
  let kept = match file {
    Some(bytes) => Some(self.keep_file(bytes, self.new_id(ids)))
    None => None
  }
  let records = self.stored("sheets")
  for id in chosen {
    ignore(
      change_cell(records, encode_id(id), cell, text => {
        match kept {
          Some((image, _)) => text["image"] = id_json(image)
          None => text.remove("image")
        }
      }),
    )
  }
  let changes = [("sheets", Json::array(records))]
  let new = match kept {
    Some((_, new)) => new
    None => []
  }
  if !new.is_empty() {
    changes.push(self.images_with(new))
  }
  (self.with_fields(changes, new~), chosen)
}

///|
/// The largest rectangle of the shape `size` inside `room`, in its middle.
fn fitted(room : Aabb2, size : (Int32, Int32)) -> Aabb2 {
  let (space, centre) = (room.size(), room.center())
  let (w, h) = (size.0.to_double(), size.1.to_double())
  let scale = fmin(space.x / w, space.y / h)
  let half = vec2(w * scale / 2.0, h * scale / 2.0)
  { min: centre - half, max: centre + half, }
}

///|
/// The pictures on sheet `sheet`: those placed on it, each with its id, by id, then the logos of its
/// title block, which take numbers from 1 that no placed one has. A logo stands in the room of its
/// cell. What can't be shown is told in `missing`.
fn Drawing::pictures_on(
  self : Drawing,
  sheet : Sheet,
  placed : BlockLayout?,
  missing : Array[String],
) -> (Array[Group], Array[Item]) raise DrawingError {
  let own = self.sheet_images.filter(place => place.sheet == sheet.id)
  let decoded : Map[UInt64, PictureFile] = Map([])
  let dpi = fmin(sheet.dpi, MAX_PICTURE_DPI)
  let mut total = 0L
  let mut unread = 0
  let file_of = (id : UInt64) => {
    if decoded.get(id) is Some(known) {
      return Some(known)
    }
    guard self.image(id) is Some({ data: Some((bytes, header)), .. } as file) else {
      unread += 1
      return None
    }
    total += pixels_of(file.pixels)
    let one = { bytes, header, image: Ref(None), }
    decoded[id] = one
    Some(one)
  }
  let groups = []
  for place in own {
    if file_of(place.image) is Some(file) {
      groups.push(
        (
          {
            object: place.id,
            kind: SheetImage,
            items: [
              Picture({
                source: place.id,
                named: place.id,
                rect: place.rect,
                dpi,
                clip: None,
                content: File(file),
              }),
            ],
          } : Group),
      )
    }
  }
  let logos = []
  if sheet.title_block is Some(block) && placed is Some(placed) {
    let mut source = 0UL
    for i, cell in block.cells {
      guard cell.kind is Value({ image: Some(image), .. }) else { continue }
      guard file_of(image) is Some(file) else { continue }
      source += 1UL
      while own.any(place => place.id == source) {
        source += 1UL
      }
      logos.push(
        Picture({
          source,
          named: image,
          rect: fitted(placed.cells[i].value_box, file.header.shown()),
          dpi,
          clip: None,
          content: File(file),
        }),
      )
    }
  }
  if unread > 0 {
    missing.push(
      if unread == 1 {
        "a picture whose file wasn't read"
      } else {
        "\{unread} pictures whose files weren't read"
      },
    )
  }
  require(
    total <= @pixels.MAX_IMAGE_PIXELS,
    "the sheet's \{decoded.length()} image files have \{total} pixels between them: at most \{@pixels.MAX_IMAGE_PIXELS}",
  )
  (groups, logos)
}

///|
/// An image file and its pixels, once something asked for them.
priv struct PictureFile {
  bytes : Bytes
  header : @pixels.Header
  image : Ref[@pixels.Image?]
}

///|
impl Eq for PictureFile with fn equal(self, other) {
  self.bytes == other.bytes
}

///|
impl @debug.Debug for PictureFile with fn to_repr(self) {
  @debug.Debug::to_repr(self.header)
}

///|
/// Where a picture's pixels come from.
priv enum PictureContent {
  File(PictureFile)
  Shaded(Shading)
}

///|
impl Eq for PictureContent with fn equal(self, other) {
  match (self, other) {
    (File(a), File(b)) => a == b
    (Shaded(a), Shaded(b)) =>
      physical_equal(a.solids, b.solids) &&
      a.roles == b.roles &&
      a.eye.origin == b.eye.origin &&
      a.eye.x == b.eye.x &&
      a.eye.y == b.eye.y &&
      a.eye.scale == b.eye.scale &&
      a.eye.shift == b.eye.shift
    _ => false
  }
}

///|
impl @debug.Debug for PictureContent with fn to_repr(self) {
  match self {
    File(file) => @debug.Debug::to_repr(file)
    Shaded(shading) => @debug.Debug::to_repr(shading.roles)
  }
}

///|
/// A picture on paper: an image file stretched over a rectangle, or the bodies of a shaded view.
#derive(Eq, @debug.Debug)
pub struct Picture {
  /// Its number on the sheet.
  source : UInt64
  /// What a message calls it by: its place, a logo's file, or its view.
  named : UInt64
  rect : Aabb2
  /// The dots to the inch of its sheet, which its pixels are drawn at.
  dpi : Double
  /// What of it shows, when not all does: a detail's window.
  clip : Region?
  priv content : PictureContent
}

///|
/// Its file as it was given, `png` or `jpeg`; none for a shaded view. A viewer has to turn it as its
/// EXIF orientation says, as browsers do.
pub fn Picture::file(self : Picture) -> (String, Bytes)? {
  match self.content {
    File(file) => Some((file.header.format, file.bytes))
    Shaded(_) => None
  }
}

///|
/// What a message calls it.
fn Picture::who(self : Picture) -> String {
  match self.content {
    File(_) => "image \{encode_id(self.named)}"
    Shaded(_) => "view \{encode_id(self.named)}"
  }
}

///|
/// Its pixels at `dpi`, its sheet's own without one: the rectangle they cover, whole pixels wide,
/// then their columns and rows, four bytes each, the top row first. A `clip` isn't cut here.
pub fn Picture::pixels(
  self : Picture,
  dpi~ : Double = self.dpi,
) -> (Aabb2, Int32, Int32, Bytes) raise DrawingError {
  match self.pixels_in(self.rect, dpi) {
    Some(own) => (own.covers, own.width, own.height, own.rows)
    None => raise Invalid("\{self.who()}: it has no pixel")
  }
}

///|
/// Pixels of a picture, and the rectangle they cover.
priv struct Pixels {
  covers : Aabb2
  width : Int32
  height : Int32
  /// The side of one in millimetres.
  pitch : Double
  rows : Bytes
}

///|
/// The pixels that meet `area`; none when no pixel does.
fn Picture::pixels_in(
  self : Picture,
  area : Aabb2,
  dpi : Double,
) -> Pixels? raise DrawingError {
  let who = self.who()
  require(
    dpi >= 25.0 && dpi <= MAX_PICTURE_DPI,
    "a sheet's pictures are 25 to 1200 dpi, not \{dpi}",
  )
  let { min, max, } = self.rect
  try {
    let grid = @pixels.Grid::new(
      min.x,
      min.y,
      max.x - min.x,
      max.y - min.y,
      dpi,
    )
    guard grid.window(area) is Some(window) else { return None }
    let (w, h) = (window.x1 - window.x0, window.y1 - window.y0)
    require(
      w.to_int64() * h.to_int64() <= @pixels.MAX_IMAGE_PIXELS,
      "\{who}: it would have \{w} by \{h} pixels",
    )
    let rows = match self.content {
      File(file) => {
        let image = match file.image.val {
          Some(image) => image
          None => {
            let image = @pixels.Image::decode(file.bytes)
            file.image.val = Some(image)
            image
          }
        }
        image.rows(self.rect, grid, window)
      }
      Shaded({ solids, roles, eye, }) =>
        @pixels.shaded(solids, roles, eye, grid, window)
    }
    Some({
      covers: {
        min: vec2(grid.column(window.x0).0, grid.row(window.y1 - 1).0),
        max: vec2(grid.column(window.x1 - 1).1, grid.row(window.y0).1),
      },
      width: w,
      height: h,
      pitch: grid.pitch,
      rows,
    })
  } catch {
    @pixels.Invalid(why) => raise DrawingError::Invalid("\{who}: \{why}")
    @pixels.NotYet(what) => raise DrawingError::NotYet("\{who}: \{what}")
    DrawingError::Invalid(why) => raise DrawingError::Invalid(why)
    e => raise DrawingError::Invalid(e.to_string())
  }
}

///|
/// Its window, when it isn't whole inside it.
fn Picture::cut_by(self : Picture) -> Region? {
  guard self.clip is Some(clip) else { return None }
  let { min, max, } = self.rect
  let holds = (p : Vec2) => {
    match clip {
      Circle(centre~, radius~) => radius - p.dist(centre) >= -1.0e-9
      Rectangle(min~, max~) =>
        fmin(fmin(p.x - min.x, max.x - p.x), fmin(p.y - min.y, max.y - p.y)) >=
        -1.0e-9
    }
  }
  if [min, vec2(max.x, min.y), max, vec2(min.x, max.y)].iter().all(holds) {
    None
  } else {
    Some(clip)
  }
}

///|
/// The pixels a file of its sheet, `page` large, shows: what is off the paper is left out.
fn Picture::on_page(self : Picture, page : Vec2) -> Pixels? raise DrawingError {
  let shown : Aabb2 = match self.cut_by() {
    Some(clip) => {
      let (own, window) = (self.rect, clip.bounds())
      {
        min: vec2(fmax(own.min.x, window.min.x), fmax(own.min.y, window.min.y)),
        max: vec2(fmin(own.max.x, window.max.x), fmin(own.max.y, window.max.y)),
      }
    }
    None => self.rect
  }
  let { min, max, } = shown
  let area : Aabb2 = {
    min: vec2(fmax(min.x, 0.0), fmax(min.y, 0.0)),
    max: vec2(fmin(max.x, page.x), fmin(max.y, page.y)),
  }
  self.pixels_in(area, self.dpi)
}

///|
/// How many pictures the scene has: a DXF file leaves them out.
pub fn Scene::pictures(self : Scene) -> Int32 {
  let mut count = 0
  for group in self.groups {
    count += group.items.iter().filter(item => item is Picture(_)).count()
  }
  count
}

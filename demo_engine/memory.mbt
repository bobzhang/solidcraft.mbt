// The linear memory that files and meshes cross to JavaScript through. Nothing else of
// the program is in it.

///|
extern "wasm" fn size_pages() -> Int32 =
  #|(func (result i32) (memory.size))

///|
extern "wasm" fn grow_pages(pages : Int32) -> Int32 =
  #|(func (param i32) (result i32) (memory.grow (local.get 0)))

///|
extern "wasm" fn load_byte(at : Int32) -> Byte =
  #|(func (param i32) (result i32) (i32.load8_u (local.get 0)))

///|
extern "wasm" fn store_byte(at : Int32, value : Byte) =
  #|(func (param i32 i32) (i32.store8 (local.get 0) (local.get 1)))

///|
extern "wasm" fn store_int(at : Int32, value : Int32) =
  #|(func (param i32 i32) (i32.store (local.get 0) (local.get 1)))

///|
extern "wasm" fn store_float(at : Int32, value : Double) =
  #|(func (param i32 f64) (f32.store (local.get 0) (f32.demote_f64 (local.get 1))))

///|
/// Make room for `bytes` bytes. False when the browser has no more.
#export_name("reserve")
pub fn reserve(bytes : Int32) -> Bool {
  if bytes < 0 {
    return false
  }
  let pages = bytes / 65536 + 1 - size_pages()
  pages <= 0 || grow_pages(pages) >= 0
}

///|
fn received(length : Int32) -> Bytes {
  Bytes::makei(length, i => load_byte(i))
}

///|
/// A place to write to, one number after the other.
priv struct Writer {
  mut at : Int32
}

///|
fn Writer::int(self : Writer, value : Int32) -> Unit {
  store_int(self.at, value)
  self.at += 4
}

///|
fn Writer::float(self : Writer, value : Double) -> Unit {
  store_float(self.at, value)
  self.at += 4
}

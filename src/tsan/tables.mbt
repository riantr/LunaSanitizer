///|
/// A hash table with a fixed capacity that maps integers to integers.
///
/// The sanitizer uses it instead of a `HashMap` because the tables are filled
/// while worker threads run, and the garbage collector of MoonBit must not be
/// involved there. A table that is full simply stops accepting new keys.
pub(all) struct Int64Map {
  /// The keys, minus one when the slot is empty.
  keys : FixedArray[Int64]
  /// The first value of every key.
  values : FixedArray[Int64]
  /// The second value of every key.
  values2 : FixedArray[Int64]
  capacity : Int32
  count : @ref.Ref[Int32]
}

///|
/// A table with room for `capacity` keys.
pub fn Int64Map::new(capacity : Int32) -> Int64Map {
  let size = if capacity < 16 { 16 } else { capacity }
  {
    keys: FixedArray::make(size, -1L),
    values: FixedArray::make(size, 0L),
    values2: FixedArray::make(size, 0L),
    capacity: size,
    count: @ref.Ref(0),
  }
}

///|
/// Mix a key so that the slots are used evenly.
fn mix(key : Int64) -> Int64 {
  let mut h = key
  h = h ^ (h >> 33)
  h = h * 0xff51afd7ed558ccdL
  h = h ^ (h >> 33)
  h = h * 0xc4ceb9fe1a85ec53L
  h = h ^ (h >> 33)
  h
}

///|
/// The slot a key lives in.
fn Int64Map::slot_of(self : Int64Map, key : Int64) -> Int32 {
  (mix(key) & (self.capacity.to_int64() - 1L)).to_int()
}

///|
/// The first value stored under `key`.
pub fn Int64Map::get(self : Int64Map, key : Int64) -> Int64? {
  let mut slot = self.slot_of(key)
  let mut probes = 0
  while probes < self.capacity {
    if self.keys[slot] == -1L {
      return None
    }
    if self.keys[slot] == key {
      return Some(self.values[slot])
    }
    slot = (slot + 1) % self.capacity
    probes = probes + 1
  }
  None
}

///|
/// The second value stored under `key`.
pub fn Int64Map::get2(self : Int64Map, key : Int64) -> Int64? {
  let mut slot = self.slot_of(key)
  let mut probes = 0
  while probes < self.capacity {
    if self.keys[slot] == -1L {
      return None
    }
    if self.keys[slot] == key {
      return Some(self.values2[slot])
    }
    slot = (slot + 1) % self.capacity
    probes = probes + 1
  }
  None
}

///|
/// Store a value under `key`.
///
/// Returns false when the table is full.
pub fn Int64Map::put(self : Int64Map, key : Int64, value : Int64) -> Bool {
  self.put2(key, value, 0L)
}

///|
/// Store two values under `key`.
///
/// Returns false when the table is full.
pub fn Int64Map::put2(
  self : Int64Map,
  key : Int64,
  value : Int64,
  value2 : Int64,
) -> Bool {
  if key == -1L {
    return false
  }
  let mut slot = self.slot_of(key)
  let mut probes = 0
  while probes < self.capacity {
    if self.keys[slot] == -1L {
      if self.count.val * 2 >= self.capacity {
        return false
      }
      self.keys[slot] = key
      self.values[slot] = value
      self.values2[slot] = value2
      self.count.val = self.count.val + 1
      return true
    }
    if self.keys[slot] == key {
      self.values[slot] = value
      self.values2[slot] = value2
      return true
    }
    slot = (slot + 1) % self.capacity
    probes = probes + 1
  }
  false
}

///|
/// Forget every key the table holds.
pub fn Int64Map::clear(self : Int64Map) -> Unit {
  self.count.val = 0
  let mut i = 0
  while i < self.keys.length() {
    self.keys[i] = -1L
    self.values[i] = 0L
    self.values2[i] = 0L
    i = i + 1
  }
}

///|
/// The number of keys the table holds.
pub fn Int64Map::size(self : Int64Map) -> Int32 {
  self.count.val
}

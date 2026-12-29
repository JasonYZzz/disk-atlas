import Darwin
import Foundation

/// APFS reports private extents separately from st_blocks. Unsupported keys stay unknown.
struct Allocation {
  let bytes: Int64
  let stream: UInt64

  static func read(_ path: String, info: stat, fd: Int32? = nil) -> Allocation? {
    var list = attrlist()
    list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
    list.commonattr = ATTR_CMN_RETURNED_ATTRS | UInt32(ATTR_CMN_FILEID)
    list.forkattr = UInt32(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID)
    // Length, returned attribute_set_t, file ID, private size, stream ID (4-byte packing).
    var data = (UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0))
    return withUnsafeMutableBytes(of: &data) { buffer -> Allocation? in
      let flags = UInt32(FSOPT_ATTR_CMN_EXTENDED)
      let result: Int32
      if let fd {
        result = fgetattrlist(fd, &list, buffer.baseAddress, buffer.count, flags)
      } else {
        result = getattrlist(
          path, &list, buffer.baseAddress, buffer.count,
          flags | UInt32(FSOPT_NOFOLLOW_ANY))
      }
      guard result == 0, buffer.load(as: UInt32.self) == 48,
        buffer.load(fromByteOffset: 4, as: UInt32.self) & UInt32(ATTR_CMN_FILEID) != 0,
        buffer.load(fromByteOffset: 20, as: UInt32.self) == list.forkattr,
        buffer.load(fromByteOffset: 24, as: UInt64.self) == info.st_ino
      else { return nil }
      let bytes = buffer.load(fromByteOffset: 32, as: Int64.self)
      let stream = buffer.load(fromByteOffset: 40, as: UInt64.self)
      guard bytes >= 0 else { return nil }
      return Allocation(bytes: min(bytes, max(0, info.st_blocks * 512)), stream: stream)
    }
  }
}

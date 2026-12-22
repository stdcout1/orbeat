import hashlib
import re
import struct
import zlib
from dataclasses import dataclass

from transfers import MAX_FILE

MIB = 1024**2
BLOCK = 64 * 1024
MAX_ENTRIES = 96
MAP_PATH = re.compile(
    r"maps/(?!(?:con|prn|aux|nul|com[0-9]|lpt[0-9])\.)[a-z0-9][a-z0-9_.-]{0,79}\.json"
)


def require(condition):
    if not condition:
        raise ValueError


@dataclass(frozen=True)
class Member:
    start: int
    compressed: int
    size: int
    crc: int
    method: int

    def read(self, spool, sha256, keep):
        spool.seek(self.start)
        remaining = self.size
        saved = bytearray()
        digest = hashlib.sha256()
        crc = 0
        decoder = zlib.decompressobj(-15) if self.method == 8 else None
        for pos in range(0, self.compressed, BLOCK):
            length = min(self.compressed - pos, BLOCK)
            data = spool.read(length)
            require(len(data) == length)
            while data:
                if decoder:
                    chunk = decoder.decompress(data, min(BLOCK, remaining + 1))
                    require(not decoder.unused_data)
                    require(chunk or len(decoder.unconsumed_tail) < len(data))
                    data = decoder.unconsumed_tail
                else:
                    chunk, data = data, b""
                remaining -= len(chunk)
                require(remaining >= 0)
                digest.update(chunk)
                crc = zlib.crc32(chunk, crc)
                if len(saved) < keep:
                    saved.extend(chunk[: keep - len(saved)])
        require(not decoder or decoder.eof)
        require(remaining == 0 and crc == self.crc and digest.hexdigest() == sha256)
        return saved


def index(spool, offer):
    size = spool.seek(0, 2)
    require(22 <= size <= MAX_FILE and size == offer["size"])
    spool.seek(0)
    require(hashlib.file_digest(spool, "sha256").hexdigest() == offer["sha256"])
    spool.seek(max(0, size - BLOCK))
    tail = spool.read()
    require(b"PK\x06\x07" not in tail and tail.rfind(b"PK\x05\x06") == len(tail) - 22)
    disk, entries, count, length, start, comment = struct.unpack("<IHHIIH", tail[-18:])
    require(disk == comment == 0 and 1 <= count == entries <= MAX_ENTRIES)
    require(start + length == size - 22)
    pos, local, documents = start, 0, 0
    files = {}
    for _ in range(count):
        spool.seek(pos)
        header = spool.read(46)
        require(len(header) == 46 and header[:4] == b"PK\x01\x02")
        version, flags, method, _, _, crc, compressed, raw, name_len, extra = struct.unpack_from(
            "<5H3I2H", header, 6
        )
        comment, disk, _, attrs, offset = struct.unpack_from("<3H2I", header, 32)
        require(10 <= version <= 20 and flags & ~0x806 == 0 and method in (0, 8))
        require(extra == comment == disk == 0 and 1 <= name_len <= 90)
        name = spool.read(name_len)
        path = name.decode("ascii")
        require(path not in files and attrs >> 28 in (0, 4 if path == "maps/" else 8))
        require(offset == local and local + 30 + name_len + compressed <= start)
        spool.seek(local)
        require(spool.read(30 + name_len) == b"PK\x03\x04" + header[6:32] + name)
        local += 30 + name_len
        files[path] = Member(local, compressed, raw, crc, method)
        local += compressed
        pos += 46 + name_len
        if path == "maps/":
            require(raw == 0)
            files[path].read(spool, hashlib.sha256().hexdigest(), 0)
        elif path == "audio.wav":
            require(44 < raw <= 64 * MIB)
        else:
            require(path in ("manifest.json", "song.json") or MAP_PATH.fullmatch(path))
            documents += raw
            require(0 < raw <= 2 * MIB and documents <= 12 * MIB)
    require(local == start and pos == size - 22)
    files.pop("maps/", None)
    return files

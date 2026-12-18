"""Reader and writer for standard (unencrypted) KiriKiri XP3 archives.

Supported: XP3 v1/v2 layout, uncompressed and zlib-compressed indexes, raw and
zlib-compressed file segments, multi-segment files. Encrypted archives (per-title
crypt schemes) are detected and reported with a clear error instead of returning
garbage. The writer produces deterministic archives (files sorted by path, fixed
zlib level) so round-trip tests and diffs are stable.

Format reference: GARbro `ArcFormats/KiriKiri/ArcXP3.cs` (XP3 header magic, footer
index offset at byte 0x0b, index header byte 0 = raw / 1 = zlib).
"""

from __future__ import annotations

import struct
import zlib
from dataclasses import dataclass, field
from pathlib import Path
from typing import Mapping

XP3_MAGIC = b"XP3\r\n \n\x1a\x8bg\x01"

_FILE = 0x656C6946  # "File"
_INFO = 0x6F666E69  # "info"
_SEGM = 0x6D676573  # "segm"
_ADLR = 0x726C6461  # "adlr"

#: Extensions stored without compression (already compressed formats).
_STORE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".webp", ".ogg", ".wav", ".ogv", ".mp3", ".zip"}


class XP3Error(Exception):
    """Raised for malformed or unsupported XP3 archives."""


@dataclass
class XP3Entry:
    """One file entry inside an XP3 archive."""

    name: str
    size: int
    packed_size: int
    compressed: bool
    adler32: int
    is_encrypted: bool = False
    segments: list[tuple[bool, int, int, int]] = field(default_factory=list)


def _read_index_bytes(data: bytes) -> bytes:
    if len(data) < 19 or not data.startswith(XP3_MAGIC):
        raise XP3Error("not an XP3 archive (bad magic)")
    dir_offset = struct.unpack_from("<q", data, 11)[0]
    if dir_offset < 19 or dir_offset >= len(data):
        raise XP3Error(f"index offset out of range: {dir_offset}")
    # Version 2 archives may point at an indirect index header (0x80 marker).
    if data[dir_offset] == 0x80:
        dir_offset = struct.unpack_from("<q", data, dir_offset + 9)[0]
        if dir_offset < 19 or dir_offset >= len(data):
            raise XP3Error(f"indirect index offset out of range: {dir_offset}")
    kind = data[dir_offset]
    if kind == 0:
        size = struct.unpack_from("<q", data, dir_offset + 1)[0]
        start = dir_offset + 9
        if start + size > len(data):
            raise XP3Error("index extends past end of file")
        return data[start:start + size]
    if kind == 1:
        packed_size, _unpacked_size = struct.unpack_from("<qq", data, dir_offset + 1)
        start = dir_offset + 17
        if start + packed_size > len(data):
            raise XP3Error("compressed index extends past end of file")
        try:
            return zlib.decompress(data[start:start + packed_size])
        except zlib.error as exc:
            raise XP3Error(f"cannot decompress index: {exc}") from exc
    raise XP3Error(f"unknown index type byte: {kind}")


def _parse_index(index: bytes) -> list[XP3Entry]:
    entries: list[XP3Entry] = []
    pos = 0
    total = len(index)
    while pos + 12 <= total:
        sig, size = struct.unpack_from("<Iq", index, pos)
        pos += 12
        end = pos + size
        if size < 0 or end > total:
            raise XP3Error("truncated index entry")
        if sig != _FILE:
            pos = end
            continue
        name = ""
        is_encrypted = False
        file_size = 0
        packed_size = 0
        adler = 0
        segments: list[tuple[bool, int, int, int]] = []
        p = pos
        while p + 12 <= end:
            section, section_size = struct.unpack_from("<Iq", index, p)
            p += 12
            if section_size < 0 or p + section_size > end:
                raise XP3Error("truncated index section")
            if section == _INFO:
                enc, usize, psize, name_len = struct.unpack_from("<IqqH", index, p)
                is_encrypted = enc != 0
                file_size, packed_size = usize, psize
                name_bytes = index[p + 22:p + 22 + name_len * 2]
                name = name_bytes.decode("utf-16-le", errors="replace")
            elif section == _SEGM:
                count = section_size // 0x1C
                for i in range(count):
                    compressed, offset, usize, psize = struct.unpack_from("<iqQQ", index, p + i * 0x1C)
                    segments.append((bool(compressed), int(offset), int(usize), int(psize)))
            elif section == _ADLR and section_size == 4:
                adler = struct.unpack_from("<I", index, p)[0]
            p += section_size
        pos = end
        if name and segments:
            first = segments[0]
            entries.append(XP3Entry(
                name=name.replace("\\", "/"),
                size=file_size or first[2],
                packed_size=packed_size or first[3],
                compressed=first[0],
                adler32=adler,
                is_encrypted=is_encrypted,
                segments=segments,
            ))
    return entries


def list_xp3(archive: str | Path) -> list[XP3Entry]:
    """Returns the file entries of [archive] in index order."""
    data = Path(archive).read_bytes()
    return _parse_index(_read_index_bytes(data))


def read_xp3(archive: str | Path) -> dict[str, bytes]:
    """Reads every file in [archive] and returns `{name: bytes}`."""
    archive = Path(archive)
    data = archive.read_bytes()
    entries = _parse_index(_read_index_bytes(data))
    files: dict[str, bytes] = {}
    for entry in entries:
        if entry.is_encrypted:
            raise XP3Error(f"'{entry.name}' is encrypted; per-title crypt schemes are not supported")
        chunks: list[bytes] = []
        for compressed, offset, usize, psize in entry.segments:
            if offset < 0 or offset >= len(data):
                raise XP3Error(f"segment offset out of range for '{entry.name}'")
            if compressed:
                stored = data[offset:offset + psize]
                try:
                    chunks.append(zlib.decompress(stored))
                except zlib.error as exc:
                    raise XP3Error(f"cannot decompress '{entry.name}': {exc}") from exc
            else:
                chunks.append(data[offset:offset + usize])
        raw = b"".join(chunks)
        if entry.adler32 and (zlib.adler32(raw) & 0xFFFFFFFF) != entry.adler32:
            raise XP3Error(f"checksum mismatch for '{entry.name}'")
        files[entry.name] = raw
    return files


def extract_xp3(archive: str | Path, out_dir: str | Path) -> list[str]:
    """Extracts all files of [archive] under [out_dir]. Returns extracted names."""
    files = read_xp3(archive)
    out_root = Path(out_dir)
    for name, raw in files.items():
        # Guard against path traversal in hostile archives.
        parts = [part for part in name.replace("\\", "/").split("/") if part not in ("", ".")]
        if any(part == ".." for part in parts):
            raise XP3Error(f"unsafe path in archive: {name}")
        target = out_root.joinpath(*parts)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(raw)
    return list(files.keys())


def pack_xp3(files: Mapping[str, bytes], out_path: str | Path, compress: bool = True) -> None:
    """Writes [files] (`{archive_name: bytes}`) into a new XP3 archive."""
    out = bytearray(XP3_MAGIC)
    out += struct.pack("<q", 0)  # index offset placeholder (byte 0x0b)
    index_entries: list[tuple[str, int, int, int, bool, int]] = []
    for name in sorted(files):
        raw = bytes(files[name])
        adler = zlib.adler32(raw) & 0xFFFFFFFF
        stored = raw
        compressed = False
        suffix = Path(name).suffix.lower()
        if compress and raw and suffix not in _STORE_EXTENSIONS:
            candidate = zlib.compress(raw, 9)
            if len(candidate) < len(raw):
                stored = candidate
                compressed = True
        offset = len(out)
        out += stored
        index_entries.append((name.replace("\\", "/"), offset, len(raw), len(stored), compressed, adler))

    index_pos = len(out)
    struct.pack_into("<q", out, 11, index_pos)
    index = bytearray()
    for name, offset, usize, psize, compressed, adler in index_entries:
        name_bytes = name.encode("utf-16-le")
        info = struct.pack("<IqqH", 0, usize, psize, len(name_bytes) // 2) + name_bytes
        segm = struct.pack("<iqqq", 1 if compressed else 0, offset, usize, psize)
        adlr = struct.pack("<I", adler)
        body = (
            struct.pack("<Iq", _INFO, len(info)) + info
            + struct.pack("<Iq", _SEGM, len(segm)) + segm
            + struct.pack("<Iq", _ADLR, len(adlr)) + adlr
        )
        index += struct.pack("<Iq", _FILE, len(body)) + body
    out += b"\x00" + struct.pack("<q", len(index)) + index
    Path(out_path).parent.mkdir(parents=True, exist_ok=True)
    Path(out_path).write_bytes(bytes(out))


def pack_directory(src_dir: str | Path, out_path: str | Path, compress: bool = True) -> int:
    """Packs every file under [src_dir] into an XP3 archive. Returns file count."""
    root = Path(src_dir)
    files: dict[str, bytes] = {}
    for path in sorted(root.rglob("*")):
        if path.is_file():
            files[path.relative_to(root).as_posix()] = path.read_bytes()
    pack_xp3(files, out_path, compress=compress)
    return len(files)

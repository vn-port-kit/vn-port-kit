"""Reader and writer for standard (unencrypted) KiriKiri XP3 archives.

Supported: XP3 v1/v2 layout, uncompressed and zlib-compressed indexes, raw and
zlib-compressed file segments, multi-segment files. Encrypted archives (per-title
crypt schemes) are detected and reported with a clear error instead of returning
garbage. Reading and extraction stream entry-by-entry via file seeks so multi-GB
archives do not need to be loaded into memory at once. The writer produces
deterministic archives (files sorted by path, fixed zlib level) so round-trip
tests and diffs are stable.

Format reference: GARbro `ArcFormats/KiriKiri/ArcXP3.cs` (XP3 header magic, footer
index offset at byte 0x0b, index header byte 0 = raw / 1 = zlib).
"""

from __future__ import annotations

import os
import struct
import zlib
from dataclasses import dataclass, field
from pathlib import Path
from typing import BinaryIO, Iterator, Mapping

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


def _read_exact(stream: BinaryIO, count: int, label: str) -> bytes:
    if count < 0:
        raise XP3Error(f"{label}: negative read length")
    data = stream.read(count)
    if len(data) != count:
        raise XP3Error(f"{label} extends past end of file")
    return data


def _read_index_bytes(stream: BinaryIO, total_size: int) -> bytes:
    stream.seek(0)
    header = stream.read(19)
    if len(header) < 19 or not header.startswith(XP3_MAGIC):
        raise XP3Error("not an XP3 archive (bad magic)")
    dir_offset = struct.unpack_from("<q", header, 11)[0]
    if dir_offset < 19 or dir_offset >= total_size:
        raise XP3Error(f"index offset out of range: {dir_offset}")
    stream.seek(dir_offset)
    kind_bytes = _read_exact(stream, 1, "index header")
    kind = kind_bytes[0]
    # Version 2 archives may point at an indirect index header (0x80 marker).
    if kind == 0x80:
        if dir_offset + 17 > total_size:
            raise XP3Error("indirect index header extends past end of file")
        stream.seek(dir_offset + 9)
        dir_offset = struct.unpack("<q", _read_exact(stream, 8, "indirect index offset"))[0]
        if dir_offset < 19 or dir_offset >= total_size:
            raise XP3Error(f"indirect index offset out of range: {dir_offset}")
        stream.seek(dir_offset)
        kind = _read_exact(stream, 1, "index header")[0]
    if kind == 0:
        size = struct.unpack("<q", _read_exact(stream, 8, "index size"))[0]
        if size < 0 or dir_offset + 9 + size > total_size:
            raise XP3Error("index extends past end of file")
        return _read_exact(stream, size, "index")
    if kind == 1:
        packed_size, _unpacked_size = struct.unpack("<qq", _read_exact(stream, 16, "compressed index header"))
        if packed_size < 0 or dir_offset + 17 + packed_size > total_size:
            raise XP3Error("compressed index extends past end of file")
        packed = _read_exact(stream, packed_size, "compressed index")
        try:
            return zlib.decompress(packed)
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
                if section_size < 22:
                    raise XP3Error("truncated info section in XP3 index")
                enc, usize, psize, name_len = struct.unpack_from("<IqqH", index, p)
                if 22 + name_len * 2 > section_size:
                    raise XP3Error("truncated entry name in XP3 index")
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


def _read_entry(stream: BinaryIO, total_size: int, entry: XP3Entry) -> bytes:
    if entry.is_encrypted:
        raise XP3Error(f"'{entry.name}' is encrypted; per-title crypt schemes are not supported")
    chunks: list[bytes] = []
    for compressed, offset, usize, psize in entry.segments:
        need = psize if compressed else usize
        if offset < 0 or offset > total_size or (need > 0 and offset + need > total_size):
            raise XP3Error(f"segment offset out of range for '{entry.name}'")
        if need == 0:
            continue
        stream.seek(offset)
        stored = _read_exact(stream, need, f"segment for '{entry.name}'")
        if compressed:
            try:
                chunks.append(zlib.decompress(stored))
            except zlib.error as exc:
                raise XP3Error(f"cannot decompress '{entry.name}': {exc}") from exc
        else:
            chunks.append(stored)
    raw = b"".join(chunks)
    if entry.adler32 and (zlib.adler32(raw) & 0xFFFFFFFF) != entry.adler32:
        raise XP3Error(f"checksum mismatch for '{entry.name}'")
    return raw


def _safe_relative_parts(name: str) -> list[str]:
    if "\x00" in name or name.startswith(("/", "\\")) or Path(name).is_absolute():
        raise XP3Error(f"unsafe path in archive: {name}")
    parts = [part for part in name.replace("\\", "/").split("/") if part not in ("", ".")]
    if not parts or any(part == ".." for part in parts) or ":" in parts[0]:
        raise XP3Error(f"unsafe path in archive: {name}")
    return parts


def list_xp3(archive: str | Path) -> list[XP3Entry]:
    """Returns the file entries of [archive] in index order without reading payloads."""
    path = Path(archive)
    total_size = path.stat().st_size
    with path.open("rb") as stream:
        return _parse_index(_read_index_bytes(stream, total_size))


def iter_xp3(archive: str | Path) -> Iterator[tuple[str, bytes]]:
    """Yields `(name, raw_bytes)` for each entry in [archive], streaming via seeks."""
    path = Path(archive)
    total_size = path.stat().st_size
    with path.open("rb") as stream:
        entries = _parse_index(_read_index_bytes(stream, total_size))
        for entry in entries:
            yield entry.name, _read_entry(stream, total_size, entry)


def read_xp3(archive: str | Path) -> dict[str, bytes]:
    """Reads every file in [archive] and returns `{name: bytes}`."""
    return dict(iter_xp3(archive))


def extract_xp3(archive: str | Path, out_dir: str | Path) -> list[str]:
    """Streams every file of [archive] under [out_dir]. Returns extracted names."""
    path = Path(archive)
    out_root = Path(out_dir)
    total_size = path.stat().st_size
    extracted: list[str] = []
    with path.open("rb") as stream:
        entries = _parse_index(_read_index_bytes(stream, total_size))
        # Validate every path before writing anything to disk.
        planned = [(entry, out_root.joinpath(*_safe_relative_parts(entry.name))) for entry in entries]
        for entry, target in planned:
            raw = _read_entry(stream, total_size, entry)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(raw)
            extracted.append(entry.name)
    return extracted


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
    tmp = Path(out_path).with_suffix(Path(out_path).suffix + ".tmp")
    tmp.write_bytes(bytes(out))
    os.replace(tmp, out_path)


def pack_directory(src_dir: str | Path, out_path: str | Path, compress: bool = True) -> int:
    """Packs every file under [src_dir] into an XP3 archive. Returns file count."""
    root = Path(src_dir)
    files: dict[str, bytes] = {}
    for path in sorted(root.rglob("*")):
        if path.is_file():
            files[path.relative_to(root).as_posix()] = path.read_bytes()
    pack_xp3(files, out_path, compress=compress)
    return len(files)

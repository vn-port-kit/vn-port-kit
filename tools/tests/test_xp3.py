"""Tests for the XP3 archive reader/writer."""

from __future__ import annotations

import struct
import zlib

import pytest

from vnkit import xp3


def _sample_files() -> dict[str, bytes]:
    return {
        "scenario/main.ks": ("; comment\n*start\n#mio\nこんにちは\n" * 40).encode("utf-8"),
        "assets/bg/room.png": b"\x89PNG\r\n\x1a\n" + bytes(range(256)),
        "assets/audio/bgm/theme.ogg": b"OggS" + b"\x00" * 5000,
        "docs/日本語ファイル.txt": "ユニコード名のファイル".encode("utf-8"),
        "empty.txt": b"",
        "nested/deep/dir/data.bin": bytes((i * 7) % 256 for i in range(4096)),
    }


def test_pack_and_read_roundtrip(tmp_path):
    files = _sample_files()
    archive = tmp_path / "demo.xp3"
    xp3.pack_xp3(files, archive)
    loaded = xp3.read_xp3(archive)
    assert set(loaded) == set(files)
    for name, raw in files.items():
        assert loaded[name] == raw, name


def test_entry_metadata_and_compression(tmp_path):
    files = _sample_files()
    archive = tmp_path / "demo.xp3"
    xp3.pack_xp3(files, archive)
    entries = {e.name: e for e in xp3.list_xp3(archive)}
    assert set(entries) == set(files)
    # Text is zlib-compressed, already-compressed formats are stored raw.
    assert entries["scenario/main.ks"].compressed is True
    assert entries["scenario/main.ks"].packed_size < entries["scenario/main.ks"].size
    assert entries["assets/bg/room.png"].compressed is False
    assert entries["assets/audio/bgm/theme.ogg"].compressed is False
    assert entries["empty.txt"].compressed is False
    for name, raw in files.items():
        entry = entries[name]
        assert entry.adler32 == (zlib.adler32(raw) & 0xFFFFFFFF)
        assert entry.size == len(raw)
        assert entry.is_encrypted is False


def test_pack_without_compression(tmp_path):
    files = _sample_files()
    archive = tmp_path / "raw.xp3"
    xp3.pack_xp3(files, archive, compress=False)
    entries = xp3.list_xp3(archive)
    assert all(not e.compressed for e in entries)
    assert xp3.read_xp3(archive) == files


def test_pack_is_deterministic(tmp_path):
    files = _sample_files()
    a = tmp_path / "a.xp3"
    b = tmp_path / "b.xp3"
    xp3.pack_xp3(files, a)
    xp3.pack_xp3(dict(reversed(list(files.items()))), b)
    assert a.read_bytes() == b.read_bytes()


def test_pack_and_extract_directory(tmp_path):
    src = tmp_path / "src"
    (src / "scenario").mkdir(parents=True)
    (src / "scenario" / "main.ks").write_text("*start\nこんにちは\n", encoding="utf-8")
    (src / "assets" / "bg").mkdir(parents=True)
    (src / "assets" / "bg" / "room.png").write_bytes(b"\x89PNG" + b"x" * 100)
    archive = tmp_path / "out.xp3"
    count = xp3.pack_directory(src, archive)
    assert count == 2
    out = tmp_path / "extracted"
    names = xp3.extract_xp3(archive, out)
    assert sorted(names) == ["assets/bg/room.png", "scenario/main.ks"]
    assert (out / "scenario" / "main.ks").read_text(encoding="utf-8") == "*start\nこんにちは\n"
    assert (out / "assets" / "bg" / "room.png").read_bytes() == b"\x89PNG" + b"x" * 100


def test_compressed_index_is_supported(tmp_path):
    files = _sample_files()
    archive = tmp_path / "plain.xp3"
    xp3.pack_xp3(files, archive)
    data = archive.read_bytes()
    index_pos = struct.unpack_from("<q", data, 11)[0]
    assert data[index_pos] == 0
    index_size = struct.unpack_from("<q", data, index_pos + 1)[0]
    index = data[index_pos + 9:index_pos + 9 + index_size]
    packed = zlib.compress(index)
    new_pos = index_pos
    compressed_archive = tmp_path / "compressed_index.xp3"
    compressed_archive.write_bytes(
        data[:new_pos] + b"\x01" + struct.pack("<qq", len(packed), len(index)) + packed
    )
    assert xp3.read_xp3(compressed_archive) == files


def _shift_index_offsets(index: bytes, delta: int) -> bytes:
    """Returns a copy of an uncompressed XP3 index with segment offsets shifted."""
    out = bytearray()
    pos = 0
    while pos + 12 <= len(index):
        sig, size = struct.unpack_from("<Iq", index, pos)
        pos += 12
        end = pos + size
        if sig != xp3._FILE:
            out += struct.pack("<Iq", sig, size) + index[pos:end]
            pos = end
            continue
        body = bytearray(index[pos:end])
        p = 0
        while p + 12 <= len(body):
            section, section_size = struct.unpack_from("<Iq", body, p)
            p += 12
            if section == xp3._SEGM:
                for i in range(section_size // 0x1C):
                    offset_at = p + i * 0x1C + 4
                    offset = struct.unpack_from("<q", body, offset_at)[0]
                    struct.pack_into("<q", body, offset_at, offset + delta)
            p += section_size
        out += struct.pack("<Iq", sig, size) + body
        pos = end
    return bytes(out)


def test_v2_indirect_index_header_is_supported(tmp_path):
    files = {"a.txt": b"hello" * 100, "b.png": b"\x89PNG" + b"x" * 50}
    archive = tmp_path / "v2.xp3"
    xp3.pack_xp3(files, archive)
    data = archive.read_bytes()
    index_pos = struct.unpack_from("<q", data, 11)[0]
    index = data[index_pos + 9:index_pos + 9 + struct.unpack_from("<q", data, index_pos + 1)[0]]
    body = data[19:index_pos]
    # Version 2 layout: offset 0x0b -> 0x17; at 0x17: 0x80 marker byte, 8 unused
    # bytes, then the real index offset at marker+9, followed by data and index.
    # The payload moves from offset 19 to offset 40, so segment offsets shift by 21.
    delta = 21
    shifted = _shift_index_offsets(index, delta)
    real_index_offset = 40 + len(body)
    out = bytearray(xp3.XP3_MAGIC)
    out += struct.pack("<q", 0x17)
    out += struct.pack("<i", 1)
    out += b"\x80" + struct.pack("<q", 0) + struct.pack("<q", real_index_offset)
    assert len(out) == 40
    out += body
    out += b"\x00" + struct.pack("<q", len(shifted)) + shifted
    v2_archive = tmp_path / "v2_built.xp3"
    v2_archive.write_bytes(bytes(out))
    assert xp3.read_xp3(v2_archive) == files


def test_encrypted_entry_is_reported(tmp_path):
    raw = b"secret data"
    name = "secret.txt"
    name_bytes = name.encode("utf-16-le")
    archive = bytearray(xp3.XP3_MAGIC) + struct.pack("<q", 0)
    offset = len(archive)
    archive += raw
    index_pos = len(archive)
    struct.pack_into("<q", archive, 11, index_pos)
    info = struct.pack("<IqqH", 0x80000000, len(raw), len(raw), len(name_bytes) // 2) + name_bytes
    segm = struct.pack("<iqqq", 0, offset, len(raw), len(raw))
    adlr = struct.pack("<I", zlib.adler32(raw) & 0xFFFFFFFF)
    body = (
        struct.pack("<Iq", xp3._INFO, len(info)) + info
        + struct.pack("<Iq", xp3._SEGM, len(segm)) + segm
        + struct.pack("<Iq", xp3._ADLR, len(adlr)) + adlr
    )
    index = struct.pack("<Iq", xp3._FILE, len(body)) + body
    archive += b"\x00" + struct.pack("<q", len(index)) + index
    path = tmp_path / "encrypted.xp3"
    path.write_bytes(bytes(archive))
    entries = xp3.list_xp3(path)
    assert entries[0].is_encrypted is True
    with pytest.raises(xp3.XP3Error, match="encrypted"):
        xp3.read_xp3(path)


def test_corrupt_archives_raise_clear_errors(tmp_path):
    bad = tmp_path / "bad.xp3"
    bad.write_bytes(b"not an xp3 archive at all")
    with pytest.raises(xp3.XP3Error, match="bad magic"):
        xp3.list_xp3(bad)
    bad.write_bytes(xp3.XP3_MAGIC + struct.pack("<q", 999999))
    with pytest.raises(xp3.XP3Error, match="out of range"):
        xp3.list_xp3(bad)
    # Checksum mismatch is detected on read.
    archive = tmp_path / "checksum.xp3"
    xp3.pack_xp3({"a.txt": b"hello world" * 50}, archive)
    data = bytearray(archive.read_bytes())
    idx = data.find(b"a.txt".decode("ascii").encode("utf-16-le"))
    # Corrupt the first payload byte after the 8-byte offset placeholder.
    data[19] ^= 0xFF
    archive.write_bytes(bytes(data))
    with pytest.raises(xp3.XP3Error, match="checksum|decompress"):
        xp3.read_xp3(archive)
    assert idx > 0


def test_unsafe_paths_are_rejected(tmp_path):
    for evil in ("../evil.txt", "\\evil.txt", "C:/evil.txt", "a\x00b.txt"):
        archive = tmp_path / "evil.xp3"
        xp3.pack_xp3({"safe.txt": b"ok", evil: b"x"}, archive)
        out = tmp_path / "out"
        with pytest.raises(xp3.XP3Error, match="unsafe path"):
            xp3.extract_xp3(archive, out)
        # Path validation runs before writing any entry.
        assert not (out / "safe.txt").exists()


def test_truncated_info_section_raises_xp3_error(tmp_path):
    bad_info = struct.pack("<Iq", xp3._INFO, 4) + b"1234"
    bad_file = struct.pack("<Iq", xp3._FILE, len(bad_info)) + bad_info
    bad_xp3 = xp3.XP3_MAGIC + struct.pack("<q", 19) + b"\x00" + struct.pack("<q", len(bad_file)) + bad_file
    path = tmp_path / "short_info.xp3"
    path.write_bytes(bad_xp3)
    with pytest.raises(xp3.XP3Error, match="truncated info"):
        xp3.list_xp3(path)


def test_iter_xp3_streams_entries(tmp_path):
    files = _sample_files()
    archive = tmp_path / "stream.xp3"
    xp3.pack_xp3(files, archive)
    streamed = list(xp3.iter_xp3(archive))
    assert dict(streamed) == files

"""Version-needs gates, including strings that do not represent dependencies."""
import struct
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import linux_abi


def elf_with_versions(*versions):
    names = b"\0.shstrtab\0.dynstr\0.gnu.version_r\0"
    strings = b"\0libc.so.6\0"
    offsets = []
    for value in versions:
        offsets.append(len(strings))
        strings += value.encode() + b"\0"
    records = struct.pack("<HHIII", 1, len(versions), 1, 16, 0)
    records += b"".join(struct.pack("<IHHII", 0, 0, index + 2, offset,
                                  16 if index + 1 < len(offsets) else 0)
                        for index, offset in enumerate(offsets))
    body = names + strings + records
    table_offset = 64 + len(body)
    header = bytearray(64)
    header[:6] = b"\x7fELF\x02\x01"
    struct.pack_into("<HH", header, 16, 3, 62)
    struct.pack_into("<Q", header, 40, table_offset)
    struct.pack_into("<HHH", header, 58, 64, 4, 1)
    def section(name, kind, offset, size, link=0):
        return struct.pack("<IIQQQQIIQQ", names.index(name), kind, 0, 0, offset, size, link, 0, 1, 0)
    table = bytes(64) + section(b".shstrtab", 3, 64, len(names))
    table += section(b".dynstr", 3, 64 + len(names), len(strings))
    table += section(b".gnu.version_r", 0x6ffffffe, 64 + len(names) + len(strings), len(records), 2)
    return bytes(header) + body + table


def test_ubuntu_2004_versions_and_incidental_newer_strings(tmp_path):
    path = tmp_path / "runtime.so"
    path.write_bytes(elf_with_versions("GLIBC_2.31", "GLIBCXX_3.4.28") + b"GLIBC_2.99\0")
    result = linux_abi.audit(path)
    assert result["maximums"] == {"GLIBC": "2.31", "GLIBCXX": "3.4.28"}


@pytest.mark.parametrize("version", ["GLIBC_2.38", "GLIBC_2.39", "GLIBCXX_3.4.29", "CXXABI_1.3.13", "GLIBC_PRIVATE"])
def test_incompatible_native_runtime_is_rejected(tmp_path, version):
    path = tmp_path / "runtime.so"
    path.write_bytes(elf_with_versions(version))
    with pytest.raises(ValueError, match="Linux.*(ABI|runtime)"):
        linux_abi.audit(path)


def test_truncated_section_table_is_rejected(tmp_path):
    path = tmp_path / "runtime.so"
    path.write_bytes(elf_with_versions("GLIBC_2.31")[:-1])
    with pytest.raises(ValueError, match="section table"):
        linux_abi.audit(path)

"""Read ELF dependency versions without running the binary; gate Ubuntu 20.04+."""
from __future__ import annotations

from pathlib import Path
import struct

LIMITS = {"GLIBC": (2, 31), "GLIBCXX": (3, 4, 28), "CXXABI": (1, 3, 12)}


def audit(path: Path) -> dict:
    data = Path(path).read_bytes()
    if len(data) < 64 or data[:6] != b"\x7fELF\x02\x01" or struct.unpack_from("<HH", data, 16) != (3, 62):
        raise ValueError("Linux native runtime must be an x86_64 ELF shared library")
    offset = struct.unpack_from("<Q", data, 40)[0]
    size, count, names_index = struct.unpack_from("<HHH", data, 58)
    if size != 64 or not count or names_index >= count or offset + count * size > len(data):
        raise ValueError("Linux native runtime has an invalid ELF section table")
    sections = [struct.unpack_from("<IIQQQQIIQQ", data, offset + index * size) for index in range(count)]

    def section_bytes(section):
        start, length = section[4:6]
        if start + length > len(data):
            raise ValueError("ELF section exceeds file")
        return data[start:start + length]

    def string(table, index):
        if index >= len(table):
            raise ValueError("ELF string exceeds table")
        end = table.find(b"\0", index)
        if end < 0:
            raise ValueError("Unterminated ELF string")
        return table[index:end].decode("ascii")

    names = section_bytes(sections[names_index])
    named = {string(names, section[0]): section for section in sections}
    required = {}
    if ".gnu.version_r" in named:
        section = named[".gnu.version_r"]
        if section[6] >= count:
            raise ValueError("ELF version string table is missing")
        strings = section_bytes(sections[section[6]])
        records = section_bytes(section)
        position = 0
        visited = set()
        while position < len(records):
            if position in visited or position + 16 > len(records):
                raise ValueError("Invalid ELF version-needs chain")
            visited.add(position)
            version, number, file, aux, next_record = struct.unpack_from("<HHIII", records, position)
            if version != 1 or not number:
                raise ValueError("Unsupported ELF dependency version record")
            library = string(strings, file)
            values = required.setdefault(library, [])
            cursor = position + aux
            for index in range(number):
                if cursor + 16 > len(records):
                    raise ValueError("ELF dependency version exceeds section")
                _, _, _, name, following = struct.unpack_from("<IHHII", records, cursor)
                values.append(string(strings, name))
                if index + 1 < number and following < 16:
                    raise ValueError("Invalid ELF auxiliary version chain")
                cursor += following
            if not next_record:
                break
            if next_record < 16:
                raise ValueError("Invalid ELF version-needs step")
            position += next_record
    maximums = {}
    for values in required.values():
        for value in values:
            family, separator, version = value.partition("_")
            if family not in LIMITS:
                continue
            if not separator or not all(part.isdecimal() for part in version.split(".")):
                raise ValueError("Unsupported Linux ABI dependency: " + value)
            parsed = tuple(map(int, version.split(".")))
            if parsed > LIMITS[family]:
                raise ValueError(f"Linux runtime requires {value}; Ubuntu 20.04 baseline allows "
                                 f"{family}_{'.'.join(map(str, LIMITS[family]))}")
            maximums[family] = max(maximums.get(family, ()), parsed)
    return {"baseline": "ubuntu-20.04", "glibc_max": "2.31",
            "required": {key: sorted(set(value)) for key, value in sorted(required.items())},
            "maximums": {key: ".".join(map(str, value)) for key, value in sorted(maximums.items())}}

#!/usr/bin/env python3
"""Give a Godot Windows export every size of icon.ico. The same file serves every Godot Mind app.

    python3 -I tools/windows/exe-icon.py BoardMind.exe icon.ico    replace the exe's icon, then check it

Godot 4.6 keeps only the 16, 32, 48, 64, 128 and 256 px pictures of application/icon. Windows also asks for 20, 24 and
40 px (small icons at 125, 150 and 200 % display scale) and blurs a larger picture down when they are missing.
The resources are written again in a new section at the end of the exe; nothing before it moves, so the game's embedded
pck stays where its own section says. Run it before signing or zipping the exe. Needs nothing but Python.
"""
import os
import struct
import sys

ICON, GROUP_ICON, RESOURCE_DIRECTORY = 3, 14, 2
SECTION = b".rsrcico"


def read_ico(data):
    """[(size, 14-byte group entry without the id, picture bytes)]"""
    reserved, kind, count = struct.unpack_from("<3H", data)
    if reserved or kind != 1 or not count:
        raise SystemExit("not an .ico file")
    pictures = []
    for i in range(count):
        entry = data[6 + 16 * i:22 + 16 * i]
        length, offset = struct.unpack_from("<2I", entry, 8)
        picture = data[offset:offset + length]
        if len(picture) != length:
            raise SystemExit("the .ico file is cut short")
        pictures.append((entry[0] or 256, entry[:12], picture))
    return pictures


class Exe:
    def __init__(self, data):
        self.data = bytearray(data)
        self.pe = struct.unpack_from("<I", data, 60)[0]
        if data[:2] != b"MZ" or data[self.pe:self.pe + 4] != b"PE\0\0":
            raise SystemExit("not a Windows executable")
        self.count, = struct.unpack_from("<H", data, self.pe + 6)
        self.optional = self.pe + 24
        magic, = struct.unpack_from("<H", data, self.optional)
        self.directories = self.optional + {0x20B: 112, 0x10B: 96}[magic]
        self.table = self.optional + struct.unpack_from("<H", data, self.pe + 20)[0]
        self.section_align, self.file_align = struct.unpack_from("<2I", data, self.optional + 32)
        self.header_size, = struct.unpack_from("<I", data, self.optional + 60)

    def sections(self):
        """[(name, virtual size, address, raw size, raw offset)]"""
        return [struct.unpack_from("<8s4I", self.data, self.table + 40 * i) for i in range(self.count)]

    def offset(self, address):
        for _, size, start, raw, at in self.sections():
            if start <= address < start + (size or raw):
                return address - start + at
        raise SystemExit("an address outside every section")

    def resources(self):
        """{type: {name: {language: (bytes, code page)}}}; a type or name is a number or text."""
        root = self.offset(struct.unpack_from("<I", self.data, self.directories + 8 * RESOURCE_DIRECTORY)[0])

        def key(value):
            if not value & 0x80000000:
                return value
            at = root + (value & 0x7FFFFFFF)
            length, = struct.unpack_from("<H", self.data, at)
            return self.data[at + 2:at + 2 + 2 * length].decode("utf-16-le")

        def walk(at, depth):
            named, numbered = struct.unpack_from("<2H", self.data, root + at + 12)
            found = {}
            for i in range(named + numbered):
                name, child = struct.unpack_from("<2I", self.data, root + at + 16 + 8 * i)
                if depth < 2:
                    found[key(name)] = walk(child & 0x7FFFFFFF, depth + 1)
                else:
                    address, size, page = struct.unpack_from("<3I", self.data, root + child)
                    start = self.offset(address)
                    found[name] = (bytes(self.data[start:start + size]), page)
            return found

        return walk(0, 0)

    def icon_sizes(self):
        groups = self.resources().get(GROUP_ICON, {})
        first = next(iter(next(iter(groups.values())).values()))[0]
        return [first[6 + 14 * i] or 256 for i in range(struct.unpack_from("<H", first, 4)[0])]

    def add_resources(self, tree):
        """Write the resource tree in a new last section and point the exe at it."""
        up = lambda value, step: (value + step - 1) // step * step
        sections = self.sections()
        if any(name == SECTION for name, *_ in sections):
            raise SystemExit("this exe already has its icon; export it again")
        header = self.table + 40 * self.count
        first_raw = min(at for _, _, _, raw, at in sections if raw)
        if header + 40 > min(self.header_size, first_raw) or any(self.data[header:header + 40]):
            raise SystemExit("no room for another section header")
        # Windows refuses a gap between sections: the new one starts right after the last one's size in memory (the pck's is 8).
        address = max(up(start + (size or raw), self.section_align) for _, size, start, raw, _ in sections)
        body = pack(tree, address)
        raw = body + bytes(up(len(body), self.file_align) - len(body))
        self.data += bytes(up(len(self.data), self.file_align) - len(self.data))
        # Initialised, readable data.
        struct.pack_into("<8s6I2HI", self.data, header, SECTION, len(body), address, len(raw), len(self.data), 0, 0, 0, 0, 0x40000040)
        self.data += raw
        self.count += 1
        struct.pack_into("<H", self.data, self.pe + 6, self.count)
        struct.pack_into("<I", self.data, self.optional + 56, up(address + len(body), self.section_align))  # SizeOfImage
        struct.pack_into("<I", self.data, self.optional + 64, 0)  # checksum: unused for programs
        struct.pack_into("<2I", self.data, self.directories + 8 * RESOURCE_DIRECTORY, address, len(body))


def pack(tree, address):
    """The resource tree as section bytes: directories, names, data entries, then the data."""
    order = lambda names: sorted(names, key=lambda n: (not isinstance(n, str), n))  # text first, then numbers
    directories, leaves, texts = [], [], []

    def visit(node):
        at = len(directories)
        directories.append(None)
        entries = []
        for name in order(node):
            if isinstance(name, str) and name not in texts:
                texts.append(name)
            if isinstance(node[name], dict):
                entries.append((name, "directory", visit(node[name])))
            else:
                leaves.append(node[name])
                entries.append((name, "leaf", len(leaves) - 1))
        directories[at] = entries
        return at

    visit(tree)
    offsets, at = [], 0
    for entries in directories:
        offsets.append(at)
        at += 16 + 8 * len(entries)
    text_at = {}
    for text in texts:
        text_at[text] = at
        at += 2 + len(text.encode("utf-16-le"))
    leaf_at = at = (at + 3) & ~3
    data_at, at = [], at + 16 * len(leaves)
    for data, _ in leaves:
        at = (at + 7) & ~7
        data_at.append(at)
        at += len(data)
    out = bytearray(at)
    for start, entries in zip(offsets, directories):
        named = sum(isinstance(name, str) for name, _, _ in entries)
        struct.pack_into("<2H", out, start + 12, named, len(entries) - named)
        for i, (name, kind, child) in enumerate(entries):
            struct.pack_into("<2I", out, start + 16 + 8 * i, 0x80000000 | text_at[name] if isinstance(name, str) else name,
                             0x80000000 | offsets[child] if kind == "directory" else leaf_at + 16 * child)
    for text, start in text_at.items():
        coded = text.encode("utf-16-le")
        struct.pack_into("<H", out, start, len(coded) // 2)
        out[start + 2:start + 2 + len(coded)] = coded
    for i, (data, page) in enumerate(leaves):
        struct.pack_into("<4I", out, leaf_at + 16 * i, address + data_at[i], len(data), page, 0)
        out[data_at[i]:data_at[i] + len(data)] = data
    return bytes(out)


def set_icon(exe_bytes, ico_bytes):
    exe, pictures = Exe(exe_bytes), read_ico(ico_bytes)
    tree = exe.resources()
    groups = tree.get(GROUP_ICON) or {1: {1033: None}}
    name = next(iter(groups))  # Windows shows the exe's first icon group
    language = next(iter(groups[name]))
    group = struct.pack("<3H", 0, 1, len(pictures))
    tree[ICON] = {}
    for number, (_, entry, picture) in enumerate(pictures, 1):
        tree[ICON][number] = {language: (picture, 0)}
        group += entry + struct.pack("<H", number)
    tree[GROUP_ICON] = {name: {language: (group, 0)}}
    exe.add_resources(tree)
    written = Exe(bytes(exe.data))
    if written.icon_sizes() != [size for size, _, _ in pictures] or written.resources() != tree:
        raise SystemExit("the exe's icon was not written correctly")
    return bytes(exe.data), written.icon_sizes()


def main():
    if len(sys.argv) != 3:
        raise SystemExit("usage: exe-icon.py APP.exe icon.ico")
    path = sys.argv[1]
    with open(path, "rb") as exe, open(sys.argv[2], "rb") as ico:
        data, sizes = set_icon(exe.read(), ico.read())
    with open(path + ".tmp", "wb") as out:
        out.write(data)
    os.chmod(path + ".tmp", os.stat(path).st_mode)
    os.replace(path + ".tmp", path)
    print(f"{path}: icon {', '.join(map(str, sizes))} px")


if __name__ == "__main__":
    main()

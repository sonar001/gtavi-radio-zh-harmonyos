"""Offline, random-access formats for the police matcher. All integers little-endian."""
import array
import struct
import sys
import zlib

HEADER = struct.Struct("<8s10I2Q")
ENTRY = struct.Struct("<QI")


def pack_index(source, dest):
    # GSFPDIF1: header, byte offsets, 16-bit bucket descriptors, payload.
    # Each bucket starts with a full posting. Pack unsigned deltas LSB first.
    if sys.byteorder != 'little' or array.array('I').itemsize != 4:
        raise ValueError("Use a little-endian build host with 32-bit unsigned int")
    with source.open("rb") as src, dest.open("wb") as dst:
        fields = list(HEADER.unpack(src.read(64)))
        if fields[0] != b"GSFPIDX1" or fields[6] != 20 or fields[8] > 2047:
            raise ValueError("Unsupported police index format")
        count = 1 << fields[6]
        offsets = array.array('I')
        offsets.fromfile(src, count + 1)
        if offsets[0] or offsets[-1] != fields[-2] or source.stat().st_size != fields[-1] + offsets[-1] * 4:
            raise ValueError("Invalid posting range")
        src.seek(fields[-1])
        fields[0] = b"GSFPDIF1"
        fields[-1] = 64 + (count + 1) * 4 + count * 2
        dst.write(HEADER.pack(*fields))
        dst.seek(fields[-1])
        packed = array.array('I', [0])
        descriptors = array.array('H')
        for start, end in zip(offsets, offsets[1:]):
            n = end - start
            if not 0 <= n <= fields[8]:
                raise ValueError("Invalid police bucket size")
            if not n:
                descriptors.append(0)
                packed.append(packed[-1])
                continue
            data = src.read(n * 4)
            values = struct.unpack(f"<{n}I", data)
            deltas = [b - a for a, b in zip(values, values[1:])]
            bits = max(1, max(deltas, default=0).bit_length())
            descriptors.append(n | ((bits - 1) << 11))
            word = 0
            for delta in reversed(deltas):
                if delta < 0:
                    raise ValueError("Unsorted police postings")
                word = (word << bits) | delta
            size = ((n - 1) * bits + 7) // 8
            dst.write(data[:4])
            dst.write(word.to_bytes(size, "little"))
            packed.append(packed[-1] + 4 + size)
        dst.seek(64)
        packed.tofile(dst)
        descriptors.tofile(dst)
        assert dst.tell() == fields[-1]


def pack_waveforms(source, dest, table):
    # WVS2 stores only the fields read by the two-term inverse transform.
    # Retain the original compressed WVT1 format for dense templates.
    with (source / "dct.packets.bin").open("rb") as src, dest.open("wb") as dst, table.open("wb") as out:
        for offset, length in ENTRY.iter_unpack((source / "dct.entries.bin").read_bytes()):
            if not length:
                out.write(ENTRY.pack(0, 0))
                continue
            if offset != src.tell():
                src.seek(offset)
            packet = src.read(length)
            magic, kind, levels, width, samples, blocks, keep, bits = struct.unpack_from("<4sBBHIIHH", packet)
            if (magic, kind, levels, bits) != (b"WVT1", 0, 4, 4) or len(packet) != length:
                raise ValueError("Invalid police waveform")
            if (width, keep) == (352, 2):
                payload = zlib.decompress(packet[20:])
                if blocks != (samples+351)//352 or len(payload) != 5*blocks + (18*blocks+7)//8:
                    raise ValueError("Invalid sparse waveform")
                packet = struct.pack("<4sI", b"WVS2", samples) + payload[2*blocks:]
            elif (width, keep) != (176, 176):
                raise ValueError("Unsupported waveform format")
            out.write(ENTRY.pack(dst.tell(), len(packet)))
            dst.write(packet)

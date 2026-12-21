"""Independent UDP peer on localhost only. Never routes to physical hardware."""
import socket
import struct
import subprocess
import zlib
from pathlib import Path

release = Path("Resources/fdpb_v908.bin.enc").read_bytes()

def crc16(data):
    state = 0x3AA3
    for octet in data:
        state ^= octet
        for _ in range(8):
            state = (state >> 1) ^ (0xA001 if state & 1 else 0)
    return state

def crc32(data):
    return zlib.crc32(data, 0xFFFFFFFF ^ 0x3AA3) ^ 0xFFFFFFFF

def encode(flags, sequence, body):
    data = struct.pack("<BHBBBHH", 0xAA, len(body) + 16, flags, 240, 241, 0, sequence)
    data += struct.pack("<H", crc16(data)) + body
    return data + struct.pack("<I", crc32(data))

def check_packet(packet):
    marker, length, flags, src, dst, zero, seq, header_crc = struct.unpack_from("<BHBBBHHH", packet)
    assert (marker, length, src, dst, zero) == (170, len(packet), 241, 240, 0)
    assert crc16(packet[:10]) == header_crc
    assert crc32(packet[:-4]) == struct.unpack("<I", packet[-4:])[0]
    return flags, seq, packet[12:-4]

def simulate(server):
    expected = [0, 0x101, 0x102] + [0x103] * 265 + [0x104, 0]
    received = bytearray()
    previous = b''
    dropped = None
    prior_token = None
    for step, command in enumerate(expected):
        packet, addr = server.recvfrom(2048)
        flags, sequence, body = check_packet(packet)
        assert command == struct.unpack_from("<H", body)[0]
        data = body[2:]
        if command == 0:
            assert data == bytes(4) and flags in range(1, 32)
            version = 0x00090008 if step else 0x00090006
            answer = encode(flags | 32, sequence, struct.pack("<I", version))
            # Supply an invalid frame, a log message and a split valid reply.
            log = encode(0, 14, b'\x01\x00ready')
            server.sendto(answer[:-1] + bytes([answer[-1] ^ 1]) + log + answer[:9], addr)
            server.sendto(answer[9:], addr)
            continue
        assert flags == 0
        random_id, ordinal, echo = struct.unpack_from("<IHH", data)
        assert ordinal == step-1 and echo == command
        token, values = data[:8], data[8:]
        assert token != prior_token
        prior_token = token
        if command == 0x101:
            assert values == release[:8]
        elif command == 0x102:
            assert values == release[:8] + struct.pack("<I", 265)
        elif command == 0x103:
            index, length = struct.unpack_from("<II", values)
            assert index == step-3 and length == len(values)-8
            assert length == (208 if index == 264 else 512)
            received += values[8:]
            if index == 107:
                # Drop a reply, then verify retry identity over a real socket.
                packet, second_addr = server.recvfrom(2048)
                flags, next_sequence, retry = check_packet(packet)
                assert second_addr == addr and retry == body and next_sequence == sequence+1
                dropped = index
        else:
            assert command == 0x104 and values == release[8:24]
            assert received == release[64:]
        # Include one command with a session that requires a transport receipt.
        response = encode(5 if step == 5 else 0, step, b'\x40\x00' + token + bytes(4))
        server.sendto(previous + response, addr)
        if step == 5:
            receipt, sender = server.recvfrom(2048)
            assert sender == addr and check_packet(receipt) == (0x25, step, bytes(4))
        previous = response if step != 5 else b''
    assert dropped == 107

with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as peer:
    peer.bind(("127.0.0.1", 0))
    peer.settimeout(5)
    client = subprocess.Popen([".build/checks", str(peer.getsockname()[1])])
    try:
        simulate(peer)
        assert client.wait(timeout=5) == 0
        print("PASS  Independent peer recovered all 135,376 bytes including a retry and transport ACK")
    finally:
        if client.poll() is None:
            client.terminate()
            client.wait()

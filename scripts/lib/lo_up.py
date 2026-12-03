"""Bring the loopback interface up inside a fresh Linux network namespace.

Used by acceptance-test.sh --offline, which runs Ollama and OpenCode in a
namespace that has localhost but no route to the internet. Equivalent to
`ip link set lo up` for systems without iproute2.
"""
import fcntl, socket, struct

SIOCGIFFLAGS, SIOCSIFFLAGS, IFF_UP = 0x8913, 0x8914, 0x1
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
    ifreq = struct.pack("16sH", b"lo", 0)
    flags = struct.unpack("16sH", fcntl.ioctl(s, SIOCGIFFLAGS, ifreq))[1]
    fcntl.ioctl(s, SIOCSIFFLAGS, struct.pack("16sH", b"lo", flags | IFF_UP))

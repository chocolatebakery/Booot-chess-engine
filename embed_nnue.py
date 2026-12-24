"""Generate a Pascal typed constant from a Bullet Chess768 x 128 network."""
import hashlib
from pathlib import Path
import re
import struct
import sys


def render(path):
    features, hidden = 768, 128
    data = path.read_bytes()
    size = 2 * (features * hidden + hidden + 2 * hidden + 1)
    if len(data) != (size + 63) // 64 * 64:
        raise ValueError('invalid Chess768 x 128 file size')
    if data[size:] != (b'bullet' * 11)[:len(data) - size]:
        raise ValueError('invalid Bullet padding')
    digest = hashlib.sha256(data).hexdigest().upper()
    # OpenBench downloads files as Networks/<8 hex digits>.
    if re.fullmatch(r'[0-9a-fA-F]{8}', path.name) and digest[:8] != path.name.upper():
        raise ValueError('network does not match the OpenBench ID')
    weights = iter(struct.unpack_from(f'<{size // 2}h', data))

    def vector(count):
        return '(' + ','.join(str(next(weights)) for _ in range(count)) + ')'

    rows = ',\n'.join(vector(hidden) for _ in range(features))
    return (f"const EmbeddedDigest = '{digest}';\n"
            f"  EmbeddedNet: TAtomicNetwork = (\n    InputWeights: (\n{rows});\n"
            f"    InputBias: {vector(hidden)};\n    OutputWeights: {vector(2 * hidden)};\n"
            f"    OutputBias: {next(weights)});\n")


if __name__ == '__main__':
    Path('booot_embedded.inc').write_text(render(Path(sys.argv[1])), encoding='ascii')

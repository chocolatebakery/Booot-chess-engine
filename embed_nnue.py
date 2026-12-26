"""Generate a Pascal typed constant from a Bullet Chess768 x 128 network."""
import hashlib
from pathlib import Path
import re
import struct
import sys


def check_i16(weights, features, hidden):
    """Same bounds as AtomicNNFitsI16. The engine would refuse to start."""
    output = weights[(features + 1) * hidden:(features + 3) * hidden]
    if max(map(abs, output)) > 127:
        raise ValueError('output weights exceed 127: build with NNUE_I16=0')
    for h in range(hidden):
        columns = [[weights[(piece * 64 + sq) * hidden + h] for piece in range(12)] for sq in range(64)]
        bias = abs(weights[features * hidden + h])
        # At most 32 pieces, each on its own square.
        top = bias + sum(sorted((max(0, *c) for c in columns), reverse=True)[:32])
        bottom = bias + sum(sorted((max(0, -min(c)) for c in columns), reverse=True)[:32])
        if max(top, bottom) > 32767:
            raise ValueError('accumulator exceeds 16 bits: build with NNUE_I16=0')


def render(path, i16=False):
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
    values = struct.unpack_from(f'<{size // 2}h', data)
    if i16:
        check_i16(values, features, hidden)
    weights = iter(values)

    def vector(count):
        return '(' + ','.join(str(next(weights)) for _ in range(count)) + ')'

    rows = ',\n'.join(vector(hidden) for _ in range(features))
    return (f"const EmbeddedDigest = '{digest}';\n"
            f"  EmbeddedNet: TAtomicNetwork = (\n    InputWeights: (\n{rows});\n"
            f"    InputBias: {vector(hidden)};\n    OutputWeights: {vector(2 * hidden)};\n"
            f"    OutputBias: {next(weights)});\n")


if __name__ == '__main__':
    Path('booot_embedded.inc').write_text(render(Path(sys.argv[1]), '--i16' in sys.argv[2:]), encoding='ascii')

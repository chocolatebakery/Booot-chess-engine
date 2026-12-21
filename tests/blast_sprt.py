"""Local BlastWin SPRT. Reuse the project's pentanomial model and Fairy checks."""
import argparse
from collections import defaultdict
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import chess.pgn
import chess.variant

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'weather-factory'))
from atomic_pentanomial import evaluate
from grouped_tt_sprt import DEFAULT_CUTE, FAIRY, check_log, sha

BASE = ROOT / 'build/search_blast'
ON, OFF = 'WinOn', 'WinOff'
TC = '5+0.1'
COMMON = dict(Threads=1, Hash=16, SearchMode='atomic', LMR='true', BoootLMR='true',
              QuietHistory='true', KillerMoves='false', BlastLMR='false', BlastQ='false')


def games(path):
    with path.open(encoding='utf-8-sig') as source:
        while (game := chess.pgn.read_game(source)) is not None:
            if game.errors or not isinstance(game.board(), chess.variant.AtomicBoard):
                raise ValueError(f'Bad Atomic PGN in {path}')
            yield game


def validate_log(text, net, n):
    finished = re.findall(r'^Finished game (\d+) ', text, re.M)
    if 'Finished match' not in text or sorted(map(int, finished)) != list(range(1, 2*n+1)):
        raise ValueError('Incomplete batch')
    if re.search('loses on time|time forfeit|timeout|connection stall|crash|disconnect|NNUE failed', text, re.I):
        raise ValueError('Clock or engine failure. Inspect batch before continuing.')
    workers = defaultdict(dict)
    for who, idx, option, value in re.findall(r'>(WinOn|WinOff)\((\d+)\): setoption name (\w+) value (.+)', text):
        workers[(who, idx)][option] = value.strip()
    if {w[0] for w in workers} != {ON, OFF}:
        raise ValueError('Missing UCI options')
    for (who, idx), options in workers.items():
        expected = dict(COMMON, BlastWin=str(who == ON).lower(), EvalFile=str(net), UCI_Variant='atomic')
        for key, value in expected.items():
            if options.get(key) != str(value):
                raise ValueError(f'{who}({idx}) unexpected {key}: {options.get(key)}')
        if f'<{who}({idx}): info string NNUE loaded {net}' not in text:
            raise ValueError(f'Unconfirmed NNUE for {who}({idx})')


def validate_games(path, openings):
    pairs = defaultdict(list)
    for game in games(path):
        h = game.headers
        rnd, white, black = int(h['Round']), h['White'], h['Black']
        if not 1 <= rnd <= len(openings) or {white, black} != {ON, OFF} or h['TimeControl'] != TC:
            raise ValueError(f'Unexpected pairing or clock in {path}')
        moves = list(game.mainline_moves())
        if game.board().fen() != openings[rnd-1].board().fen() or moves[:8] != list(openings[rnd-1].mainline_moves()):
            raise ValueError(f'Wrong opening in round {rnd}')
        nodes = list(game.mainline())
        if any('book' not in x.comment for x in nodes[:8]) or any('book' in x.comment for x in nodes[8:]):
            raise ValueError(f'Opening length mismatch in round {rnd}')
        board = game.board()
        for move in moves:
            if move not in board.legal_moves:
                raise ValueError(f'Illegal move in round {rnd}: {move}')
            board.push(move)
        outcome = board.outcome(claim_draw=False)
        if outcome and outcome.result() != h['Result']:
            raise ValueError(f'Terminal result disagreement in round {rnd}: {board.fen()}')
        score = {'1-0': 1, '1/2-1/2': .5, '0-1': 0}[h['Result']]
        pairs[rnd].append(dict(white=white, black=black, result=h['Result'], terminal=outcome is not None,
                               fen=board.fen(en_passant='fen'), score=score if white == ON else 1-score))
    for rnd in range(1, len(openings)+1):
        if len(pairs[rnd]) != 2 or {x['white'] for x in pairs[rnd]} != {ON, OFF}:
            raise ValueError(f'Missing reversed pair in round {rnd}')
    return pairs


def audit_forced_losses(text, pairs, fairy):
    """Keep a disputed loss only if every legal move permits immediate explosion."""
    disputed = []
    pattern = (r'^Finished game (\d+) \((WinOn|WinOff) vs (WinOn|WinOff)\): '
               r'(1-0|0-1) \{(White|Black) makes an illegal move: ([a-h][1-8][a-h][1-8][qrbn]?)\}$')
    for match in re.finditer(pattern, text, re.M):
        number, white, black, result, side, move = match.groups()
        game, = [g for g in pairs[(int(number)+1)//2] if g['white'] == white and g['black'] == black]
        board = chess.variant.AtomicBoard(game['fen'])
        if (game['terminal'] or game['result'] != result or board.turn != (side == 'White')
                or result != ('0-1' if board.turn else '1-0')):
            raise ValueError(match.group())
        # Compare the complete legal lists, including promotions, in both engines.
        def legal():
            commands = ('uci\nsetoption name UCI_Variant value atomic\nisready\n'
                        f'position fen {board.fen(en_passant="fen")}\ngo perft 1\nquit\n')
            log = subprocess.run([str(fairy)], input=commands, capture_output=True,
                                 text=True, timeout=10, check=True).stdout
            found = set(re.findall(r'^([a-h][1-8][a-h][1-8][qrbn]?): 1$', log, re.M))
            if found != {m.uci() for m in board.legal_moves} or f'Nodes searched: {len(found)}\n' not in log:
                raise ValueError(f'Fairy disagreement: {board.fen()}')
            return found

        choices = legal()
        if move not in choices:
            raise ValueError(match.group())
        replies = {}
        for choice in sorted(choices):
            board.push_uci(choice)
            if board.is_game_over(claim_draw=True):
                raise ValueError(f'Alternative result after {choice}')
            candidates = legal()
            for capture in list(board.generate_legal_captures()):
                board.push(capture)
                wins = board.is_variant_loss()
                board.pop()
                if wins and capture.uci() in candidates:
                    replies[choice] = capture.uci()
                    break
            if choice not in replies:
                raise ValueError(f'No forced loss after {choice}')
            board.pop()
        disputed.append(dict(game=int(number), fen=game['fen'], result=result, move=move,
                             winning_replies=replies))
    # All other issues, including 0000, go through the existing strict checks.
    return disputed, check_log(re.sub(pattern, '', text, flags=re.M), pairs, fairy)


def save(path, data):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data, indent=2) + '\n', encoding='utf8')
    tmp.replace(path)


def launch(paths, batch, prefix, concurrency):
    book, pgn, log = [prefix.with_suffix(ext) for ext in ('.openings.pgn', '.pgn', '.log')]
    with book.open('x', encoding='utf8') as f:
        for game in batch:
            print(game, file=f, end='\n\n')
    cmd = [str(paths['cute']), '-debug', '-variant', 'atomic', '-openings', f'file={book}',
           'format=pgn', 'order=sequential', 'plies=8', '-repeat', '-games', '2',
           '-rounds', str(len(batch)), '-concurrency', str(concurrency), '-recover',
           '-engine', 'name='+ON, 'cmd='+str(paths['engine']), 'option.BlastWin=true',
           '-engine', 'name='+OFF, 'cmd='+str(paths['engine']), 'option.BlastWin=false',
           '-each', 'proto=uci', 'tc='+TC, *[f'option.{k}={v}' for k,v in COMMON.items()],
           'option.EvalFile='+str(paths['net']), '-pgnout', str(pgn)]
    prefix.with_suffix('.cmd.txt').write_text(subprocess.list2cmdline(cmd), encoding='utf8')
    with log.open('xb') as f:
        subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, check=True,
                       creationflags=subprocess.BELOW_NORMAL_PRIORITY_CLASS if os.name == 'nt' else 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--concurrency', type=int, default=6)
    parser.add_argument('--resume', action='store_true')
    args = parser.parse_args()
    if not 1 <= args.concurrency <= 12:
        parser.error('Use 1 to 12 concurrent games')
    out = args.output.resolve()
    paths = dict(cute=DEFAULT_CUTE, net=ROOT/'build/atomic_grouped_tt/gen00_v17.nnue',
                 engine=BASE/'candidate/booot_atomic.exe', book=BASE/'lichess-604.pgn',
                 fairy=FAIRY, runner=Path(__file__).resolve(),
                 checks=ROOT/'weather-factory/grouped_tt_sprt.py',
                 model=ROOT/'weather-factory/atomic_pentanomial.py')
    hashes = {k:sha(p) for k,p in paths.items()}
    if hashes['net'] != '04b2f8d9d9a902af6634fc5b9d354b21823b960c69d320d9c11ec2dfad22fdc7':
        raise ValueError('Expected v17')
    book = list(games(paths['book']))
    if len(book) != 604 or len({tuple(g.end().board().fen().split()[:4]) for g in book}) != 604:
        raise ValueError('Expected the 604 distinct openings, last four for smoke only')
    manifest = dict(paths={k:str(p) for k,p in paths.items()}, sha256=hashes, tc=TC, common=COMMON,
                    candidate='BlastWin=true', baseline='BlastWin=false', max_pairs=600, batch_pairs=30,
                    concurrency=args.concurrency, elo0=0, elo1=10, alpha=.05, beta=.05,
                    model='logistic pentanomial', boundary_check='after each complete batch',
                    limit='inconclusive_max_pairs', openings='first 600, 8 plies, reversed colours')
    if args.resume:
        original = json.loads((out/'manifest.json').read_text())
        revision = out/'manifest-forced-loss.json'
        if original != manifest and original['sha256']['runner'] == '6eeeee250acfb4000b874377f90c27b1e4c8aee452fad5abf5449bd6e76320af':
            # Recorded batch 5 exposed a Cute Chess adjudication issue. Keep
            # the original manifest and require every other input to match.
            original['sha256']['runner'] = hashes['runner']
            if original == manifest and not revision.exists():
                save(revision, manifest)
            if original == manifest:
                original = json.loads(revision.read_text())
        if original != manifest:
            raise ValueError('Changed inputs or parameters')
    else:
        out.mkdir(parents=True)
        save(out/'manifest.json',manifest)
    counts = [0]*5
    by_colour = {'white':[0]*3, 'black':[0]*3}
    anomalies = []
    forced = []
    for offset in range(0, 600, 30):
        batch = book[offset:offset+30]
        prefix = out / f'batch-{1+offset//30:04d}'
        if not prefix.with_suffix('.log').exists():
            print(f'{prefix.name} | {offset}/600 pairs', flush=True)
            launch(paths, batch, prefix, args.concurrency)
        if any(sha(p) != hashes[k] for k,p in paths.items()):
            raise ValueError('Changed input during match')
        text = prefix.with_suffix('.log').read_text(encoding='utf8', errors='replace')
        validate_log(text, paths['net'], len(batch))
        pairs = validate_games(prefix.with_suffix('.pgn'), batch)
        losses, zeros = audit_forced_losses(text, pairs, paths['fairy'])
        forced.extend(dict(batch=prefix.name, **x) for x in losses)
        anomalies.extend(dict(batch=prefix.name, **x) for x in zeros)
        for games_in_pair in pairs.values():
            counts[round(2*sum(g['score'] for g in games_in_pair))] += 1
            for g in games_in_pair:
                by_colour['white' if g['white']==ON else 'black'][round(2-2*g['score'])] += 1
        result = dict(pairs=sum(counts), games=2*sum(counts), pentanomial=counts,
                      win_on_wdl=by_colour, verified_0000=anomalies, verified_forced_losses=forced,
                      **evaluate(counts, 0, 10, .05, .05))
        if sum(counts) == 600 and result['decision'] == 'continue':
            result['decision'] = 'inconclusive_max_pairs'
        if prefix.with_suffix('.json').exists():
            previous = json.loads(prefix.with_suffix('.json').read_text())
            previous.setdefault('verified_forced_losses', [])
            if previous != result:
                raise ValueError(f'Changed result at {prefix}')
            if result['decision'] != 'continue':
                save(out/'result.json', result)
                break
            continue
        save(prefix.with_suffix('.json'), result)
        save(out/'result.json', result)
        print(json.dumps({k:v for k,v in result.items() if not k.startswith('verified_')}), flush=True)
        if result['decision'] != 'continue':
            break


if __name__ == '__main__':
    main()

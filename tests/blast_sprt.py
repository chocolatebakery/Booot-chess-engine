"""Local paired search SPRT with pinned networks and Fairy adjudication checks."""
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
NAMES = {'BlastWin': ('WinOn', 'WinOff'), 'ReversibleTT': ('TTOn', 'TTOff'),
         'PersistentTT': ('PersistOn', 'PersistOff'), 'NullMovePruning': ('NmpOn', 'NmpOff'),
         'BoootTime': ('TimeOn', 'TimeOff'), 'BoootTTMove': ('MoveOn', 'MoveOff'),
         'BoootSingular': ('SingularOn', 'SingularOff'),
         'BoootCorrection': ('CorrectionOn', 'CorrectionOff'),
         'BoootProbCut': ('ProbCutOn', 'ProbCutOff'),
         'Threads': ('SixThreads', 'OneThread')}
TC = '5+0.1'
COMMON = dict(Threads=1, Hash=16, SearchMode='atomic', LMR='true', BoootLMR='true',
              QuietHistory='true', KillerMoves='false', BlastLMR='false', BlastQ='false')


def setting(option, enabled):
    if option == 'Threads':
        return '6' if enabled else '1'
    if option in ('NullMovePruning', 'BoootSingular', 'BoootCorrection', 'BoootProbCut'):
        return 'on' if enabled else 'off'
    return str(enabled).lower()


def common(option):
    if option == 'Threads':
        options = dict(common('BoootProbCut'), BoootProbCut='off')
        del options['Threads']
        return options
    if option == 'BoootProbCut':
        return dict(common('BoootCorrection'), BoootCorrection='off')
    if option == 'BoootCorrection':
        return dict(common('BoootSingular'), BoootSingular='off')
    if option == 'BoootSingular':
        return dict(common('BoootTTMove'), BoootTTMove='false')
    if option == 'BoootTTMove':
        return dict(common('BoootTime'), BoootTime='true', BoootIIR='off')
    if option == 'BoootTime':
        return dict(common('NullMovePruning'), NullMovePruning='off', LateMovePruning='off',
                    FutilityPruning='off', DeltaPruning='off', Aspiration='true',
                    AspirationFailHighReduction='false')
    if option == 'NullMovePruning':
        return dict(COMMON, BlastWin='false', GroupedTT='false', ReversibleTT='false',
                    PersistentTT='false', DeeperTT='off', ReverseFutility='false',
                    MateDistancePruning='false', BoootImproving='false', SearchDiagnostics='false')
    if option == 'PersistentTT':
        return dict(COMMON, BlastWin='false', GroupedTT='false', ReversibleTT='false', DeeperTT='off')
    return dict(COMMON, BlastWin='false', GroupedTT='false') if option == 'ReversibleTT' else COMMON


def games(path):
    with path.open(encoding='utf-8-sig') as source:
        while (game := chess.pgn.read_game(source)) is not None:
            if game.errors or not isinstance(game.board(), chess.variant.AtomicBoard):
                raise ValueError(f'Bad Atomic PGN in {path}')
            yield game


def validate_log(text, net, n, option='BlastWin'):
    finished = re.findall(r'^Finished game (\d+) ', text, re.M)
    if 'Finished match' not in text or sorted(map(int, finished)) != list(range(1, 2*n+1)):
        raise ValueError('Incomplete batch')
    if re.search('loses on time|time forfeit|timeout|connection stall|crash|disconnect|NNUE failed', text, re.I):
        raise ValueError('Clock or engine failure. Inspect batch before continuing.')
    workers = defaultdict(dict)
    on, off = NAMES[option]
    for who, idx, key, value in re.findall(r'>(\w+)\((\d+)\): setoption name (\w+) value (.+)', text):
        opts = workers[(who, idx)]
        if opts.setdefault(key, value.strip()) != value.strip():
            raise ValueError(f'{who}({idx}) changed {key} during play')
    if {w[0] for w in workers} != {on, off}:
        raise ValueError('Missing UCI options')
    if set(re.findall(r'>(\w+)\((\d+)\): go ', text)) != set(workers):
        raise ValueError('Inconsistent UCI worker list')
    loaded = defaultdict(set)
    for who, idx, path in re.findall(r'<(\w+)\((\d+)\): info string NNUE loaded (.+)$', text, re.M):
        loaded[(who, idx)].add(path.strip())
    for (who, idx), options in workers.items():
        expected = dict(common(option), EvalFile=str(net), UCI_Variant='atomic')
        expected[option] = setting(option, who == on)
        for key, value in expected.items():
            if options.get(key) != str(value):
                raise ValueError(f'{who}({idx}) unexpected {key}: {options.get(key)}')
        if loaded[(who, idx)] != {str(net)}:
            raise ValueError(f'Unconfirmed NNUE for {who}({idx})')


def validate_games(path, openings, option='BlastWin'):
    on, off = NAMES[option]
    pairs = defaultdict(list)
    for game in games(path):
        h = game.headers
        rnd, white, black = int(h['Round']), h['White'], h['Black']
        if not 1 <= rnd <= len(openings) or {white, black} != {on, off} or h['TimeControl'] != TC:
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
        pairs[rnd].append(dict(white=white, black=black, result=h['Result'], terminal=outcome is not None, board=board,
                               fen=board.fen(en_passant='fen'), score=score if white == on else 1-score))
    for rnd in range(1, len(openings)+1):
        if len(pairs[rnd]) != 2 or {x['white'] for x in pairs[rnd]} != {on, off}:
            raise ValueError(f'Missing reversed pair in round {rnd}')
    return pairs


def check_results(text, pairs):
    results = re.findall(r'^Finished game (\d+) \((\w+) vs (\w+)\): (\S+) ', text, re.M)
    observed = {((int(n)+1)//2, w, b): r for n, w, b, r in results}
    expected = {(rnd, g['white'], g['black']): g['result'] for rnd, pair in pairs.items() for g in pair}
    if observed != expected:
        raise ValueError('PGN and log results differ')


def prove_loss(board, disputed_move, fairy):
    """Prove a loss against every defence. Quiet attacking moves are witnesses only."""
    # The second witness comes from the f6f5 adjudication in TT-2. Unknown
    # positions still require an immediate explosion against every legal move.
    hints = ()
    if board.fen() == 'r5kr/p2Rn1pp/5p2/1pp5/8/3BBP2/P5PP/2K4R b - - 3 17':
        hints = ('d3h7', 'e3h6', 'h6g7', 'e3f4', 'f4e5', 'd7d8')
    legal = {}

    def moves():
        fen = board.fen(en_passant='fen')
        if fen not in legal:
            legal[fen] = {m.uci() for m in board.legal_moves}
        return legal[fen]

    def attack(depth):
        if board.is_game_over(claim_draw=True):
            return None
        choices = moves()
        for m in list(board.generate_legal_captures()):
            board.push(m)
            wins = board.is_variant_loss()
            board.pop()
            if wins and m.uci() in choices:
                return {m.uci(): {}}
        if depth > 1:
            for hint in hints:
                if hint in choices:
                    board.push_uci(hint)
                    subtree = defend(depth - 1)
                    board.pop()
                    if subtree:
                        return {hint: subtree}
        return None

    def defend(depth):
        if board.is_game_over(claim_draw=True):
            return None
        subtree = {}
        for choice in sorted(moves()):
            board.push_uci(choice)
            response = attack(depth)
            board.pop()
            if not response:
                return None
            subtree[choice] = response
        return subtree

    if disputed_move not in moves():
        raise ValueError(f'Illegal move: {disputed_move}')
    tree = defend(4 if hints else 1)
    if not tree:
        raise ValueError(f'No forced loss proved for {board.fen()}')

    # Cross-check every explored nonterminal position, not just the PV.
    commands = 'uci\nsetoption name UCI_Variant value atomic\nisready\n'
    commands += ''.join(f'position fen {fen}\ngo perft 1\n' for fen in legal)
    log = subprocess.run([str(fairy)], input=commands+'quit\n', capture_output=True,
                         text=True, timeout=30, check=True).stdout
    reports = re.split(r'^Nodes searched: (\d+)\s*$', log, flags=re.M)
    if len(reports) != 2*len(legal)+1:
        raise ValueError('Incomplete Fairy legal-move verification')
    for (fen, expected), body, count in zip(legal.items(), reports[:-1:2], reports[1::2], strict=True):
        found = set(re.findall(r'^([a-h][1-8][a-h][1-8][qrbn]?): 1$', body, re.M))
        if found != expected or int(count) != len(expected):
            raise ValueError(f'Fairy disagreement: {fen}')
    return tree


def audit_forced_losses(text, pairs, fairy):
    """Keep a disputed loss only if a forced explosion is proved against every defence."""
    disputed = []
    pattern = (r'^Finished game (\d+) \((\w+) vs (\w+)\): '
               r'(1-0|0-1) \{(White|Black) makes an illegal move: ([a-h][1-8][a-h][1-8][qrbn]?)\}$')
    for match in re.finditer(pattern, text, re.M):
        number, white, black, result, side, move = match.groups()
        game, = [g for g in pairs[(int(number)+1)//2] if g['white'] == white and g['black'] == black]
        board = game['board'].copy() if 'board' in game else chess.variant.AtomicBoard(game['fen'])
        if (game['terminal'] or game['result'] != result or board.turn != (side == 'White')
                or result != ('0-1' if board.turn else '1-0')):
            raise ValueError(match.group())
        tree = prove_loss(board, move, fairy)
        record = dict(game=int(number), fen=game['fen'], result=result, move=move,
                      winning_replies={m: next(iter(reply)) for m, reply in tree.items()})
        if any(next(iter(reply.values())) for reply in tree.values()):
            record['proof'] = tree
        disputed.append(record)
    # All other issues, including 0000, go through the existing strict checks.
    return disputed, check_log(re.sub(pattern, '', text, flags=re.M), pairs, fairy)


def save(path, data):
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(data, indent=2) + '\n', encoding='utf8')
    tmp.replace(path)


def launch(paths, batch, prefix, concurrency, option='BlastWin'):
    on, off = NAMES[option]
    book, pgn, log = [prefix.with_suffix(ext) for ext in ('.openings.pgn', '.pgn', '.log')]
    with book.open('x', encoding='utf8') as f:
        for game in batch:
            print(game, file=f, end='\n\n')
    cmd = [str(paths['cute']), '-debug', '-variant', 'atomic', '-openings', f'file={book}',
           'format=pgn', 'order=sequential', 'plies=8', '-repeat', '-games', '2',
           '-rounds', str(len(batch)), '-concurrency', str(concurrency), '-recover',
           '-engine', 'name='+on, 'cmd='+str(paths['engine']), f'option.{option}={setting(option, True)}',
           '-engine', 'name='+off, 'cmd='+str(paths['engine']), f'option.{option}={setting(option, False)}',
           '-each', 'proto=uci', 'tc='+TC, *[f'option.{k}={v}' for k,v in common(option).items()],
           'option.EvalFile='+str(paths['net']), '-pgnout', str(pgn)]
    prefix.with_suffix('.cmd.txt').write_text(subprocess.list2cmdline(cmd), encoding='utf8')
    with log.open('xb') as f:
        subprocess.run(cmd, stdout=f, stderr=subprocess.STDOUT, check=True,
                       creationflags=subprocess.BELOW_NORMAL_PRIORITY_CLASS if os.name == 'nt' else 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--option', choices=NAMES, default='BlastWin')
    parser.add_argument('--smoke', action='store_true', help='Use only the last four reserved pairs')
    parser.add_argument('--concurrency', type=int)
    parser.add_argument('--resume', action='store_true')
    args = parser.parse_args()
    parallel = args.option == 'Threads'
    if args.concurrency is None:
        args.concurrency = 1 if parallel else 6
    if parallel and args.concurrency != 1:
        parser.error('Use one game at a time for the 6 vs 1 thread comparison')
    max_pairs = 120 if parallel else 600
    elo1 = 30 if parallel else 10
    if not 1 <= args.concurrency <= 12:
        parser.error('Use 1 to 12 concurrent games')
    out = args.output.resolve()
    option = args.option
    on, _ = NAMES[option]
    paths = dict(cute=DEFAULT_CUTE, net=ROOT/'build/atomic_grouped_tt/gen00_v17.nnue',
                 engine=BASE/'candidate/booot_atomic.exe', book=BASE/'lichess-604.pgn',
                 fairy=FAIRY, runner=Path(__file__).resolve(),
                 checks=ROOT/'weather-factory/grouped_tt_sprt.py',
                 model=ROOT/'weather-factory/atomic_pentanomial.py')
    if option == 'ReversibleTT':
        paths['engine'] = ROOT/'build/search_tt2/release/booot_atomic.exe'
    elif option == 'PersistentTT':
        paths['engine'] = ROOT/'build/search_tt4/candidate/booot_atomic.exe'
    elif option == 'NullMovePruning':
        paths['engine'] = ROOT/'build/search_nmp/release/booot_atomic.exe'
    elif option == 'BoootTime':
        paths['engine'] = ROOT/'build/search_time/release/booot_atomic.exe'
    elif option == 'BoootTTMove':
        paths['engine'] = ROOT/'build/search_ttmove/release/booot_atomic.exe'
    elif option == 'BoootSingular':
        paths['engine'] = ROOT/'build/search_singular/candidate/booot_atomic.exe'
    elif option == 'BoootCorrection':
        paths['engine'] = ROOT/'build/search_correction/candidate/booot_atomic.exe'
        paths['net'] = ROOT/'nets/gen01_v00.nnue'
    elif option in ('BoootProbCut', 'Threads'):
        paths['engine'] = ROOT/'build/search_probcut/candidate/booot_atomic.exe'
        paths['net'] = ROOT/'nets/gen01_v00.nnue'
    hashes = {k:sha(p) for k,p in paths.items()}
    if option in ('BoootProbCut', 'Threads') and hashes['engine'] != 'b656fb8fc5a20f0691e0513d3d08c417fc25b3c1bfc32adc3641831d49ddcebb':
        raise ValueError('Expected BoootProbCut candidate')
    if option == 'BoootCorrection' and hashes['engine'] != 'b54b5da22fe94003f5e92204b9f0cf7572040e0aa58c6d967fa3af19bc49a60c':
        raise ValueError('Expected BoootCorrection candidate')
    if option == 'BoootSingular' and hashes['engine'] != 'c0affe435f11c1f433a12c7b7c581f9896a14ef96ad590e927d958ec7c11c59a':
        raise ValueError('Expected BoootSingular candidate')
    if option == 'BoootTTMove' and hashes['engine'] != '03a5b9abea0d7ea2a5d1ae8bb79448eb1989a5df364b6bf924aa815a01f6e4b3':
        raise ValueError('Expected BoootTTMove candidate')
    if option == 'BoootTime' and hashes['engine'] != '2169a5acd278be9f6509e38cbe6ea63456a712f244e2adc2f378072b73d34a39':
        raise ValueError('Expected BoootTime candidate')
    if option == 'NullMovePruning' and hashes['engine'] != 'b197543efb1eefd0f4e238266e4ff1a3fa49458b7292cf64fab0cb4ca1f233da':
        raise ValueError('Expected NMP candidate')
    if option == 'PersistentTT' and hashes['engine'] != 'b103f87036468decb267820ef7f38f498b88aa09c52739c0c1eb114899c056ae':
        raise ValueError('Expected TT-4 candidate')
    if option == 'ReversibleTT' and hashes['engine'] != '8cf3f381f9a84e705f24a97cbccc8056052e83f83e73bdc3946a33cc70c98d2f':
        raise ValueError('Expected TT-2 release')
    if hashes['book'] != 'd4bdc7ff74ec58bff06ddf6d541e62990d9daf98152c4b574e4fbf1c4305f256':
        raise ValueError('Unexpected opening book')
    if option in ('BoootCorrection', 'BoootProbCut', 'Threads'):
        if hashes['net'] != 'd79ee2299cfe36e4414994c40df470a97da780eaab4e5aa31eb505e2e07af31c':
            raise ValueError('Expected Gen01 v00')
    elif hashes['net'] != '04b2f8d9d9a902af6634fc5b9d354b21823b960c69d320d9c11ec2dfad22fdc7':
        raise ValueError('Expected v17')
    book = list(games(paths['book']))
    if len(book) != 604 or len({tuple(g.end().board().fen().split()[:4]) for g in book}) != 604:
        raise ValueError('Expected the 604 distinct openings, last four for smoke only')
    book = book[600:] if args.smoke else book[:max_pairs]
    manifest = dict(paths={k:str(p) for k,p in paths.items()}, sha256=hashes, tc=TC, common=common(option),
                    candidate=option+'='+setting(option, True), baseline=option+'='+setting(option, False),
                    max_pairs=len(book), batch_pairs=min(30,len(book)),
                    concurrency=args.concurrency, elo0=0, elo1=elo1, alpha=.05, beta=.05,
                    model='logistic pentanomial', boundary_check='after each complete batch',
                    limit='inconclusive_max_pairs', openings=f'first {max_pairs}, 8 plies, reversed colours')
    if args.smoke:
        manifest.update(openings='last 4, smoke only', limit='smoke')
    if args.resume:
        original = json.loads((out/'manifest.json').read_text())
        # The TT-2 batch 7 adjudication required a deeper proof. Only this
        # validator revision may change. Preserve the pre-match manifest.
        if (option == 'ReversibleTT' and original['sha256']['runner'] ==
                'd1cedb6b004bf7d37d86d0f7fe4c7868a71817039e7c10f9a32cba0a72531f4b'):
            revised = out/'manifest-mate.json'
            original['sha256']['runner'] = hashes['runner']
            if original == manifest:
                if not revised.exists():
                    save(revised, manifest)
                original = json.loads(revised.read_text())
        # Allow replay of the completed TT-2 match with its original validator
        # hash. Never extend a run with a changed script or rewrite its manifest.
        if (option == 'ReversibleTT' and original['sha256']['runner'] ==
                '08b6eeabc8baf78f891cbe87c25c3d63e89887c671270ea894b6a997eb4fbaca'
                and (out/'result.json').is_file() and all(
                    (out/f'batch-{i:04d}.log').is_file() and (out/f'batch-{i:04d}.json').is_file()
                    for i in range(1, 21))):
            original['sha256']['runner'] = hashes['runner']
        if original != manifest:
            raise ValueError('Changed inputs or parameters')
    else:
        out.mkdir(parents=True)
        save(out/'manifest.json',manifest)
    counts = [0]*5
    by_colour = {'white':[0]*3, 'black':[0]*3}
    anomalies = []
    forced = []
    for offset in range(0, len(book), 30):
        batch = book[offset:offset+30]
        prefix = out / f'batch-{1+offset//30:04d}'
        if not prefix.with_suffix('.log').exists():
            print(f'{prefix.name} | {offset}/{len(book)} pairs', flush=True)
            launch(paths, batch, prefix, args.concurrency, option)
        if any(sha(p) != hashes[k] for k,p in paths.items()):
            raise ValueError('Changed input during match')
        text = prefix.with_suffix('.log').read_text(encoding='utf8', errors='replace')
        validate_log(text, paths['net'], len(batch), option)
        pairs = validate_games(prefix.with_suffix('.pgn'), batch, option)
        check_results(text, pairs)
        losses, zeros = audit_forced_losses(text, pairs, paths['fairy'])
        forced.extend(dict(batch=prefix.name, **x) for x in losses)
        anomalies.extend(dict(batch=prefix.name, **x) for x in zeros)
        for games_in_pair in pairs.values():
            counts[round(2*sum(g['score'] for g in games_in_pair))] += 1
            for g in games_in_pair:
                by_colour['white' if g['white']==on else 'black'][round(2-2*g['score'])] += 1
        result = dict(pairs=sum(counts), games=2*sum(counts), pentanomial=counts,
                      win_on_wdl=by_colour, verified_0000=anomalies, verified_forced_losses=forced,
                      **evaluate(counts, 0, elo1, .05, .05))
        if args.smoke:
            result['decision'] = 'smoke'
        elif sum(counts) == len(book) and result['decision'] == 'continue':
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

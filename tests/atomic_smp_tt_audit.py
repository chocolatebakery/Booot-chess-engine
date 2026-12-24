"""Observe foreign TT scores in an isolated BoootSMP build. Never use for NPS."""
import argparse
from collections import Counter
import json
from pathlib import Path

from atomic_mate_probe import mates
from atomic_parallel_probe import NET, Session, positions, sha
from atomic_pool_probe import fields
from atomic_search_cost import EXE, SRC, build
from atomic_smp_probe import audit


def compile_probe(out, *, observe=True, fixed=False):
    source = out / 'source'
    source.mkdir(parents=True)
    for glob in ('*.pas', '*.dpr'):
        for path in SRC.glob(glob):
            (source / path.name).write_bytes(path.read_bytes())

    def edit(unit, changes):
        path = source / f'uAtomic{unit}.pas'
        text = path.read_text(encoding='utf-8-sig')
        for old, new in changes:
            if text.count(old) != 1:
                raise ValueError(f'Unexpected marker in {unit}: {old}')
            text = text.replace(old, new)
        path.write_text(text, encoding='utf8')

    if fixed:
        # Fixed depth only. Remove scheduling effects from *both* controls:
        # ignore live move hints and let every helper finish its last iteration.
        edit('SearchAdvanced', [
            ('\nimplementation\n', '''
var VisitDigest: array[0..63] of QWord;
implementation
'''),
            ('orderingMove := state.SMP^.Hints.Suggest(board.Key, state.SMP^.Index);',
             'orderingMove := 0;'),
            ('  Inc(state.Nodes);', '''  Inc(state.Nodes);
  if state.SMP <> nil then
    with state.SMP^ do VisitDigest[Index] :=
      ((VisitDigest[Index] shl 9) or (VisitDigest[Index] shr 55)) xor QWord(board.Key)
      xor (QWord(depth) shl 32) xor (QWord(alpha) shl 16) xor QWord(beta);''')])
        edit('Uci', [
            ('      FSMP.Hints := TSMPHints.Create;',
             '      FillChar(VisitDigest, SizeOf(VisitDigest), 0);\n      FSMP.Hints := TSMPHints.Create;'),
            ('        for i := 1 to started do FHelpers[i].Terminate;', ''),
            ('        w := FHelpers[i];', '''        w := FHelpers[i];
        SendLine('info string digest ' + IntToStr(i) + ' ' + IntToHex(VisitDigest[i], 16));''')])
    if observe:
        pascal = Path(__file__).with_name('smp_tt_audit.inc').read_text(encoding='utf8')
        edit('SearchAdvanced', [
            ('\nimplementation\n', '''
procedure ResetShadow;
function ShadowReport(id: integer): string;
function ShadowSample(id: integer): string;
implementation
'''),
            ('function ProbeScore(', pascal + '\nfunction ProbeScore('),
            ('  else entry^.Bound := 1;\nend;', '''  else entry^.Bound := 1;
  PublishShadow(state, entry^);
end;'''),
            ('    probCandidate: boolean;', '    probCandidate: boolean; mark: TShadowMark;'),
            ('  if ProbeScore(board, depth, ply, alpha, beta, state, value) then Exit(value);',
             '''  if ProbeScore(board, depth, ply, alpha, beta, state, value) then Exit(value);
  ObserveShadow(board, state, depth, ply, alpha, beta, mark);
  try'''),
            ('\nend;\n\nfunction AtomicAdvancedSearch(var board:', '''
  finally
    if mark.Active then CheckShadow(state, mark, board.Key, ply, Result);
  end;
end;

function AtomicAdvancedSearch(var board:'''),
            ('  InitBoootLMR;', '''  InitBoootLMR;
  for ShadowLockIndex := 0 to High(ShadowLocks) do InitCriticalSection(ShadowLocks[ShadowLockIndex]);
finalization
  for ShadowLockIndex := 0 to High(ShadowLocks) do DoneCriticalSection(ShadowLocks[ShadowLockIndex]);''')])
        edit('Uci', [
            ('      FSMP.Hints := TSMPHints.Create;',
             '      ResetShadow;\n      FSMP.Hints := TSMPHints.Create;'),
            ('        w := FHelpers[i];', '''        w := FHelpers[i];
        SendLine(ShadowReport(i));
        if ShadowSample(i) <> '' then
          SendLine('info string conflict reader ' + IntToStr(i) + ShadowSample(i));''')])
    build(source, out / 'bin', False)
    return out / 'bin' / EXE


def check_row(row):
    smp = audit(row)
    workers = [fields({'log': [s]}, 'info string smpworker ')
               for s in row['log'] if s.startswith('info string smpworker ')]
    stats = [fields({'log': [s]}, 'info string shadow ')
             for s in row['log'] if s.startswith('info string shadow ')]
    if len(stats) != smp['workers']:
        raise ValueError('missing statistics')
    total = Counter()
    for w, c in zip(workers, stats, strict=True):
        checked = c['exact'] + c['lower'] + c['upper']
        rejected = sum(c[k] for k in ('history', 'rule', 'config', 'depth', 'mateband', 'bound'))
        if (w['id'] != c.pop('id') or min(c.values()) < 0
                or c['foreign'] > c['probes'] or c['probes'] > w['nodes']
                or c['foreign'] != rejected + c['candidates']
                or checked + c['interrupted'] != c['candidates']
                or not c['disagree'] <= c['different'] <= checked
                or not c['equalcovered'] <= c['covered'] <= w['nodes']
                or not c['shallowequal'] <= c['shallowcovered'] <= c['covered']
                or c['shallowequal'] > c['equalcovered']
                or c['shallowdifferent'] > min(checked - c['deep'], c['different'])
                or c['matedifferent'] > min(c['mate'], c['different'])
                or c['matedisagree'] > min(c['mate'], c['disagree'])
                or c['deepdisagree'] > min(c['deep'], c['disagree'])):
            raise ValueError((w, c))
        total.update(c, nodes=w['nodes'], checked=checked)
    return total


def run(engine, cases, depth, lmr, observe=True):
    session = Session(engine)
    totals = Counter()
    rows = {}
    try:
        session.setup()
        for k, v in dict(Threads=6, Hash=16, BoootSMP='true', PersistentTT='false',
                         LMR=str(lmr).lower(), BoootProbCut='off').items():
            session.send(f'setoption name {k} value {v}')
        for name, pos in cases.items():
            row = session.search(pos, f'go depth {depth}')
            if row['trace'][-1][0] != depth:
                raise ValueError(name)
            if observe:
                row['shadow'] = check_row(row)
                totals.update(row['shadow'])
            rows[name] = row
    finally:
        session.close()
    return rows, totals


def verify(out, cases):
    ref = compile_probe(out / 'fixed-control', observe=False, fixed=True)
    probe = compile_probe(out / 'fixed-audit', fixed=True)
    a, _ = run(ref, cases, 6, True, False)
    b, counters = run(probe, cases, 6, True)
    for label, rows in [('control', a), ('audit', b)]:
        (out / f'fixed-{label}.json').write_text(json.dumps(rows))
    for name in cases:
        def trace(row):
            return [s for s in row['log'] if s.startswith(('info string digest ', 'info string smpworker '))]
        # Interim node totals include whichever helpers finished by then.
        if (trace(a[name]) != trace(b[name]) or len(trace(a[name])) != 12
                or signature_final(a[name]) != signature_final(b[name])):
            raise ValueError(f'audit changed fixed search: {name}')
    if not counters['checked']:
        raise ValueError('verification did not observe any foreign cutoffs')
    print('Fixed trees verified', len(cases), 'checked', counters['checked'], flush=True)


def signature_final(row):
    return row['trace'][-1], row['pv'], row['bestmove']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out', type=Path)
    parser.add_argument('--depth', type=int, default=7, choices=range(5, 10))
    parser.add_argument('--rounds', type=int, default=2)
    parser.add_argument('--verify', action='store_true')
    parser.add_argument('--no-lmr', action='store_true')
    parser.add_argument('--mates', action='store_true', help='use the tactical suite')
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error('rounds must be positive')
    cases = dict(positions())
    del cases['game_44']
    args.out.mkdir(parents=True)
    if args.verify:
        verify(args.out, dict(list(cases.items())[:8]))
    if args.mates:
        cases = dict(mates())
    engine = compile_probe(args.out / 'live')
    manifest = dict(engine=sha(engine), net=sha(NET), cases=cases, depth=args.depth,
                    threads=6, hash_mb=16, lmr=not args.no_lmr, rounds=args.rounds)
    (args.out / 'manifest.json').write_text(json.dumps(manifest, indent=2))
    totals = Counter()
    for i in range(args.rounds):
        rows, stats = run(engine, cases, args.depth, not args.no_lmr)
        (args.out / f'round-{i}.json').write_text(json.dumps(rows))
        totals.update(stats)
        print(i, dict(stats), flush=True)
    (args.out / 'totals.json').write_text(json.dumps(totals, indent=2))


if __name__ == '__main__':
    main()

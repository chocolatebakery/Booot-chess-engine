"""Profile private TT usage and root splits in a disposable build. Never time it."""
import argparse
from collections import Counter
import json
from pathlib import Path
import shutil
import struct

from atomic_parallel_probe import NET, Session, run_series, sha, signature
from atomic_search_cost import EXE, SRC, build


def instrument(dest):
    dest.mkdir(parents=True)
    for glob in ('*.pas', '*.dpr'):
        for path in SRC.glob(glob):
            shutil.copyfile(path, dest / path.name)

    def edit(unit, changes):
        path = dest / ('uAtomic' + unit + '.pas')
        text = path.read_text(encoding='utf-8-sig')
        for old, new in changes:
            if text.count(old) != 1:
                raise ValueError(f'Unexpected marker in {unit}: {old}')
            text = text.replace(old, new)
        path.write_text(text, encoding='utf8')

    # Each table has one writer. The coordinator uses slot zero before
    # starting the groups, and reads all buffers only after joining them.
    edit('SearchAdvanced', [
        ('\nimplementation\n', '''
procedure DumpProbes;
threadvar ProfileSlot: integer;
implementation
'''),
        ('function ProbeScore(', '''
type
  TProbeRecord = packed record
    Key, History: QWord;
    Rule50: LongInt;
    Depth, Slot, Hit, Cut: Byte;
  end;
var Buffers: array[0..63] of record
  Count: integer;
  Items: array of TProbeRecord;
end;

procedure DumpProbes;
var f: file of TProbeRecord; i: integer;
begin
  AssignFile(f, ParamStr(0) + '.trace');
  Rewrite(f);
  try
    for i := 0 to High(Buffers) do
      with Buffers[i] do
      begin
        if Count > 0 then BlockWrite(f, Items[0], Count);
        Count := 0;
      end;
  finally
    CloseFile(f);
  end;
end;

procedure RecordProbe(const board: TBoard; const state: TAdvancedState; d: integer; found: boolean);
begin
  with Buffers[ProfileSlot] do
  begin
    if Count = Length(Items) then SetLength(Items, Count * 2 + 1024);
    with Items[Count] do
    begin
      Key := QWord(board.Key);
      History := ScoreHistoryHash(state, board.Rule50);
      Rule50 := board.Rule50;
      Depth := d;
      Slot := ProfileSlot;
      Hit := Ord(found);
      Cut := 0;
    end;
    Inc(Count);
  end;
end;

function ProbeScore('''),
        ('  if (state.MoveTable = nil) or (state.Net = nil) or (depth <= 0) then Exit;\n'
         '  index := AtomicTTFindIndex(state.MoveTable, board.Key);\n  if index < 0 then Exit;',
         '''  if (state.MoveTable = nil) or (state.Net = nil) or (depth <= 0) then Exit;
  index := AtomicTTFindIndex(state.MoveTable, board.Key);
  RecordProbe(board, state, depth, index >= 0);
  if index < 0 then Exit;'''),
        ('  if Result and (entry^.ScoreAge <> state.MoveTable^.Age) then',
         '''  if Result then with Buffers[ProfileSlot] do Items[Count - 1].Cut := 1;
  if Result and (entry^.ScoreAge <> state.MoveTable^.Age) then''')])
    edit('Uci', [
        ('    FOwner: TSearchWorker;', '    FOwner: TSearchWorker;\n    FSlot: integer;'),
        ('procedure TParallelSearchTask.Execute;\nbegin',
         'procedure TParallelSearchTask.Execute;\nbegin\n  ProfileSlot := FSlot;'),
        ('            tasks[i].Start;\n          end;\n        except',
         '            tasks[i].FSlot := i;\n            tasks[i].Start;\n          end;\n        except'),
        ('  FStarted.SetEvent;', '  ProfileSlot := 0;\n  FStarted.SetEvent;'),
        ('  if FSession <> nil then\n  begin\n    // A time limit',
         '''  if Result = nil then raise Exception.Create('missing profile table');
  SendLine('info string capacity ' + IntToStr(Length(Result^.Entries) * SizeOf(TAtomicMoveEntry)));
  if FSession <> nil then
  begin
    // A time limit'''),
        ('        for i := 0 to workerCount - 1 do tasks[i].JoinGroup;',
         '''        for i := 0 to workerCount - 1 do tasks[i].JoinGroup;
        SendLine('info string split ' + IntToStr(depth) + ' -1 ' + IntToStr(resultAtDepth.Nodes));
        for i := 0 to workerCount - 1 do
          SendLine('info string split ' + IntToStr(depth) + ' ' + IntToStr(i) + ' ' +
                   IntToStr(tasks[i].FResult.Nodes));'''),
        ('  if not FDiagnostics then Exit;\n  if (FSession <> nil)',
         '  DumpProbes;\n  if not FDiagnostics then Exit;\n  if (FSession <> nil)')])


def overlap(trace):
    # Count distinct slots per key across this go, including all iterations.
    # Multiple visits to the same key within one slot are not duplicates here.
    counts = Counter()
    boards, contexts = {}, {}
    for key, hist, rule, depth, slot, hit, cut in struct.iter_unpack('<QQiBBBB', trace):
        if not (0 <= cut <= hit <= 1):
            raise ValueError('inconsistent TT hit/cut flags')
        counts['probes'] += 1
        counts['hits'] += hit
        counts['cuts'] += cut
        # The binary trace is grouped by slot, so a last-slot index suffices.
        board = (key, depth)
        context = (key, depth, hist, rule)
        if boards.get(board) != slot:
            counts['boards'] += 1
            boards[board] = slot
        if contexts.get(context) != slot:
            counts['contexts'] += 1
            contexts[context] = slot
    counts['boards_extra'] = counts['boards'] - len(boards)
    counts['contexts_extra'] = counts['contexts'] - len(contexts)
    return counts


def profile(row, trace, threads, budget):
    counts = overlap(trace)
    capacities = []
    split = {}
    for line in row['log']:
        if line.startswith('info string capacity '):
            capacities.append(int(line.split()[-1]))
        if line.startswith('info string split '):
            depth, slot, nodes = map(int, line.split()[3:])
            split.setdefault(depth, {})[slot] = nodes
    if not capacities or sum(capacities) > budget * 1024**2:
        raise ValueError(capacities)
    counts['nodes'] = row['trace'][-1][3]
    if threads > 1:
        previous = 0
        for depth, _, _, nodes, _ in row['trace']:
            group = split[depth]
            if sum(group.values()) != nodes - previous or set(group) != set(range(-1, len(capacities))):
                raise ValueError((depth, group))
            previous = nodes
            counts['serial'] += group[-1]
            counts['largest'] += max(n for k, n in group.items() if k >= 0)
    return dict(counts=counts, capacities=capacities, split=split)


def aggregate(results):
    counts = Counter()
    capacities = Counter()
    for row in results.values():
        counts.update(row['counts'])
        capacities[sum(row['capacities'])] += 1
    fields = ('nodes', 'serial', 'largest', 'probes', 'hits', 'cuts', 'boards',
              'boards_extra', 'contexts', 'contexts_extra')
    return dict(capacity_bytes=capacities, **{key: counts[key] for key in fields})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('benchmark', type=Path)
    parser.add_argument('out', type=Path)
    args = parser.parse_args()
    m = json.loads((args.benchmark/'manifest.json').read_text())
    if sha(NET) != m['network']:
        parser.error('network mismatch')
    out = args.out.resolve()
    out.mkdir(parents=True)
    instrument(out/'source')
    build(out/'source', out/'profile', False)
    engine = out/'profile'/EXE
    trace = Path(str(engine) + '.trace')
    session = Session(engine)
    try:
        session.setup()
        totals = {}
        for mode in m['modes']:
            reference = json.loads((args.benchmark/f'0-{mode}.json').read_text())
            results = {}
            for name, pos in m['cases'].items():
                rows = run_series(session, {name: pos}, m['depth'], m['hash_mb'], mode)
                if signature(rows) != signature({name: reference[name]}):
                    raise ValueError(f'profile changed search at {mode} threads, {name}')
                results[name] = profile(rows[name], trace.read_bytes(), 1 if mode == 'serial-wide'
                                        else int(mode), m['hash_mb'])
            (out/f'{mode}.json').write_text(json.dumps(results))
            totals[mode] = aggregate(results)
            print(mode, 'verified', len(results), flush=True)
        (out/'totals.json').write_text(json.dumps(totals, indent=2))
    finally:
        session.close()


if __name__ == '__main__':
    main()

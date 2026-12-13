function ok = run_gate(outDir, part)
%RUN_GATE One entry point for CI: benchmark against the frozen baseline, then
%the regression suite. Exits non-zero when either fails.
%
%   ok = run_gate()                   % results in a fresh temp folder
%   ok = run_gate(outDir)
%   ok = run_gate(outDir,"benchmark") % quality half only (used before a release)
%
% The benchmark half enforces, on R2023b:
%   - every model still has zero block overlaps, zero through-block lines and
%     zero non-orthogonal segments  (hard defects may never reappear),
%   - no model's defect cost is worse than the frozen baseline by more than
%     Tolerance, so a gain on one model cannot be paid for by another,
%   - crossings never exceed the human layout on a model that already met it.
% The regression half requires every test to pass.
%
% This is the check that caught four harmful "optimisations" during 1.2-1.5:
% each looked faster or cleaner in aggregate while one model got worse.

arguments
    outDir (1,1) string = string(fullfile(tempdir,['snj_gate_' char(datetime('now','Format','HHmmss'))]))
    part (1,1) string {mustBeMember(part,["all","benchmark"])} = "all"
    % Kept as a name-value-free signature so CI can call run_gate() directly.
end
if part=="all" && ~batchStartupOptionUsed
    error('simunanju:test:BatchRequired','Run the full gate in an isolated R2023b -batch process.');
end
root = fileparts(fileparts(mfilename('fullpath')));
baselineFile = fullfile(root,'tests','layout_baseline.json');
assert(isfile(baselineFile),'gate:noBaseline','Missing %s',baselineFile);
baseline = jsondecode(fileread(baselineFile));
tolerance = 0.02;          % 2% slack for run-to-run numeric noise

fprintf('=== layout benchmark ===\n');
bench = bench_layout_quality(outDir,'rpt');
ok = true;
byModel = containers.Map;
for k = 1:numel(bench)
    byModel(bench(k).model) = bench(k);
end
for k = 1:numel(baseline.models)
    want = baseline.models(k);
    if ~isKey(byModel, want.model)
        fprintf('GATE FAIL %-45s missing from the benchmark run\n', want.model);
        ok = false; continue
    end
    got = byModel(want.model);
    if ~strcmp(got.status,'ok')
        fprintf('GATE FAIL %-45s status %s (%s)\n', want.model, got.status, got.note);
        ok = false; continue
    end
    a = got.after;
    if a.numBlockOverlaps > 0 || a.numLinesCrossingBlocks > 0 || a.numNonOrthogonalSegments > 0
        fprintf('GATE FAIL %-45s hard defect reappeared ov%d th%d no%d\n', want.model, ...
            a.numBlockOverlaps, a.numLinesCrossingBlocks, a.numNonOrthogonalSegments);
        ok = false; continue
    end
    gotRatio = got.gap.defectCostRatio;
    if gotRatio > want.defectCostRatio*(1+tolerance)
        fprintf('GATE FAIL %-45s defect cost %.2fx worse than baseline %.2fx\n', ...
            want.model, gotRatio, want.defectCostRatio);
        ok = false; continue
    end
    if want.after.crossings <= want.human.crossings && a.numCrossings > want.human.crossings
        fprintf('GATE FAIL %-45s crossings %d exceed the human layout %d\n', ...
            want.model, a.numCrossings, want.human.crossings);
        ok = false; continue
    end
    fprintf('gate pass %-45s defect %.2fx (baseline %.2fx)\n', want.model, gotRatio, want.defectCostRatio);
end

if part == "all"
    fprintf('\n=== regression suite ===\n');
    res = run_regressions(fullfile(outDir,'regressions'));
    bad = res(~[res.ok]);
    if ~isempty(bad)
        for k = 1:numel(bad)
            fprintf('GATE FAIL regression %s: %s\n', bad(k).test, bad(k).message);
        end
        ok = false;
    end
end

if ok
    fprintf('\nGATE: PASS\n');
else
    fprintf('\nGATE: FAIL\n');
    if nargout == 0
        error('gate:failed','Layout gate failed; see the lines above.');
    end
end
end

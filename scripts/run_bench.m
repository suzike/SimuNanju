function run_bench(tag)
%RUN_BENCH Run the human-baseline benchmark into artifacts/bench-<tag>-<release>.
%   run_bench("v14")  -> artifacts/bench-v14-r2023b/
% The directory is explicit so a run can never overwrite an earlier baseline:
% an earlier version of this script hard-coded the path and one run silently
% replaced the reference JSON.
arguments
    tag (1,1) string = "latest"
end
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root, fullfile(root,'tests'));
out = fullfile(root,'artifacts',['bench-' char(tag) '-' char(version('-release'))]);
fprintf('benchmark output: %s\n', out);
bench_layout_quality(out,'rpt');
end

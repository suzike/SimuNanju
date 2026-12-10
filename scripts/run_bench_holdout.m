% Held-out benchmark: models that share nothing with the tuned demo family.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root, fullfile(root,'tests'));
out = fullfile(root,'artifacts','bench-holdout-2023b');
bench_layout_quality(out,'holdout');

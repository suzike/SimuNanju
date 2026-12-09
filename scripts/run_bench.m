% Run the honest benchmark against the human layout for the report subset.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root, fullfile(root,'tests'));
out = fullfile(root,'artifacts','bench-v10-r2023b');
bench_layout_quality(out,'rpt');

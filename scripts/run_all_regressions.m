% Full regression suite in an isolated R2023b process.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root, fullfile(root,'tests'), fullfile(root,'tests','helpers'));
run_regressions(fullfile(root,'artifacts','regressions-v12'));

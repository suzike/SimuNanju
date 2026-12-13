function trials_report(model)
%TRIALS_REPORT Print every candidate's verdict for one scrambled demo.
root = fileparts(fileparts(mfilename('fullpath')));
old=path; pathGuard=onCleanup(@()path(old)); addpath(root);
saved=rng; rngGuard=onCleanup(@()rng(saved));
demos = fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
addpath(demos);
work = tempname; mkdir(work); files=onCleanup(@()rmdir(work,'s'));
[~,id] = fileparts(tempname); name = ['snj_trial_' id(end-7:end)];
dst = fullfile(work,[name '.slx']);
copyfile(fullfile(demos,[model '.slx']),dst); fileattrib(dst,'+w');
assert(~bdIsLoaded(name)); h = load_system(dst); owner=onCleanup(@()close_system(h,0));
rng(7,'twister');
bs = find_system(name,'SearchDepth',1,'Type','block');
for k = 1:numel(bs)
    p = get_param(bs{k},'Position');
    xy = [20+round(rand*900), 20+round(rand*700)];
    set_param(bs{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off');
r = simunanju.previewLayout(name,'Mode','auto','OutputDir',work, ...
    'ForceReevaluate',true,'OpenPreview',false);
fprintf('WINNER\t%s\n',r.strategy);
for k = 1:numel(r.trials)
    t = r.trials(k); m = t.metrics;
    if isempty(m)
        fprintf('%s\t-1\t-1\t-1\t-1\t%s\n',t.strategy,t.reason);
    else
        fprintf('%s\t%d\t%d\t%d\t%d\t%s\n',t.strategy, ...
            m.numBlockOverlaps,m.numLinesCrossingBlocks,m.numCrossings, ...
            m.numBends,ternary(t.accepted,'accept',t.reason));
    end
end
clear owner files
end

function out = ternary(c,a,b)
if c, out = a; else, out = b; end
end

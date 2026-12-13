function render_case(model, stem)
%RENDER_CASE Render human / scrambled / auto-layout canvases for one demo.
%   Annotations are removed in the throw-away copy so the canvas shows layout,
%   not copyright text or a title banner.
root = fileparts(fileparts(mfilename('fullpath')));
old=path; pathGuard=onCleanup(@()path(old)); addpath(root);
saved=rng; rngGuard=onCleanup(@()rng(saved));
demos = fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
addpath(demos);
out = fullfile(root,'docs','images');
work = tempname; mkdir(work); files=onCleanup(@()rmdir(work,'s'));
src = fullfile(demos,[model '.slx']);
assert(isfile(src),'missing demo %s',src);
[~,id] = fileparts(tempname); name = ['snj_case_' id(end-7:end)];
dst = fullfile(work,[name '.slx']);
copyfile(src,dst); fileattrib(dst,'+w');
sd = dir(fullfile(demos,'*.sldd'));
for k = 1:numel(sd), copyfile(fullfile(demos,sd(k).name),work); end
assert(~bdIsLoaded(name)); h = load_system(dst); owner=onCleanup(@()close_system(h,0));
stripAnnotations(name);
print(['-s' name],'-dpng','-r150',fullfile(out,[stem '-human.png']));
rng(7,'twister');
bs = find_system(name,'SearchDepth',1,'Type','block');
for k = 1:numel(bs)
    p = get_param(bs{k},'Position');
    xy = [20+round(rand*900), 20+round(rand*700)];
    set_param(bs{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off');
clear owner
h = load_system(dst); owner=onCleanup(@()close_system(h,0));
stripAnnotations(name);
print(['-s' name],'-dpng','-r150',fullfile(out,[stem '-before.png']));
r = simunanju.previewLayout(name,'Mode','auto','OutputDir',work, ...
    'ForceReevaluate',true,'OpenPreview',false);
fprintf('%s accepted=%d strategy=%s\n',stem,r.accepted,r.strategy);
if r.accepted
    v = load_system(r.file); viewer=onCleanup(@()close_system(v,0)); %#ok<NASGU>
    stripAnnotations(r.previewScope);
    print(['-s' r.previewScope],'-dpng','-r150',fullfile(out,[stem '-after.png']));
    b = r.baseline; m = r.metrics;
    fprintf('  before O%d T%d X%d S%d B%d\n',b.numBlockOverlaps,b.numLinesCrossingBlocks,b.numCrossings,b.numNonOrthogonalSegments,b.numBends);
    fprintf('  after  O%d T%d X%d S%d B%d\n',m.numBlockOverlaps,m.numLinesCrossingBlocks,m.numCrossings,m.numNonOrthogonalSegments,m.numBends);
end
clear viewer owner files
end

function stripAnnotations(scope)
h = find_system(scope,'FindAll','on','Type','annotation');
for k = 1:numel(h)
    try
        delete(h(k));
    catch
    end
end
end

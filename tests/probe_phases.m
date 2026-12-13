function probe_phases(model)
%PROBE_PHASES Time each Simulink call a candidate makes, on one small model.
arguments
    model (1,1) string = "soc_image_rotation"
end
src = which(model + ".slx");
demos = fileparts(src); old=path; pg=onCleanup(@()path(old)); addpath(demos); %#ok<NASGU>
work = tempname; mkdir(work); cw = onCleanup(@() rmdir(work,'s'));
[~,tag]=fileparts(work); base=['snj_phase_' tag(end-11:end)];
assert(~bdIsLoaded(base) && ~bdIsLoaded([base '_out']));
f = fullfile(work,[base '.slx']); copyfile(src,f); fileattrib(f,'+w');
dds = dir(fullfile(demos,'*.sldd'));
for k = 1:numel(dds), copyfile(fullfile(dds(k).folder,dds(k).name), work); end
f2 = fullfile(work,[base '_out.slx']);

t=tic; h=load_system(f); fprintf('load          %6.2fs\n',toc(t));
owner=onCleanup(@()close_system(h,0));name = get_param(h,'Name');
t=tic; S=simunanju.metrics.layoutMetrics(name); fprintf('layoutMetrics %6.2fs  (blocks %d lines %d)\n',toc(t),S.numBlocks,S.numSignalLines);
t=tic; g=simunanju.layout.buildGraph(name); fprintf('buildGraph    %6.2fs  (edges %d)\n',toc(t),size(g.edges,1));
pos=cell2mat(cellfun(@(p) get_param(p,'Position'),g.blocks(:),'UniformOutput',false));
fprintf('canvas: x %d..%d  y %d..%d\n', min(pos(:,1)), max(pos(:,3)), min(pos(:,2)), max(pos(:,4)));
t=tic; [xy,info]=simunanju.layout.layeredLayout(numel(g.blocks),g.sz,g.edges, ...
    'NIn',g.nIn,'NOut',g.nOut,'InOffset',g.inOffset,'OutOffset',g.outOffset, ...
    'RootNodes',unique(g.rootNodes,'stable'),'PortRows',true); fprintf('layeredLayout %6.2fs\n',toc(t));
t=tic; simunanju.layout.rerouteAll(name); fprintf('rerouteAll    %6.2fs\n',toc(t));
t=tic; simunanju.layout.routeFeedbackLanes(name); fprintf('feedbackLanes %6.2fs\n',toc(t));
t=tic; save_system(h,f2,'SaveDirtyReferencedModels','off'); fprintf('save_system   %6.2fs\n',toc(t));
t=tic; clear owner; fprintf('close         %6.2fs\n',toc(t));
clear cw
end

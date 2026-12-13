function report=mergeSubsystems(ctx,blocks,opts)
%MERGESUBSYSTEMS Group siblings using native port mapping, then inline the
% virtual children. Atomic/enabled children retain their execution boundary.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
if ~isfield(opts,'IntoIndex'),opts.IntoIndex=1;end
assert(isscalar(opts.IntoIndex) && ismember(opts.IntoIndex,[1 2]),'simunanju:merge:Direction','Invalid merge direction.');
report=struct('target',"",'source',"",'dryRun',ctx.DryRun,'preserved',strings(0,1));
if ctx.DryRun,return;end
if isstring(blocks),blocks=cellstr(blocks);end
if iscell(blocks),blocks=cellfun(@(b)get_param(b,'Handle'),blocks);end
assert(isnumeric(blocks) && numel(unique(blocks))==2 && numel(blocks)==2, ...
    'simunanju:merge:Selection','Select two distinct subsystems.');
blocks=blocks([opts.IntoIndex 3-opts.IntoIndex]);
assert(all(strcmp(get_param(blocks,'BlockType'),'SubSystem')),'simunanju:merge:NotSubsystem','Select two subsystems.');
parent=get_param(blocks(1),'Parent');
assert(strcmp(parent,get_param(blocks(2),'Parent')),'simunanju:merge:Parent','Both subsystems must share one parent.');
paths={getfullname(blocks(1)),getfullname(blocks(2))};
report.target=string(paths{1});report.source=string(paths{2});
inline=false(1,2);
for k=1:2
    ports=get_param(blocks(k),'Ports');
    inline(k)=strcmp(get_param(blocks(k),'TreatAsAtomicUnit'),'off') && ~any(ports(3:end));
end
report.preserved=string(paths(~inline));
name=get_param(blocks(1),'Name'); pos=get_param(blocks(1),'Position');
subsystemEdit(ctx,'合并子系统',blocks,@()combine(paths,parent,name,pos,inline));
end

function combine(paths,parent,name,pos,inline)
h=cellfun(@(p)get_param(p,'Handle'),paths);
[~,uid]=fileparts(tempname); temp=['snj_merge_' uid(end-11:end)]; path=[parent '/' temp];
assert(getSimulinkBlockHandle(path)<0,'simunanju:merge:Conflict','Temporary group name already used.');
Simulink.BlockDiagram.createSubsystem(h,'Name',temp,'MakeNameUnique','off');
for k=find(inline)
    Simulink.BlockDiagram.expandSubsystem(h(k),'CreateArea','off');
end
set_param(path,'Position',pos);set_param(path,'Name',name);
end

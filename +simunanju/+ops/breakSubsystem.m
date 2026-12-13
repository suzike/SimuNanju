function report=breakSubsystem(ctx,blocks,opts)
%BREAKSUBSYSTEM Expand a virtual subsystem; undo restores the original block.
arguments
    ctx
    blocks
    opts (1,1) struct = struct() %#ok<INUSA>
end
report=struct('expanded',"",'blocks',strings(0,1),'dryRun',ctx.DryRun);
if ctx.DryRun,return;end
if ischar(blocks),blocks={blocks};end
assert(numel(blocks)==1,'simunanju:break:Selection','Select exactly one subsystem.');
if iscell(blocks),blocks=blocks{1};end
h=get_param(blocks,'Handle');path=getfullname(h);
assert(strcmp(get_param(h,'BlockType'),'SubSystem'),'simunanju:break:NotSubsystem','Select a subsystem.');
assert(strcmp(get_param(h,'Mask'),'off'),'simunanju:break:Masked','Cannot expand a masked subsystem.');
assert(strcmp(get_param(h,'TreatAsAtomicUnit'),'off'),'simunanju:break:Atomic','原子子系统不能在保持执行边界的前提下打散。');
content=find_system(path,'SearchDepth',1,'FollowLinks','off','Type','block','Parent',path);
content=content(~ismember(get_param(content,'BlockType'),{'Inport','Outport'}));
assert(~isempty(content),'simunanju:break:Empty','The subsystem has no content blocks to expand.');
report.expanded=string(path);report.blocks=string(content(:));
subsystemEdit(ctx,'打散子系统',h,@()Simulink.BlockDiagram.expandSubsystem(path,'CreateArea','off'));
end

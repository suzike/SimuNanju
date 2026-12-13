function subsystemEdit(ctx,caption,blocks,transform)
%SUBSYSTEMEDIT Keep the actual subsystem definitions, not a guess based on
% the names left behind by expandSubsystem. Only replace the edited group.
sys=get_param(blocks(1),'Parent'); root=bdroot(sys);
assert(strcmp(sys,ctx.SystemPath) && strcmp(get_param(root,'SimulationStatus'),'stopped') && ...
    strcmp(get_param(root,'Lock'),'off'),'simunanju:structure:Scope','Expected the active writable layer.');
for h=reshape(blocks,1,[])
    assert(strcmp(get_param(h,'Parent'),sys) && strcmp(get_param(h,'BlockType'),'SubSystem') && ...
        strcmp(get_param(h,'StaticLinkStatus'),'none') && strcmp(get_param(h,'Mask'),'off') && ...
        strcmp(get_param(h,'Permissions'),'ReadWrite') && strcmpi(get_param(h,'SFBlockType'),'NONE') && ...
        strcmp(get_param(h,'Variant'),'off') && isempty(get_param(h,'ReferencedSubsystem')), ...
        'simunanju:structure:Protected','只处理本层普通、非链接、非引用的可写子系统。');
    % R2023b can terminate in DashboardBlock::renumberPorts while copying
    % bound instruments. Refuse before creating a snapshot or any live edit.
    contents=find_system(h,'FindAll','on','FollowLinks','off','LookUnderMasks','all', ...
        'IncludeCommented','on','Type','block');
    types=string(get_param(contents,'BlockType'));
    assert(~any(startsWith(types,'Dashboard') | endsWith(types,'GaugeBlock') | ...
        ismember(types,["LampBlock","SliderSwitchBlock","ToggleSwitchBlock","KnobBlock","SliderBlock","PushButtonBlock"])), ...
        'simunanju:structure:Dashboard','不能安全复制带仪表绑定的子系统，未更改模型。');
end
before=captureWiring(sys); initial=simunanju.layout.diagramSignature(sys);
paths=arrayfun(@(h)getfullname(h),blocks(:),'UniformOutput',false);
rest=setdiff(before.blocks,paths); notes=noteHandles(sys);
copy=saveBlocks(paths); dirty=get_param(root,'Dirty');
try
    transform();
    % Native expansion may shift neighbours to off-grid X positions which
    % cannot be written back (454 becomes 455). Record the replayable frame.
    for k=1:numel(rest)
        path=rest{k}; pos=get_param(path,'Position');
        if ~isequal(pos,before.pos(strcmp(before.blocks,path),:))
            dx=round(pos(1)/5)*5-pos(1);
            if dx~=0,set_param(path,'Position',pos+[dx 0 dx 0]);end
        end
    end
    after=captureWiring(sys); final=simunanju.layout.diagramSignature(sys);
    assert(all(ismember(rest,after.blocks)),'simunanju:structure:Conflict','An unrelated block disappeared.');
    added=setdiff(after.blocks,rest); extras=setdiff(noteHandles(sys),notes);
    assert(~isempty(added),'simunanju:structure:Empty','No output blocks were produced.');
catch err
    if ~isequaln(before,tryRead(sys))
        try
            revert(sys,before,rest,notes,copy,initial);
            set_param(root,'Dirty',dirty);
        catch back
            err=addCause(err,back);
        end
    end
    rethrow(err);
end
box=simunanju.ops.StateBox(extras);
try
    ctx.push(caption,@undoEdit,@redoEdit);
catch err
    undoEdit();rethrow(err);
end
    function undoEdit()
        assert(isequaln(simunanju.layout.diagramSignature(sys),final) && ...
            isequaln(captureWiring(sys),after),'simunanju:structure:Conflict','结构编辑后画布已改变，未撤销。');
        undoNotes=box.Value;
        assert(all(ismember(undoNotes,noteHandles(sys))),'simunanju:structure:Conflict','原有标注已改变。');
        revert(sys,before,rest,setdiff(noteHandles(sys),undoNotes),copy,initial);
    end
    function redoEdit()
        assert(isequaln(simunanju.layout.diagramSignature(sys),initial),'simunanju:structure:Conflict','撤销后图层已改变。');
        priorNotes=noteHandles(sys);
        try
            transform();
            assert(isequal(setdiff(direct(sys),rest),added),'simunanju:structure:Conflict','重做时块身份不同。');
            restoreWiring(after);
            assert(isequaln(simunanju.layout.diagramSignature(sys),final),'simunanju:structure:Readback','重做未恢复信号。');
            % Simulink may enumerate siblings in a different order despite
            % restoring every sink, vertex and attribute. Bind the next undo
            % to that verified concrete order, not the first traversal order.
            after=captureWiring(sys);
            box.Value=setdiff(noteHandles(sys),priorNotes);
        catch err
            revert(sys,before,rest,priorNotes,copy,initial);rethrow(err);
        end
    end
end

function copy=saveBlocks(paths)
folder=tempname; [ok,msg,id]=mkdir(folder);assert(ok && isempty(id),'%s',msg);
copy.cleanup=onCleanup(@()rmdir(folder,'s'));
[~,token]=fileparts(folder);copy.name=['snj_undo_' token(end-11:end)];
copy.file=fullfile(folder,[copy.name '.slx']);copy.paths=paths;
h=new_system(copy.name,'Model','ErrorIfShadowed'); owner=onCleanup(@()close_system(h,0));
for k=1:numel(paths)
    key=sprintf('%s/Original%d',copy.name,k);
    add_block(paths{k},key);
    assert(isequaln(simunanju.layout.diagramSignature(paths{k}),simunanju.layout.diagramSignature(key)), ...
        'simunanju:structure:CopyMismatch','子系统备份无法复现原始内部连接。');
end
save_system(h,copy.file,'SaveDirtyReferencedModels','off','SaveModelWorkspace','off');clear owner
copy.hash=Simulink.getFileChecksum(copy.file);
end

function revert(sys,before,rest,notes,copy,initial)
assert(~bdIsLoaded(copy.name) && isfile(copy.file) && strcmp(copy.hash,Simulink.getFileChecksum(copy.file)), ...
    'simunanju:structure:Snapshot','撤销副本已改变或正在使用，未写入。');
h=load_system(copy.file); owner=onCleanup(@()close_system(h,0));
remove=setdiff(direct(sys),rest); newNotes=setdiff(noteHandles(sys),notes);
% Disconnect only the incident limbs; deleting a connected block alone
% leaves a dangling child on a shared trunk in R2023b.
for k=1:numel(remove)
    b=remove{k}; ports=get_param(b,'PortHandles');
    for kind=fieldnames(ports).'
        for pin=reshape(ports.(kind{1}),1,[])
            l=get_param(pin,'Line'); if l>0,delete_line(l);end
        end
    end
    delete_block(b);
end
for a=newNotes(:).',if ishandle(a),delete(get_param(a,'Object'));end;end
for k=1:numel(copy.paths)
    path=copy.paths{k}; template=sprintf('%s/Original%d',copy.name,k);
    add_block(template,path,'Position',before.pos(strcmp(before.blocks,path),:));
    assert(isequaln(simunanju.layout.diagramSignature(path),simunanju.layout.diagramSignature(template)), ...
        'simunanju:structure:Readback','子系统内部未正确还原。');
end
restoreWiring(before);
assert(isequaln(simunanju.layout.diagramSignature(sys),initial),'simunanju:structure:Readback','原图信号属性未正确还原。');
end
function paths=direct(sys)
paths=sort(find_system(sys,'SearchDepth',1,'LookUnderMasks','all','FollowLinks','off', ...
    'IncludeCommented','on','Type','block','Parent',sys));paths=paths(:);
end
function notes=noteHandles(sys)
notes=find_system(sys,'SearchDepth',1,'FindAll','on','FollowLinks','off','Type','annotation');notes=notes(:);
end
function state=tryRead(sys)
try
    state=captureWiring(sys);
catch
    state=[];
end
end

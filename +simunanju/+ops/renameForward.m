function report=renameForward(ctx,blocks,opts)
%RENAMEFORWARD Rename a signal label and its named ports along the signal path.
% Starting from the selected blocks' output lines, walks the signal through
% subsystems (down through their Inport blocks, up through their Outport blocks)
% and renames every line segment plus every Inport/Outport port block that
% carries the old signal name. Model references, library links, variants and
% Goto/From blocks are reported as stopping points, never entered.
%
% opts.NewName  new signal/port name ("" only allowed with PlanOnly/DryRun)
% opts.OldName  override the inferred old name
% opts.PlanOnly return the affected lines/ports without writing
%
% One undoable command keyed by block handles; block renames and line labels
% are restored exactly.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('NewName',"",'OldName',"",'PlanOnly',false);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
newName=string(opts.NewName);
handles=blockHandles(blocks);
if isempty(handles)
    error('simunanju:rename:NoSelection','Select a block or signal before renaming.');
end
plan=buildPlan(handles,string(opts.OldName));
report=struct('oldName',plan.oldName,'newName',newName, ...
    'lines',plan.segments,'lineCount',numel(plan.segments), ...
    'ports',plan.portPaths,'portNames',plan.portOldNames, ...
    'boundaries',plan.boundaries,'planOnly',logical(opts.PlanOnly)||ctx.DryRun, ...
    'dryRun',ctx.DryRun,'applied',false);
if ctx.DryRun||opts.PlanOnly, return; end
if strlength(newName)==0
    error('simunanju:rename:NewName','A non-empty new signal/port name is required.');
end
if contains(newName,"/")
    error('simunanju:rename:NewName','A block name cannot contain "/": %s',newName);
end
if newName==plan.oldName
    return;
end
validateConflicts(plan.portHandles,newName);
% Snapshot the exact pre-edit state.
segNames=strings(numel(plan.segments),1);
for k=1:numel(plan.segments)
    if ishandle(plan.segments(k)), segNames(k)=string(get_param(plan.segments(k),'Name')); end
end
rootNames=strings(numel(plan.rootLines),1);
for k=1:numel(plan.rootLines)
    if ishandle(plan.rootLines(k)), rootNames(k)=string(get_param(plan.rootLines(k),'Name')); end
end
portNames=strings(numel(plan.portHandles),1);
for k=1:numel(plan.portHandles)
    if ishandle(plan.portHandles(k)), portNames(k)=string(get_param(plan.portHandles(k),'Name')); end
end
try
    applyBlocks(plan.portHandles,repmat(newName,numel(plan.portHandles),1));
    applyLines(plan.rootLines,repmat(newName,numel(plan.rootLines),1), ...
        plan.segments,repmat(newName,numel(plan.segments),1));
catch ME
    restoreAll(plan,portNames,rootNames,segNames);
    rethrow(ME);
end
try
    ctx.push("信号/端口前向改名", ...
        @() restoreAll(plan,portNames,rootNames,segNames), ...
        @() redoAll(plan,newName));
catch ME
    restoreAll(plan,portNames,rootNames,segNames);
    rethrow(ME);
end
report.applied=true;
end

function plan=buildPlan(handles,requestedOld)
% Collect the complete physical signal chain reachable from the selection.
roots=zeros(0,1); selectedPorts=zeros(0,1);
for k=1:numel(handles)
    h=handles(k);
    if h<=0||~ishandle(h), continue; end
    if strcmp(get_param(h,'Type'),'line')
        roots(end+1,1)=lineRoot(h); %#ok<AGROW>
        continue
    end
    bt=get_param(h,'BlockType');
    if any(strcmp(bt,{'Inport','Outport'})), selectedPorts(end+1,1)=h; end %#ok<AGROW>
    ph=get_param(h,'PortHandles');
    before=numel(roots);
    for p=reshape(ph.Outport,1,[])
        l=get_param(p,'Line');
        if l>0, roots(end+1,1)=lineRoot(l); end %#ok<AGROW>
    end
    if numel(roots)==before
        for p=reshape(ph.Inport,1,[])
            l=get_param(p,'Line');
            if l>0, roots(end+1,1)=lineRoot(l); end %#ok<AGROW>
        end
    end
end
roots=unique(roots,'stable');
if isempty(roots)
    error('simunanju:rename:NoSignal','The selection has no connected signal to rename.');
end
seenRoots=zeros(0,1); segments=zeros(0,1); outports=zeros(0,1); inports=zeros(0,1);
boundaries=strings(0,1); queue=roots(:);
while ~isempty(queue)
    r=queue(1); queue(1)=[];
    if any(seenRoots==r), continue; end
    seenRoots(end+1,1)=r; %#ok<AGROW>
    src=get_param(r,'SrcPortHandle');
    if isscalar(src) && src>0 && strcmp(get_param(get_param(src,'Parent'),'BlockType'),'BusSelector')
        error('simunanju:rename:BusElement', ...
            'Bus Selector 输出名由总线元素决定，不能直接修改信号标签；没有改动线路或端口。');
    end
    segs=segmentsOf(r);
    segments=[segments;segs];
    for s=reshape(segs,1,[])
        dps=get_param(s,'DstPortHandle');
        for dp=reshape(dps,1,[])
            if dp<=0||~ishandle(dp), continue; end
            bp=get_param(dp,'Parent');
            bt=get_param(bp,'BlockType');
            switch bt
                case 'Outport'
                    bh=get_param(bp,'Handle'); outports(end+1,1)=bh; %#ok<AGROW>
                    parentSys=get_param(bp,'Parent');
                    if ~strcmp(get_param(parentSys,'Type'),'block_diagram')
                        pnum=str2double(get_param(bp,'Port'));
                        ph=get_param(get_param(parentSys,'Handle'),'PortHandles');
                        if pnum>=1&&pnum<=numel(ph.Outport)
                            l=get_param(ph.Outport(pnum),'Line');
                            if l>0, queue=[queue;lineRoot(l)]; end
                        end
                    end
                case 'SubSystem'
                    bh=get_param(bp,'Handle');
                    if isBoundarySubsystem(bh)
                        boundaries(end+1,1)=boundaryLabel(bh,bp); %#ok<AGROW>
                    else
                        idx=find(get_param(bh,'PortHandles').Inport==dp,1);
                        ins=find_system(getfullname(bh),'SearchDepth',1, ...
                            'Type','Block','BlockType','Inport');
                        if ischar(ins), ins={ins}; end
                        for j=1:numel(ins)
                            if str2double(get_param(ins{j},'Port'))~=idx, continue; end
                            ih=get_param(ins{j},'Handle'); inports(end+1,1)=ih; %#ok<AGROW>
                            iph=get_param(ih,'PortHandles');
                            l=get_param(iph.Outport(1),'Line');
                            if l>0, queue=[queue;lineRoot(l)]; end
                            break
                        end
                    end
                case 'ModelReference'
                    boundaries(end+1,1)="模型引用: "+string(bp); %#ok<AGROW>
                case 'Goto'
                    boundaries(end+1,1)="Goto: "+string(bp); %#ok<AGROW>
                case 'From'
                    boundaries(end+1,1)="From: "+string(bp); %#ok<AGROW>
            end
        end
    end
end
segments=unique(segments,'stable');
outports=unique(outports,'stable'); inports=unique(inports,'stable');
% Old name: a stored root label wins; otherwise the unique port name.
lineNames=strings(0,1);
for k=1:numel(seenRoots)
    nm=string(get_param(seenRoots(k),'Name'));
    if strlength(nm)>0, lineNames(end+1,1)=nm; end %#ok<AGROW>
end
lineNames=unique(lineNames,'stable');
allPorts=[outports;inports;selectedPorts]; allPorts=unique(allPorts,'stable');
% For name inference, exclude the selected source ports (they are the starting
% point, not downstream targets that could cause ambiguity).
downstreamPorts=[outports;inports]; downstreamPorts=unique(downstreamPorts,'stable');
portNames=strings(0,1);
for k=1:numel(downstreamPorts)
    nm=string(get_param(downstreamPorts(k),'Name'));
    if strlength(nm)>0, portNames(end+1,1)=nm; end %#ok<AGROW>
end
portNames=unique(portNames,'stable');
if strlength(requestedOld)>0
    old=requestedOld;
elseif ~isempty(lineNames)
    if numel(lineNames)>1
        error('simunanju:rename:AmbiguousOld', ...
            'The selection reaches differently named signals: %s',strjoin(lineNames,", "));
    end
    old=lineNames(1);
elseif ~isempty(portNames)
    if numel(portNames)>1
        error('simunanju:rename:AmbiguousPorts', ...
            'The unnamed signal reaches differently named ports: %s. Select one branch.', ...
            strjoin(portNames,", "));
    end
    old=portNames(1);
else
    old="";
end
targets=zeros(0,1);
if strlength(old)>0
    for k=1:numel(allPorts)
        if string(get_param(allPorts(k),'Name'))==old
            targets(end+1,1)=allPorts(k); %#ok<AGROW>
        end
    end
end
portPaths=strings(numel(targets),1); portOldNames=strings(numel(targets),1);
for k=1:numel(targets)
    portPaths(k)=string(getfullname(targets(k)));
    portOldNames(k)=string(get_param(targets(k),'Name'));
end
plan=struct('oldName',old,'rootLines',seenRoots,'segments',segments, ...
    'portHandles',targets,'portPaths',portPaths,'portOldNames',portOldNames, ...
    'boundaries',unique(boundaries,'stable'));
end

function tf=isBoundarySubsystem(bh)
tf=false; label="";
try
    label=string(get_param(bh,'LinkStatus'));
catch
end
if strlength(label)>0&&label~="none", tf=true; return; end
try
    vc=string(get_param(bh,'VariantControl'));
    if strlength(vc)>0, tf=true; end
catch
end
end

function s=boundaryLabel(bh,bp)
try
    ls=string(get_param(bh,'LinkStatus'));
catch
    ls="";
end
if strlength(ls)>0&&ls~="none", s="库引用: "+string(bp);
else, s="变体子系统: "+string(bp); end
end

function segs=segmentsOf(root)
segs=root; todo=root;
while ~isempty(todo)
    s=todo(1); todo(1)=[];
    ch=get_param(s,'LineChildren'); ch=ch(ch>0);
    segs=[segs;ch(:)];
    todo=[todo;ch(:)];
end
segs=unique(segs,'stable');
end

function r=lineRoot(l)
r=l;
p=get_param(r,'LineParent');
while p>0
    r=p; p=get_param(r,'LineParent');
end
end

function validateConflicts(targets,newName)
for k=1:numel(targets)
    sys=get_param(targets(k),'Parent');
    existing=find_system(sys,'SearchDepth',1,'Type','Block','Name',char(newName));
    if ischar(existing), existing={existing}; end
    for j=1:numel(existing)
        if get_param(existing{j},'Handle')~=targets(k)
            error('simunanju:rename:Conflict', ...
                'Cannot rename to "%s": %s already uses that name.',newName,existing{j});
        end
    end
end
end

function applyBlocks(handles,names)
for k=1:numel(handles)
    if ishandle(handles(k)), set_param(handles(k),'Name',char(names(k))); end
end
end

function applyLines(roots,rootNames,segments,segNames)
for k=1:numel(roots)
    if ishandle(roots(k)), set_param(roots(k),'Name',char(rootNames(k))); end
end
for k=1:numel(segments)
    if ishandle(segments(k)), set_param(segments(k),'Name',char(segNames(k))); end
end
end

function restoreAll(plan,portNames,rootNames,segNames)
applyLines(plan.rootLines,rootNames,plan.segments,segNames);
applyBlocks(plan.portHandles,portNames);
end

function redoAll(plan,newName)
applyBlocks(plan.portHandles,repmat(newName,numel(plan.portHandles),1));
applyLines(plan.rootLines,repmat(newName,numel(plan.rootLines),1), ...
    plan.segments,repmat(newName,numel(plan.segments),1));
end

function handles=blockHandles(blocks)
if ischar(blocks) || isstring(blocks),blocks=cellstr(blocks);end
if iscell(blocks)
    handles=zeros(numel(blocks),1);
    for k=1:numel(blocks)
        b=blocks{k};
        if isnumeric(b), handles(k)=double(b);
        else, handles(k)=get_param(char(b),'Handle'); end
    end
else
    handles=double(blocks(:));
end
end

function report=convertGotoFroms(ctx,blocks,opts)
%CONVERTGOTOFROMS Replace Goto/From connections by real lines, including chains.
% Tags are resolved by Simulink visibility (local/scoped/global). A Goto whose
% source is a From, or a From whose destination is a Goto, is resolved
% recursively until a real source and real destinations are found. All virtual
% blocks along the chain are removed and the real source is connected to each
% real destination through the hierarchy. Undo restores the complete graphical
% state (ports, lines, Goto/From) from a snapshot.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Tags',strings(0,1));
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('convertedTags',strings(0,1),'removedGotos',strings(0,1), ...
    'removedFroms',strings(0,1),'addedLines',0,'skipped',strings(0,1), ...
    'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
sys=char(ctx.SystemPath); model=bdroot(sys);
handles=resolveHandles(blocks);
% Bind the selection to actual transmitters, not every same-named tag in
% the model. A selected From may legitimately resolve outside the layer.
if isempty(handles)
    scopeBlocks=[findBlocks(sys,'Goto');findBlocks(sys,'From')];
    handles=cellfun(@(p)get_param(p,'Handle'),scopeBlocks);
end
tags=strings(0,1); selected=strings(0,1);
for h=reshape(handles,1,[])
    switch get_param(h,'BlockType')
        case 'Goto', sender=h;
        case 'From', sender=simunanju.analysis.tagPeers(h);
        otherwise,continue
    end
    tag=string(get_param(h,'GotoTag'));
    if ~isempty(opts.Tags) && ~ismember(tag,string(opts.Tags)),continue;end
    tags(end+1,1)=tag; %#ok<AGROW>
    if isscalar(sender),selected(end+1,1)=string(getfullname(sender));end %#ok<AGROW>
end
tags=unique(tags,'stable');
if isempty(tags)
    report.skipped="当前模型中没有 Goto/From 块";
    return
end
allGotos=findBlocks(model,'Goto'); allFroms=findBlocks(model,'From');
plans=struct('tag',{},'connections',{},'virtuals',{});
for ti=1:numel(tags)
    [p,why]=buildTagPlan(tags(ti),allGotos,allFroms,selected);
    if isempty(p)
        report.skipped(end+1,1)=tags(ti)+": "+why; %#ok<AGROW>
    else
        plans=[plans p];
        report.convertedTags(end+1,1)=tags(ti); %#ok<AGROW>
    end
end
if isempty(plans)
    report.skipped=unique(report.skipped,'stable'); return;
end
snap=simunanju.ops.graphicalSnapshot(sys);
% Conversion only removes the planned virtual blocks and their incident
% connections. Never replay unrelated bus parameters or reorder other ports.
virtuals=unique(vertcat(plans.virtuals));
snap.ports=[];snap.systems=[];snap.busBlocks=[];
snap.virtual=snap.virtual(ismember([snap.virtual.path],virtuals));
snap.lines=snap.lines(ismember([snap.lines.srcPath],virtuals) | ismember([snap.lines.dstPath],virtuals));
for k=1:numel(plans)
    for j=1:numel(plans(k).virtuals)
        v=plans(k).virtuals(j);
        if strcmp(get_param(char(v),'BlockType'),'Goto')
            report.removedGotos(end+1,1)=v; %#ok<AGROW>
        else
            report.removedFroms(end+1,1)=v; %#ok<AGROW>
        end
    end
end
report.removedGotos=unique(report.removedGotos,'stable');
report.removedFroms=unique(report.removedFroms,'stable');
box=simunanju.ops.StateBox(cell(0,1));
try
    report.addedLines=applyPlans(plans,box);
catch ME
    undoPlans(snap,box); rethrow(ME);
end
try
    ctx.push("Goto/From 转真实连线", ...
        @() undoPlans(snap,box), ...
        @() redoPlans(plans,box,snap));
catch ME
    undoPlans(snap,box); rethrow(ME);
end
report.skipped=unique(report.skipped,'stable');
end

function [plans,why]=buildTagPlan(tag,allGotos,allFroms,selected)
plans=[]; why="";
gch=strings(0,1);
for k=1:numel(allGotos)
    if ismember(string(allGotos{k}),selected) && string(get_param(allGotos{k},'GotoTag'))==tag
        gch(end+1,1)=string(allGotos{k}); %#ok<AGROW>
    end
end
if isempty(gch), why="找不到 Goto"; return; end
anyConnection=false;
for gi=1:numel(gch)
    gpath=gch(gi);
    [ok,srcPath,srcIdx,srcVirt]=resolveGotoSource(gpath,allGotos,strings(0,1));
    if ~ok, continue; end
    % A selected downstream tag can share its upstream transmitter with
    % other receivers. Resolve the whole component, or leave it intact.
    if ~isempty(srcVirt),gpath=srcVirt(end);end
    fch=visibleFroms(gpath,allFroms);
    if isempty(fch), continue; end
    dests=struct('path',{},'idx',{},'pts',{},'name',{});
    virtuals=[srcVirt; gpath];
    okAll=true;
    for j=1:numel(fch)
        [ok2,dd,virt]=resolveFromDests(fch(j),allGotos,allFroms,strings(0,1));
        if ~ok2, okAll=false; break; end
        dests=[dests dd];
        virtuals=[virtuals; fch(j); virt];
    end
    if ~okAll||isempty(dests), continue; end
    virtuals=unique(virtuals,'stable');
    conn=struct('srcPath',srcPath,'srcIdx',srcIdx,'dests',dests);
    p=struct('tag',tag,'connections',conn,'virtuals',virtuals);
    if isempty(plans), plans=p; else, plans(end+1)=p; end %#ok<AGROW>
    anyConnection=true;
end
if ~anyConnection, why="没有可解析的真实源/目的地"; end
end

function [ok,srcPath,srcIdx,virtuals]=resolveGotoSource(gpath,allGotos,visited)
ok=false; srcPath=""; srcIdx=0; virtuals=strings(0,1);
if any(visited==gpath), return; end
visited(end+1,1)=gpath;
gh=getSimulinkBlockHandle(char(gpath));
if gh<=0, return; end
inp=get_param(gh,'PortHandles').Inport;
if isempty(inp)||get_param(inp(1),'Line')<=0, return; end
root=lineRoot(get_param(inp(1),'Line'));
sp=get_param(root,'SrcPortHandle');
if ~isscalar(sp)||sp<=0, return; end
sb=string(get_param(sp,'Parent'));
bt=get_param(sb,'BlockType');
if strcmp(bt,'From')
    vis=visibleGotos(sb,allGotos);
    if numel(vis)~=1, return; end
    [ok2,sp2,si2,v2]=resolveGotoSource(vis(1),allGotos,visited);
    if ~ok2, return; end
    ok=true; srcPath=sp2; srcIdx=si2; virtuals=[sb; vis(1); v2];
    return
end
if any(strcmp(bt,{'Goto','From'})), return; end
idx=find(get_param(sb,'PortHandles').Outport==sp,1);
if isempty(idx), return; end
ok=true; srcPath=sb; srcIdx=idx;
end

function [ok,dests,virtuals]=resolveFromDests(fpath,allGotos,allFroms,visited)
ok=false; dests=struct('path',{},'idx',{},'pts',{},'name',{}); virtuals=strings(0,1);
if any(visited==fpath), return; end
visited(end+1,1)=fpath;
fh=getSimulinkBlockHandle(char(fpath));
if fh<=0, return; end
outp=get_param(fh,'PortHandles').Outport;
if isempty(outp)||get_param(outp(1),'Line')<=0, return; end
for sg=segmentsOf(lineRoot(get_param(outp(1),'Line')))'
    if any(get_param(sg,'LineChildren')>0),continue;end
    dps=get_param(sg,'DstPortHandle');
    if isempty(dps) || any(dps<=0),return;end
    for dp=reshape(dps,1,[])
        db=string(get_param(dp,'Parent'));
        idx=find(get_param(db,'PortHandles').Inport==dp,1);
        if isempty(idx), return; end
        bt=get_param(db,'BlockType');
        if strcmp(bt,'Goto')
            fs=visibleFroms(db,allFroms);
            if isempty(fs), return; end
            virtuals=[virtuals; db];
            for q=1:numel(fs)
                [ok2,dd,v2]=resolveFromDests(fs(q),allGotos,allFroms,visited);
                if ~ok2, return; end
                dests=[dests dd];
                virtuals=[virtuals; fs(q); v2];
            end
        else
            dests(end+1)=struct('path',db,'idx',idx, ...
                'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')));
        end
    end
end
if isempty(dests), return; end
dests=dedupeDests(dests);
virtuals=unique(virtuals,'stable');
ok=true;
end

function dests=dedupeDests(dests)
if isempty(dests), return; end
keep=true(size(dests));
for k=1:numel(dests)
    if ~keep(k), continue; end
    for j=k+1:numel(dests)
        if dests(j).path==dests(k).path&&dests(j).idx==dests(k).idx
            keep(j)=false;
        end
    end
end
dests=dests(keep);
end

function vis=visibleGotos(fromPath,gotos)
vis=resolvedPeers(fromPath,gotos);
end

function froms=visibleFroms(gpath,allFroms)
froms=resolvedPeers(gpath,allFroms);
end

function paths=resolvedPeers(block,allowed)
h=simunanju.analysis.tagPeers(char(block));
if isempty(h),paths=strings(0,1);return;end
paths=reshape(arrayfun(@(v)string(getfullname(v)),h),[],1);
% Never convert just a subset of a transmitter's receivers.
if ~all(ismember(paths,string(allowed))),paths=strings(0,1);end
end

function added=applyPlans(plans,box)
added=0;
virtuals=strings(0,1);
for k=1:numel(plans), virtuals=[virtuals; plans(k).virtuals]; end
virtuals=unique(virtuals,'stable');
for k=1:numel(virtuals)
    path=char(virtuals(k)); ph=get_param(path,'PortHandles');
    % A Goto owns one incoming leaf, a From owns its outgoing tree. Removing
    % only the block would leave a floating tip on a shared source net.
    for pin=reshape([ph.Inport(:);ph.Outport(:)],1,[])
        line=get_param(pin,'Line');
        if line>0,delete_line(line);end
    end
    delete_block(path);
end
seen=strings(0,1);
for k=1:numel(plans)
    for c=1:numel(plans(k).connections)
        con=plans(k).connections(c);
        for q=1:numel(con.dests)
            d=con.dests(q);
            key=con.srcPath+"/"+string(con.srcIdx)+"->"+d.path+"/"+string(d.idx);
            if any(seen==key), continue; end
            seen(end+1,1)=key; %#ok<AGROW>
            clearDest(d.path,d.idx);
            r=simunanju.ops.connectAcrossHierarchy(con.srcPath,con.srcIdx, ...
                d.path,d.idx,struct('PortName',plans(k).tag));
            box.Value{end+1,1}=r;
            added=added+numel(r.lines);
        end
    end
end
end

function undoPlans(snap,box)
for k=numel(box.Value):-1:1
    simunanju.ops.removeCreatedPath(box.Value{k});
end
box.Value={};
simunanju.ops.restoreGraphicalSnapshot(snap);
end

function redoPlans(plans,box,snap)
box.Value=cell(0,1);
try
    applyPlans(plans,box);
catch err
    undoPlans(snap,box);rethrow(err);
end
end

function clearDest(path,idx)
b=getSimulinkBlockHandle(char(path));
if b<=0, return; end
ph=get_param(b,'PortHandles');
if idx<=numel(ph.Inport)
    l=get_param(ph.Inport(idx),'Line');
    if l>0, delete_line(l); end
end
end

function b=findBlocks(sys,type)
b=find_system(sys,'Type','Block','BlockType',type);
if ischar(b), b={b}; end
if isempty(b), b={}; end
end

function handles=resolveHandles(blocks)
handles=zeros(0,1);
if isempty(blocks), return; end
items=blocks; if ~iscell(items), items=num2cell(items); end
for k=1:numel(items)
    b=items{k};
    if isnumeric(b), h=double(b);
    elseif ischar(b)||isstring(b)
        h=getSimulinkBlockHandle(char(b));
        if h<=0, h=get_param(char(b),'Handle'); end
    else, continue
    end
    if ishandle(h)&&h>0, handles(end+1,1)=h; end %#ok<AGROW>
end
handles=unique(handles,'stable');
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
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

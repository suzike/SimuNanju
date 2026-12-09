function report=straightenLines(ctx,blocks,opts)
%STRAIGHTENLINES Move signal neighbours of the selected blocks into one row.
% Forward aligns each destination block so its input port matches the selected
% block's output port; backward aligns each source block to the selected input.
% Moves are Y-only, collision-checked and capped; affected roots are re-routed.
% One undoable command with exact block rectangles and line points.
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('Direction',"both",'Recursive',false,'MaxDepth',2,'MaxShift',200,'Route',true);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
opts.Direction=string(opts.Direction);
assert(ismember(opts.Direction,["forward","backward","both"]),'simunanju:straighten:Options','Unknown Direction.');
report=struct('moved',strings(0,1),'skipped',0,'routed',0,'dryRun',ctx.DryRun);
if iscell(blocks), blocks=cellfun(@asHandle,blocks); end
selected=double(blocks(:));
if ctx.DryRun||isempty(selected), return; end
sys=char(ctx.SystemPath);
bs=find_system(sys,'SearchDepth',1,'Type','Block'); bs=bs(~strcmp(bs,sys)); bs=bs(:);
bh=zeros(numel(bs),1); for k=1:numel(bs), bh(k)=get_param(bs{k},'Handle'); end
pos=zeros(numel(bs),4);
for k=1:numel(bs), pos(k,:)=get_param(bs{k},'Position'); end
ls=find_system(sys,'SearchDepth',1,'FindAll','on','Type','line'); ls=ls(:);
pts=arrayfun(@(l)get_param(l,'Points'),ls,'UniformOutput',false);
before=struct('blocks',{bs},'pos',pos,'lines',ls,'points',{pts});
moved=false(numel(bs),1); movedBlocks=strings(0,1); skipped=0; roots=zeros(0,1);
queue=selected; depth=0;
while ~isempty(queue) && depth<opts.MaxDepth
    next=zeros(0,1);
    for c=reshape(queue,1,[])
        [nb,dl,rt]=neighbours(c,sys,opts.Direction);
        for k=1:numel(nb)
            b=nb(k);
            if any(selected==b)||any(bh==b & moved), continue; end
            idx=find(bh==b,1); if isempty(idx), continue; end
            delta=dl(k);
            if abs(delta)>opts.MaxShift, skipped=skipped+1; continue; end
            if delta==0, continue; end
            proposed=pos(idx,:)+[0 delta 0 delta];
            if any(proposed(3:4)<=proposed(1:2))||collides(proposed,pos,idx)
                skipped=skipped+1; continue
            end
            set_param(bs{idx},'Position',proposed); pos(idx,:)=proposed;
            moved(idx)=true; movedBlocks(end+1,1)=string(bs{idx}); %#ok<AGROW>
            roots=[roots;rt];
            next(end+1,1)=b; %#ok<AGROW>
        end
    end
    if ~opts.Recursive, break; end
    queue=next; depth=depth+1;
end
if isempty(movedBlocks), report.skipped=skipped; return; end
if opts.Route && ~isempty(roots)
    roots=unique(roots); roots=roots(ishandle(roots));
    try
        Simulink.BlockDiagram.routeLine(roots);
        report.routed=numel(roots);
    catch
        % Routing is best-effort; the translation itself is already valid.
    end
end
afterPos=zeros(numel(bs),4);
for k=1:numel(bs), afterPos(k,:)=get_param(bs{k},'Position'); end
afterPts=arrayfun(@(l)get_param(l,'Points'),ls,'UniformOutput',false);
after=struct('blocks',{bs},'pos',afterPos,'lines',ls,'points',{afterPts});
try
    ctx.push("从块拉直信号线", ...
        @() applyState(before), @() applyState(after));
catch ME
    applyState(before); rethrow(ME);
end
report.moved=movedBlocks; report.skipped=skipped;
end

function [blocks,deltas,roots]=neighbours(cur,sys,direction)
% Direct signal neighbours of one block with the Y shift that aligns the port.
blocks=zeros(0,1); deltas=zeros(0,1); roots=zeros(0,1);
ph=get_param(cur,'PortHandles');
if any(direction==["forward","both"])
    for p=ph.Outport(:).'
        l=get_param(p,'Line'); if l<=0, continue; end
        root=l; while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        sp=get_param(p,'Position'); ports=leafPorts(root);
        for d=reshape(ports,1,[])
            db=get_param(d,'Parent'); dbh=get_param(db,'Handle');
            if ~startsWith(getfullname(dbh),[sys '/']), continue; end
            dp=get_param(d,'Position');
            blocks(end+1,1)=dbh; deltas(end+1,1)=sp(2)-dp(2); roots(end+1,1)=root; %#ok<AGROW>
        end
    end
end
if any(direction==["backward","both"])
    for p=ph.Inport(:).'
        l=get_param(p,'Line'); if l<=0, continue; end
        root=l; while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        s=get_param(root,'SrcPortHandle'); if ~isscalar(s)||s<=0, continue; end
        sb=get_param(s,'Parent'); sbh=get_param(sb,'Handle');
        if ~startsWith(getfullname(sbh),[sys '/']), continue; end
        sp=get_param(s,'Position'); dp=get_param(p,'Position');
        blocks(end+1,1)=sbh; deltas(end+1,1)=dp(2)-sp(2); roots(end+1,1)=root; %#ok<AGROW>
    end
end
[blocks,ia]=unique(blocks,'stable'); deltas=deltas(ia); roots=roots(ia);
end

function ports=leafPorts(root)
ports=zeros(0,1); todo=root;
while ~isempty(todo)
    seg=todo(1); todo(1)=[];
    d=get_param(seg,'DstPortHandle');
    for q=reshape(d,1,[])
        if q>0, ports(end+1,1)=q; end %#ok<AGROW>
    end
    kids=get_param(seg,'LineChildren'); todo=[todo(:);kids(kids>0)];
end
end

function tf=collides(rect,pos,skip)
others=pos; others(skip,:)=[];
tf=any(others(:,1)<rect(3) & rect(1)<others(:,3) & others(:,2)<rect(4) & rect(2)<others(:,4));
end

function applyState(s)
for k=1:numel(s.blocks)
    if getSimulinkBlockHandle(s.blocks{k})>0, set_param(s.blocks{k},'Position',s.pos(k,:)); end
end
for k=1:numel(s.lines)
    if ishandle(s.lines(k)), set_param(s.lines(k),'Points',s.points{k}); end
end
end

function h=asHandle(b)
if isnumeric(b), h=double(b); else, h=double(get_param(char(b),'Handle')); end
end

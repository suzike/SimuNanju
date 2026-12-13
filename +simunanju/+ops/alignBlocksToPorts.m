function report=alignBlocksToPorts(ctx,blocks,direction,opts)
%ALIGNBLOCKSTOPORTS Centre selected blocks on their connected port rows.
% destinations: aim at the destination port Y range of the block's outputs.
% sources: aim at the source port Y range of the block's inputs.
% Resizable blocks may grow (with padding) to cover the range; others only move.
% One undoable command with exact rectangles; collision-checked.
arguments
    ctx
    blocks
    direction (1,1) string {mustBeMember(direction,["destinations","sources"])}
    opts (1,1) struct = struct()
end
defaults=struct('Pad',10,'AllowResize',true,'MaxShift',400);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('moved',strings(0,1),'skipped',0,'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
sys=char(ctx.SystemPath);
if iscell(blocks), h=cellfun(@asHandle,blocks); else, h=double(blocks(:)); end
h=h(:);
bs=find_system(sys,'SearchDepth',1,'Type','Block'); bs=bs(~strcmp(bs,sys)); bs=bs(:);
bh=zeros(numel(bs),1); for k=1:numel(bs), bh(k)=get_param(bs{k},'Handle'); end
pos=zeros(numel(bs),4); for k=1:numel(bs), pos(k,:)=get_param(bs{k},'Position'); end
before=[]; moved=strings(0,1); skipped=0;
resizable=["SubSystem","BusSelector","BusCreator","Mux","Demux","Sum"];
for k=1:numel(h)
    idx=find(bh==h(k),1); if isempty(idx), continue; end
    type=string(get_param(h(k),'BlockType'));
    ys=portRows(h(k),direction);
    if isempty(ys), continue; end
    lo=min(ys); hi=max(ys); center=(lo+hi)/2; rect=pos(idx,:); height=rect(4)-rect(2);
    newRect=rect;
    if opts.AllowResize && ismember(type,resizable) && (hi-lo)+2*opts.Pad>height
        height=(hi-lo)+2*opts.Pad;
        newRect(2)=round(center-height/2); newRect(4)=newRect(2)+height;
    else
        newRect(2)=round(center-height/2); newRect(4)=newRect(2)+height;
    end
    if newRect(2)==rect(2)&&newRect(4)==rect(4), continue; end
    if abs(newRect(2)-rect(2))>opts.MaxShift, skipped=skipped+1; continue; end
    others=pos; others(idx,:)=[];
    if any(others(:,1)<newRect(3)&newRect(1)<others(:,3)&others(:,2)<newRect(4)&newRect(2)<others(:,4))
        skipped=skipped+1; continue
    end
    if isempty(before),before=captureWiring(sys);end
    set_param(h(k),'Position',newRect); pos(idx,:)=get_param(h(k),'Position'); moved(end+1,1)=string(getfullname(h(k))); %#ok<AGROW>
end
if isempty(moved), report.skipped=skipped; return; end
try
    after=captureWiring(sys);
    ctx.push("对齐到端口行", @() replay(after,before), @() replay(before,after));
catch ME
    restoreWiring(before); rethrow(ME);
end
report.moved=moved; report.skipped=skipped;
end

function ys=portRows(block,direction)
ys=zeros(0,1); ph=get_param(block,'PortHandles');
if direction=="destinations"
    for p=ph.Outport(:).'
        l=get_param(p,'Line'); if l<=0, continue; end
        root=l; while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        for q=leafPorts(root).'
            pp=get_param(q,'Position'); ys(end+1,1)=pp(2); %#ok<AGROW>
        end
    end
else
    for p=ph.Inport(:).'
        l=get_param(p,'Line'); if l<=0, continue; end
        root=l; while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        s=get_param(root,'SrcPortHandle'); if ~isscalar(s)||s<=0, continue; end
        pp=get_param(s,'Position'); ys(end+1,1)=pp(2); %#ok<AGROW>
    end
end
ys=unique(ys(:));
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

function replay(expected,goal)
assert(isequaln(captureWiring(expected.scope),expected),'simunanju:align:Conflict', ...
    '对齐后图层已更改，未覆盖后续编辑。');
try
    restoreWiring(goal);
catch err
    restoreWiring(expected);rethrow(err);
end
end

function h=asHandle(b)
if isnumeric(b), h=double(b); else, h=double(get_param(char(b),'Handle')); end
end

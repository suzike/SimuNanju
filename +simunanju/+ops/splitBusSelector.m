function report=splitBusSelector(ctx,blocks,opts)
%SPLITBUSSELSELECTOR Split one Bus Selector below a chosen output signal.
% The original selector keeps the upper outputs; a new selector receives the
% lower outputs and all their original destinations. Both read the same bus.
% opts.AfterSignal  signal name or 1-based output index at which to split
arguments
    ctx
    blocks
    opts (1,1) struct = struct()
end
defaults=struct('AfterSignal',[]);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('original',"",'created',"",'kept',strings(0,1), ...
    'moved',strings(0,1),'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
h=oneHandle(blocks);
if ~strcmp(get_param(h,'BlockType'),'BusSelector')
    error('simunanju:bus:NotSelector','Select a Bus Selector block.');
end
sys=char(get_param(h,'Parent'));
bsPath=string(getfullname(h));
signals=splitSignals(string(get_param(h,'OutputSignals')));
if numel(signals)<2
    error('simunanju:bus:TooFew','The Bus Selector needs at least two outputs.');
end
k=splitIndex(signals,opts.AfterSignal);
if k<1||k>=numel(signals)
    error('simunanju:bus:SplitIndex','Choose a split point that leaves outputs on both sides.');
end
keep=signals(1:k); moved=signals(k+1:end);
bsPh=get_param(h,'PortHandles');
inLine=get_param(bsPh.Inport(1),'Line');
if inLine<=0
    error('simunanju:bus:NoBus','The Bus Selector input is not connected.');
end
root=lineRoot(inLine); sp=get_param(root,'SrcPortHandle');
if ~isscalar(sp)||sp<=0
    error('simunanju:bus:NoSource','The bus line has no source port.');
end
srcBlock=string(get_param(sp,'Parent'));
srcIdx=find(get_param(srcBlock,'PortHandles').Outport==sp,1);
movedDests=cell(numel(moved),1);
for j=1:numel(moved)
    q=k+j;
    l=get_param(bsPh.Outport(q),'Line');
    dd=struct('path',{},'idx',{},'pts',{},'name',{});
    if l>0
        for sg=segmentsOf(lineRoot(l))'
            if any(get_param(sg,'LineChildren')>0),continue;end
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp<=0, continue; end
                db=get_param(dp,'Parent');
                idx=find(get_param(db,'PortHandles').Inport==dp,1);
                if isempty(idx), continue; end
                dd(end+1)=struct('path',string(db),'idx',idx, ...
                    'pts',get_param(sg,'Points'), ...
                    'name',string(get_param(sg,'Name')));
            end
        end
    end
    movedDests{j}=dd;
end
bs2Name=uniqueBlockName(sys,"BusSelector");
bs2Path=string(sys)+"/"+bs2Name;
pos=get_param(h,'Position');
try
    removeMovedDestLines(movedDests);
    set_param(h,'OutputSignals',char(strjoin(keep,",")));
    add_block('built-in/BusSelector',char(bs2Path), ...
        'Position',[pos(1) pos(4)+60 pos(1)+40 pos(4)+100+20*numel(moved)], ...
        'OutputSignals',char(strjoin(moved,",")));
    add_line(sys,char(relSpec(srcBlock,srcIdx,sys)),char(bs2Name+"/1"), ...
        'autorouting','on');
    addMovedLines(sys,bs2Name,movedDests,1);
catch ME
    undoCore(sys,bsPath,bs2Path,signals,movedDests,k);
    rethrow(ME);
end
report.original=bsPath; report.created=bs2Path;
report.kept=keep; report.moved=moved;
try
    ctx.push("拆分 Bus Selector", ...
        @() undoCore(sys,bsPath,bs2Path,signals,movedDests,k), ...
        @() redoCore(sys,bsPath,bs2Path,keep,moved,movedDests,k));
catch ME
    undoCore(sys,bsPath,bs2Path,signals,movedDests,k); rethrow(ME);
end
end

function removeMovedDestLines(movedDests)
for j=1:numel(movedDests)
    for q=1:numel(movedDests{j})
        d=movedDests{j}(q);
        b=getSimulinkBlockHandle(char(d.path));
        if b<=0, continue; end
        ph=get_param(b,'PortHandles');
        if d.idx<=numel(ph.Inport)
            l=get_param(ph.Inport(d.idx),'Line');
            if l>0, delete_line(l); end
        end
    end
end
end

function undoCore(sys,bsPath,bs2Path,signals,movedDests,k)
removeSelectorNet(bs2Path);
try
    if getSimulinkBlockHandle(char(bs2Path))>0, delete_block(char(bs2Path)); end
catch
end
try
    set_param(char(bsPath),'OutputSignals',char(strjoin(signals,",")));
catch
end
% Output k stayed on the original selector. The first moved pin is k+1.
addMovedLines(sys,string(get_param(char(bsPath),'Name')),movedDests,k+1);
end

function redoCore(sys,bsPath,bs2Path,keep,moved,movedDests,k) %#ok<INUSD>
removeMovedDestLines(movedDests);
set_param(char(bsPath),'OutputSignals',char(strjoin(keep,",")));
if getSimulinkBlockHandle(char(bs2Path))<=0
    pos=get_param(char(bsPath),'Position');
    add_block('built-in/BusSelector',char(bs2Path), ...
        'Position',[pos(1) pos(4)+60 pos(1)+40 pos(4)+100+20*numel(moved)], ...
        'OutputSignals',char(strjoin(moved,",")));
end
ph=get_param(char(bsPath),'PortHandles');
l=get_param(ph.Inport(1),'Line'); root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
srcBlock=string(get_param(sp,'Parent'));
srcIdx=find(get_param(srcBlock,'PortHandles').Outport==sp,1);
add_line(sys,char(relSpec(srcBlock,srcIdx,sys)), ...
    char(string(get_param(bs2Path,'Name'))+"/1"),'autorouting','on');
addMovedLines(sys,string(get_param(bs2Path,'Name')),movedDests,1);
end

function addMovedLines(sys,bsName,movedDests,firstIdx)
for j=1:numel(movedDests)
    for q=1:numel(movedDests{j})
        d=movedDests{j}(q);
        lh=add_line(sys,char(bsName+"/"+string(firstIdx+j-1)), ...
            char(relSpec(d.path,d.idx,sys)),'autorouting','on');
        if strlength(d.name)>0
            try
                set_param(lh,'Name',char(d.name));
            catch
            end
        end
        try
            set_param(lh,'Points',d.pts);
        catch
        end
    end
end
end

function removeSelectorNet(bsPath)
if getSimulinkBlockHandle(char(bsPath))<=0, return; end
ph=get_param(char(bsPath),'PortHandles');
for p=reshape(ph.Outport,1,[])
    l=get_param(p,'Line');
    if l>0, delete_line(lineRoot(l)); end
end
if ~isempty(ph.Inport)
    l=get_param(ph.Inport(1),'Line');
    if l>0
        seg=leafInto(lineRoot(l),ph.Inport(1));
        if seg>0, delete_line(seg); end
    end
end
end

function k=splitIndex(signals,requested)
k=0;
if isempty(requested)
    [sel,ok]=listdlg('PromptString','在哪个输出信号下方拆分？', ...
        'SelectionMode','single','ListString',cellstr(signals),'ListSize',[300 160]);
    if ~ok, return; end
    k=sel;
elseif isstring(requested)||ischar(requested)
    k=find(signals==string(requested),1);
else
    k=double(requested);
end
end

function signals=splitSignals(text)
parts=strtrim(split(text,","));
signals=parts(strlength(parts)>0);
end

function name=uniqueBlockName(sys,base)
name=base; n=1;
while getSimulinkBlockHandle(string(sys)+"/"+name)>0
    name=base+"_"+string(n); n=n+1;
end
end

function h=oneHandle(blocks)
if isempty(blocks), error('simunanju:bus:NoSelection','Select a Bus Selector.'); end
if iscell(blocks), b=blocks{1}; else, b=blocks(1); end
if isnumeric(b), h=double(b); else, h=get_param(char(b),'Handle'); end
end

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end

function r=lineRoot(l)
r=l; p=get_param(r,'LineParent');
while p>0, r=p; p=get_param(r,'LineParent'); end
end

function seg=leafInto(root,port)
seg=0;
for s=segmentsOf(root)'
    ch=get_param(s,'LineChildren');
    if any(ch>0), continue; end
    if any(get_param(s,'DstPortHandle')==port), seg=s; return; end
end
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

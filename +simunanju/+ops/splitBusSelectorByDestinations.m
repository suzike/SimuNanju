function report=splitBusSelectorByDestinations(ctx,blocks,opts)
%SPLITBUSSELSELECTORBYDESTINATIONS Give every destination block its own selector.
% Each new Bus Selector reads the same bus and exposes only the signals that
% feed that destination. Signals with no destination are kept in a spare
% selector. Undo recreates the original selector and all original lines.
arguments
    ctx
    blocks
    opts (1,1) struct = struct() %#ok<INUSA>
end
report=struct('original',"",'created',strings(0,1),'groups',0,'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
h=oneHandle(blocks);
if ~strcmp(get_param(h,'BlockType'),'BusSelector')
    error('simunanju:bus:NotSelector','Select a Bus Selector block.');
end
sys=char(get_param(h,'Parent'));
bsPath=string(getfullname(h));
signals=splitSignals(string(get_param(h,'OutputSignals')));
bsPh=get_param(h,'PortHandles');
inLine=get_param(bsPh.Inport(1),'Line');
if inLine<=0, error('simunanju:bus:NoBus','The Bus Selector input is not connected.'); end
root=lineRoot(inLine); sp=get_param(root,'SrcPortHandle');
if ~isscalar(sp)||sp<=0, error('simunanju:bus:NoSource','The bus line has no source port.'); end
srcBlock=string(get_param(sp,'Parent'));
srcIdx=find(get_param(srcBlock,'PortHandles').Outport==sp,1);
outputDests=cell(numel(signals),1);
for j=1:numel(signals)
    l=get_param(bsPh.Outport(j),'Line');
    dd=struct('path',{},'idx',{},'pts',{},'name',{});
    if l>0
        for sg=segmentsOf(lineRoot(l))'
            dps=get_param(sg,'DstPortHandle');
            for dp=reshape(dps,1,[])
                if dp<=0, continue; end
                db=get_param(dp,'Parent');
                idx=find(get_param(db,'PortHandles').Inport==dp,1);
                if isempty(idx), continue; end
                if ~isempty(dd)&&any([dd.path]==string(db)&[dd.idx]==idx), continue; end
                dd(end+1)=struct('path',string(db),'idx',idx, ...
                    'pts',get_param(sg,'Points'), ...
                    'name',string(get_param(sg,'Name')));
            end
        end
    end
    outputDests{j}=dd;
end
% Group signals by destination block.
groupBlocks=strings(0,1); groupSigs=cell(0,1); groupDests=cell(0,1);
for j=1:numel(signals)
    for q=1:numel(outputDests{j})
        d=outputDests{j}(q);
        gi=find(groupBlocks==d.path,1);
        if isempty(gi)
            groupBlocks(end+1,1)=d.path; groupSigs{end+1,1}=j;
            groupDests{end+1,1}=d; %#ok<AGROW>
        else
            if ~any(groupSigs{gi}==j), groupSigs{gi}(end+1)=j; end
            groupDests{gi}(end+1)=d;
        end
    end
end
unused=find(cellfun(@(x) isempty(x),outputDests));
if ~isempty(unused)
    groupBlocks(end+1,1)="";
    groupSigs{end+1,1}=unused(:).';
    groupDests{end+1,1}=struct('path',{},'idx',{},'pts',{},'name',{});
end
pos=get_param(h,'Position'); originalName=string(get_param(h,'Name'));
created=strings(0,1);
y=pos(4)+40;
try
    removeDestLines(outputDests);
    removeAllOutputLines(h);
    removeInputLine(bsPath);
    try
        delete_block(char(bsPath));
    catch
    end
    for g=1:numel(groupBlocks)
        name=uniqueBlockName(sys,originalName+"_"+string(g));
        sigIdx=groupSigs{g};
        bs=string(sys)+"/"+name;
        add_block('built-in/BusSelector',char(bs), ...
            'Position',[pos(1) y pos(1)+40 y+40+20*numel(sigIdx)], ...
            'OutputSignals',char(strjoin(signals(sigIdx),",")));
        created(end+1,1)=bs; %#ok<AGROW>
        add_line(sys,char(relSpec(srcBlock,srcIdx,sys)),char(name+"/1"), ...
            'autorouting','on');
        for q=1:numel(groupDests{g})
            d=groupDests{g}(q);
            outIdx=findSignalOutput(sigIdx,signals,outputDests,d);
            lh=add_line(sys,char(name+"/"+string(outIdx)), ...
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
        y=y+80+20*numel(sigIdx);
    end
catch ME
    cleanupCreated(created);
    rebuildOriginal(sys,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx);
    rethrow(ME);
end
report.original=bsPath; report.created=created; report.groups=numel(created);
try
    ctx.push("按目的地拆分 Bus Selector", ...
        @() undoAll(sys,created,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx), ...
        @() redoAll(sys,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx));
catch ME
    undoAll(sys,created,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx);
    rethrow(ME);
end
end

function outIdx=findSignalOutput(sigIdx,signals,outputDests,d) %#ok<INUSD>
% Index of the signal within this group that owns the destination port.
outIdx=1;
for q=1:numel(sigIdx)
    if any(arrayfun(@(e) e.idx==d.idx&&e.path==d.path,outputDests{sigIdx(q)}))
        outIdx=q; return;
    end
end
end

function undoAll(sys,created,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx)
removeDestLines(outputDests);
cleanupCreated(created);
rebuildOriginal(sys,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx);
end

function cleanupCreated(created)
for k=numel(created):-1:1
    removeAllOutputLines(getSimulinkBlockHandle(char(created(k))));
    removeInputLine(created(k));
    try
        if getSimulinkBlockHandle(char(created(k)))>0, delete_block(char(created(k))); end
    catch
    end
end
end

function rebuildOriginal(sys,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx)
if getSimulinkBlockHandle(char(bsPath))>0
    removeDestLines(outputDests);
    removeAllOutputLines(getSimulinkBlockHandle(char(bsPath)));
    removeInputLine(bsPath);
    try
        delete_block(char(bsPath));
    catch
    end
end
removeDestLines(outputDests);
add_block('built-in/BusSelector',char(bsPath),'Position',pos, ...
    'OutputSignals',char(strjoin(signals,",")));
add_line(sys,char(relSpec(srcBlock,srcIdx,sys)), ...
    char(originalName+"/1"),'autorouting','on');
for j=1:numel(signals)
    for q=1:numel(outputDests{j})
        d=outputDests{j}(q);
        lh=add_line(sys,char(originalName+"/"+string(j)), ...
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

function redoAll(sys,bsPath,pos,originalName,signals,outputDests,srcBlock,srcIdx)
% Rebuild the grouped selectors from the same captured destination table.
unused=find(cellfun(@(x) isempty(x),outputDests));
groupBlocks=strings(0,1); groupSigs=cell(0,1); groupDests=cell(0,1);
for j=1:numel(signals)
    for q=1:numel(outputDests{j})
        d=outputDests{j}(q);
        gi=find(groupBlocks==d.path,1);
        if isempty(gi)
            groupBlocks(end+1,1)=d.path; groupSigs{end+1,1}=j; %#ok<AGROW>
            groupDests{end+1,1}=d; %#ok<AGROW>
        else
            if ~any(groupSigs{gi}==j), groupSigs{gi}(end+1)=j; end
            groupDests{gi}(end+1)=d;
        end
    end
end
if ~isempty(unused)
    groupBlocks(end+1,1)=""; groupSigs{end+1,1}=unused(:).';
    groupDests{end+1,1}=struct('path',{},'idx',{},'pts',{},'name',{});
end
if getSimulinkBlockHandle(char(bsPath))>0
    removeDestLines(outputDests);
    removeAllOutputLines(getSimulinkBlockHandle(char(bsPath)));
    removeInputLine(bsPath);
    try
        delete_block(char(bsPath));
    catch
    end
end
removeDestLines(outputDests);
y=pos(4)+40;
for g=1:numel(groupBlocks)
    name=uniqueBlockName(sys,originalName+"_"+string(g));
    sigIdx=groupSigs{g}; bs=string(sys)+"/"+name;
    add_block('built-in/BusSelector',char(bs), ...
        'Position',[pos(1) y pos(1)+40 y+40+20*numel(sigIdx)], ...
        'OutputSignals',char(strjoin(signals(sigIdx),",")));
    add_line(sys,char(relSpec(srcBlock,srcIdx,sys)),char(name+"/1"), ...
        'autorouting','on');
    for q=1:numel(groupDests{g})
        d=groupDests{g}(q);
        outIdx=findSignalOutput(sigIdx,signals,outputDests,d);
        lh=add_line(sys,char(name+"/"+string(outIdx)), ...
            char(relSpec(d.path,d.idx,sys)),'autorouting','on');
        try
        set_param(lh,'Points',d.pts);
    catch
    end
    end
    y=y+80+20*numel(sigIdx);
end
end

function removeDestLines(outputDests)
for j=1:numel(outputDests)
    for q=1:numel(outputDests{j})
        d=outputDests{j}(q);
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

function removeAllOutputLines(h)
if h<=0||~ishandle(h), return; end
ph=get_param(h,'PortHandles');
for p=reshape(ph.Outport,1,[])
    l=get_param(p,'Line');
    if l>0, delete_line(lineRoot(l)); end
end
end

function removeInputLine(bsPath)
h=getSimulinkBlockHandle(char(bsPath));
if h<=0, return; end
ph=get_param(h,'PortHandles');
if isempty(ph.Inport), return; end
l=get_param(ph.Inport(1),'Line');
if l<=0, return; end
seg=leafInto(lineRoot(l),ph.Inport(1));
if seg>0, delete_line(seg); end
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

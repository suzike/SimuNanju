function report=mergeBusSelectors(ctx,blocks,opts)
%MERGEBUSSELECTORS Merge selected selectors that read the same bus source.
% The first selected selector stays and exposes the union of all output
% signals; every destination keeps its binding. Other selectors are deleted.
% Undo recreates them at their original positions with their original outputs.
arguments
    ctx
    blocks
    opts (1,1) struct = struct() %#ok<INUSA>
end
report=struct('merged',"",'removed',strings(0,1),'signals',strings(0,1), ...
    'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
handles=resolveHandles(blocks);
if numel(handles)<2
    error('simunanju:bus:TooFew','Select at least two Bus Selectors.');
end
entries=struct('path',{},'name',{},'pos',{},'signals',{},'dests',{},'src',{});
for k=1:numel(handles)
    h=handles(k);
    if ~strcmp(get_param(h,'BlockType'),'BusSelector')
        error('simunanju:bus:NotSelector','All selected blocks must be Bus Selectors.');
    end
    signals=splitSignals(string(get_param(h,'OutputSignals')));
    ph=get_param(h,'PortHandles');
    l=get_param(ph.Inport(1),'Line');
    if l<=0, error('simunanju:bus:NoBus','Every selector must have a bus input.'); end
    root=lineRoot(l); sp=get_param(root,'SrcPortHandle');
    if ~isscalar(sp)||sp<=0, error('simunanju:bus:NoSource','The bus line has no source port.'); end
    srcPath=string(get_param(sp,'Parent'));
    srcIdx=find(get_param(srcPath,'PortHandles').Outport==sp,1);
    dests=cell(numel(signals),1);
    for j=1:numel(signals)
        lj=get_param(ph.Outport(j),'Line');
        dd=struct('path',{},'idx',{},'pts',{},'name',{});
        if lj>0
            for sg=segmentsOf(lineRoot(lj))'
                if any(get_param(sg,'LineChildren')>0),continue;end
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
        dests{j}=dd;
    end
    entries(end+1)=struct('path',string(getfullname(h)), ...
        'name',string(get_param(h,'Name')),'pos',get_param(h,'Position'), ...
        'signals',signals,'dests',{dests},'src',string(srcPath)+"/"+string(srcIdx));
end
for k=2:numel(entries)
    if entries(k).src~=entries(1).src
        error('simunanju:bus:DifferentSource','All selectors must read the same source port.');
    end
end
% Union of signal names and destinations, preserving first-seen order.
unionSignals=strings(0,1); unionDests=cell(0,1);
for k=1:numel(entries)
    for j=1:numel(entries(k).signals)
        si=find(unionSignals==entries(k).signals(j),1);
        if isempty(si)
            unionSignals(end+1,1)=entries(k).signals(j); %#ok<AGROW>
            unionDests{end+1,1}=entries(k).dests{j}; %#ok<AGROW>
        else
            unionDests{si}=mergeDests(unionDests{si},entries(k).dests{j});
        end
    end
end
srcPath=entries(1).src;
[srcBlock,srcIdx]=splitSrc(srcPath);
mergePath=entries(1).path; mergeName=entries(1).name;
try
    applyMerge(mergePath,mergeName,entries,unionSignals,unionDests,srcBlock,srcIdx);
catch ME
    undoMerge(entries,unionSignals,unionDests,srcBlock,srcIdx);
    rethrow(ME);
end
report.merged=mergePath; report.signals=unionSignals;
for k=2:numel(entries), report.removed(end+1,1)=entries(k).path; end
try
    ctx.push("合并 Bus Selector", ...
        @() undoMerge(entries,unionSignals,unionDests,srcBlock,srcIdx), ...
        @() redoMerge(entries,unionSignals,unionDests,srcBlock,srcIdx));
catch ME
    undoMerge(entries,unionSignals,unionDests,srcBlock,srcIdx); rethrow(ME);
end
end

function applyMerge(mergePath,mergeName,entries,unionSignals,unionDests,srcBlock,srcIdx)
sys=char(get_param(getSimulinkBlockHandle(char(mergePath)),'Parent'));
removeAllDestLines(entries);
for k=1:numel(entries)
    h=getSimulinkBlockHandle(char(entries(k).path));
    if h<=0, continue; end
    removeOutputLines(h);
    removeInputLine(entries(k).path);
    if k>1
        try
            delete_block(char(entries(k).path));
        catch
        end
    end
end
set_param(char(mergePath),'OutputSignals',char(strjoin(unionSignals,",")));
add_line(sys,char(relSpec(srcBlock,srcIdx,sys)),char(mergeName+"/1"),'autorouting','on');
for j=1:numel(unionSignals)
    for q=1:numel(unionDests{j})
        d=unionDests{j}(q);
        lh=add_line(sys,char(mergeName+"/"+string(j)), ...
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

function undoMerge(entries,unionSignals,unionDests,srcBlock,srcIdx) %#ok<INUSD>
removeAllDestLines(entries);
for k=1:numel(entries)
    h=getSimulinkBlockHandle(char(entries(k).path));
    if h<=0, continue; end
    removeOutputLines(h);
    removeInputLine(entries(k).path);
    removeDestLines(entries(k).dests);
end
sys=char(get_param(getSimulinkBlockHandle(char(entries(1).path)),'Parent'));
for k=1:numel(entries)
    h=getSimulinkBlockHandle(char(entries(k).path));
    if h<=0
        add_block('built-in/BusSelector',char(entries(k).path), ...
            'Position',entries(k).pos,'OutputSignals',char(strjoin(entries(k).signals,",")));
    else
        set_param(char(entries(k).path),'OutputSignals',char(strjoin(entries(k).signals,",")));
    end
end
for k=1:numel(entries)
    add_line(sys,char(relSpec(srcBlock,srcIdx,sys)), ...
        char(entries(k).name+"/1"),'autorouting','on');
    for j=1:numel(entries(k).signals)
        for q=1:numel(entries(k).dests{j})
            d=entries(k).dests{j}(q);
            lh=add_line(sys,char(entries(k).name+"/"+string(j)), ...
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
end

function redoMerge(entries,unionSignals,unionDests,srcBlock,srcIdx)
applyMerge(entries(1).path,entries(1).name,entries,unionSignals,unionDests,srcBlock,srcIdx);
end

function merged=mergeDests(a,b)
merged=a;
for k=1:numel(b)
    if isempty(merged)||~any([merged.path]==b(k).path&[merged.idx]==b(k).idx)
        merged(end+1)=b(k);
    end
end
end

function [block,idx]=splitSrc(src)
parts=split(src,"/");
idx=str2double(parts(end));
block=strjoin(parts(1:end-1),"/");
end

function removeAllDestLines(entries)
for k=1:numel(entries), removeDestLines(entries(k).dests); end
end

function removeDestLines(dests)
for j=1:numel(dests)
    for q=1:numel(dests{j})
        d=dests{j}(q);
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

function removeOutputLines(h)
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

function report=addOutputUpToHigherLevel(ctx,opts)
%ADDOUTPUTUPTOHIGHERLEVEL Add a new output port to the current subsystem and
% lead its signal up to a chosen ancestor system. The ancestor gets a new
% Outport block; the current subsystem gets a new Outport block. If a source
% block with a free output port is selected, it is connected to the new port.
arguments
    ctx
    opts (1,1) struct = struct()
end
defaults=struct('DestLevel',"",'Name',"sig",'SourceBlock',[]);
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('level',"",'name',"",'blocks',strings(0,1),'lines',zeros(0,1), ...
    'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
S=char(ctx.SystemPath);
if ~strcmp(get_param(S,'Type'),'block')
    error('simunanju:higher:Top','Open a subsystem before adding an output to a higher level.');
end
level=chooseLevel(S,string(opts.DestLevel));
if isempty(level), return; end
base=sanitize(string(opts.Name));
[inner,target,result]=createOutputPath(S,level,base,opts.SourceBlock);
report.level=string(level); report.name=base;
report.blocks=[inner;target;result.blocks]; report.lines=result.lines;
box=simunanju.ops.StateBox({result,inner,target});
try
    ctx.push("向上层引出输出信号", ...
        @() undoAll(box.Value{:}), ...
        @() redoAdd(box,S,level,base,opts.SourceBlock));
catch ME
    undoAll(result,inner,target); rethrow(ME);
end
end

function [inner,target,result]=createOutputPath(S,level,base,sourceBlock)
outName=uniquePortName(S,base);
add_block('built-in/Outport',char(string(S)+"/"+outName),'Position',outportPosition(S));
inner=string(S)+"/"+outName;
localLine=[]; target="";
try
    p=str2double(get_param(char(inner),'Port'));
    if ~isempty(sourceBlock)
        srcH=sourceBlock;
        if ~isnumeric(srcH),srcH=getSimulinkBlockHandle(char(srcH));end
        assert(ishandle(srcH) && strcmp(get_param(srcH,'Parent'),S), ...
            'simunanju:higher:Source','The selected source is no longer in this diagram.');
        ph=get_param(srcH,'PortHandles');
        q=find(arrayfun(@(pin)get_param(pin,'Line')<=0,ph.Outport),1);
        assert(~isempty(q),'simunanju:higher:Source','The source has no free output.');
        sink=get_param(char(inner),'PortHandles');
        localLine=add_line(S,ph.Outport(q),sink.Inport(1),'autorouting','on');
    end
    tName=uniquePortName(level,base);
    add_block('built-in/Outport',char(level+"/"+tName),'Position',outportPosition(level));
    target=string(level)+"/"+tName;
    result=simunanju.ops.connectAcrossHierarchy(S,p,target,1,struct('PortName',base));
    % The hierarchy helper starts outside S; its undo must include the feed inside S.
    result.lines=[localLine;result.lines];
catch ME
    undoAll(struct('lines',localLine),inner,target);
    rethrow(ME);
end
end

function undoAll(result,inner,target)
simunanju.ops.removeCreatedPath(result);
if strlength(target)>0 && getSimulinkBlockHandle(char(target))>0,delete_block(char(target));end
if getSimulinkBlockHandle(char(inner))>0,delete_block(char(inner));end
end

function redoAdd(box,S,level,base,sourceBlock)
[inner,target,result]=createOutputPath(S,level,base,sourceBlock);
box.Value={result,inner,target};
end

function level=chooseLevel(S,requested)
anc=ancestors(S);
if isempty(anc)
    error('simunanju:higher:NoAncestor','The current system has no ancestor system.');
end
if strlength(requested)>0
    if any(anc==requested), level=char(requested); return; end
    error('simunanju:higher:Level','The requested destination level is not an ancestor.');
end
[sel,ok]=listdlg('PromptString','选择信号去向的上级系统：','SelectionMode','single', ...
    'ListString',cellstr(anc),'ListSize',[420 180]);
if ~ok, level=''; return; end
level=char(anc(sel));
end

function anc=ancestors(S)
anc=strings(0,1); cur=char(get_param(S,'Parent'));
while strlength(string(cur))>0
    anc(end+1,1)=string(cur); %#ok<AGROW>
    if strcmp(get_param(cur,'Type'),'block_diagram'), break; end
    cur=char(get_param(cur,'Parent'));
end
end

function name=uniquePortName(sys,base)
used=strings(0,1);
blocks=find_system(sys,'SearchDepth',1,'Type','Block');
for k=1:numel(blocks), used(end+1,1)=string(get_param(blocks{k},'Name')); end %#ok<AGROW>
name=base; n=1;
while any(used==name)
    name=base+"_"+string(n); n=n+1;
end
end

function pos=outportPosition(sys)
blocks=find_system(sys,'SearchDepth',1,'Type','Block');
pos=[100 100 130 114];
if isempty(blocks), return; end
maxX=-inf; minY=inf;
for k=1:numel(blocks)
    p=get_param(blocks{k},'Position');
    maxX=max(maxX,p(3)); minY=min(minY,p(2));
end
pos=[maxX+80 minY maxX+110 minY+14];
end

function s=sanitize(s)
s=replace(strtrim(string(s)),"/","_");
if strlength(s)==0, s="sig"; end
end

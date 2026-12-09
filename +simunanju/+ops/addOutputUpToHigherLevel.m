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
try
    ctx.push("向上层引出输出信号", ...
        @() undoAll(result,inner,target), ...
        @() redoAdd(S,level,base,opts.SourceBlock));
catch ME
    undoAll(result,inner,target); rethrow(ME);
end
end

function [inner,target,result]=createOutputPath(S,level,base,sourceBlock)
outName=uniquePortName(S,base);
add_block('built-in/Outport',char(string(S)+"/"+outName),'Position',outportPosition(S));
inner=string(S)+"/"+outName;
p=str2double(get_param(char(inner),'Port'));
if ~isempty(sourceBlock)
    srcH=sourceBlock;
    if ~isnumeric(srcH), srcH=getSimulinkBlockHandle(char(srcH)); end
    if srcH>0&&strcmp(get_param(srcH,'Parent'),S)
        ph=get_param(srcH,'PortHandles');
        for q=1:numel(ph.Outport)
            if get_param(ph.Outport(q),'Line')<=0
                try
                    add_line(S,char(relSpec(string(getfullname(srcH)),q,S)), ...
                        char(outName+"/1"),'autorouting','on');
                catch
                end
                break
            end
        end
    end
end
tName=uniquePortName(level,base);
add_block('built-in/Outport',char(level+"/"+tName),'Position',outportPosition(level));
target=string(level)+"/"+tName;
try
    result=simunanju.ops.connectAcrossHierarchy(S,p,target,1, ...
        struct('PortName',base));
catch ME
    try
        delete_block(char(inner));
    catch
    end
    try
        delete_block(char(target));
    catch
    end
    rethrow(ME);
end
end

function undoAll(result,inner,target)
simunanju.ops.removeCreatedPath(result);
try
    if getSimulinkBlockHandle(char(inner))>0, delete_block(char(inner)); end
catch
end
try
    if getSimulinkBlockHandle(char(target))>0, delete_block(char(target)); end
catch
end
end

function redoAdd(S,level,base,sourceBlock)
createOutputPath(S,level,base,sourceBlock);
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

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end

function s=sanitize(s)
s=replace(strtrim(string(s)),"/","_");
if strlength(s)==0, s="sig"; end
end

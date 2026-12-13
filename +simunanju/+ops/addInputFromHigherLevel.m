function report=addInputFromHigherLevel(ctx,opts)
%ADDINPUTFROMHIGHERLEVEL Add a new input port to the current subsystem and
% bring its signal down from a chosen ancestor system. The ancestor gets a new
% Inport block; the current subsystem gets a new Inport block, and all
% intermediate subsystems get the necessary ports and lines.
arguments
    ctx
    opts (1,1) struct = struct()
end
defaults=struct('SourceLevel',"",'Name',"sig");
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('level',"",'name',"",'blocks',strings(0,1),'lines',zeros(0,1), ...
    'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
S=char(ctx.SystemPath);
if ~strcmp(get_param(S,'Type'),'block')
    error('simunanju:higher:Top','Open a subsystem before adding an input from a higher level.');
end
level=chooseLevel(S,string(opts.SourceLevel));
if isempty(level), return; end
base=sanitize(string(opts.Name));
[inner,src,result]=createInputPath(S,level,base);
report.level=string(level); report.name=base;
report.blocks=[inner;src;result.blocks]; report.lines=result.lines;
box=simunanju.ops.StateBox({result,inner,src});
try
    ctx.push("从上层引入输入信号", ...
        @() undoAll(box.Value{:}), ...
        @() redoAdd(box,S,level,base));
catch ME
    undoAll(result,inner,src); rethrow(ME);
end
end

function [inner,src,result]=createInputPath(S,level,base)
inName=uniquePortName(S,base);
add_block('built-in/Inport',char(string(S)+"/"+inName),'Position',inportPosition(S));
inner=string(S)+"/"+inName;
p=str2double(get_param(char(inner),'Port'));
srcName=uniquePortName(level,base);
add_block('built-in/Inport',char(level+"/"+srcName),'Position',inportPosition(level));
src=string(level)+"/"+srcName;
try
    result=simunanju.ops.connectAcrossHierarchy(src,1,S,p,struct('PortName',base));
catch ME
    try
        delete_block(char(inner));
    catch
    end
    try
        delete_block(char(src));
    catch
    end
    rethrow(ME);
end
end

function undoAll(result,inner,src)
simunanju.ops.removeCreatedPath(result);
try
    if getSimulinkBlockHandle(char(inner))>0, delete_block(char(inner)); end
catch
end
try
    if getSimulinkBlockHandle(char(src))>0, delete_block(char(src)); end
catch
end
end

function redoAdd(box,S,level,base)
[inner,src,result]=createInputPath(S,level,base);
box.Value={result,inner,src};
end

function level=chooseLevel(S,requested)
anc=ancestors(S);
if isempty(anc)
    error('simunanju:higher:NoAncestor','The current system has no ancestor system.');
end
if strlength(requested)>0
    if any(anc==requested), level=char(requested); return; end
    error('simunanju:higher:Level','The requested source level is not an ancestor.');
end
[sel,ok]=listdlg('PromptString','选择信号来源的上级系统：','SelectionMode','single', ...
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

function pos=inportPosition(sys)
blocks=find_system(sys,'SearchDepth',1,'Type','Block');
pos=[100 100 130 114];
if isempty(blocks), return; end
minX=inf; minY=inf;
for k=1:numel(blocks)
    p=get_param(blocks{k},'Position');
    minX=min(minX,p(1)); minY=min(minY,p(2));
end
pos=[minX-120 minY minX-90 minY+14];
end

function s=sanitize(s)
s=replace(strtrim(string(s)),"/","_");
if strlength(s)==0, s="sig"; end
end

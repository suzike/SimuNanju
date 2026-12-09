function result=connectAcrossHierarchy(srcBlock,srcPort,dstBlock,dstPort,opts)
%CONNECTACROSSHIERARCHY Draw a real signal path between two block ports.
% Adds the necessary Outport blocks on the source's ancestor chain, Inport
% blocks on the destination's ancestor chain, and the lines between them.
% Returns the created block paths and line handles. On failure everything
% created here is removed again.
% opts.PortName  base name for created ports (default "sig")
arguments
    srcBlock
    srcPort (1,1) double
    dstBlock
    dstPort (1,1) double
    opts (1,1) struct = struct()
end
defaults=struct('PortName',"sig");
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
srcH=asHandle(srcBlock); dstH=asHandle(dstBlock);
if srcH<=0||dstH<=0
    error('simunanju:hierarchy:Block','Source or destination block does not exist.');
end
if ~strcmp(bdroot(getfullname(srcH)),bdroot(getfullname(dstH)))
    error('simunanju:hierarchy:Model','Both blocks must belong to the same model.');
end
srcSys=char(get_param(srcH,'Parent')); dstSys=char(get_param(dstH,'Parent'));
srcPath=string(getfullname(srcH)); dstPath=string(getfullname(dstH));
base=sanitize(string(opts.PortName));
result=struct('blocks',strings(0,1),'lines',zeros(0,1),'srcSystem',srcSys, ...
    'dstSystem',dstSys,'baseName',base);
if strcmp(srcSys,dstSys)
    lh=add_line(srcSys,char(relSpec(srcPath,srcPort,srcSys)), ...
        char(relSpec(dstPath,dstPort,dstSys)),'autorouting','on');
    result.lines=lh;
    return
end
common=commonSystem(srcSys,dstSys);
createdBlocks=strings(0,1); createdLines=zeros(0,1);
try
    % Upward: source signal leaves each ancestor subsystem through a new Outport.
    curSys=srcSys; curSpec=relSpec(srcPath,srcPort,curSys);
    while ~strcmp(curSys,common)
        parentSys=char(get_param(curSys,'Parent'));
        name=uniquePortName(curSys,base);
        add_block('built-in/Outport',char(string(curSys)+"/"+name), ...
            'Position',outportPosition(curSys));
        blockPath=string(curSys)+"/"+name;
        createdBlocks(end+1,1)=blockPath; %#ok<AGROW>
        outIdx=str2double(get_param(char(blockPath),'Port'));
        lh=add_line(curSys,char(curSpec),char(name+"/1"),'autorouting','on');
        createdLines(end+1,1)=lh; %#ok<AGROW>
        curSpec=relSpec(string(curSys),outIdx,parentSys);
        curSys=parentSys;
    end
    % Downward: destination subsystem receives a new Inport at each level.
    chain=strings(0,1); cur=dstSys;
    while ~strcmp(cur,common)
        chain(end+1,1)=string(cur); %#ok<AGROW>
        cur=char(get_param(cur,'Parent'));
    end
    chain=flipud(chain);
    for k=1:numel(chain)
        childSys=char(chain(k));
        parentSys=char(get_param(childSys,'Parent'));
        name=uniquePortName(childSys,base);
        add_block('built-in/Inport',char(string(childSys)+"/"+name), ...
            'Position',inportPosition(childSys));
        blockPath=string(childSys)+"/"+name;
        createdBlocks(end+1,1)=blockPath; %#ok<AGROW>
        inIdx=str2double(get_param(char(blockPath),'Port'));
        lh=add_line(parentSys,char(curSpec), ...
            char(relSpec(string(childSys),inIdx,parentSys)),'autorouting','on');
        createdLines(end+1,1)=lh; %#ok<AGROW>
        curSpec=relSpec(blockPath,1,childSys);
    end
    lh=add_line(dstSys,char(curSpec), ...
        char(relSpec(dstPath,dstPort,dstSys)),'autorouting','on');
    createdLines(end+1,1)=lh;
catch ME
    deleteCreated(createdLines,createdBlocks);
    rethrow(ME);
end
result.blocks=createdBlocks; result.lines=createdLines;
end

function deleteCreated(lines,blocks)
for k=numel(lines):-1:1
    try
        if ishandle(lines(k)), delete_line(lines(k)); end
    catch
    end
end
for k=numel(blocks):-1:1
    try
        if getSimulinkBlockHandle(char(blocks(k)))>0
            delete_block(char(blocks(k)));
        end
    catch
    end
end
end

function common=commonSystem(a,b)
pa=split(string(a),"/"); pb=split(string(b),"/");
n=min(numel(pa),numel(pb)); k=0;
while k<n&&strcmp(pa(k+1),pb(k+1)), k=k+1; end
common=strjoin(pa(1:k),"/");
if strlength(common)==0, common=string(bdroot(a)); end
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

function s=relSpec(blockPath,idx,sys)
b=string(blockPath); prefix=string(sys)+"/";
if startsWith(b,prefix), b=extractAfter(b,strlength(prefix)); end
s=b+"/"+string(idx);
end

function h=asHandle(block)
if isnumeric(block), h=double(block); return; end
h=getSimulinkBlockHandle(char(block));
if h<=0, h=get_param(char(block),'Handle'); end
end

function s=sanitize(s)
s=replace(strtrim(string(s)),"/","_");
if strlength(s)==0, s="sig"; end
end

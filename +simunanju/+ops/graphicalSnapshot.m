function state=graphicalSnapshot(model)
%GRAPHICALSNAPSHOT Capture all visible Inport/Outport blocks and line leaves.
% Used to undo destructive cross-hierarchy removals that delete port blocks
% and line trees. Only graphical state is captured (no configuration sets).
scope=getfullname(get_param(model,'Handle'));
model=char(bdroot(scope));
state=struct();
state.model=string(model);
% Leaf points alone cannot recover the tap of a shared trunk. Capture the
% edited layer once; the port/leaf records below handle hierarchy crossings.
state.wiring=captureWiring(scope);
ports=[];
for type={'Inport','Outport'}
    blocks=find_system(model,'Type','Block','BlockType',type{1});
    if ischar(blocks), blocks={blocks}; end
    for k=1:numel(blocks)
        p=blocks{k};
        e=struct('path',string(p),'parent',string(get_param(p,'Parent')), ...
            'name',string(get_param(p,'Name')), ...
            'type',string(type{1}), ...
            'port',str2double(get_param(p,'Port')), ...
            'pos',get_param(p,'Position'),'props',captureProps(p));
        if isempty(ports), ports=e; else, ports(end+1)=e; end %#ok<AGROW>
    end
end
if isempty(ports)
    state.ports=struct('path',{},'parent',{},'name',{},'type',{}, ...
        'port',{},'pos',{},'props',{});
else
    state.ports=ports;
end
% Port order per system/type.
systems=strings(0,1);
if ~isempty(ports), systems=unique([ports.parent],'stable'); end
state.systems=struct('path',{},'type',{},'entries',{});
for s=1:numel(systems)
    for type={'Inport','Outport'}
        idx=find([ports.parent]==systems(s)&[ports.type]==string(type{1}));
        if isempty(idx), continue; end
        entries=ports(idx);
        [~,order]=sort([entries.port]);
        entries=entries(order);
        state.systems(end+1)=struct('path',systems(s),'type',string(type{1}), ...
            'entries',entries);
    end
end
% Goto/From virtual blocks.
virtual=struct('path',{},'type',{},'pos',{},'props',{});
for type={'Goto','From'}
    blocks=find_system(model,'Type','Block','BlockType',type{1});
    if ischar(blocks), blocks={blocks}; end
    for k=1:numel(blocks)
        e=struct('path',string(blocks{k}),'type',string(type{1}), ...
            'pos',get_param(blocks{k},'Position'), ...
            'props',captureVirtualProps(blocks{k}));
        if isempty(virtual), virtual=e; else, virtual(end+1)=e; end %#ok<AGROW>
    end
end
state.virtual=virtual;
% Bus Creator/Selector parameters.
busBlocks=struct('path',{},'type',{},'params',{});
for type={'BusCreator','BusSelector'}
    blocks=find_system(model,'Type','Block','BlockType',type{1});
    if ischar(blocks), blocks={blocks}; end
    for k=1:numel(blocks)
        params=struct();
        if strcmp(type{1},'BusCreator')
            try
                params.Inputs=get_param(blocks{k},'Inputs');
            catch
            end
        else
            try
                params.OutputSignals=get_param(blocks{k},'OutputSignals');
            catch
            end
        end
        busBlocks(end+1)=struct('path',string(blocks{k}),'type',string(type{1}), ...
            'params',params);
    end
end
state.busBlocks=busBlocks;
% Line leaves.
lines=find_system(model,'FindAll','on','Type','line');
leaves=struct('sys',{},'srcPath',{},'srcIdx',{},'dstPath',{},'dstIdx',{}, ...
    'pts',{},'name',{},'outputProps',{});
roots=zeros(0,1);
for k=1:numel(lines)
    l=lines(k); p=get_param(l,'LineParent');
    if p<=0, roots(end+1,1)=l; end %#ok<AGROW>
end
for r=reshape(roots,1,[])
    src=get_param(r,'SrcPortHandle');
    if ~isscalar(src)||src<=0, continue; end
    srcPath=string(get_param(src,'Parent'));
    srcIdx=find(get_param(srcPath,'PortHandles').Outport==src,1);
    if isempty(srcIdx), continue; end
    props=struct();
    for key={'DataLogging','DataLoggingNameMode','DataLoggingName','DataLoggingDecimateData', ...
            'DataLoggingDecimation','DataLoggingSampleTime','DataLoggingLimitDataPoints', ...
            'DataLoggingMaxPoints','TestPoint','MustResolveToSignalObject','ShowPropagatedSignals'}
        props.(key{1})=get_param(src,key{1});
    end
    for sg=segmentsOf(r)'
        if any(get_param(sg,'LineChildren')>0),continue;end
        dps=get_param(sg,'DstPortHandle');
        for dp=reshape(dps,1,[])
            if dp<=0, continue; end
            dstPath=string(get_param(dp,'Parent'));
            dstIdx=find(get_param(dstPath,'PortHandles').Inport==dp,1);
            if isempty(dstIdx), continue; end
            e=struct('sys',string(get_param(dstPath,'Parent')), ...
                'srcPath',srcPath,'srcIdx',srcIdx, ...
                'dstPath',dstPath,'dstIdx',dstIdx, ...
                'pts',get_param(sg,'Points'),'name',string(get_param(sg,'Name')),'outputProps',props);
            if isempty(leaves), leaves=e; else, leaves(end+1)=e; end %#ok<AGROW>
        end
    end
end
state.lines=leaves;
end

function props=captureVirtualProps(h)
props=struct(); names={'GotoTag','TagVisibility','IconDisplay','SampleTime', ...
    'Orientation','ShowName','NamePlacement','ForegroundColor','BackgroundColor', ...
    'DropShadow','AttributesFormatString','Description'};
for k=1:numel(names)
    try
        props.(names{k})=get_param(h,names{k});
    catch
    end
end
end

function props=captureProps(h)
props=struct(); names={'Orientation','ForegroundColor','BackgroundColor', ...
    'ShowName','NamePlacement','DropShadow','AttributesFormatString','Description'};
for k=1:numel(names)
    try
        props.(names{k})=get_param(h,names{k});
    catch
    end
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

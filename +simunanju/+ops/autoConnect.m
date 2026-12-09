function report=autoConnect(ctx,opts)
%AUTOCONNECT Connect uniquely name-matched source and sink ports in this system.
% Sources: subsystem output ports (inside Outport block names) and Inport blocks.
% Sinks: subsystem input ports (inside Inport block names) and Outport blocks.
% Only an unconnected sink with exactly one matching source is connected.
% Unnamed ports and Simulink's automatic names (In1, Out4, ...) are never
% matched: two unrelated ports both called 'In1' would otherwise be wired
% together silently. Set ConnectDefaultNames=true to opt back in.
% Scope: a block path restricts the pass to lines touching that block.
arguments
    ctx
    opts (1,1) struct = struct()
end
defaults=struct('IgnoreCase',false,'ConnectDefaultNames',false,'Scope','');
for f=reshape(fieldnames(defaults),1,[])
    if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end
end
report=struct('added',strings(0,1),'ambiguous',strings(0,1),'alreadyConnected',0, ...
    'skippedDefaultNames',strings(0,1),'dryRun',ctx.DryRun);
if ctx.DryRun, return; end
sys=char(ctx.SystemPath);
blocks=find_system(sys,'SearchDepth',1,'Type','Block'); blocks=blocks(~strcmp(blocks,sys));
scopeBlock='';
if ~isempty(opts.Scope)
    scopeBlock=char(opts.Scope);
    if ~ismember(scopeBlock,blocks)
        error('simunanju:autoConnect:Scope','Scope 必须是本层的直接子块：%s',scopeBlock);
    end
end
srcName=strings(0,1); srcSpec=strings(0,1);
snkName=strings(0,1); snkSpec=strings(0,1);
for k=1:numel(blocks)
    b=blocks{k}; type=get_param(b,'BlockType');
    switch type
        case 'SubSystem'
            ins=find_system(b,'SearchDepth',1,'Type','Block','BlockType','Inport');
            for j=1:numel(ins)
                snkName(end+1,1)=string(get_param(ins{j},'Name')); %#ok<AGROW>
                snkSpec(end+1,1)=string(b)+"/"+string(get_param(ins{j},'Port')); %#ok<AGROW>
            end
            outs=find_system(b,'SearchDepth',1,'Type','Block','BlockType','Outport');
            for j=1:numel(outs)
                srcName(end+1,1)=string(get_param(outs{j},'Name')); %#ok<AGROW>
                srcSpec(end+1,1)=string(b)+"/"+string(get_param(outs{j},'Port')); %#ok<AGROW>
            end
        case 'Inport'
            srcName(end+1,1)=string(get_param(b,'Name')); srcSpec(end+1,1)=string(b)+"/1"; %#ok<AGROW>
        case 'Outport'
            snkName(end+1,1)=string(get_param(b,'Name')); snkSpec(end+1,1)=string(b)+"/1"; %#ok<AGROW>
    end
end
pairs=strings(0,2);
for i=1:numel(snkName)
    if ~opts.ConnectDefaultNames && isDefaultName(snkName(i))
        report.skippedDefaultNames(end+1,1)=snkName(i); %#ok<AGROW>
        continue
    end
    if opts.IgnoreCase, m=find(strcmpi(srcName,snkName(i))); else, m=find(srcName==snkName(i)); end
    if ~opts.ConnectDefaultNames
        m=m(~arrayfun(@(s) isDefaultName(s), srcName(m)));
    end
    if numel(m)~=1
        if numel(m)>1, report.ambiguous(end+1,1)=snkName(i); end
        continue
    end
    if ~isempty(scopeBlock) && ~touchesScope(srcSpec(m),snkSpec(i),scopeBlock)
        continue
    end
    parts=split(snkSpec(i),"/"); b=strjoin(parts(1:end-1),"/"); p=str2double(parts(end));
    ph=get_param(char(b),'PortHandles');
    if p<1||p>numel(ph.Inport)||get_param(ph.Inport(p),'Line')>0
        report.alreadyConnected=report.alreadyConnected+1; continue
    end
    add_line(sys,char(relSpec(srcSpec(m),sys)),char(relSpec(snkSpec(i),sys)),'autorouting','on');
    pairs(end+1,:)=[srcSpec(m) snkSpec(i)]; %#ok<AGROW>
    report.added(end+1,1)=snkName(i); %#ok<AGROW>
end
if isempty(pairs), return; end
try
    ctx.push("按端口名自动连线", @() removeAt(pairs), @() addAt(sys,pairs));
catch ME
    removeAt(pairs); rethrow(ME);
end
end

function s=relSpec(spec,sys)
s=spec;
if startsWith(s,string(sys)+"/"), s=extractAfter(s,strlength(string(sys))+1); end
end

function tf=isDefaultName(name)
% Simulink's automatic port names carry no user intent: matching them wires
% unrelated ports together. Empty/whitespace names are equally meaningless.
s=strtrim(char(name));
tf=isempty(s) || ~isempty(regexp(s,'^(In|Out)\d+$','once'));
end

function tf=touchesScope(srcSpec,snkSpec,scopeBlock)
% A scoped pass only connects lines whose source or sink belongs to the block.
sb=string(scopeBlock);
tf=startsWith(srcSpec,sb+"/") || startsWith(snkSpec,sb+"/") || srcSpec==sb || snkSpec==sb;
end

function removeAt(pairs)
for k=1:size(pairs,1)
    parts=split(pairs(k,2),"/"); b=strjoin(parts(1:end-1),"/"); p=str2double(parts(end));
    try
        ph=get_param(char(b),'PortHandles');
        if p<=numel(ph.Inport)&&get_param(ph.Inport(p),'Line')>0, delete_line(get_param(ph.Inport(p),'Line')); end
    catch
    end
end
end

function addAt(sys,pairs)
for k=1:size(pairs,1)
    parts=split(pairs(k,2),"/"); b=strjoin(parts(1:end-1),"/"); p=str2double(parts(end));
    ph=get_param(char(b),'PortHandles');
    if p>numel(ph.Inport)||get_param(ph.Inport(p),'Line')>0, continue; end
    try
        add_line(sys,char(relSpec(pairs(k,1),sys)),char(relSpec(pairs(k,2),sys)),'autorouting','on');
    catch
    end
end
end

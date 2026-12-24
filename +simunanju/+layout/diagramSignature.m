function [semantic, geometry, branches] = diagramSignature(sys)
%DIAGRAMSIGNATURE Compare one editor scope across models without comparing handles.
% Endpoints are relative block paths + port kind + port number. Preserve the
% signal tree's metadata, independent of how the router splits empty branches.
% Optional third result also distinguishes unlabeled branch partitions and depth.
% Block properties are read in batches, endpoint keys are computed once per
% port, and behavior-key masks are cached by dialog-field list.
sys = getfullname(get_param(sys,'Handle')); model = bdroot(sys);
bs = find_system(sys,'SearchDepth',1,'FollowLinks','off','LookUnderMasks','all','Type','block');
bs = sort(bs(~strcmp(bs,sys)));
lines = find_system(sys,'SearchDepth',1,'FindAll','on','FollowLinks','off','LookUnderMasks','all','Type','line');
wantGeometry = nargout > 1;
if nargout>2, branches=strings(numel(lines),1); end
geometry = struct('positions',zeros(numel(bs),4),'segments',strings(0,1),'orientations',strings(numel(bs),1));
n = numel(bs);
types = getParamCell(bs,'BlockType');
commented = getParamCell(bs,'Commented');
refs = getParamCell(bs,'ReferenceBlock');
orient = getParamCell(bs,'Orientation');
positions = getParamCell(bs,'Position');
portKeys = containers.Map('KeyType','double','ValueType','char');
blocks = cell(n,1); ports = cell(0,1); wires = cell(0,1); attrs = cell(0,1); chartMeta = strings(0,1);
logFields={'DataLogging','DataLoggingNameMode','DataLoggingName','DataLoggingDecimateData', ...
    'DataLoggingDecimation','DataLoggingSampleTime','DataLoggingLimitDataPoints', ...
    'DataLoggingMaxPoints','TestPoint','MustResolveToSignalObject'};
% Read expressions, never evaluate model or workspace code. These common
% behavior parameters supplement (but do not replace) a simulation comparison.
behaviorKeys={'Gain','Value','Inputs','Port','SampleTime','InitialCondition','Numerator','Denominator', ...
    'Multiplication','UpperLimit','LowerLimit','Threshold','OutDataTypeStr','RndMeth','SaturateOnIntegerOverflow', ...
    'Operator','Criteria','PortDimensions','SignalType','OutputSignals','VariableName','GotoTag','TagVisibility', ...
    'TreatAsAtomicUnit','DelayLength','Amplitude','Frequency','Phase','Time','Before','After'};
for i = 1:n
    b = bs{i}; rel = b(numel(sys)+2:end);
    sfType=''; try, sfType=get_param(b,'SFBlockType'); catch, end
    if ischar(sfType) && any(strcmp(sfType,{'Chart','State Transition Table','Truth Table','MATLAB Function'}))
        fingerprint=stateflowFingerprint(b,model);
        if isempty(fingerprint)
            error('simunanju:preview:UnsupportedChart','Cannot fingerprint Stateflow chart in %s; source has not been edited.',b);
        end
        chartMeta(end+1,1)=fingerprint; %#ok<AGROW>
    end
    ph = get_param(b,'PortHandles'); kinds = fieldnames(ph);
    declared=get_param(b,'DialogParameters'); keys={};
    if ~isempty(declared),keys=behaviorKeys(behaviorMask(fieldnames(declared),behaviorKeys));keys=keys(:);end
    values=cellfun(@(f)get_param(b,f),keys,'UniformOutput',false);
    % Orientation is a graphical attribute (it mirrors the icon and port
    % sides); port numbers and connectivity are unchanged by it. Layout may
    % normalise it, so it belongs to geometry, not to the semantic record.
    blocks{i} = {rel,types{i},cellfun(@(k) numel(ph.(k)),kinds), ...
        commented{i},refs{i},keys,values};
    if wantGeometry
        geometry.positions(i,:) = positions{i};
        geometry.orientations(i) = string(orient{i});
    end
    for j = 1:numel(kinds)
        kind = kinds{j}; hs = ph.(kind);
        if isempty(hs), continue; end
        for k = 1:numel(hs)
            port = hs(k); lh = get_param(port,'Line');
            if strcmp(kind,'Outport')
                values=cellfun(@(f) get_param(port,f),logFields,'UniformOutput',false);
                ports{end+1,1} = [{rel,k},values]; %#ok<AGROW>
            else
                from = '';
                if lh ~= -1
                    root = lh;
                    while get_param(root,'LineParent') ~= -1, root = get_param(root,'LineParent'); end
                    from = portKey(get_param(root,'SrcPortHandle'),portKeys,sys);
                end
                % Inputs and control/physical ports share the wire record; the
                % kind and index together identify the port.
                wires{end+1,1} = {rel,[kind ':' num2str(k)],from}; %#ok<AGROW>
            end
        end
    end
end
% A router may change the number of line segments. Associate a non-empty
% label/tag/description with the set of destinations it actually annotates.
lineRoot = zeros(numel(lines),1);
lineSrc = strings(numel(lines),1);
lineDest = cell(numel(lines),1);
lineMeta = cell(numel(lines),1);
lineHandle = double(lines(:));
for i = 1:numel(lines)
    h = lines(i); targets = get_param(h,'DstPortHandle');
    if any(targets == -1) || isempty(targets)
        error('simunanju:preview:Dangling','Dangling signal in %s; automatic routing skipped.',sys);
    end
    root = h; depth=0;
    while get_param(root,'LineParent') ~= -1
        root = get_param(root,'LineParent'); depth=depth+1;
    end
    src = portKey(get_param(root,'SrcPortHandle'),portKeys,sys);
    nm = get_param(h,'Name'); tag = get_param(h,'Tag'); desc = get_param(h,'Description');
    lineRoot(i) = root; lineSrc(i) = string(src); lineMeta{i} = {nm,tag,desc};
    if wantGeometry || ~isempty(nm) || ~isempty(tag) || ~isempty(desc)
        dest = sort(arrayfun(@(p) string(portKey(p,portKeys,sys)),targets(:)));
        lineDest{i} = dest;
        if nargout>2, branches(i)=string(jsonencode({depth,src,cellstr(dest)})); end
        if wantGeometry
            geometry.segments(end+1,1) = string(jsonencode({src,cellstr(dest),get_param(h,'Points')}));
        end
    end
end
for rr = reshape(unique(lineRoot(lineRoot > 0)),1,[])
    idx = find(lineRoot == rr);
    ir = find(lineHandle(idx) == rr,1);
    if isempty(ir), ir = 1; end
    rootMeta = lineMeta{idx(ir)};
    keys = strings(numel(idx),1);
    for k = 1:numel(idx)
        keys(k) = string(jsonencode(lineMeta{idx(k)}));
    end
    [ukeys,first] = unique(keys,'stable');
    for k = 1:numel(ukeys)
        meta = lineMeta{idx(first(k))};
        if isempty(meta{1}) && isempty(meta{2}) && isempty(meta{3}), continue; end
        if isequal(meta,rootMeta)
            % Inherited net metadata is recorded once for the entire tree.
            attrTargets = subtreeTargets(rr);
            dest = sort(arrayfun(@(p) string(portKey(p,portKeys,sys)),attrTargets(:)));
        else
            sel = idx(keys == ukeys(k));
            dest = unique(vertcat(lineDest{sel}),'stable');
            dest = sort(dest);
        end
        attrs{end+1,1} = jsonencode({lineSrc(idx(first(k))),cellstr(dest),meta{:}}); %#ok<AGROW>
    end
end

semantic = struct('blocks',{blocks},'inputs',{wires},'outputs',{ports},'lineMetadata',{sort(string(attrs))}, ...
    'chartMetadata',{sort(chartMeta)});
if wantGeometry, geometry.segments = sort(geometry.segments); end
if nargout>2, branches=sort(branches); end
end

function dst = subtreeTargets(root)
% A signal name/tag/description belongs to the whole net represented by a
% line handle, including branches below it. Direct DstPortHandle on a branch
% root can describe only the descendants attached at that handle.
dst = zeros(0,1);
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    p = get_param(h,'DstPortHandle'); p = p(p > 0);
    dst = [dst; p(:)]; %#ok<AGROW>
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    stack = [stack; ch(:)]; %#ok<AGROW>
end
dst = unique(dst,'stable');
end

function key=portKey(port,map,sys)
if ~isscalar(port) || port == -1
    error('simunanju:preview:Endpoint','Unresolved signal endpoint; candidate cannot be verified.');
end
if isKey(map,double(port)), key = map(double(port)); return; end
key = endpoint(port,sys); map(double(port)) = key;
end

function key = endpoint(port,scope)
if ~isscalar(port) || port == -1
    error('simunanju:preview:Endpoint','Unresolved signal endpoint; candidate cannot be verified.');
end
block = get_param(port,'Parent');
if ~startsWith(block,[scope '/'])
    error('simunanju:preview:Scope','Signal endpoint outside requested scope.');
end
key = jsonencode({block(numel(scope)+2:end),get_param(port,'PortType'),get_param(port,'PortNumber')});
end

function mask=behaviorMask(fields,behavior)
persistent cache
if isempty(cache), cache = containers.Map('KeyType','char','ValueType','any'); end
key = strjoin(fields,char(1));
if isKey(cache,key)
    mask = cache(key);
else
    mask = ismember(behavior,fields);
    cache(key) = mask;
end
end

function s=stateflowFingerprint(blockPath,model)
% Read-only, deterministic fingerprint of a Stateflow chart's semantics.
% Identities use hierarchy paths (model prefix stripped); junction internal
% IDs are not used because they are not stable across save/reload.
s=''; r=sfroot();
classes={'Stateflow.Chart','Stateflow.StateTransitionTableChart','Stateflow.TruthTableChart','Stateflow.EMChart'};
ch=[];
for k=1:numel(classes)
    try
        v=r.find('-isa',classes{k},'-and','Path',blockPath);
    catch
        v=[];
    end
    if ~isempty(v), ch=v(1); break; end
end
if isempty(ch), return; end
parts=strings(0,1);
parts(end+1)="C|"+sfRel(ch.Path,model)+"|"+sfStr(ch.Name);
if isprop(ch,'Script'), parts(end+1)="P|"+sfStr(ch.Script); end
states=ch.find('-isa','Stateflow.State');
for i=1:numel(states)
    x=states(i);
    parts(end+1)="S|"+sfRel(x.getFullName,model)+"|"+sfStr(x.Type)+"|"+sfStr(x.LabelString)+"|"+ ...
        sfStr(x.EntryAction)+"|"+sfStr(x.DuringAction)+"|"+sfStr(x.ExitAction)+"|"+sfStr(x.OnAction)+"|"+ ...
        string(x.IsExplicitlyCommented);
end
js=ch.find('-isa','Stateflow.Junction');
for i=1:numel(js), parts(end+1)="J|"+sfParentId(js(i),model); end %#ok<AGROW>
data=ch.find('-isa','Stateflow.Data');
for i=1:numel(data)
    x=data(i);
    parts(end+1)="D|"+sfParentId(x,model)+"|"+sfStr(x.Name)+"|"+sfStr(x.Scope)+"|"+sfStr(x.DataType)+"|"+ ...
        string(x.SaveToWorkspace)+"|"+string(x.Tunable);
end
trs=ch.find('-isa','Stateflow.Transition');
for i=1:numel(trs)
    x=trs(i);
    parts(end+1)="T|"+sfEndpointId(x.Source,model)+"|"+sfEndpointId(x.Destination,model)+"|"+sfStr(x.LabelString); %#ok<AGROW>
end
s=strjoin(sort(parts),newline);
end

function id=sfEndpointId(o,model)
if isempty(o)||isnumeric(o), id="default"; return; end
if ~isobject(o)||~isscalar(o), id="multi"; return; end
if isa(o,'Stateflow.State'), id="state:"+sfRel(o.getFullName,model); return; end
if isa(o,'Stateflow.Junction'), id="junction@"+sfParentId(o,model); return; end
try, id=string(class(o))+":"+sfRel(o.getFullName,model);
catch, id=string(class(o)); end
end

function id=sfParentId(o,model)
try
    p=o.getParent;
    if isa(p,'Stateflow.State'), id="state:"+sfRel(p.getFullName,model);
    else, id="chart:"+sfRel(p.getFullName,model); end
catch
    id="none";
end
end

function s=sfRel(p,model)
p=string(p);
if startsWith(p,model+"/"), s=extractAfter(p,strlength(model)+1); else, s=p; end
end

function s=sfStr(v)
try
    s=string(v);
catch
    s="";
end
if isempty(s), s=""; return; end
if ~isscalar(s), s=strjoin(reshape(s,1,[]),newline); end
if iscell(s), s=strjoin(string(v),'|'); end
end

function out=getParamCell(list,name)
value = get_param(list,name);
if iscell(value)
    out = value;
elseif ischar(value)
    out = repmat({value},numel(list),1);
elseif isstring(value)
    out = cellstr(value);
else
    out = num2cell(value);
end
end

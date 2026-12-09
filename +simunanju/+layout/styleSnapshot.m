function [actual,expected] = styleSnapshot(scope,relativeNames,style)
%STYLESNAPSHOT Read one diagram's appearance; optionally predict a whitelisted edit.
%   actual = simunanju.layout.styleSnapshot(scope) never writes. It contains:
%     blocks  - Path, BlockType, BackgroundColor, ForegroundColor for EVERY
%               direct child, ordered by escaped relative path (e.g. A//B).
%     outputs - Block (relative path), Port (1-based output index), and
%               ShowPropagatedSignals for EVERY data output, even unwired ones.
%   Neither model names, handles, line segment IDs nor coordinates are stored.
%   This is a snapshot of these properties, not of every Simulink property.
%   Use diagramSignature separately for endpoints, metadata and geometry.
%
%   [before,goal] = simunanju.layout.styleSnapshot(source,names,style) reads
%   before and projects ONLY the permitted changes onto it. It never learns
%   the goal from the styled result. Compare the fresh clone with before, and
%   the styled and reloaded clone with goal using isequaln. For disabled style
%   use struct(): goal == before. Comparing the WHOLE snapshot checks exterior
%   blocks, mixed fanouts, unrequested properties and unconnected ports too.
%
%   names: [] / {} / strings(0,1) = entire layer. Otherwise use exact relative
%   direct-child paths (char, string vector or cell vector of scalar text).
%   Unknown paths are errors, never a fallback to the whole diagram.
%   See also simunanju.layout.applyLayoutStyle.
if nargin < 2, relativeNames = []; end
if nargin < 3, style = struct(); end
style = checkedStyle(style);
scope = getfullname(get_param(scope,'Handle'));
paths = find_system(scope,'SearchDepth',1,'FollowLinks','off','LookUnderMasks','none', ...
    'LookInsideSubsystemReference','off','IncludeCommented','on','MatchFilter',@Simulink.match.allVariants, ...
    'Type','block','Parent',scope);
paths = sort(paths(:));
names = cellfun(@(p) p(numel(scope)+2:end),paths,'UniformOutput',false);
selected = selection(names,relativeNames);

block = struct('Path','','BlockType','','BackgroundColor','','ForegroundColor','');
output = struct('Block','','Port',0,'ShowPropagatedSignals','');
blocks = repmat(block,numel(paths),1); ports = cell(size(paths)); sinks = cell(size(paths));
for i = 1:numel(paths)
    b = paths{i};
    blocks(i) = struct('Path',names{i},'BlockType',get_param(b,'BlockType'), ...
        'BackgroundColor',get_param(b,'BackgroundColor'),'ForegroundColor',get_param(b,'ForegroundColor'));
    ph = get_param(b,'PortHandles'); ports{i} = ph.Outport(:); sinks{i} = ph.Inport(:);
end
outputs = repmat(output,sum(cellfun(@numel,ports)),1);
k = 0;
for i = 1:numel(paths)
    for j = 1:numel(ports{i})
        k = k + 1;
        outputs(k) = struct('Block',names{i},'Port',j, ...
            'ShowPropagatedSignals',get_param(ports{i}(j),'ShowPropagatedSignals'));
    end
end
actual = struct('blocks',blocks,'outputs',outputs);
expected = actual;
if nargout < 2 || isempty(fieldnames(style)), return; end

% Only ordinary stopped models / writable subsystems can be edited. Masked,
% linked, referenced, variant and commented children remain in the snapshot,
% but are not targets, nor may they complete a selected signal network.
root = bdroot(scope);
assert(strcmp(get_param(root,'BlockDiagramType'),'model') && strcmp(get_param(root,'SimulationStatus'),'stopped'), ...
    'simunanju:style:Scope','Expected a stopped, ordinary model copy.');
ancestor = scope;
while ~strcmp(ancestor,root)
    assert(strcmp(get_param(ancestor,'BlockType'),'SubSystem') && ordinary(ancestor,'SubSystem'), ...
        'simunanju:style:Scope','Cannot style this subsystem: %s.',ancestor);
    ancestor = get_param(ancestor,'Parent');
end
for i = reshape(find(selected),1,[])
    selected(i) = ordinary(paths{i},blocks(i).BlockType);
end
allowedInputs = [];
if any(selected), allowedInputs = vertcat(sinks{selected}); end
k = 0;
for i = 1:numel(paths)
    n = numel(ports{i}); type = blocks(i).BlockType;
    if selected(i)
        if strcmp(type,'Inport') && isfield(style,'InportColor')
            expected.blocks(i).BackgroundColor = style.InportColor;
        elseif strcmp(type,'Outport') && isfield(style,'OutportColor')
            expected.blocks(i).BackgroundColor = style.OutportColor;
        end
        % R2023b advertises the port enum even on Gain, Mux, etc. that
        % reject the setter. Opt in only the verified producer types; never
        % probe by writing or create a name to force a label into existence.
        if isfield(style,'ShowPropagatedSignals') && any(strcmp(type,{'SubSystem','From'}))
            for j = 1:n
                if wholeNetwork(ports{i}(j),allowedInputs)
                    expected.outputs(k+j).ShowPropagatedSignals = style.ShowPropagatedSignals;
                end
            end
        end
    end
    k = k + n;
end
end

function tf = ordinary(path,type)
tf = strcmp(get_param(path,'StaticLinkStatus'),'none') && strcmp(get_param(path,'Mask'),'off') && ...
    strcmp(get_param(path,'Commented'),'off') && ~strcmp(type,'ModelReference');
if tf && strcmp(type,'SubSystem')
    tf = strcmp(get_param(path,'Permissions'),'ReadWrite') && isempty(get_param(path,'ReferencedSubsystem')) && ...
        strcmpi(get_param(path,'SFBlockType'),'NONE') && strcmp(get_param(path,'Variant'),'off');
end
end

function tf = wholeNetwork(port,allowedInputs)
% ShowPropagatedSignals belongs to the source port, NOT to a selected leaf.
% Walk every branch to its final input. An open end never qualifies, even
% if other sinks on the same output are selected. No traversal into blocks.
tf = false;
line = get_param(port,'Line');
if ~isscalar(line) || line <= 0 || get_param(line,'LineParent') ~= -1 || ...
        ~isequal(get_param(line,'SrcPortHandle'),port), return; end
pending = line;
while ~isempty(pending)
    h = pending(end); pending(end) = [];
    kids = get_param(h,'LineChildren'); kids = kids(kids > 0);
    if ~isempty(kids)
        pending = [pending(:);kids(:)];
    else
        dst = get_param(h,'DstPortHandle');
        if ~isscalar(dst) || dst <= 0 || ~any(dst == allowedInputs), return; end
    end
end
tf = true;
end

function selected = selection(names,v)
if isempty(v) && (ischar(v) || iscell(v) || isstring(v) || (isa(v,'double') && isequal(size(v),[0 0])))
    selected = true(size(names)); return
end
if ischar(v) && isrow(v)
    v = {v};
elseif isstring(v) && isvector(v) && ~any(ismissing(v(:)))
    v = cellstr(v(:));
elseif iscell(v) && isvector(v) && all(cellfun(@scalarText,v(:)))
    v = cellfun(@char,v(:),'UniformOutput',false);
else
    error('simunanju:style:Selection','Expected relative direct-child paths or an empty selection.');
end
if ~all(ismember(v,names))
    error('simunanju:style:Selection','Selection contains a path that is not a direct child of the scope.');
end
selected = ismember(names,v);
end

function s = checkedStyle(s)
assert(isstruct(s) && isscalar(s),'simunanju:style:Schema','Style must be a scalar struct (struct() disables it).');
fields = fieldnames(s);
assert(all(ismember(fields,{'InportColor','OutportColor','ShowPropagatedSignals'})), ...
    'simunanju:style:Field','Unknown Style field; only InportColor, OutportColor and ShowPropagatedSignals are allowed.');
colors = {'black','white','red','green','blue','cyan','magenta','yellow','gray','lightBlue','orange','darkGreen'};
for i = 1:numel(fields)
    key = fields{i}; value = s.(key);
    assert(scalarText(value),'simunanju:style:Value','Style.%s must be a scalar text value.',key);
    choices = colors;
    if strcmp(key,'ShowPropagatedSignals'), choices = {'off','on','all'}; end % R2023b output-port Enum
    index = find(strcmpi(char(value),choices),1);
    assert(~isempty(index),'simunanju:style:Value','Invalid value for Style.%s. Allowed: %s.',key,strjoin(choices,', '));
    token = choices{index}; % literal token from our allowlist, never caller code
    if strcmp(key,'ShowPropagatedSignals') && strcmp(token,'all')
        token = 'on'; % R2023b accepts the legacy alias with a warning and reads back 'on'.
    end
    s.(key) = token;
end
end

function tf = scalarText(v)
tf = (ischar(v) && isrow(v) && ~isempty(v)) || ...
    (isstring(v) && isscalar(v) && ~ismissing(v) && strlength(v) > 0);
end

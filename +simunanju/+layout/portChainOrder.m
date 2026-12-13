function [changed,note] = portChainOrder(scope,opt)
%PORTCHAINORDER Place independent, numbered Inport -> Outport paths on pin rows.
%   [eligible,why] = simunanju.layout.portChainOrder(scope,struct('Probe',true));
%   [changed,note] = simunanju.layout.portChainOrder(copyScope,opt);
%   scope must already be loaded. The writer is for a DISPOSABLE trial only.
%   Probe runs the same read-only preflight, even for an already canonical layer.
%   HGap/VGap are minimum clearances (model pixels); nonempty Selection is refused.
%   Only immediate block rectangles (translations) and existing unbranched line
%   Points can be written. Never compile, open, save, descend, resize or reconnect.
%   If a setter/readback fails, the caller must discard the trial, not accept it.
if nargin < 2, opt = struct(); end
assert(isstruct(opt) && isscalar(opt),'simunanju:portChainOrder:Options','Expected a scalar options struct.');
probe = option(opt,'Probe',false);
validateattributes(probe,{'logical','numeric'},{'real','scalar','binary'},mfilename,'Probe');
changed = false;
if ~isempty(option(opt,'Selection',[])) || isequal(option(opt,'Mode',''),"refine") || strcmp(option(opt,'Mode',''),'refine')
    note = 'whole-layer auto ordering only'; return
end
hg = option(opt,'HGap',70); vg = option(opt,'VGap',40);
validateattributes(hg,{'numeric'},{'scalar','real','finite','nonnegative'},mfilename,'HGap');
validateattributes(vg,{'numeric'},{'scalar','real','finite','nonnegative'},mfilename,'VGap');
% This catch ends BEFORE the first setter. Read-inaccessible or unsupported
% layers are ineligible; a failure after this boundary must never look like a no-op.
try
    g = readPaths(scope,isequal(option(opt,'BySignal',false),true));
    [rect,rows] = pack(g,double(hg),double(vg));
catch ME
    note = ME.message; return
end
note = sprintf('%d independent paths, %d columns',max(g.lane),max(g.col));
if probe, changed = true; return; end
moving = find(any(rect ~= g.pos,2));
for i = reshape(moving,1,[]), set_param(g.blocks(i),'Position',rect(i,:)); end
% Moving a connected block carries the wire. Re-read both endpoints and the
% actual wire tips (R2023b input pin Position is an approach point, not the tip).
verify(isequal(cell2mat(values(g.blocks,'Position')),rect),'block translation snapped unexpectedly');
verify(isequal(str2double(values(g.boundary,'Port')),g.numbers),'boundary port number changed');
lines = cell2mat(values(g.op,'Line'));
verify(isequal(lines,g.lines) && isequal(cell2mat(values(g.dp,'Line')),lines) && ...
    isequal(cell2mat(values(lines,'SrcPortHandle')),g.op) && ...
    isequal(cell2mat(values(lines,'DstPortHandle')),g.dp),'wire identity changed');
points = values(lines,'Points'); straightened = 0;
for k = 1:numel(lines)
    p = points{k}; y = rows(g.lane(g.src(k)));
    verify(p(1,2)==y && p(end,2)==y && p(end,1)>p(1,1),'unexpected wire tips');
    if straight(p,y), continue; end
    set_param(lines(k),'Points',p([1 end],:));
    q = get_param(lines(k),'Points');
    verify(isequal(q([1 end],:),p([1 end],:)) && straight(q,y),'wire did not straighten');
    straightened = straightened+1;
end
changed = ~isempty(moving) || straightened>0;
note = sprintf('%s; %d block translations, %d wire straightens',note,numel(moving),straightened);
end

function g = readPaths(scope,bySignal)
sys = get_param(scope,'Handle'); root = bdroot(sys);
require(strcmp(get_param(root,'BlockDiagramType'),'model') && ...
    strcmp(get_param(root,'SimulinkSubDomain'),'Simulink') && ...
    strcmp(get_param(root,'Lock'),'off') && strcmp(get_param(root,'SimulationStatus'),'stopped'), ...
    'requires a stopped, unlocked Simulink model');
at = sys;
while at ~= root
    require(strcmp(get_param(at,'BlockType'),'SubSystem') && ordinarySubsystem(at) && ...
        strcmp(get_param(at,'Mask'),'off') && strcmp(get_param(at,'StaticLinkStatus'),'none') && ...
        strcmp(get_param(at,'Permissions'),'ReadWrite') && strcmp(get_param(at,'Commented'),'off'), ...
        'protected, referenced or non-ordinary scope');
    at = get_param(get_param(at,'Parent'),'Handle');
end
search = {'SearchDepth',1,'FindAll','on','FollowLinks','off','LookUnderMasks','none', ...
    'LookInsideSubsystemReference','off','IncludeCommented','on','MatchFilter',@Simulink.match.allVariants};
b = find_system(sys,search{:},'Type','block','Parent',getfullname(sys)); b = b(:); n = numel(b);
type = values(b,'BlockType'); first = strcmp(type,'Inport'); last = strcmp(type,'Outport');
kRows = nnz(first); require(kRows>=2 && nnz(last)==kRows,'not a bank of numbered input/output paths');
% Only ordinary, explicit data pins. Unknown primitives (including Goto/From,
% Data Store, Function Caller, State Reader/Writer, S-functions) are NOT unary
% stages just because one of their visible pins happens to be connected.
allowed = {'Inport','Outport','SubSystem','Gain','Abs','Bias','Signum','Saturate','DeadZone', ...
    'DataTypeConversion','SignalConversion','SignalSpecification','RateLimiter', ...
    'UnitDelay','Delay','Memory','Integrator','DiscreteIntegrator','DiscreteFilter', ...
    'TransferFcn','DiscreteTransferFcn','RateTransition','ZeroOrderHold','Math','Trigonometry', ...
    'Logic','Sum','Product','MinMax','Sqrt','Rounding','Quantizer','Relay','Reshape'};
require(all(ismember(type,allowed)),'implicit or unsupported block type');
require(isempty(find_system(sys,search{:},'Type','annotation')),'annotations or areas in the layer');
require(all(strcmp(values(b,'Orientation'),'right')),'requires right-facing blocks');
require(all(strcmp(values(b,'Commented'),'off')) && all(cellfun(@isempty,values(b,'MoveFcn'))) && ...
    all(ismember(values(b,'StaticLinkStatus'),{'none','resolved'})),'commented, unresolved or move-callback block');
for h = reshape(b(strcmp(type,'SubSystem')),1,[])
    require(ordinarySubsystem(h),'chart, variant, function or subsystem reference');
end
% A resolved library/masked instance can be an opaque graphical stage. Do
% not follow its link, inspect descendants, or execute custom drawing code.
masked = b(strcmp(values(b,'Mask'),'on'));
require(all(cellfun(@isempty,values(masked,'MaskDisplay'))) && ...
    all(cellfun(@isempty,values(masked,'MaskInitialization'))),'dynamic mask drawing or initialization');
boundary = find(first|last);
require(all(strcmp(values(b(boundary),'IsBusElementPort'),'off')) && ...
    all(strcmp(values(b(first),'OutputFunctionCall'),'off')),'bus-element or function-call interface');
number = zeros(n,1); number(boundary) = str2double(values(b(boundary),'Port'));
[order,ix] = sort(number(first)); starts = find(first); starts = starts(ix);
require(isequal(order,(1:kRows)') && isequal(sort(number(last)),order),'incomplete or duplicate port numbers');
ph = values(b,'PortHandles'); src = find(~last); sinks = find(~first);
op = zeros(numel(src),1); ip = op;
for i = 1:n
    p = ph{i};
    require(numel(p.Inport)==~first(i) && numel(p.Outport)==~last(i) && ...
        all(structfun(@isempty,rmfield(p,{'Inport','Outport'}))),'requires single data pins; no shared stages or control pins');
end
op(:) = cellfun(@(p)p.Outport,ph(src)); ip(:) = cellfun(@(p)p.Inport,ph(sinks));
require(all([op;ip]>0) && all(cellfun(@isempty,values([op;ip],'ConnectionCallback'))),'unavailable pin or connection callback');
lines = cell2mat(values(op,'Line')); listing = get_param(sys,'Lines');
require(all(lines>0) && numel(unique(lines))==numel(lines) && ...
    isequal(sort(lines),sort(reshape([listing.Handle],[],1))),'missing wire or extra/dangling root');
dests = values(lines,'DstPortHandle');
require(all(cellfun(@isscalar,dests)) && all(cellfun(@(h)~any(h>0),values(lines,'LineChildren'))) && ...
    all(cell2mat(values(lines,'LineParent'))==-1),'branched or incomplete wire');
dp = cell2mat(dests); [found,j] = ismember(dp,ip);
require(all(found) && numel(unique(j))==numel(ip) && ...
    isequal(cell2mat(values(lines,'SrcPortHandle')),op) && isequal(cell2mat(values(dp,'Line')),lines), ...
    'endpoints are not one-to-one on this layer');
dst = sinks(j); next = zeros(n,1); next(src) = dst;
lane = zeros(n,1); col = lane; ends = zeros(kRows,1);
for r = 1:kRows
    v = starts(r); c = 0;
    while v ~= 0
        require(lane(v)==0,'shared or cyclic route'); c = c+1; lane(v) = r; col(v) = c;
        ends(r) = v; v = next(v);
    end
end
require(all(lane>0) && all(last(ends)),'cycle or component not covered by a boundary path');
if ~bySignal
    require(all(diff(number(ends))>0),'input and output port orders conflict');
end % In by-signal mode the output BLOCK is translated; its Port is never changed.
col(last) = max(col); % shorter paths can skip columns; all outputs share the same last column
pos = cell2mat(values(b,'Position')); a = cell2mat(values(op,'Position')); z = cell2mat(values(dp,'Position'));
require(all(isfinite([pos(:);a(:);z(:)])) && all(pos(:,3:4)>pos(:,1:2),'all') && ...
    all(a(:,1)>=pos(src,3)) && all(z(:,1)<=pos(dst,1)), 'invalid rectangle or non-horizontal pin side');
pinY = zeros(n,1); pinY(src) = a(:,2); pinY(dst) = z(:,2);
require(all(pinY(src)==a(:,2)) && all(pinY>=pos(:,2) & pinY<=pos(:,4)), ...
    'input and output pins cannot lie on one row without resizing');
points = values(lines,'Points');
for e = 1:numel(lines)
    p = points{e}; require(size(p,2)==2 && size(p,1)>=2 && all(isfinite(p),'all') && ...
        p(1,2)==a(e,2) && p(end,2)==z(e,2),'missing or unverified wire tips');
end
g = struct('root',root,'blocks',b,'pos',pos,'src',src,'dst',dst,'op',op,'dp',dp,'lines',lines, ...
    'boundary',b(boundary),'numbers',number(boundary),'dy',pinY-pos(:,2),'lane',lane,'col',col, ...
    'outX',a(:,1)-pos(src,1),'inLead',pos(dst,1)-z(:,1));
end

function tf = ordinarySubsystem(h)
tf = strcmpi(get_param(h,'SFBlockType'),'NONE') && strcmp(get_param(h,'Variant'),'off') && ...
    isempty(get_param(h,'ReferencedSubsystem')) && strcmp(get_param(h,'IsSimulinkFunction'),'off');
end

function [rect,row] = pack(g,hgap,vgap)
% Use separate envelopes for the actual text in each column/row. No allowance
% based on a path, a hidden name, or merely the fact that a block has a mask.
b = g.blocks; w = g.pos(:,3)-g.pos(:,1); h = g.pos(:,4)-g.pos(:,2);
name = values(b,'Name'); shown = strcmp(values(b,'ShowName'),'on'); loc = values(b,'NameLocation');
attr = values(b,'AttributesFormatString');
require(~any(contains(attr,'%<')),'dynamic attribute display is not supported'); % never evaluate expressions
% Automatic-name hiding is deliberately not queried: overestimate if in doubt.
name(~shown)={''};
[tw,nh]=textSizes(b,g.root,'Block',name);
[aw,ah]=textSizes(b,g.root,'Block',attr); tw=max(tw,aw);
top=strcmp(loc,'top'); bottom=strcmp(loc,'bottom');
require(all(~shown | top | bottom),'unsupported block label placement');
% Literal attributes may appear below the icon even for a name above it.
above=top.*(nh+ah); below=bottom.*nh+ah;
left = max(0,ceil((tw-w)/2)); right = w+left; % block + external text only
label = values(g.lines,'Name'); prop = values(g.op,'PropagatedSignals');
displayProp = strcmp(get_param(g.root,'ShowAllPropagatedSignalLabels'),'on') | ...
    strcmp(values(g.op,'ShowPropagatedSignals'),'on');
for e = 1:numel(label)
    if isempty(label{e}) && displayProp(e) && ~isempty(prop{e}), label{e} = ['<' prop{e} '>']; end
end
[lw,lh]=textSizes(g.lines,g.root,'Line',label);
% Right-facing stages have a single measured dy. The margin is relative to
% each real pin, not a box centre or a uniform guessed block height.
rise = g.dy+above; fall = h-g.dy+below;
rise(g.src) = max(rise(g.src),lh); fall(g.src) = max(fall(g.src),lh);
rise = accumarray(g.lane,rise,[],@max); fall = accumarray(g.lane,fall,[],@max);
% VGap is the minimum block-to-block clearance. The visible text envelope
% and a label envelope compete with it; they are not added on top of it.
bodyRise = accumarray(g.lane,g.dy,[],@max); bodyFall = accumarray(g.lane,h-g.dy,[],@max);
bodyStep = bodyFall(1:end-1)+vgap+bodyRise(2:end);
visibleStep = fall(1:end-1)+8+rise(2:end);
row = cumsum(gridCeil([30+rise(1); max(bodyStep,visibleStep)]));
% Column separation includes text overhang and approach points. A long
% labelled edge that skips a column constrains only its actual destination.
cl = accumarray(g.col,left,[],@max); cr = accumarray(g.col,right,[],@max);
cw = accumarray(g.col,w,[],@max);
L = numel(cl); x = zeros(L,1); x(1) = gridCeil(30+cl(1));
into = accumarray(g.col(g.dst),(1:numel(g.dst))',[L 1],@(v){v},{[]});
for c = 2:L
    e = into{c};
    % HGap is the minimum block-to-block clearance. Text and a signal label
    % are alternative constraints on the same gap, not extra gaps to add.
    blockGap = x(c-1)+cw(c-1)+hgap;
    textGap = x(c-1)+cr(c-1)+8+cl(c);
    labelGap = x(g.col(g.src(e)))+g.outX(e)+8+lw(e)+g.inLead(e);
    x(c) = gridCeil(max([blockGap; textGap; labelGap]));
end
xy = [x(g.col),row(g.lane)-g.dy]; rect = [xy xy+[w h]];
require(all(rect==fix(rect),'all') && all(rect(:,1)-left>=0) && all(rect(:,1)+right<=32760) && ...
    row(end)+fall(end)<=32760,'planned layout exceeds the integer canvas');
end

function x = gridCeil(x)
% Connected data pin rows snap to the 5-pixel pin grid in R2023b.
x = 5*ceil(x/5);
end
function tf = straight(p,y)
tf = all(p(:,2)==y) && all(diff(p(:,1))>=0);
end
function v = values(h,key)
v = cell(0,1); if isempty(h), return; end
v = get_param(h(:),key); if ~iscell(v), v = {v}; end; v = v(:);
end
function v = option(s,k,v)
if isfield(s,k), v = s.(k); end
end
function require(tf,msg)
if ~tf, error('simunanju:portChainOrder:Ineligible','%s',msg); end
end
function verify(tf,msg)
if ~tf, error('simunanju:portChainOrder:Readback','%s; discard the trial.',msg); end
end

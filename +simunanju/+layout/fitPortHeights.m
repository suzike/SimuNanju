function changed = fitPortHeights(scope,relativeNames,allowOverlap)
%FITPORTHEIGHTS Fit pin banks on a disposable, loaded copy of ONE diagram.
% changed is the number of resized blocks, not a quality-gate verdict. []
% means this layer; otherwise pass exact direct-child path suffixes (A//B
% for a literal slash). Fixed neighbours may supply pin Y, but never move.
% Caller owns the copy, discards it on error, and gates it again after reload.
% No save, compilation, recursion, link resolution, or signal reconstruction.
if nargin < 2, relativeNames = []; end
if nargin < 3, allowOverlap = false; end
changed = 0; scope = getfullname(get_param(scope,'Handle')); root = bdroot(scope);
if ~strcmp(get_param(root,'BlockDiagramType'),'model') || ...
        ~strcmp(get_param(root,'SimulationStatus'),'stopped') || strcmp(get_param(root,'Lock'),'on'), return; end
b = scope;
while ~strcmp(b,root)
    if ~strcmp(get_param(b,'BlockType'),'SubSystem') || ~editable(b,'SubSystem'), return; end
    b = get_param(b,'Parent');
end
search = {'SearchDepth',1,'FollowLinks','off','LookUnderMasks','none', ...
    'LookInsideSubsystemReference','off','IncludeCommented','on','MatchFilter',@Simulink.match.allVariants};
blocks = sort(find_system(scope,search{:},'Type','block','Parent',scope)); blocks = blocks(:);
selected = true(size(blocks));
if ~isempty(relativeNames)
    names = string(cellfun(@(s) s(numel(scope)+2:end),blocks,'UniformOutput',false));
    if ~(isstring(relativeNames) || iscellstr(relativeNames) || (ischar(relativeNames) && isrow(relativeNames)))
        error('simunanju:heightFit:Selection','Expected direct-child relative paths.');
    end
    wanted = string(relativeNames);
    if ~isvector(wanted) || any(ismissing(wanted(:))) || ~all(ismember(wanted(:),names))
        error('simunanju:heightFit:Selection','Every path must name a direct child of %s.',scope);
    end
    selected = ismember(names,wanted(:));
end
if ~any(selected), return; end
rect = cell2mat(cellfun(@(p) double(get_param(p,'Position')),blocks,'UniformOutput',false));
notes = find_system(scope,search{:},'FindAll','on','Type','annotation');
fixed = zeros(0,4);
for i = 1:numel(notes)
    a = get_param(notes(i),'Object'); r = double(a.Position(:).');
    if numel(r)==4, fixed(end+1,:) = r; end %#ok<AGROW>
end
types = cellfun(@(p) get_param(p,'BlockType'),blocks,'UniformOutput',false);
% Splitters first: fit their outputs to stationary receiving pins, not vice
% versa. Later candidates read current pins rather than stale initial anchors.
for kind = {'BusSelector','Demux','BusCreator','Mux','Sum','SubSystem'}
    for i = reshape(find(selected & strcmp(types,kind{1})),1,[])
        b = blocks{i}; old = rect(i,:);
        if any(old<1 | old>32760) || ~editable(b,kind{1}) || ~strcmp(get_param(b,'Orientation'),'right'), continue; end
        ph = get_param(b,'PortHandles');
        if any(~structfun(@isempty,rmfield(ph,{'Inport','Outport'}))), continue; end
        if max(numel(ph.Inport),numel(ph.Outport))<2, continue; end
        if strcmp(kind{1},'Sum') && (numel(ph.Inport)<=4 || ~strcmp(get_param(b,'IconShape'),'rectangular') || ...
                contains(get_param(b,'Inputs'),'|')), continue; end
        [pins,own,goal,f,ok] = observations(ph);
        if ~ok, continue; end
        % During a layout round the peer pins can still move on the next
        % placement pass.  Growing a dense port bank to match a coarser peer
        % is useful, but shrinking the coarser peer first propagates the
        % wrong pitch through the graph and can leave a small diagonal stub.
        candidate = proposal(old,own,goal,f,numel(ph.Inport),allowOverlap);
        boxes = [rect([1:i-1 i+1:end],:);fixed];
        if isempty(candidate) || (~allowOverlap && ~safe(candidate,boxes)), continue; end
        set_param(b,'Position',candidate);
        fitted = double(get_param(b,'Position')); y = pinRows(pins);
        % R2023b quantises pin spacing and can adjust the icon's margins.
        % Correct only a common residual; never move another block or a pin.
        used = isfinite(goal); shift = round(median(goal(used)-y(used)));
        shifted = fitted+[0 shift 0 shift];
        if shift~=0 && abs(shift)<=5 && (allowOverlap || safe(shifted,boxes)) && ...
                sum(abs(goal(used)-y(used)-shift)) < sum(abs(goal(used)-y(used)))
            set_param(b,'Position',shifted); fitted = double(get_param(b,'Position')); y = pinRows(pins);
        end
        if allowOverlap
            % Simulink can round a taller icon to a larger even height even
            % when the resulting pin rows are already identical.  Recover the
            % smallest height that keeps the matched rows on their targets.
            bestPos = fitted; bestY = y; bestHeight = diff(fitted([2 4]));
            currentError = sum(abs(goal(used)-y(used)));
            for trim = 1:8
                trialPos = fitted; trialPos(4) = fitted(4)-trim;
                set_param(b,'Position',trialPos);
                got = double(get_param(b,'Position')); gotY = pinRows(pins);
                gotHeight = diff(got([2 4]));
                if gotHeight < bestHeight && ...
                        sum(abs(goal(used)-gotY(used))) <= currentError+1e-9 && ...
                        (allowOverlap || safe(got,boxes))
                    bestPos = got; bestY = gotY; bestHeight = gotHeight;
                end
            end
            set_param(b,'Position',bestPos);
            fitted = double(get_param(b,'Position')); y = bestY;
        end
        if ~isequal(fitted([1 3]),old([1 3])) || diff(fitted([2 4]))==diff(old([2 4])) || ...
                (~allowOverlap && ~safe(fitted,boxes)) || any(abs(goal(used)-y(used)) > abs(goal(used)-own(used))+12) || ...
                sum(abs(goal(used)-y(used))) >= sum(abs(goal(used)-own(used)))
            error('simunanju:heightFit:Readback','Unexpected actual pin placement on %s; discard this candidate copy.',b);
        end
        rect(i,:) = fitted; changed = changed+1;
        straightenAligned(pins(used & y==goal & own~=goal),boxes);
    end
end
end

function ok = editable(b,type)
% A library-linked or masked block is an ordinary block for layout: its size
% may change. What must not change is anything inside it, so only a leaf
% instance (one whose content lives in the library, not in this diagram) may
% be resized. Plain blocks keep exactly the previous rules.
ok = strcmp(get_param(b,'Commented'),'off') && isempty(get_param(b,'MoveFcn'));
if ok && (~strcmp(get_param(b,'StaticLinkStatus'),'none') || strcmp(get_param(b,'Mask'),'on'))
    ok = ~simunanju.layout.hasModelContent(b);
end
if ok && strcmp(type,'SubSystem')
    % A Stateflow chart is a leaf icon here: its states live in the chart's own
    % coordinate space, so changing the block height only re-spaces the ports -
    % exactly the fix for a port that is 20 px away from its peer. Charts used
    % to be excluded, which is why a 2-bend jog survived next to a state machine.
    sf = get_param(b,'SFBlockType');
    leafChart = any(strcmpi(sf,{'Chart','State Transition Table','Truth Table'}));
    ok = strcmp(get_param(b,'Permissions'),'ReadWrite') && (leafChart || strcmpi(sf,'NONE')) && ...
        isempty(get_param(b,'ReferencedSubsystem')) && strcmp(get_param(b,'Variant'),'off');
end
end

function [pins,y,target,f,ok] = observations(ph)
% One vote per numbered pin. Never use a block centre as a remote pin or
% pick one arbitrary destination of a fanout. Leftward/control nets abstain
% by disqualifying this icon; unrelated icons in this layer can still fit.
ni = numel(ph.Inport); no = numel(ph.Outport); pins = [ph.Inport(:);ph.Outport(:)];
y = pinRows(pins); target = nan(size(y)); f = [fractions(ni);fractions(no)]; ok = false;
for j = 1:numel(pins)
    line = get_param(pins(j),'Line'); if line==-1, continue; end
    p = double(get_param(pins(j),'Position'));
    if j<=ni
        parent = get_param(line,'LineParent');
        while parent~=-1, line = parent; parent = get_param(line,'LineParent'); end
        peer = get_param(line,'SrcPortHandle'); direction = -1; kind = 'outport';
    else
        peer = get_param(line,'DstPortHandle'); direction = 1; kind = 'inport';
    end
    if isempty(peer) || any(peer<=0), return; end
    ys = zeros(numel(peer),1);
    for qidx = 1:numel(peer)
        if ~strcmp(get_param(peer(qidx),'PortType'),kind), return; end
        q = double(get_param(peer(qidx),'Position'));
        if ~all(isfinite(q)) || direction*(q(1)-p(1))<=0, return; end
        ys(qidx) = q(2);
    end
    % A fan-out pin can still inform the pitch when every branch reaches the
    % same row. Conflicting destination rows abstain for this one pin rather
    % than disqualifying the whole block (a fanout hub is common on real maps).
    if max(ys) - min(ys) <= 3
        target(j) = median(ys);
    end
end
ok = all(isfinite(y));
end

function f = fractions(n)
f = ((1:n)'-.5)/max(1,n);
end

function y = pinRows(pins)
y = zeros(numel(pins),1);
for k = 1:numel(pins), p = get_param(pins(k),'Position'); y(k) = p(2); end
end

function best = proposal(old,y,target,f,ni,growOnly)
% The pitch comes from matched physical pins IN PORT ORDER. Median pitch
% resists grid rounding. A reversed row, sparse bank or large residual is
% not evidence for resizing. A single opposite pin can veto, not drive, a fit.
best = []; bestError = inf; seen = isfinite(target); oldH = old(4)-old(2);
if nargin < 6, growOnly = false; end
if ~any(seen) || all(abs(y(seen)-target(seen))<=2), return; end
for side = {1:ni,ni+1:numel(y)}
    bank = side{1}; ix = find(seen(bank)); n = numel(bank);
    if n<2 || isempty(ix), continue; end
    if numel(ix)<max(2,ceil(.5*n)), return; end
    sel = bank(ix); t = target(sel); steps = diff(t)./diff(ix(:));
    if any(steps<=0) || any(diff(y(sel))<=0), return; end
    pitch = median(steps); h = round(n*pitch); top = round(median(t-h*f(sel)));
    if pitch<10 || any(abs(t-(top+h*f(sel)))>3), best=[]; return; end
    beforePitch = median(diff(y(sel))./diff(ix(:)));
    if abs(beforePitch-pitch)<1 || abs(h-oldH)<3, continue; end % no translation-only candidate
    if growOnly && h < oldH, continue; end
    pred = top+h*f(seen); err = abs(pred-target(seen));
    if any(err>abs(y(seen)-target(seen))+12) || sum(err)>=sum(abs(y(seen)-target(seen))), continue; end
    if sum(err)<bestError, bestError=sum(err); best=[old(1) top old(3) top+h]; end
end
end

function ok = safe(p,boxes)
ok = all(isfinite(p) & p>=1 & p<=32760) && all(p(3:4)>p(1:2)) && ...
    ~any(boxes(:,1)<p(3)+5 & boxes(:,3)>p(1)-5 & boxes(:,2)<p(4)+5 & boxes(:,4)>p(2)-5);
end

function straightenAligned(pins,boxes)
% Only newly matched, unbranched direct wires. Keep real wire tips (the
% approach point reported by PortHandles can be offset in X). No general router.
for j = 1:numel(pins)
    h = get_param(pins(j),'Line'); if h<=0 || get_param(h,'LineParent')~=-1 || any(get_param(h,'LineChildren')>0), continue; end
    p = double(get_param(h,'Points')); if size(p,1)<3, continue; end
    a = p(1,:); b = p(end,:);
    if a(2)~=b(2) || b(1)<=a(1) || all(p(:,2)==a(2)), continue; end
    % Strict open interval excludes the peer rectangle ending/starting at a tip.
    if any(boxes(:,1)<b(1) & boxes(:,3)>a(1) & boxes(:,2)<=a(2) & boxes(:,4)>=a(2)), continue; end
    set_param(h,'Points',[a;b]);
end
end

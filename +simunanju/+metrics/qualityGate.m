function [accepted,reason,envelope] = qualityGate(base,candidate,strategy)
%QUALITYGATE 在调用方已独立确认拓扑等价后比较两个布局快照。越小越好。
%   硬计数：重叠、穿块、非正交、端口 X、端口 Y 序、三向分叉。
%   硬计数与交叉数不得增加；任一严格下降即可通过。
%   折弯数原则上也不得增加。无块重叠时，可以用额外折弯换取穿块严格
%   下降且交叉不增加，或同时减少交叉与穿块；加权缺陷成本仍须下降。
%   这避免把“去掉斜线/交叉/穿块但多了拐角”的修复整票否决。
%   若全部持平，仅在可比的总线长、布局面积、左右边界数都不增加
%   且至少一项下降时通过。线长/面积的浮点比较留 32 ULP 的舍入余量。
%   score、反馈方向、硬违规总和均不能作为通过的理由。
%   三个几何硬计数及交叉、折弯必须可比；旧快照可从 hard 取硬计数。
%   可选项双方均未测则跳过；已测计数/指标单方缺失不视为 0。
%   普通放置候选另受 qualityEnvelope 的灾难级面积、线长、宽高和纵横比护栏；
%   精修与局部走线候选只记录该护栏的警告。
%   快照可以没有 canCompare 字段；如果显式提供，它必须为标量 true/1。

if nargin<3, strategy=''; end
% Placement candidates get a broad compactness guard. Refinement and routing
% candidates remain governed by their existing local invariants. Keep the
% report available to callers without changing the two-output API.
[envelopeOk,envelopeReason,envelope] = simunanju.metrics.qualityEnvelope(base,candidate,strategy);
% This is a display convention, NOT a relaxation of port identity. Only the
% explicit numbered-chain strategy can trade output-block Y order for four
% measurable facts: a crossing disappears, all routes are straight, input
% numbers are still in order, and every other geometric hard count is zero.
% The original snapshots (including output inversions) remain reportable.
signalRows=strcmp(strategy,'port-chains-by-signal');
quiet=strcmp(strategy,'quiet-channels');
joint=strcmp(strategy,'joint-terminals');
protectRouting=quiet || joint || ismember(strategy,["fan-two-sided","lane-refine", ...
    "refine-routing","deconflict","fan-trunks","fan-trees","compact-outer","spread-parallels"]);
channelGain=false;
accepted = false; displayTrade=false;
if ~ready(base) || ~ready(candidate)
    reason = 'cannot compare: expected scalar metric snapshots (canCompare must be true when supplied)';
    return
end
if envelope.enabled && ~envelopeOk
    reason = envelopeReason;
    return
end
% 第一列为测量值，第二列为旧/嵌套的同义字段（不使用可能过期的聚合值）。
required = {
    'numBlockOverlaps',         'hard.numOverlaps';
    'numLinesCrossingBlocks',   'hard.numCrossingBlocks';
    'numNonOrthogonalSegments', 'hard.numNonOrthogonal';
    'numCrossings',             '';
    'numBends',                 ''};
otherHard = {
    'portBlockChecks.numIncorrectX',      'hard.numPortX';
    'portBlockChecks.numIncorrectYOrder', 'hard.numPortYOrder';
    'numTripleBranchings',                'hard.numTripleBranch'};
% A split point farther than 80 px from every receiving leaf is a readable-layout
% defect (reference Java invariant), but the current engine still produces them on
% real layers. Report and prefer fewer; do NOT block a candidate that fixes
% crossings or through-block lines while adding one. Promote to protected only
% after the engine meets the threshold on the frozen models.
soft = {'totalLineLength',''; 'layoutArea',''; 'uniqueLRBoundaries',''; 'numFarSplitPoints',''; ...
    'numAntiClockwiseEdges',''; 'numBulges',''; 'numTopPortClaws',''; ...
    'numEastWestPortsOffGrid',''; 'numVerticalGapsAbove40',''; ...
    'numSplitPointsBeyond80',''; 'totalTooSmallLineLineDistance',''; ...
    'numStackingStacks',''; 'numSelfCrossingFeedbackLoops',''};
% These hints are not hard constraints. A loss must not veto a candidate
% that fixes a protected defect, and an isolated loss must not turn
% a tie into a rejection. Record it as a hint, reward a decrease.
neverVeto = {'numFarSplitPoints','numAntiClockwiseEdges','numBulges', ...
    'numTopPortClaws','numEastWestPortsOffGrid','numVerticalGapsAbove40', ...
    'numSplitPointsBeyond80','totalTooSmallLineLineDistance', ...
    'numStackingStacks','numSelfCrossingFeedbackLoops'};
fields = [required; otherHard; soft];
lastProtected = size(required,1)+size(otherHard,1);
firstGain = ''; softGain = ''; softLoss = ''; hint = '';
for k = 1:size(fields,1)
    name = fields{k,1};
    [a,ka] = measurement(base,name,fields{k,2});
    [b,kb] = measurement(candidate,name,fields{k,2});
    % 0 = 未测（包括 [] / NaN），1 = 可比，-1 = 类型、形状或值错误。
    if ka == 0 && kb == 0 && k > size(required,1)
        if joint && ismember(name,{'totalLineLength','layoutArea','totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'})
            reason=['端点联合排布缺少可比指标：' name]; return
        end
        continue
    end
    if ka ~= 1 || kb ~= 1
        reason = sprintf('cannot compare %s: missing or invalid measurement',name);
        return
    end
    continuous = ismember(name,{'totalLineLength','layoutArea','totalTooSmallLineLineDistance'});
    slack = 0;
    if continuous
        slack = 32*eps(max([1,a,b]));
    elseif a ~= fix(a) || b ~= fix(b)
        reason = sprintf('cannot compare %s: expected integer counts',name);
        return
    end
    delta = b-a;
    if strcmp(strategy,'virtual-flow') && k<=3 && b~=0
        reason=['逻辑关系排布仍有几何缺陷：' name]; return
    end
    % Enforce this at every gate, including final publication and the extra
    % comparison against a dirty diagram (not only against its saved copy).
    if joint && ((k<=3 && b~=0) || (strcmp(name,'numCrossings') && delta>=0) || ...
            (ismember(name,{'numBends','totalLineLength','layoutArea'}) && delta>slack))
        reason=['端点联合排布须消除几何硬缺陷、严格减少交叉且不增加折弯、线长或面积：' name];return
    end
    if protectRouting && ismember(name,{'totalTooSmallLineLineDistance','numSelfCrossingFeedbackLoops'}) && delta>slack
        reason=['走线增加了过近线长或反馈自交：' name]; return
    end
    if quiet
        if (k<=3 && b~=0) || (strcmp(name,'numBends') && delta>0)
            reason=['通道调整要求零重叠、零穿块、全正交且不增加折弯：' name]; return
        end
        if ismember(name,{'numCrossings','totalTooSmallLineLineDistance'}) && delta < -slack
            channelGain=true;
        end
    end
    if strcmp(strategy,'fan-two-sided') && ((k<=3 && b~=0) || ...
            (strcmp(name,'numCrossings') && delta>=0) || (strcmp(name,'numBends') && delta>0))
        reason=['双侧布线要求零重叠、零穿块、全正交、交叉严格减少且不增加折弯：' name];
        return
    end
    if abs(delta) <= slack, continue; end
    change = sprintf('%s: %.17g -> %.17g',name,a,b);
    if k <= lastProtected
        if delta > 0
            if signalRows && strcmp(name,'portBlockChecks.numIncorrectYOrder') && ...
                    straightOutputPermutation(base,candidate)
                displayTrade=true;
            elseif strcmp(name,'numBends') && bendTradeAllowed(base,candidate)
                % Orthogonalising a diagonal-heavy layout adds corners; allow
                % it only when every other routing defect strictly falls and
                % the weighted defect cost decreases.
            else
                reason = ['regression: ' change];
                return;
            end
        elseif isempty(firstGain)
            firstGain = change;
        end
    elseif delta > 0 && isempty(softLoss)
        % A far split point is a readability hint, not a veto: in a raw scatter
        % blocks are packed, so almost any real layout raises it. Reward a
        % decrease, never reject an otherwise good candidate for it. The
        % supplementary readability metrics follow the same rule.
        if ~ismember(name,neverVeto)
            softLoss = change;
        elseif isempty(hint)
            hint = change;
        end
    elseif delta < 0 && isempty(softGain)
        softGain = change;
    end
end
if quiet && ~channelGain
    reason='通道调整未减少交叉或过近线长'; return
end
if ~isempty(firstGain)
    accepted = true; reason = ['improved: ' firstGain];
elseif ~isempty(softLoss)
    reason = ['soft regression with protected counts unchanged: ' softLoss];
elseif ~isempty(softGain)
    accepted = true; reason = ['improved: ' softGain];
else
    reason = 'no measurable improvement';
end
if ~isempty(hint), reason = [reason '; reference hint: ' hint]; end
if accepted && displayTrade
    reason=sprintf('%s; output row order follows wires (%d visual inversions; Port numbers unchanged)', ...
        reason,candidate.portBlockChecks.numOutputYInversions);
end
end

function ok=straightOutputPermutation(a,b)
% Called only for an explicitly requested signal-ordered chain layout. Never
% excuse a wrong input row, or a layout with remaining crossings or elbows.
[oldX,state]=measurement(a,'numCrossings','');
zero={'numCrossings','numBends','numLinesCrossingBlocks','numBlockOverlaps', ...
    'numNonOrthogonalSegments','numTripleBranchings','portBlockChecks.numIncorrectX', ...
    'portBlockChecks.numInputYInversions'};
ok=state==1 && oldX>0;
for i=1:numel(zero)
    [v,state]=measurement(b,zero{i},''); ok=ok && state==1 && v==0;
end
[n,ns]=measurement(b,'portBlockChecks.numIncorrectYOrder','');
[o,os]=measurement(b,'portBlockChecks.numOutputYInversions','');
ok=ok && ns==1 && os==1 && o>0 && n==o;
end

function tf = bendTradeAllowed(base,candidate)
% Weights are this project's documented heuristic:
% crossings outweigh through-block, through-block outweighs diagonals, and a
% bend is the cheapest routing defect. Every term must be measured.
[bc,sc]=measurement(base,'numCrossings',''); [cc,tc]=measurement(candidate,'numCrossings','');
[bh,sh]=measurement(base,'numLinesCrossingBlocks',''); [ch,th]=measurement(candidate,'numLinesCrossingBlocks','');
[bn,sn]=measurement(base,'numNonOrthogonalSegments',''); [cn,tn]=measurement(candidate,'numNonOrthogonalSegments','');
[bb,sb]=measurement(base,'numBends',''); [cb,tb]=measurement(candidate,'numBends','');
% Removing a line-through-block defect is a valid orthogonalisation trade even
% when the input already has crossings at the same count. A through-block
% segment is visually destructive and the weighted cost must still decrease.
% Crossing reduction remains the stronger case, while both cases forbid new
% diagonals and require every measured hard defect to improve or hold.
% A bend increase normally requires both crossing and through-block gains.
% A clean input with no block overlap may trade bends for removing a
% through-block line even when its crossing count is unchanged.
gain = (cc<bc && ch<bh) || ...
    (ch<bh && cc<=bc && base.numBlockOverlaps==0);
bendBudget = bb + 2*(bn-cn) + (bh-ch) + (bc-cc);
if base.numBlockOverlaps==0 && ch<bh && cc==bc
    bendBudget = bb + 2*(bh-ch) + 2*(bn-cn);
end
tf = all([sc sh sn sb tc th tn tb]==1) && gain && cn<=bn && ...
    cb <= bendBudget && ...
    (8*cc+10*ch+3*cn+cb) < (8*bc+10*bh+3*bn+bb);
end

function tf = ready(s)
tf = isstruct(s) && isscalar(s);
if tf && isfield(s,'canCompare')
    v = s.canCompare;
    tf = (islogical(v) || isnumeric(v)) && isscalar(v) && isreal(v) && v == 1;
end
end

function [v,state] = measurement(s,name,alias)
[v,state] = readField(s,name);
if state == 0 && ~isempty(alias), [v,state] = readField(s,alias); end
end

function [v,state] = readField(s,name)
v = []; state = 0;
for key = strsplit(name,'.')
    if isempty(s), return; end
    if ~isstruct(s) || ~isscalar(s), state = -1; return; end
    if ~isfield(s,key{1}), return; end
    s = s.(key{1});
end
if isempty(s), return; end
if ~isnumeric(s) || ~isscalar(s) || ~isreal(s), state = -1; return; end
if isnan(s), return; end
if ~isfinite(s) || s < 0, state = -1; return; end
v = double(s); state = 1;
end

function [accepted,reason] = qualityGate(base,candidate)
%QUALITYGATE 在调用方已独立确认拓扑等价后比较两个布局快照。越小越好。
%   硬计数：重叠、穿块、非正交、端口 X、端口 Y 序、三向分叉。
%   硬计数与交叉数不得增加；任一严格下降即可通过。
%   折弯数原则上也不得增加；唯一的例外是“正交化交换”：当重叠、穿块、
%   非正交与交叉均不增加，且穿块、交叉两者都严格下降、非正交不增加，
%   并且加权缺陷成本 8*交叉+10*穿块+3*非正交+折弯 严格下降时，允许折弯增加。
%   这避免把“去掉斜线/交叉/穿块但多了拐角”的修复整票否决。
%   若全部持平，仅在可比的总线长、布局面积、左右边界数都不增加
%   且至少一项下降时通过。线长/面积的浮点比较留 32 ULP 的舍入余量。
%   score、反馈方向、硬违规总和均不能作为通过的理由。
%   三个几何硬计数及交叉、折弯必须可比；旧快照可从 hard 取硬计数。
%   可选项双方均未测则跳过；已测计数/指标单方缺失不视为 0。
%   快照可以没有 canCompare 字段；如果显式提供，它必须为标量 true/1。

accepted = false;
if ~ready(base) || ~ready(candidate)
    reason = 'cannot compare: expected scalar metric snapshots (canCompare must be true when supplied)';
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
soft = {'totalLineLength',''; 'layoutArea',''; 'uniqueLRBoundaries',''};
fields = [required; otherHard; soft];
lastProtected = size(required,1)+size(otherHard,1);
firstGain = ''; softGain = ''; softLoss = '';
for k = 1:size(fields,1)
    name = fields{k,1};
    [a,ka] = measurement(base,name,fields{k,2});
    [b,kb] = measurement(candidate,name,fields{k,2});
    % 0 = 未测（包括 [] / NaN），1 = 可比，-1 = 类型、形状或值错误。
    if ka == 0 && kb == 0 && k > size(required,1), continue; end
    if ka ~= 1 || kb ~= 1
        reason = sprintf('cannot compare %s: missing or invalid measurement',name);
        return
    end
    continuous = strcmp(name,'totalLineLength') || strcmp(name,'layoutArea');
    slack = 0;
    if continuous
        slack = 32*eps(max([1,a,b]));
    elseif a ~= fix(a) || b ~= fix(b)
        reason = sprintf('cannot compare %s: expected integer counts',name);
        return
    end
    delta = b-a;
    if abs(delta) <= slack, continue; end
    change = sprintf('%s: %.17g -> %.17g',name,a,b);
    if k <= lastProtected
        if delta > 0
            if strcmp(name,'numBends') && bendTradeAllowed(base,candidate)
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
        softLoss = change;
    elseif delta < 0 && isempty(softGain)
        softGain = change;
    end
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
end

function tf = bendTradeAllowed(base,candidate)
% Weights are this project's documented heuristic, not a MoRe objective:
% crossings outweigh through-block, through-block outweighs diagonals, and a
% bend is the cheapest routing defect. Every term must be measured.
[bc,sc]=measurement(base,'numCrossings',''); [cc,tc]=measurement(candidate,'numCrossings','');
[bh,sh]=measurement(base,'numLinesCrossingBlocks',''); [ch,th]=measurement(candidate,'numLinesCrossingBlocks','');
[bn,sn]=measurement(base,'numNonOrthogonalSegments',''); [cn,tn]=measurement(candidate,'numNonOrthogonalSegments','');
[bb,sb]=measurement(base,'numBends',''); [cb,tb]=measurement(candidate,'numBends','');
tf = all([sc sh sn sb tc th tn tb]==1) && cc<bc && ch<bh && cn<=bn && ...
    cb <= bb + 2*(bn-cn) + (bh-ch) + (bc-cc) && ...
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

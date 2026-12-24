function test_metric_gate()
%TEST_METRIC_GATE R2023b 回归断言。只建不保存的唯一模型，不改路径或其他模型。
[~,token] = fileparts(tempname);
mdl = matlab.lang.makeValidName(['sn_metric_' token]);
owned = new_system(mdl,'Model','ErrorIfShadowed');
cleanup = onCleanup(@() close_system(owned,0));

[empty,info] = simunanju.metrics.layoutMetrics(owned);
assert(isequal(size(info.pairs),[0 2]) && isequal(size(info.xy),[0 2]) && isempty(info.lineIndex));
assert(strcmp(empty.system,mdl) && empty.numBlocks == 0 && empty.numSignalLines == 0);
assert(empty.layoutArea == 0 && empty.score == 0 && isfinite(empty.score));
assert(empty.hard.passes && empty.hard.numViolations == 0 && isempty(empty.hard.violations));
assert(numel(empty.unsupported) == 1 && strcmp(empty.unsupported.name,'numLabelsNotBelowNextToSource'));
assert(empty.numAntiClockwiseEdges == 0 && empty.numBulges == 0 && empty.numTopPortClaws == 0);
assert(empty.numEastWestPortsOffGrid == 0 && empty.numSplitPointsBeyond80 == 0);
assert(empty.totalTooSmallLineLineDistance == 0 && empty.numStackingStacks == 0);
assert(empty.numSelfCrossingFeedbackLoops == 0 && empty.numVerticalGapsAbove40 == 0);
checkBlockOnly(mdl,empty);
checkGeometry(mdl);
checkWireShapes(mdl);
checkBranches(mdl);
checkFeedback(mdl);
checkGate();
checkEnvelope();
checkBendTrade();
checkChannelGate();
fprintf('test_metric_gate: all assertions passed\n');
end

function checkBlockOnly(mdl,empty)
s = [mdl '/BlockOnly'];
% 父块故意远离子系统内部坐标：若混入父块则块数和包围盒都错。
add_block('built-in/Subsystem',s,'Position',[900 800 980 860]);
add_block('built-in/Gain',[s '/A'],'Position',[40 40 100 80]);
add_block('built-in/Gain',[s '/B'],'Position',[80 60 140 100]);
a = simunanju.metrics.layoutMetrics(s);
assert(isequal(sort(fieldnames(a)),sort(fieldnames(empty))));
assert(isequal(sort(fieldnames(a.hard)),sort(fieldnames(empty.hard))));
assert(a.numBlocks == 2 && a.numSignalLines == 0 && a.numBends == 0);
assert(a.layoutWidth == 100 && a.layoutHeight == 60 && a.layoutArea == 6000);
assert(abs(a.unusedSpaceRatio-(1-4400/6000)) < 1e-12 && a.uniqueLRBoundaries == 4);
assert(a.numBlockOverlaps == 1 && ~a.hard.passes && a.hard.numViolations == 1);
assert(a.score > 0 && isfinite(a.score));
set_param([s '/B'],'Position',[100 60 160 100]);  % 贴边但不重叠
b = simunanju.metrics.layoutMetrics(string(s),'Tolerance',0);
assert(b.numBlockOverlaps == 0 && b.hard.passes && b.uniqueLRBoundaries == 3);
expect(a,b,true,'numBlockOverlaps');
% 两个 x 区间完全分离：活动集合在再次插入前恰好从单元素变为空。
set_param([s '/B'],'Position',[200 60 260 100]);
b = simunanju.metrics.layoutMetrics(s);
assert(b.numBlockOverlaps == 0 && b.layoutArea == 220*60 && isfinite(b.score));

p = [mdl '/Ports'];
add_block('built-in/Subsystem',p);
for k = 1:3
    x = 50 + 10*(k==2); y = 200-50*k;
    add_block('built-in/Inport',sprintf('%s/I%d',p,k),'Port',num2str(k), ...
        'Position',[x y x+30 y+20]);
end
c = simunanju.metrics.layoutMetrics(get_param(p,'Handle'),'Tolerance',0);
assert(c.numSignalLines == 0 && c.numBlocks == 3 && c.portBlockChecks.numPortBlocks == 3);
assert(c.hard.numPortYOrder == 3 && c.hard.numPortX == 1 && c.hard.numViolations == 4);
assert(isfinite(c.score));
end

function checkGeometry(mdl)
s = [mdl '/OnlyLines'];
add_block('built-in/Subsystem',s);
add_line(s,[360 60; 240 63; 120 60]); % 两个向左的航向跨 ±pi，实际仅转约 3°
add_line(s,[60 160; 120 160; 120 220; 200 220]); % 与上条折线点数不同
m = simunanju.metrics.layoutMetrics(s);
assert(m.numBlocks == 0 && m.numSignalLines == 2 && m.numBends == 2);
assert(m.numNonOrthogonalSegments == 2 && m.numCrossings == 0 && m.numBranchPoints == 0);
lengths = [2*hypot(120,3); 200];
assert(abs(m.totalLineLength-sum(lengths)) < 1e-10 && m.longestLineLength == max(lengths));
assert(abs(m.lineLengthVariation-std(lengths)/mean(lengths)) < 1e-12 && isfinite(m.score));
% 强制交叉扫描反复清空活动集合，再插入独立的单段线。
add_line(s,[420 260; 460 260]); add_line(s,[520 260; 570 260]);
m = simunanju.metrics.layoutMetrics(s);
assert(m.numSignalLines == 4 && m.numCrossings == 0 && isfinite(m.score));

s = [mdl '/Independent'];
add_block('built-in/Subsystem',s);
add_line(s,[60 100; 240 100]);
add_line(s,[150 40; 150 160]);
% 两条独立折线的内部顶点几何重合，四个段端点不是电气分叉。
add_line(s,[60 250; 140 250; 140 320]);
add_line(s,[140 190; 140 250; 220 250]);
m = simunanju.metrics.layoutMetrics(s);
assert(m.numSignalLines == 4 && m.numCrossings == 1 && m.numBends == 2);
assert(m.numBranchPoints == 0 && m.numTripleBranchings == 0);

s = [mdl '/Obstacle'];
add_block('built-in/Subsystem',s);
add_block('built-in/Gain',[s '/G'],'Position',[100 100 160 160]);
add_line(s,[50 50; 210 210]);    % 对角线穿内部
add_line(s,[40 100; 230 100]);   % 沿顶边
add_line(s,[30 170; 170 30]);    % 只碰左上角
m = simunanju.metrics.layoutMetrics(s,'Tolerance',0);
assert(m.numLinesCrossingBlocks == 1 && m.numNonOrthogonalSegments == 2);
end

function checkBranches(mdl)
s = [mdl '/Fanout'];
add_block('built-in/Subsystem',s);
add_block('built-in/Constant',[s '/Src'],'Position',[40 90 80 110]);
add_block('built-in/Terminator',[s '/Straight'],'Position',[500 90 520 110]);
add_line(s,'Src/1','Straight/1','autorouting','off');
% 指定两处分叉的实际位置，不以同一个源的目的端口总数猜测出度。
for k = 1:2
    name = sprintf('%s/Drop%d',s,k);
    add_block('built-in/Terminator',name,'Position',[480 180+80*k 500 200+80*k]);
    port = get_param(name,'PortHandles'); dest = get_param(port.Inport,'Position');
    x = 80+120*k;
    add_line(s,[x 100; x dest(2); dest]);
end
m = simunanju.metrics.layoutMetrics(s);
assert(m.numBranchPoints == 2 && m.numTripleBranchings == 0 && m.numSignalLines == 5);
assert(m.numCrossings == 0 && isfinite(m.score));
% 在第一个分叉点再接一条，两个二叉点变为一个三叉点和一个二叉点。
name = [s '/Above'];
add_block('built-in/Terminator',name,'Position',[470 20 490 40]);
port = get_param(name,'PortHandles'); dest = get_param(port.Inport,'Position');
add_line(s,[200 100; 200 dest(2); dest]);
t = simunanju.metrics.layoutMetrics(s);
assert(t.numBranchPoints == 2 && t.numTripleBranchings == 1 && t.numSignalLines == 6);
assert(t.hard.numTripleBranch == 1 && ~t.hard.passes);
r = simunanju.metrics.layoutMetrics(s,'IncludeBranches',false);
assert(r.numSignalLines == 1 && r.numBranchPoints == 0 && r.numTripleBranchings == 0);
assert(r.totalLineLength > 0 && r.totalLineLength < t.totalLineLength);
% 独立参照：从四个目的端反向追踪到根，取物理线句柄的并集。
% R2023b 实际 Points 锚点不必等于端口 Position，不能按端口中心估算。
ends = {'Straight','Drop1','Drop2','Above'};
physical = zeros(0,1);
for k = 1:numel(ends)
    h = get_param([s '/' ends{k}],'LineHandles'); h = h.Inport;
    while ~isempty(h) && h > 0 && ~ismember(h,physical)
        physical = [physical; h]; %#ok<AGROW>
        h = get_param(h,'LineParent');
    end
end
assert(numel(physical) == 6,'Expected 6 distinct physical line handles, got %d.',numel(physical));
lengths = zeros(size(physical));
for k = 1:numel(physical)
    d = diff(double(get_param(physical(k),'Points')),1,1);
    lengths(k) = sum(hypot(d(:,1),d(:,2)));
end
expected = sum(lengths);
assert(abs(expected-t.totalLineLength) < 1e-9, ...
    'Fanout totalLineLength: expected %.17g, actual %.17g; physical lengths %s.', ...
    expected,t.totalLineLength,mat2str(lengths.'));
end

function checkFeedback(mdl)
s = [mdl '/Feedback'];
add_block('built-in/Subsystem',s);
add_block('built-in/UnitDelay',[s '/A'],'Position',[100 100 140 140]);
add_block('built-in/Gain',[s '/B'],'Position',[300 100 340 140]);
add_line(s,'A/1','B/1','autorouting','off');
l = add_line(s,'B/1','A/1','autorouting','off'); p = get_param(l,'Points');
a = p(1,:); b = p(end,:);
set_param(l,'Points',[a; a(1)+40 a(2); a(1)+40 220; b(1)-40 220; b(1)-40 b(2); b]);
m = simunanju.metrics.layoutMetrics(s);
assert(m.numLinesNotLeftToRight == 1 && m.hard.numNotLeftToRight == 1);
assert(m.hard.passes && m.hard.numViolations == 0 && isempty(m.hard.violations));
assert(m.numBends == 4 && m.absSumVerticalLength == 0 && isfinite(m.score));
% A tap to a sink crosses the return, but is NOT on the A -> B -> A cycle.
add_block('built-in/Terminator',[s '/Tap'],'Position',[300 255 320 275]);
tip=get_param(get_param([s '/Tap'],'PortHandles').Inport,'Position');
add_line(s,[180 120;180 tip(2);tip]);
[side,info]=simunanju.metrics.layoutMetrics(s);
assert(isequaln(side,simunanju.metrics.layoutMetrics(s)) && isequal(size(info.pairs),[1 2]));
assert(max(abs(info.xy-[180 220]))<1e-9 && all(info.tree(info.lineIndex)==info.segments(:,5)));
ids=info.lineIndex(info.pairs(1,:));
assert(numel(unique(info.tree(ids)))==2 && any(info.lines(ids)==l) && any(info.tree(ids)~=ids));
pairs=simunanju.metrics.crossingDetails(s,info);
assert(isscalar(pairs) && pairs.branched && pairs.returning && ~pairs.interface);
assert(contains(pairs.first.label+pairs.second.label,'Tap:inport1') && ...
    max(numel(pairs.first.path),numel(pairs.second.path))==2);
assert(side.numCrossings==1 && side.numSelfCrossingFeedbackLoops==0, ...
    'A crossing on a sibling branch was attributed to the cycle.');
% Now cross the real A -> B leaf, leaving the junction at x=180 fixed.
ph=get_param([s '/B'],'PortHandles'); leaf=get_param(ph.Inport,'Line');
p=get_param(leaf,'Points');
set_param(leaf,'Points',[p(1,:);210 120;210 240;250 240;250 120;p(end,:)]);
inside=simunanju.metrics.layoutMetrics(s);
assert(inside.numSelfCrossingFeedbackLoops==1,'Two intersections on one cycle must count once.');
end

function checkWireShapes(mdl)
% 三条几何检查：反时针三段、bulge 四段、
% East/West 端口的 5 网格，以及线距/split 的连续指标。
s = [mdl '/Shapes'];
add_block('built-in/Subsystem',s);
add_line(s,[60 200; 160 200; 160 100; 60 100]);            % right, up, left
add_line(s,[300 200; 300 100; 400 100; 400 50; 300 50]);   % up, right, up, left
m = simunanju.metrics.layoutMetrics(s);
assert(m.numAntiClockwiseEdges == 2 && m.numBulges == 1, ...
    'Expected two anti-clockwise paths and one bulge, got %d/%d.', ...
    m.numAntiClockwiseEdges,m.numBulges);

% Two parallel nets 2 px apart over 150 px: the whole overlap is too close.
% Create the second line away from the first, then move it: adding it directly
% at an overlapping coordinate makes Simulink branch the first line instead.
s = [mdl '/Close'];
add_block('built-in/Subsystem',s);
add_line(s,[500 100; 700 100]);
l2 = add_line(s,[550 300; 750 300]);
set_param(l2,'Points',[550 102; 750 102]);
c = simunanju.metrics.layoutMetrics(s);
assert(abs(c.totalTooSmallLineLineDistance-150) < 1e-9, ...
    'Expected 150 px too-close overlap, got %.17g.',c.totalTooSmallLineLineDistance);

% Simulink itself keeps East/West anchors on the 5 grid for a stock block.
% The metric guards the invariant after height optimisation, so the block case
% must report two measured anchors and no violation.
s = [mdl '/Grid'];
add_block('built-in/Subsystem',s);
add_block('built-in/Gain',[s '/G'],'Position',[40 40 80 80]);
g = simunanju.metrics.layoutMetrics(s);
assert(g.numEastWestPorts == 2 && g.numEastWestPortsOffGrid == 0, ...
    'Expected two on-grid anchors, got %d/%d.', ...
    g.numEastWestPortsOffGrid,g.numEastWestPorts);

% Split into two adjacent ports of one block from one branch point far away.
s = [mdl '/SplitFar'];
add_block('built-in/Subsystem',s);
add_block('built-in/Constant',[s '/Src'],'Position',[40 100 80 120]);
add_block('built-in/Sum',[s '/Sum'],'Position',[400 80 440 140]);
add_line(s,'Src/1','Sum/1','autorouting','on');
add_line(s,'Src/1','Sum/2','autorouting','on');
p = simunanju.metrics.layoutMetrics(s);
assert(p.numSplitPointsBeyond80 >= 1, 'Expected a far split point, got %d.', ...
    p.numSplitPointsBeyond80);

% Uncovered 120 px band between two blocks.
s = [mdl '/Gap'];
add_block('built-in/Subsystem',s);
add_block('built-in/Gain',[s '/A'],'Position',[40 40 80 80]);
add_block('built-in/Gain',[s '/B'],'Position',[40 200 80 240]);
q = simunanju.metrics.layoutMetrics(s);
assert(q.maxVerticalGap == 120 && q.numVerticalGapsAbove40 == 1, ...
    'Expected one 120 px gap, got %.17g/%d.',q.maxVerticalGap,q.numVerticalGapsAbove40);
end

function checkGate()
a = struct('numBlockOverlaps',2,'numLinesCrossingBlocks',2,'numNonOrthogonalSegments',2, ...
    'numCrossings',2,'numBends',2,'numTripleBranchings',2,'totalLineLength',300, ...
    'layoutArea',4000,'uniqueLRBoundaries',6,'numLinesNotLeftToRight',1,'score',30);
a.portBlockChecks = struct('numIncorrectX',2,'numIncorrectYOrder',2);
expect(a,a,false,'no measurable improvement');
b = a; b.score = 1; b.numLinesNotLeftToRight = 0;
expect(a,b,false,'no measurable improvement');
% 每个保护项都单独否决，哪怕总分下降且另一硬缺陷消失。
for f = {'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments', ...
        'numCrossings','numBends','numTripleBranchings'}
    b = a; b.score = 1; b.totalLineLength = 1;
    if strcmp(f{1},'numBlockOverlaps'), b.numBends = 0; else, b.numBlockOverlaps = 0; end
    b.(f{1}) = 3;
    expect(a,b,false,f{1});
end
for f = {'numIncorrectX','numIncorrectYOrder'}
    b = a; b.portBlockChecks.(f{1}) = 3; b.numBlockOverlaps = 0;
    expect(a,b,false,f{1});
end
b = a; b.numNonOrthogonalSegments = 1; b.layoutArea = 8000; b.score = 100;
expect(a,b,true,'numNonOrthogonalSegments');  % 无须一下消除全部既有违规
b = a; b.numCrossings = 1; expect(a,b,true,'numCrossings');
b = a; b.numBends = 1; expect(a,b,true,'numBends');
b = a; b.totalLineLength = 290; expect(a,b,true,'totalLineLength');
b.layoutArea = 4010; expect(a,b,false,'layoutArea');
b = a; b.totalLineLength = a.totalLineLength-eps(a.totalLineLength);
expect(a,b,false,'no measurable improvement');
% A far-split increase is a hint, not a veto: the raw scatter can be tighter
% than any organised layout, so it must not turn a tie into a rejection.
c = a; c.numFarSplitPoints = 0; d = c; d.numFarSplitPoints = 3;
expect(c,d,false,'no measurable improvement');

% 旧结构的别名、双方未支持、单方丢测和不等长非标量，不触发下标异常。
legacy = rmfield(a,{'score','numLinesNotLeftToRight','numBlockOverlaps','numLinesCrossingBlocks', ...
    'numNonOrthogonalSegments','portBlockChecks','numTripleBranchings','layoutArea'});
legacy.hard = struct('numOverlaps',2,'numCrossingBlocks',2,'numNonOrthogonal',2);
legacy.totalLineLength = []; b = legacy; b.totalLineLength = NaN;
b.hard.numOverlaps = 1; expect(legacy,b,true,'numBlockOverlaps');
b.canCompare = true; expect(legacy,b,true,'numBlockOverlaps');
b.canCompare = false; expect(legacy,b,false,'canCompare');
b = rmfield(a,'numCrossings'); expect(a,b,false,'numCrossings');
b = a; b.numBends = NaN; expect(a,b,false,'numBends');
b = a; b.numBlockOverlaps = []; expect(a,b,false,'numBlockOverlaps');
b = a; b.numBends = 0; b.totalLineLength = []; expect(a,b,false,'totalLineLength');
b = a; b.uniqueLRBoundaries = [2 3]; expect(a,b,false,'uniqueLRBoundaries');
b = a; b.numBends = 1.5; expect(a,b,false,'numBends');
end

function expect(a,b,expected,fragment)
[accepted,reason] = simunanju.metrics.qualityGate(a,b);
assert(isequal(accepted,expected) && contains(reason,fragment), ...
    'Expected accepted=%d and "%s" in reason; got %d, "%s".',expected,fragment,accepted,reason);
end

function checkChannelGate()
a=snapshot(0,0,0,2,7); a.totalTooSmallLineLineDistance=25.5; a.numSelfCrossingFeedbackLoops=0;
b=a; b.totalTooSmallLineLineDistance=0;
assert(simunanju.metrics.qualityGate(a,b,'quiet-channels'));
b=a; b.numBends=6; assert(~simunanju.metrics.qualityGate(a,b,'quiet-channels'));
b=a; b.numCrossings=1; b.numSelfCrossingFeedbackLoops=1;
assert(simunanju.metrics.qualityGate(a,b) && ~simunanju.metrics.qualityGate(a,b,'quiet-channels'));
b.numSelfCrossingFeedbackLoops=0; b.totalTooSmallLineLineDistance=26;
assert(~simunanju.metrics.qualityGate(a,b,'quiet-channels') && ~simunanju.metrics.qualityGate(a,b,'fan-two-sided'));
near=snapshot(0,0,0,2,7); near.totalTooSmallLineLineDistance=0; near.numSelfCrossingFeedbackLoops=0;
trade=near; trade.numCrossings=1; trade.totalTooSmallLineLineDistance=12;
assert(~simunanju.metrics.qualityGate(near,trade,'lane-refine'), ...
    'Lane refinement must not trade one crossing for collinear near-line length.');
u=a; u.numSelfCrossingFeedbackLoops=NaN;
measured=simunanju.metrics.rankingKey(a,a); unknown=simunanju.metrics.rankingKey(a,u);
assert(unknown(end)>measured(end),'An unmeasured loop count must not beat a measured one.');
b=a; b.numCrossings=1; assert(simunanju.metrics.qualityGate(a,b,'joint-terminals'));
for name={'numBends','totalLineLength','layoutArea','numSelfCrossingFeedbackLoops','totalTooSmallLineLineDistance'}
    bad=b; bad.(name{1})=a.(name{1})+1;
    assert(~simunanju.metrics.qualityGate(a,bad,'joint-terminals'));
end
b=a; b.numBends=1; assert(~simunanju.metrics.qualityGate(a,b,'joint-terminals'));
u2=u; u2.numCrossings=1; assert(~simunanju.metrics.qualityGate(u,u2,'joint-terminals'));
end

function checkBendTrade()
% A diagonal-heavy, crossing-heavy layout may gain corners when it becomes
% orthogonal; require every other routing defect to fall and the weighted cost
% to decrease. A bare bend increase stays a regression.
base=snapshot(3,16,2,80,39);
expect(base,snapshot(0,8,0,48,62),true,'improved');
expect(base,snapshot(0,8,0,80,62),false,'numBends');   % crossings flat
expect(base,snapshot(0,16,0,48,62),false,'numBends');  % through flat
expect(base,snapshot(0,8,0,48,39),true,'improved');    % no bend growth
expect(base,snapshot(0,8,0,48,90),false,'numBends');   % cost rises
% A diagonal-free base may still trade bends for fewer crossings and
% through-block lines; the diagonals must never increase.
flat=snapshot(0,27,0,110,41);
expect(flat,snapshot(0,3,0,41,66),true,'improved');
expect(flat,snapshot(0,3,1,41,66),false,'numNonOrthogonalSegments'); % a new diagonal
end

function checkEnvelope()
% Placement candidates reject catastrophic canvas growth, while refinement
% and routing-only candidates retain the advisory-only behavior.
a = snapshot(2,2,2,20,10);
a.layoutArea = 100; a.totalLineLength = 100;
a.layoutWidth = 100; a.layoutHeight = 100; a.aspectRatio = 2;
b = a; b.numCrossings = 10; b.layoutArea = 801;
[ok,why,report] = simunanju.metrics.qualityEnvelope(a,b,'port-layers');
assert(~ok && report.enabled && contains(why,'layoutArea') && contains(why,'envelope regression'));

b = a; b.numCrossings = 10; b.aspectRatio = 17;
[ok,why] = simunanju.metrics.qualityEnvelope(a,b,'auto');
assert(~ok && contains(why,'aspectRatio'));

b = a; b.numCrossings = 10; b.layoutArea = 901; b.aspectRatio = 25;
[ok,~,report] = simunanju.metrics.qualityEnvelope(a,b,'refine-routing');
assert(ok && ~report.enabled && ~isempty(report.warnings), ...
    'Refinement must report, but not veto, compactness warnings.');

% The ordinary gate must expose the envelope reason before accepting a hard
% routing improvement that would create a catastrophic canvas.
b = a; b.numCrossings = 1; b.layoutArea = 801;
[ok,why] = simunanju.metrics.qualityGate(a,b,'port-layers');
assert(~ok && contains(why,'envelope regression'));

% Compactness is a tie-break after the protected routing counts.
small = a; small.numCrossings = 1; small.layoutArea = 120;
large = small; large.layoutArea = 300;
kSmall = simunanju.metrics.rankingKey(a,small);
kLarge = simunanju.metrics.rankingKey(a,large);
assert(kSmall(9) < kLarge(9) || kSmall(10) < kLarge(10), ...
    'Compact candidates must rank ahead when protected counts tie.');
baseTrade=snapshot(0,0,0,2,10);
fewerCross=baseTrade; fewerCross.numCrossings=0; fewerCross.numBends=5;
fewerBends=baseTrade; fewerBends.numCrossings=1; fewerBends.numBends=3;
assert(lexless(simunanju.metrics.rankingKey(baseTrade,fewerBends), ...
    simunanju.metrics.rankingKey(baseTrade,fewerCross)), ...
    'Saving two bends at the cost of one crossing must rank ahead on a small cycle.');
for name = {'lane-refine','route-only','direct-paths','fan-trunks'}
    [~,~,report] = simunanju.metrics.qualityEnvelope(a,b,name{1});
    assert(report.enabled, 'Placement envelope missing strategy %s.',name{1});
end
end

function s=snapshot(overlap,through,nonorth,cross,bends)
s=struct('numBlockOverlaps',overlap,'numLinesCrossingBlocks',through, ...
    'numNonOrthogonalSegments',nonorth,'numCrossings',cross,'numBends',bends, ...
    'portBlockChecks',struct('numIncorrectX',0,'numIncorrectYOrder',0), ...
    'numTripleBranchings',0,'totalLineLength',1000,'layoutArea',1000,'uniqueLRBoundaries',4);
end

function tf=lexless(a,b)
i=find(a~=b,1); tf=~isempty(i) && a(i)<b(i);
end

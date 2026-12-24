function key = rankingKey(base,candidate)
%RANKINGKEY Rank already-admitted candidates. Never replaces qualityGate.
% Hard defects come first. Among clean candidates, crossings and bends are
% normalised by the actual input counts so neither metric dominates merely
% because diagrams naturally contain more of it. The aggregate normalised
% count keeps the trade-off balanced: saving two bends at the cost of one
% crossing is better than saving neither on a small tangled diagram. This is
% a multi-objective score, not a model-frozen lexicographic target. Ties fall
% through to actual counts and readability/compactness, with aspect ratio last
% so a quadratic shape never beats strictly shorter/fully-spaced wiring.
% Compactness participates in the primary balance rather than acting only as a
% last tie-break: doubling area and height to save one or two bends is not a
% better engineering layout.
fields={'numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends'};
a=cellfun(@(name) base.(name),fields);
b=cellfun(@(name) candidate.(name),fields);
routeBalance=mean(b./max(1,a)) + sum(b(3:4))/max(1,sum(a(3:4)));
compactRatios=[];
for name={'totalLineLength','layoutArea','layoutWidth','layoutHeight'}
    if isfield(base,name{1}) && isfield(candidate,name{1}) && ...
            isnumeric(base.(name{1})) && isnumeric(candidate.(name{1})) && ...
            isscalar(base.(name{1})) && isscalar(candidate.(name{1})) && ...
            isfinite(base.(name{1})) && isfinite(candidate.(name{1})) && ...
            base.(name{1})>=0 && candidate.(name{1})>=0
        compactRatios(end+1)=candidate.(name{1})/max(1,base.(name{1})); %#ok<AGROW>
    end
end
if isempty(compactRatios), compactScore=0; else, compactScore=mean(compactRatios); end
balance=routeBalance+compactScore;
extra={'numAntiClockwiseEdges','numBulges','numTopPortClaws', ...
    'numSplitPointsBeyond80','numStackingStacks','numSelfCrossingFeedbackLoops'};
e=inf(1,numel(extra));
for k=1:numel(extra)
    if isfield(candidate,extra{k}) && isnumeric(candidate.(extra{k})) && ...
            isscalar(candidate.(extra{k})) && isfinite(candidate.(extra{k}))
        e(k)=candidate.(extra{k});
    end
end
ratioCompact=[ratioPenalty(base,candidate,'layoutArea'),ratioPenalty(base,candidate,'totalLineLength'), ...
    ratioPenalty(base,candidate,'layoutWidth'),ratioPenalty(base,candidate,'layoutHeight'), ...
    ratioPenalty(base,candidate,'aspectRatio')];
key=[scalarOrInf(candidate,'numBlockOverlaps'), ...
     scalarOrInf(candidate,'numLinesCrossingBlocks'), ...
     scalarOrInf(candidate,'numNonOrthogonalSegments'), ...
     balance, ...
     b(3),b(4), ...
     scalarOrInf(candidate,'totalTooSmallLineLineDistance'), ...
     scalarOrInf(candidate,'numTripleBranchings'), ...
     scalarOrInf(candidate,'totalLineLength'), ...
     scalarOrInf(candidate,'layoutArea'), ...
     ratioCompact,scalarOrInf(candidate,'aspectRatio'),e];
end
function p=ratioPenalty(base,candidate,name)
[b,bok]=scalar(base,name);[c,cok]=scalar(candidate,name);
if ~cok,p=Inf;return;end
if ~bok||b<=0,p=0;return;end
p=max(0,c/b-1);
end
function v=scalarOrInf(s,name),[v,ok]=scalar(s,name);if ~ok,v=Inf;end;end
function [v,ok]=scalar(s,name)
v=NaN;ok=isstruct(s)&&isscalar(s)&&isfield(s,name);if ~ok,return;end
v=s.(name);ok=isnumeric(v)&&isscalar(v)&&isreal(v)&&isfinite(v)&&v>=0;if ~ok,v=NaN;end
end

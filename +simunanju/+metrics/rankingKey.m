function key = rankingKey(base,candidate)
%RANKINGKEY Rank already-admitted candidates. Never replaces qualityGate.
% Prefer fewer block overlaps, then a completely clear route (no line-block
% hits), then a completely orthogonal route. Otherwise balance four counts
% relative to the actual input instead of treating one hit as outweighing
% arbitrarily many extra crossings/bends. No timing or fixture constants.
fields={'numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends'};
a=cellfun(@(name) base.(name),fields); b=cellfun(@(name) candidate.(name),fields);
% Late tie-breakers: readability metrics. They only decide between
% candidates that are already identical on every routing defect, so they can
% improve shape without trading away a crossing or a bend.
extra={'numAntiClockwiseEdges','numBulges','numTopPortClaws', ...
    'numSplitPointsBeyond80','totalTooSmallLineLineDistance', ...
    'numStackingStacks','numSelfCrossingFeedbackLoops'};
% Unknown is not a perfect zero. Two equally unmeasured entries still tie.
e=inf(1,numel(extra));
for k=1:numel(extra)
    if isfield(candidate,extra{k}) && isnumeric(candidate.(extra{k})) && ...
            isscalar(candidate.(extra{k})) && isfinite(candidate.(extra{k}))
        e(k)=candidate.(extra{k});
    end
end
key=[candidate.numBlockOverlaps,b(1)>0,b(2)>0,mean(b./max(1,a)), ...
     b(1),b(2),b(3),b(4),candidate.totalLineLength,candidate.layoutArea,e];
end

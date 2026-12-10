function rows = feasibleRows(winLo, winHi, blockBands, jogBands, sRow, dRow)
%FEASIBLEROWS Rows a long horizontal run may use, exactly.
%   A long edge is routed at ONE row through every column it crosses, so the
%   row must satisfy two interval constraints at once:
%     - it must miss every block it passes (blockBands),
%     - it must miss the vertical jog of every short edge crossing the same
%       gaps (jogBands): a horizontal at row r crosses a vertical spanning
%       [a,b] iff a < r < b, with no dependence on x, so no choice of x or of
%       "nicer" r helps - r has to leave the interval.
%   Both are lists of [lo hi] bands; the feasible set is their complement, a
%   list of disjoint intervals. Because all short edges have fixed geometry
%   (their two ports decide the jog) this set is known before any long edge is
%   placed, so it can be computed exactly rather than scored greedily.
%
%   rows: candidate rows, cheapest first - the endpoints and midpoint of each
%   feasible interval, ordered by |sRow-r| + |dRow-r|. Empty when the two
%   constraint sets leave no room.
%
%   Pure computation: no model access, so it is unit-testable on its own.

arguments
    winLo (1,1) double {mustBeReal,mustBeFinite}
    winHi (1,1) double {mustBeReal,mustBeFinite}
    blockBands (:,2) double = zeros(0,2)
    jogBands (:,2) double = zeros(0,2)
    sRow (1,1) double {mustBeReal,mustBeFinite} = 0
    dRow (1,1) double {mustBeReal,mustBeFinite} = 0
end
if winHi <= winLo
    rows = zeros(0,1); return
end
bands = [normalizeBands(blockBands); normalizeBands(jogBands)];
free = subtract(winLo, winHi, bands);
if isempty(free)
    rows = zeros(0,1); return
end
cand = zeros(0,1);
for i = 1:size(free,1)
    a = free(i,1); b = free(i,2);
    if b - a <= 0, continue; end
    cand(end+1,1) = a;            %#ok<AGROW>
    cand(end+1,1) = b;            %#ok<AGROW>
    cand(end+1,1) = (a + b)/2;    %#ok<AGROW>
end
if isempty(cand)
    rows = zeros(0,1); return
end
cand = unique(cand);
cost = abs(cand - sRow) + abs(cand - dRow);
[~,order] = sort(cost);
rows = cand(order);
end

function b = normalizeBands(b)
% Drop flipped or empty bands so the subtraction never sees lo > hi.
if isempty(b), b = zeros(0,2); return; end
lo = min(b(:,1), b(:,2));
hi = max(b(:,1), b(:,2));
b = [lo hi];
b = b(hi > lo, :);
end

function out = subtract(lo, hi, bands)
% [lo,hi] minus every band, as disjoint intervals.
out = [lo, hi];
if isempty(bands), return; end
bands = sortrows(bands,1);
for i = 1:size(bands,1)
    b0 = bands(i,1); b1 = bands(i,2);
    next = zeros(0,2);
    for j = 1:size(out,1)
        p = out(j,1); q = out(j,2);
        if b1 <= p || b0 >= q
            next(end+1,:) = [p q];  %#ok<AGROW>
        else
            if b0 > p, next(end+1,:) = [p b0]; end  %#ok<AGROW>
            if b1 < q, next(end+1,:) = [b1 q]; end  %#ok<AGROW>
        end
    end
    out = next;
    if isempty(out), return; end
end
end

function test_line_conflict_report()
%TEST_LINE_CONFLICT_REPORT Pure segment-level conflict contract.
% The fifth column identifies a physical signal tree. Shared segments in the
% same tree must not be reported as conflicts.

segments = [
     0  0 100   0 1;  % horizontal tree 1
    50 -50  50  50 2;  % proper crossing with tree 1
     0   2  40   2 3;  % near parallel to tree 1 (2 px away)
   200   0 300   0 1;  % same-tree shared geometry, ignored
   200   0 300   0 1;  % same-tree duplicate does not affect other-tree counts
     20  40  80  40 4;  % exact collinear overlap with no other segment
     40  40  90  40 5;  % collinear overlap with tree 4
     0 100 100 100 6;  % far enough to be ignored
];

r = simunanju.metrics.lineConflictReport(segments);
assert(r.schemaVersion == 1 && r.measured);
assert(r.segmentCount == size(segments,1));
assert(r.numCrossings == 3, 'Expected three proper crossings.');
assert(r.numCollinearOverlaps == 1, 'Expected one collinear overlap.');
assert(abs(r.totalCollinearOverlapLength - 40) < 1e-12);
assert(r.numNearParallelPairs == 1, 'Expected one near-parallel pair.');
assert(abs(r.totalNearParallelOverlapLength - 40) < 1e-12);
crossingXY = vertcat(r.crossings.xy);
assert(all([r.crossings.firstTree] ~= [r.crossings.secondTree]));
assert(any(all(abs(crossingXY - [50 0]) < 1e-12,2)));
assert(strcmp(r.collinearOverlaps(1).orientation,'horizontal'));
assert(r.collinearOverlaps(1).overlapLength == 40);

% Same-tree crossings and overlaps are deliberately excluded.
sameTree = [0 0 100 0 7; 50 -50 50 50 7; 20 0 80 0 7];
s = simunanju.metrics.lineConflictReport(sameTree);
assert(s.numCrossings == 0 && s.numCollinearOverlaps == 0 && ...
    s.numNearParallelPairs == 0);

empty = simunanju.metrics.lineConflictReport(zeros(0,5));
assert(empty.segmentCount == 0 && empty.numCrossings == 0 && ...
    empty.numCollinearOverlaps == 0 && empty.numNearParallelPairs == 0);

% Reject malformed or non-finite segment matrices instead of silently
% producing an incomplete quality report.
try
    simunanju.metrics.lineConflictReport([0 0 1 1]);
    error('test_line_conflict_report:missingError', ...
        'Malformed segment input was accepted.');
catch ME
    assert(strcmp(ME.identifier,'simunanju:lineConflictReport:segments'), ...
        'Unexpected malformed-input error: %s',ME.identifier);
end
try
    simunanju.metrics.lineConflictReport([0 0 NaN 1 1]);
    error('test_line_conflict_report:missingError', ...
        'Non-finite segment input was accepted.');
catch ME
    assert(strcmp(ME.identifier,'simunanju:lineConflictReport:segments'), ...
        'Unexpected non-finite-input error: %s',ME.identifier);
end

fprintf('test_line_conflict_report: all assertions passed\n');
end

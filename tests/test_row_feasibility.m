function test_row_feasibility()
%TEST_ROW_FEASIBILITY The long-edge row constraint set, on synthetic bands.
% The router may only place a horizontal run at a row that misses every block
% it passes and every short-edge vertical it crosses. A horizontal at row r
% crosses a vertical spanning [a,b] iff a < r < b - independent of x - so the
% row has to leave those intervals. These assertions pin that down before any
% of it is wired into the solver.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');

% 1. An empty constraint set leaves the whole window open.
r = simunanju.layout.feasibleRows(0, 100, zeros(0,2), zeros(0,2), 40, 60);
assert(~isempty(r),'No row offered for an unconstrained window.');
assert(r(1) >= 0 && r(1) <= 100,'First candidate outside the window.');
assert(abs(r(1) - 50) < 1e-9,'Cheapest row should sit between the two ports.');

% 2. A block band is never offered, and neither is its interior.
r = simunanju.layout.feasibleRows(0, 100, [40 60], zeros(0,2), 45, 55);
for v = reshape(r,1,[])
    assert(~(v > 40 && v < 60),'Row %.3f lies inside a block band.', v);
end
% The cheapest survivors are the band edges, closest to the ports first.
assert(min(abs(r - 40)) < 1e-9 || min(abs(r - 60)) < 1e-9, ...
    'Band edges should be offered as candidates.');

% 3. A short-edge jog is treated exactly like a block: same interval rule.
r = simunanju.layout.feasibleRows(0, 100, zeros(0,2), [30 50], 35, 45);
for v = reshape(r,1,[])
    assert(~(v > 30 && v < 50),'Row %.3f lies inside a short-edge jog %.', v);
end

% 4. Both constraint sets apply at once.
r = simunanju.layout.feasibleRows(0, 100, [10 20; 70 80], [30 40; 50 60], 35, 65);
for v = reshape(r,1,[])
    assert(~(v > 10 && v < 20) && ~(v > 70 && v < 80),'Row %.3f hits a block.', v);
    assert(~(v > 30 && v < 40) && ~(v > 50 && v < 60),'Row %.3f hits a jog.', v);
end
assert(~isempty(r),'Feasible rows exist between the bands.');

% 5. When the bands cover the window there is nothing to offer - the caller
% must fall back to one jog per column rather than guess.
r = simunanju.layout.feasibleRows(0, 100, [0 100], zeros(0,2), 40, 60);
assert(isempty(r),'Covered window must report no feasible row.');

% 6. Flipped bands are normalised, not trusted.
r = simunanju.layout.feasibleRows(0, 10, [8 2], zeros(0,2), 4, 6);
for v = reshape(r,1,[])
    assert(~(v > 2 && v < 8),'Row %.3f ignored a flipped band.', v);
end

% 7. Ordering: the first candidate must be a true optimum, checked against a
%    fine brute-force grid rather than against a hand-guessed row.
r = simunanju.layout.feasibleRows(0, 100, [55 65], zeros(0,2), 20, 30);
assert(~isempty(r),'Expected feasible rows around the band.');
grid = 0:0.01:100;
ok = ~(grid > 55 & grid < 65);              % same constraint, evaluated densely
bestGrid = min(abs(grid(ok)-20) + abs(grid(ok)-30));
assert(abs((abs(r(1)-20) + abs(r(1)-30)) - bestGrid) < 0.02, ...
    'First candidate is not a cost optimum: got %.3f, best %.3f.', ...
    abs(r(1)-20) + abs(r(1)-30), bestGrid);

fprintf('test_row_feasibility: all assertions passed\n');
end

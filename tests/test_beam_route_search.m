function test_beam_route_search()
%TEST_BEAM_ROUTE_SEARCH Pure routing tests, using physical-limb coordinates.
run = @simunanju.layout.beamRouteSearch;
% Two equally ordered pairs, with inverted jog columns. Neither line can
% afford an extra bend. The joint plan must remove both intersections.
a = [0 10;40 10;40 100;180 100];
b = [0 40;130 40;130 130;180 130];
seed = {a;b};
[plan,s] = run(seed,[1;2]);
assert(s.changed && s.before(1)==2 && isequal(s.after,[0 4 0 540]));
assert(s.expanded>s.candidates && isequal(plan,run(seed,[1;2])));
verifyPlan(seed,plan,[1;2],s);

% Releasing only one line keeps the other exactly as supplied, including
% interior collinear waypoints. Foreign tips may not hide a crossing.
b = [0 40;20 40;130 40;130 130;180 130];
[plan,s] = run({a;b},[1;2],zeros(0,4),'Movable',[true;false]);
assert(isequal(plan{2},b) && s.changed && s.after(1)==0);
assert(all(plan{1}(2:3,1)>130));

% Same-row doglegs become straight only with a free corridor. Include a
% deferred path, one immutable return and a reversed receiving direction.
step = [0 20;20 20;20 60;80 60;80 20;100 20];
seed = {step,[],flipud(step+[0 100]),step(:,[2 1])+[200 0]};
[plan,s] = run(seed,[1;2;3;4]);
assert(s.changed && s.after(2)==0 && isempty(plan{2}) && isequal(size(plan),size(seed)));
for k=[1 3 4], assert(isequal(plan{k},seed{k}([1 end],:))); end
[plan,s] = run({step},1,[40 0 60 40]);
assert(s.after(2)==4 && s.after(4)<s.before(4));
assert(all(plan{1}(3:4,2)>=40 | plan{1}(3:4,2)<=0));

% An existing trunk may be touched at its junction only. No cross-tree
% pressure may be invented from two sibling limbs of the same source.
seed = {[0 30;30 30];[30 30;30 50;80 50;80 30;100 30]};
[plan,s] = run(seed,[8;8],zeros(0,4),'FreeStart',[false;true]);
assert(s.changed && all(s.after(1:3)==0));
assert(isequal(plan{1},seed{1}) && isequal(plan{2},[30 30;100 30]));
[plan,s] = run(seed,[8;8],zeros(0,4),'IsCancelled',@()true);
assert(s.cancelled && ~s.changed && isequal(plan,seed));
% A straight shortcut would run over an existing sibling. A sibling may
% share the source, but after departure no shared segment is permissible.
seed = {step;[0 20;60 20;60 0]};
[plan,s] = run(seed,[1;1],zeros(0,4),'Movable',[true;false]);
assert(~s.changed && isequal(plan,seed));
% A sibling passing through the source coordinate is not a true junction.
seed = {step;[0 0;0 40]};
[plan,s] = run(seed,[1;1],zeros(0,4),'Movable',[true;false]);
assert(~s.changed && isequal(plan,seed));
% A vertical foreign tip blocks a shortcut even though touching at the
% elbow scores zero proper crossings. A near-parallel span is also illegal.
for fixture = {[50 0;50 20],[30 20;70 20],[30 21;70 21]}
    seed = {step;fixture{1}};
    [plan,s] = run(seed,[1;2],zeros(0,4),'Movable',[true;false]);
    assert(isequal(plan{2},seed{2}) && size(plan{1},1)>2 && s.after(3)==s.before(3));
    verifyPlan(seed,plan,[1;2],s);
end
% A return can improve without moving the incoming and outgoing stubs.
feedback = [120 0;160 0;160 100;-50 100;-50 40;0 40];
[plan,s] = run({feedback},1,[40 -20 60 50]);
assert(s.changed && s.after(2)==4 && s.after(4)<s.before(4));
assert(plan{1}(2,1)>120 && plan{1}(end-1,1)<0 && plan{1}(3,2)>50);
% Cancel after the beam is populated. No part of a provisional plan leaks.
calls = 0;
seed = {a;b};
[plan,s] = run(seed,[1;2],zeros(0,4),'IsCancelled',@cancelLate);
assert(isequal(plan,seed) && s.cancelled && s.expanded>0 && ~s.changed);
[plan,s] = run({[0 0;10 30]},1);
assert(~s.changed && isequal(plan{1},[0 0;10 30]));
[plan,s] = run({},zeros(0,1));
assert(~s.changed && isempty(plan));
fprintf('test_beam_route_search: all assertions passed\n');
    function yes=cancelLate()
        calls = calls+1;
        yes = calls>=5;
    end
end

function verifyPlan(seed,plan,net,stats)
segments = zeros(0,5);
for k=1:numel(seed)
    q = plan{k};
    assert(isequal(q([1 end],:),seed{k}([1 end],:)));
    assert(all(any(diff(q,1,1)==0,2)));
    segments = [segments;q(1:end-1,:),q(2:end,:),repmat(net(k),size(q,1)-1,1)]; %#ok<AGROW>
end
r = simunanju.metrics.lineConflictReport(segments);
assert(r.numCrossings==stats.after(1));
assert(r.totalCollinearOverlapLength+r.totalNearParallelOverlapLength==stats.after(3));
end

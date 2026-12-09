function trials = test_channel_lanes(channels)
%TEST_CHANNEL_LANES R2023b regression on generated, independently saved clones.
%   test_channel_lanes() tests 24 physical channels; e.g. 7 exercises cascades.
%   Prints BOTH actual gate verdicts. Fails if neither candidate survives
%   the unmodified gate in memory AND on disk; no score-based fallback.
if nargin < 1, channels = 24; end
validateattributes(channels,{'double'},{'scalar','integer','>=',2,'<=',256});
dirName = tempname; mkdir(dirName);
folderCleanup = onCleanup(@() rmdir(dirName,'s'));
[source,bank] = make_complex_fixture(dirName,channels);
sourceHandle = get_param(source,'Handle'); suffix = bank(numel(source)+1:end);
sourceCleanup = onCleanup(@() closeOwned(sourceHandle));
[s0,g0] = simunanju.layout.diagramSignature(bank); base = simunanju.metrics.layoutMetrics(bank);
for k = 1:2
    keep = k == 1;
    [~,tag] = fileparts(tempname); name = matlab.lang.makeValidName(['snj_lane_' tag]);
    assert(~bdIsLoaded(name) && isempty(which(name)),'Scratch model name already exists.');
    file = fullfile(dirName,[name '.slx']); [copied,msg] = copyfile(get_param(source,'FileName'),file);
    assert(copied,'%s',msg); h = load_system(file); scope = [name suffix];
    closeCopy = onCleanup(@() closeOwned(h));
    parent = get_param(scope,'Parent'); [sp,gp] = simunanju.layout.diagramSignature(parent);
    assert(~simunanju.layout.channelLanes(parent,struct('PreserveRouting',keep)), ...
        'A subsystem with no collector must not get a guessed layout.');
    [sp1,gp1] = simunanju.layout.diagramSignature(parent);
    assert(isequaln(sp,sp1) && isequaln(gp,gp1) && strcmp(get_param(h,'Dirty'),'off'));
    assert(isequaln(s0,simunanju.layout.diagramSignature(scope)));
    assert(simunanju.layout.channelLanes(scope,struct('PreserveRouting',keep)),'Bank not recognized.');
    [s1,g1] = simunanju.layout.diagramSignature(scope);
    assert(isequaln(s0,s1),'Layout changed endpoints or signal metadata.');
    assert(isequal(g0.positions(:,3:4)-g0.positions(:,1:2),g1.positions(:,3:4)-g1.positions(:,1:2)), ...
        'A candidate must translate rather than resize blocks.');
    if k == 1, placement = g1.positions; else, assert(isequal(placement,g1.positions)); end
    checkFixtureRows(scope,channels);
    live = simunanju.metrics.layoutMetrics(scope); [a,r1] = simunanju.metrics.qualityGate(base,live);
    save_system(h,file,'SaveDirtyReferencedModels','off'); clear closeCopy
    h = load_system(file); closeCopy = onCleanup(@() closeOwned(h));
    assert(isequaln(s0,simunanju.layout.diagramSignature(scope)),'Saved clone changed signal semantics.');
    disk = simunanju.metrics.layoutMetrics(scope); [b,r2] = simunanju.metrics.qualityGate(base,disk);
    trials(k) = struct('preserveRouting',keep,'accepted',a && b,'liveReason',r1,'diskReason',r2, ...
        'baseline',base,'live',live,'reloaded',disk); %#ok<AGROW>
    fprintf(['PreserveRouting=%d: crossings %d -> %d, bends %d -> %d (reloaded); ' ...
        'live: %s; disk: %s\n'],keep,base.numCrossings,disk.numCrossings,base.numBends,disk.numBends,r1,r2);
    clear closeCopy
end
[s2,g2] = simunanju.layout.diagramSignature(bank);
assert(isequaln(s0,s2) && isequaln(g0,g2) && strcmp(get_param(source,'Dirty'),'off'),'Source changed.');
assert(any([trials.accepted]),'Neither standalone lane proposal passed the real gate twice.');
clear sourceCleanup folderCleanup
end

function checkFixtureRows(scope,channels)
% No label or name conventions. For this fixture each readout has a delayed
% bypass at input 2, plus a first-input chain of feed-forward sections.
mux = find_system(scope,'SearchDepth',1,'BlockType','Mux'); assert(isscalar(mux));
h = get_param(mux{1},'PortHandles'); assert(numel(h.Inport) == channels);
y = zeros(channels,1);
for j = 1:channels
    dst = h.Inport(j); src = driver(dst); pt = get_param(src,'Position'); y(j) = pt(2);
    seed = get_param(src,'Parent'); p = get_param(seed,'PortHandles'); state = get_param(driver(p.Inport(2)),'Parent');
    assert(strcmp(get_param(state,'BlockType'),'UnitDelay'));
    correction = get_param(driver(p.Inport(1)),'Parent'); u = get_param(correction,'PortHandles');
    merge = get_param(driver(u.Inport(1)),'Parent');
    zs = get_param(state,'Position'); ms = get_param(merge,'Position');
    assert(zs(3) < ms(1) && zs(2) > ms(2),'Delay is not on a local forward side track.');
    % Walk all the way through cascades. Every first-input chain edge is
    % horizontal up to the shared outer input, which must not join any row.
    cur = seed;
    while true
        ph = get_param(cur,'PortHandles'); q = ph.Inport(1); src = driver(q);
        upstream = get_param(src,'Parent'); if strcmp(get_param(upstream,'BlockType'),'Inport'), break; end
        p1 = get_param(src,'Position'); p2 = get_param(q,'Position');
        assert(p1(1) < p2(1) && p1(2) == p2(2),'Broken main-chain alignment.');
        cur = upstream;
    end
end
pitch = diff(y); assert(all(pitch > 0) && all(pitch == pitch(1)),'Readouts not in Mux pin order.');
end

function src = driver(port)
h = get_param(port,'Line'); parent = get_param(h,'LineParent');
while parent ~= -1, h = parent; parent = get_param(h,'LineParent'); end
src = get_param(h,'SrcPortHandle');
end

function closeOwned(h)
if ishandle(h), close_system(h,0); end
end

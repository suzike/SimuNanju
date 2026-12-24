function test_compact_outer_lanes()
%TEST_COMPACT_OUTER_LANES Verify safe inward compaction of outer wire loops.
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
folder = tempname;
[ok,msg,id] = mkdir(folder);
assert(ok && isempty(id),'%s',msg);
cleanup = onCleanup(@()cleanupFolder(folder)); %#ok<NASGU>

checkDetour(folder);
checkStraight(folder);
checkCancel(folder);
fprintf('test_compact_outer_lanes: all assertions passed\n');
end

function checkDetour(folder)
[s,line,file] = makeDetour(folder);
try
    beforeBlocks = blockState(s);
    [q0,d0] = simunanju.metrics.layoutMetrics(s);
    [sem0,geo0,tree0] = simunanju.layout.diagramSignature(s);
    assert(q0.layoutWidth > 300 && q0.numCrossings == 0, ...
        'The synthetic detour fixture must start with a wide clear loop.');

    [changed,note,report] = simunanju.layout.compactOuterLanes(s);
    assert(changed && ~isempty(note) && report.acceptedMoves > 0);
    q1 = simunanju.metrics.layoutMetrics(s);
    [sem1,geo1,tree1] = simunanju.layout.diagramSignature(s);
    assert(q1.layoutWidth < q0.layoutWidth, ...
        'Outer-lane compaction did not strictly reduce layout width.');
    assert(q1.numBlockOverlaps == 0 && q1.numLinesCrossingBlocks == 0 && ...
        q1.numNonOrthogonalSegments == 0);
    assert(q1.numCrossings <= q0.numCrossings);
    assert(q1.numBends <= q0.numBends);
    assert(q1.totalTooSmallLineLineDistance <= ...
        q0.totalTooSmallLineLineDistance + 1e-9);
    assert(q1.totalLineLength < q0.totalLineLength);
    assert(q1.numSignalLines == q0.numSignalLines);
    assert(q1.numBranchPoints == q0.numBranchPoints);
    assert(isequaln(sem0,sem1) && isequaln(tree0,tree1));
    assert(isequaln(geo0.positions,geo1.positions));
    assert(isequal(blockState(s),beforeBlocks));
    assert(~isempty(d0.points{1}) && size(get_param(line,'Points'),1) >= 3);

    [again,~,report2] = simunanju.layout.compactOuterLanes(s);
    assert(~again && report2.acceptedMoves == 0, ...
        'Outer-lane compaction must be idempotent.');
    q2 = simunanju.metrics.layoutMetrics(s);
    assert(isequaln(q1.layoutWidth,q2.layoutWidth) && ...
        isequaln(q1.totalLineLength,q2.totalLineLength));

    save_system(s,file,'SaveDirtyReferencedModels','off');
    close_system(s,0);
    h = load_system(file);
    s = getfullname(h);
    q3 = simunanju.metrics.layoutMetrics(s);
    [sem3] = simunanju.layout.diagramSignature(s);
    assert(isequaln(sem0,sem3) && ...
        isequaln(q1.layoutWidth,q3.layoutWidth) && ...
        isequaln(q1.totalLineLength,q3.totalLineLength));
    close_system(h,0);
catch ME
    closeIfLoaded(s);
    rethrow(ME);
end
end

function checkStraight(folder)
[s,line] = makeStraight(folder);
try
    p0 = get_param(line,'Points');
    q0 = simunanju.metrics.layoutMetrics(s);
    [changed,note,report] = simunanju.layout.compactOuterLanes(s);
    assert(~changed && report.acceptedMoves == 0);
    assert(~isempty(note));
    q1 = simunanju.metrics.layoutMetrics(s);
    assert(isequaln(q0,q1) && isequal(get_param(line,'Points'),p0));
    close_system(s,0);
catch ME
    closeIfLoaded(s);
    rethrow(ME);
end
end

function checkCancel(folder)
[s,line] = makeDetour(folder);
try
    p0 = get_param(line,'Points');
    q0 = simunanju.metrics.layoutMetrics(s);
    [changed,note] = simunanju.layout.compactOuterLanes(s,@()true);
    assert(~changed && strcmp(note,'已取消'));
    q1 = simunanju.metrics.layoutMetrics(s);
    assert(isequaln(q0,q1) && isequal(get_param(line,'Points'),p0));
    close_system(s,0);
catch ME
    closeIfLoaded(s);
    rethrow(ME);
end
end

function [s,line,file] = makeDetour(folder)
[s,line,file] = makeBase(folder,'detour');
p = get_param(line,'Points');
route = [p(1,:); 380 60; 380 200; 60 200; 60 140; p(end,:)];
set_param(line,'Points',route);
assert(isequal(get_param(line,'Points'),route));
save_system(s,file,'SaveDirtyReferencedModels','off');
end

function [s,line,file] = makeStraight(folder)
[s,line,file] = makeBase(folder,'straight');
save_system(s,file,'SaveDirtyReferencedModels','off');
end

function [s,line,file] = makeBase(folder,tag)
[~,token] = fileparts(tempname);
name = ['snj_outer_' tag '_' token(end-6:end)];
assert(~bdIsLoaded(name) && isempty(which(name)));
h = new_system(name,'Model','ErrorIfShadowed');
s = getfullname(h);
add_block('built-in/Constant',[s '/A'],'Position',[300 45 340 75]);
add_block('built-in/Gain',[s '/B'],'Position',[420 125 460 155]);
line = add_line(s,'A/1','B/1','autorouting','off');
file = fullfile(folder,[name '.slx']);
save_system(s,file,'SaveDirtyReferencedModels','off');
end

function state = blockState(s)
blocks = find_system(s,'SearchDepth',1,'Type','block');
state = strings(numel(blocks),2);
for k = 1:numel(blocks)
    state(k,1) = string(mat2str(double(get_param(blocks{k},'Position'))));
    state(k,2) = string(get_param(blocks{k},'Orientation'));
end
end

function closeIfLoaded(s)
try
    if bdIsLoaded(bdroot(s)), close_system(bdroot(s),0); end
catch
end
end

function cleanupFolder(folder)
if isfolder(folder), rmdir(folder,'s'); end
end

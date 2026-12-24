function test_rebuild_fanout_trees()
%TEST_REBUILD_FANOUT_TREES End-to-end nested orthogonal fan-out rebuild on a
% generated model (not a MathWorks demo).

assert(strcmp(version('-release'),'2023b') || strcmp(version('-release'),'2025b'), ...
    'Run this Simulink regression on a supported MATLAB release.');
root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);

token = char(java.util.UUID.randomUUID);
mdl = ['snj_fan_tree_' token(1:8)];
assert(~bdIsLoaded(mdl) && isempty(which(mdl)),'Generated test model name collided.');
folder = tempname; mkdir(folder);
file = fullfile(folder,[mdl '.slx']);
cleanup = onCleanup(@() cleanModel(mdl,folder)); %#ok<NASGU>
new_system(mdl,'Model','ErrorIfShadowed');
load_system(mdl);
set_param(mdl,'StopTime','1');
add_block('simulink/Sources/Constant',[mdl '/src'], ...
    'Position',[100 120 130 140],'Value','1');
for k = 1:4
    y = 300 + (k-1)*50;
    add_block('simulink/Sinks/Out1',[mdl '/y' num2str(k)], ...
        'Position',[320 y 350 y+16]);
    add_line(mdl,'src/1',['y' num2str(k) '/1'],'autorouting','on');
end
simunanju.layout.flattenFanoutLines(mdl);
srcPort = get_param([mdl '/src'],'PortHandles');
srcPort = srcPort.Outport(1);
rootLine = get_param(srcPort,'Line');
assert(rootLine > 0,'Source line was not created.');
kids = get_param(rootLine,'LineChildren'); kids = kids(kids>0);
assert(numel(kids) == 4,'Expected a flat four-way fan-out tree.');

set_param(rootLine,'Name','fanbus','Tag','fanbus-tag','Description','fanbus description');
sp = double(get_param(srcPort,'Position'));
B = sp + [5 0];
dest = zeros(numel(kids),2);
for k = 1:numel(kids)
    p = double(get_param(kids(k),'Points'));
    dest(k,:) = p(end,:);
    set_param(kids(k),'Points',[B; B(1) dest(k,2); dest(k,:)]);
end
set_param(rootLine,'Points',[sp; B]);

blocks0 = get_param(find_system(mdl,'SearchDepth',1,'Type','block'),'Position');
[sem0,geo0] = simunanju.layout.diagramSignature(mdl);
q0 = simunanju.metrics.layoutMetrics(mdl);
assert(q0.numBends >= 4 && q0.numTripleBranchings >= 1, ...
    'Fixture must start with the intentionally flat, bent fan-out.');

[changed,note,report] = simunanju.layout.rebuildFanoutTrees(mdl);
assert(changed >= 1 && report.rebuilt >= 1 && ~isempty(note), ...
    'Fan-out tree rebuild did not accept the strict improvement.');
q1 = simunanju.metrics.layoutMetrics(mdl);
[sem1,geo1] = simunanju.layout.diagramSignature(mdl);
assert(isequaln(sem0,sem1),'Fan-out rebuild changed connectivity or metadata.');
assert(isequaln(blocks0,get_param(find_system(mdl,'SearchDepth',1,'Type','block'),'Position')), ...
    'Fan-out rebuild moved a block.');
assert(q1.numBlockOverlaps == 0 && q1.numLinesCrossingBlocks == 0 && ...
    q1.numNonOrthogonalSegments == 0,'Fan-out rebuild introduced a hard defect.');
assert(q1.numCrossings <= q0.numCrossings && ...
    q1.totalTooSmallLineLineDistance <= q0.totalTooSmallLineLineDistance+1e-9 && ...
    q1.numBends < q0.numBends,'Fan-out rebuild did not improve the tree.');

newRoot = get_param(srcPort,'Line');
assert(strcmp(get_param(newRoot,'Name'),'fanbus') && ...
    strcmp(get_param(newRoot,'Tag'),'fanbus-tag') && ...
    strcmp(get_param(newRoot,'Description'),'fanbus description'), ...
    'Root signal metadata was not preserved.');

save_system(mdl,file);
close_system(mdl,0);
h = load_system(file); reload = onCleanup(@() close_system(h,0)); %#ok<NASGU>
scope = getfullname(h);
q2 = simunanju.metrics.layoutMetrics(scope);
fields = {'numBends','numCrossings','numTripleBranchings','totalLineLength', ...
    'totalTooSmallLineLineDistance','numBlockOverlaps','numLinesCrossingBlocks', ...
    'numNonOrthogonalSegments'};
for k = 1:numel(fields)
    assert(isequal(q1.(fields{k}),q2.(fields{k})), ...
        'Fan-out rebuild metrics changed after save and reload: %s',fields{k});
end
clear reload   % close the reloaded model before the outer folder cleanup runs
fprintf('test_rebuild_fanout_trees: all assertions passed\n');
end

function cleanModel(name,folder)
if bdIsLoaded(name), close_system(name,0); end
if isfolder(folder), rmdir(folder,'s'); end
end

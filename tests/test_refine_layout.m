function test_refine_layout()
%TEST_REFINE_LAYOUT Measure the registered portfolio on a saved, real model.
% Only the fresh fixture, its published copy and this test's directory are owned.
folder = tempname;
[ok,msg] = mkdir(folder); assert(ok,'%s',msg);
cleanFolder = onCleanup(@() rmdir(folder,'s'));exerciseFixture(folder);  % model cleanups run before the directory is removed
end

function exerciseFixture(folder)
entries = simunanju.actions.registry();
action = entries(3);
assert(isa(action,'simunanju.actions.RefineLayout') && isa(action,'simunanju.actions.AutoLayout'));
modes = action.strategies();
assert(isequal(modes,["refine-routing","refine-overlaps"]));

% 50 real channels put >=300 blocks in the edited layer alone. The nested
% RateLaw diagrams and outer model provide additional, strictly fixed blocks.
[mdl,scope] = make_complex_fixture(folder,50);
sourceHandle = get_param(mdl,'Handle');
closeSource = onCleanup(@() close_system(sourceHandle,0));file = get_param(mdl,'FileName');
bytes = readBytes(file);
[s0,g0] = simunanju.layout.diagramSignature(scope);
base = simunanju.metrics.layoutMetrics(scope);
source = blockSnapshot(mdl);
direct = find_system(scope,'SearchDepth',1,'LookUnderMasks','all','FollowLinks','off', ...
    'IncludeCommented','on','Type','block','Parent',scope);
editable = ismember(source.paths,cellfun(@(b) b(numel(mdl)+2:end),direct,'UniformOutput',false));
assert(nnz(editable) >= 300 && nnz(editable) == base.numBlocks, 'Fixture layer is too small.');
[participants,nPairs] = initialOverlaps(source.rect(editable,:));
assert(nPairs > 0 && nPairs == base.numBlockOverlaps && base.numBends > 0, ...
    'Fixture must have actual overlaps and routing defects before refinement.');
ports = ismember(source.types,{'Inport','Outport'});
assert(any(ports & editable) && any(~editable));
movable = false(size(editable));
movable(editable) = participants;
movable(ports) = false;

outDir = fullfile(folder,'published');
r = simunanju.previewLayout(scope,'Strategies',modes,'OpenPreview',false,'OutputDir',outDir);
[s1,g1] = simunanju.layout.diagramSignature(scope);
assert(isequal(readBytes(file),bytes) && strcmp(get_param(mdl,'Dirty'),'off') && ...
    isequaln(s1,s0) && isequaln(g1,g0) && isequal(blockSnapshot(mdl),source), ...
    'Refinement changed the source SLX, live geometry, or signal semantics.');
assert(isequal(reshape(string({r.trials.strategy}),1,[]),modes), 'Refinement tried the wrong portfolio.');
for k = 1:numel(r.trials)
    assert(isempty(r.trials(k).errorId),'%s failed: %s',r.trials(k).strategy,r.trials(k).reason);
end
assert(r.accepted && ~r.cancelled && isfile(r.file), 'No accepted preview: %s', strjoin({r.trials.reason},'; '));
assert(ismember(string(r.strategy),modes) && any([r.trials.accepted] & strcmp({r.trials.strategy},r.strategy)));
[dest,copyName] = fileparts(r.file);
assert(strcmpi(dest,outDir) && ~strcmp(copyName,mdl) && ~bdIsLoaded(copyName), ...
    'Expected a separately saved and closed preview, not a live/source diagram.');

copy = load_system(r.file);
closeCopy = onCleanup(@() close_system(copy,0));copyScope = [copyName scope(numel(mdl)+1:end)];
assert(strcmp(copyScope,r.previewScope));
[s2,g2] = simunanju.layout.diagramSignature(copyScope);
assert(isequaln(s2,s0),'Reopened preview changed block/port identities, endpoints or signal metadata.');
after = simunanju.metrics.layoutMetrics(copyScope);
[pass,reason] = simunanju.metrics.qualityGate(base,after);
assert(pass,'Reopened preview failed the ordinary quality gate: %s',reason);
defects = @(q) [q.numBlockOverlaps q.numLinesCrossingBlocks q.numCrossings q.numBends];
assert(isequal(defects(r.baseline),defects(base)) && isequal(defects(r.metrics),defects(after)), ...
    'Reported defects do not match the independently measured source and reloaded copy.');
assert(any(defects(after) < defects(base)) && ~isequaln(g0,g2), ...
    'No measured overlap or routing defect was removed; a no-op does not pass.');

% Compare saved rectangles by root-relative path, not handle or traversal order.
preview = blockSnapshot(copyName);
assert(isequal(source.paths,preview.paths) && isequal(source.types,preview.types));
old = source.rect; new = preview.rect;
assert(isequal(old(:,3:4)-old(:,1:2),new(:,3:4)-new(:,1:2)), 'A block was resized.');
distance = max(abs(new(:,1:2)-old(:,1:2)),[],2);
assert(all(distance <= 50), 'Largest block displacement was %g px (limit: 50).',max(distance));
bad = find(distance > 0 & ~movable,1);
if ~isempty(bad)
    error('simunanju:test:NonParticipantMoved','Fixed block %s moved %g px.',source.paths{bad},distance(bad));
end
fprintf('PASS RefineLayout %s: %d blocks in scope; overlaps / through-block / crossings / bends %s -> %s; %d blocks moved, max %g px.\n', ...
    r.strategy,base.numBlocks,mat2str(defects(base)),mat2str(defects(after)),nnz(distance),max(distance));
end

function snap = blockSnapshot(root)
blocks = sort(find_system(root,'LookUnderMasks','all','FollowLinks','off','IncludeCommented','on','Type','block'));
blocks = blocks(:);
snap.paths = cellfun(@(b) b(numel(root)+2:end),blocks,'UniformOutput',false);
snap.types = cellfun(@(b) get_param(b,'BlockType'),blocks,'UniformOutput',false);
positions = cellfun(@(b) double(get_param(b,'Position')),blocks,'UniformOutput',false);
snap.rect = vertcat(positions{:});
end

function [participants,nPairs] = initialOverlaps(rect)
% Test oracle on the ORIGINAL layer only. Mere edge/point contact is not overlap.
no = size(rect,1);
participants = false(no,1); nPairs = 0;
for i = 1:no-1
    rest = rect(i+1:end,:);
    intersection = min(rect(i,3:4),rest(:,3:4)) - max(rect(i,1:2),rest(:,1:2));
    peers = find(all(intersection > 0,2));
    if ~isempty(peers)
        participants([i; i+peers]) = true;
        nPairs = nPairs + numel(peers);
    end
end
end

function bytes = readBytes(file)
f = fopen(file,'rb'); assert(f >= 0,'Cannot read %s.',file);
closeFile = onCleanup(@() fclose(f));bytes = fread(f,inf,'*uint8');
end

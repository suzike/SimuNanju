function evidence = test_layout_modes_r2023b()
%TEST_LAYOUT_MODES_R2023B Saved-model acceptance test. From the project root:
%   addpath('tests'); evidence = test_layout_modes_r2023b();
% No editor, base-workspace variables, menu dispatch or persistent output.
% An assertion fails the run; the returned struct contains measurements only
% from a completed run. All SLXs live under this invocation's temp directory.
assert(strcmp(version('-release'),'2023b'),'This acceptance test targets R2023b.');
folder = tempname;
[ok,msg,id] = mkdir(folder); assert(ok && isempty(id),'Cannot create private directory: %s',msg);
files = onCleanup(@() rmdir(folder,'s')); %#ok<NASGU>
evidence = exercise(folder); % close models before removing the directory
end

function e = exercise(folder)
[mdl,scope] = make_complex_fixture(folder,24);
h = get_param(mdl,'Handle'); source = onCleanup(@() close_system(h,0)); %#ok<NASGU>
f = struct('folder',folder,'mdl',mdl,'scope',scope,'file',get_param(mdl,'FileName'));
f.anchors = ["DocAnchorA","DocAnchorB"];
% A positive-area overlap well away from the wiring. Neither block is a
% DocBlock, a mask, a script, or a block with unconnected ports.
rect = [1200 190 1260 220; 1245 200 1305 230];
for k = 1:2
    b = add_block('built-in/SubSystem',char(string(scope)+"/"+f.anchors(k)), ...
        'Position',rect(k,:),'Description','Fixed reference when blocks without ports are excluded.');
    assert(all(structfun(@isempty,get_param(b,'PortHandles'))) && strcmp(get_param(b,'Mask'),'off') ...
        && strcmp(get_param(b,'StaticLinkStatus'),'none'),'Expected a plain portless subsystem.');
end
% Displace existing wired blocks without replacing lines or changing sizes.
% Keep Error -> RateLaw's deliberately bad route as a repair opportunity
% even with the anchors locked. State fans out AND lies on the delay loop.
wired = ["Drive_c01_s01","Trim_c01_s01","State_c01_s01","Next_c01_s01","Error_c01_s01","RateLaw_c01_s01"];
delta = [8 5; -5 -2; -11 -19; 7 -9];
for k = 1:size(delta,1)
    b = char(string(scope)+"/"+wired(k));
    set_param(b,'Position',get_param(b,'Position')+[delta(k,:) delta(k,:)]);
end
save_system(h,f.file);

% Seed BOTH branches of the same stack the menu consults. An empty-stack
% depth check would miss a discarded redo or a wholesale registry reset.
reg = simunanju.undo.ActionStack.registry(); assert(~isKey(reg,scope));
f.stack = simunanju.undo.ActionStack.of(scope);
history = onCleanup(@() forgetStack(reg,scope)); %#ok<NASGU>
f.stack.push('existing undo',@() [],@() []); f.stack.push('existing redo',@() [],@() []);
f.stack.undo(); checkHistory(f);
base = snapshot(f); assert(strcmp(base.dirty,'off'));
names = cellfun(@(b) b{1},base.semantic.blocks,'UniformOutput',false);
f.names = string(names(:));
f.baseMetrics = simunanju.metrics.layoutMetrics(scope);
e.release = version('-release'); e.sourceChecksum = Simulink.getFileChecksum(f.file);
e.modelBlocks = numel(find_system(mdl,'FollowLinks','off','LookUnderMasks','none','Type','block'));
e.scopeBlocks = numel(f.names); e.stateFanout = checkFeedback(scope);
e.anchors = cellstr(f.anchors); mixed = [wired f.anchors]; e.mixedSelection = cellstr(mixed);
assert(e.modelBlocks > 300 && all(ismember(mixed,f.names)) && ...
    anchorOverlap(base.geometry.positions(ismember(f.names,f.anchors),:)), ...
    'Fixture must contain >300 blocks, the feedback selection and two overlapping references.');

modes = {'auto',"refine"}; % both public text forms; no Strategies override
for k = 1:numel(modes)
    m = modes{k};
    e.modes(k).mode = char(m);
    e.modes(k).wholeExcluded = layoutCase(f,base,m,strings(1,0),false);
    e.modes(k).wholeIncluded = layoutCase(f,base,m,strings(1,0),true);
    e.modes(k).mixedExcluded = layoutCase(f,base,m,mixed,false);
    e.modes(k).mixedIncluded = layoutCase(f,base,m,mixed,true);
    e.modes(k).onlyExcluded = noEligibleCase(f,base,m);
    e.modes(k).onlyIncluded = layoutCase(f,base,m,f.anchors,true);
end
% onlyIncluded above is the positive control: same input, options and
% selection as the following interrupted runs, with a publishable winner.
e.lateCancel = interruptedCase(f,base,'auto','cancel');
e.savedChange = interruptedCase(f,base,"refine",'save');
% The callback's save is now the user's baseline. Never 'restore' it.
e.liveChange = interruptedCase(f,snapshot(f),'auto','edit');
end

function r = preview(f,mode,selection,include,out,varargin)
r = simunanju.previewLayout(f.scope,'Mode',mode,'Selection',selection, ...
    'IncludeBlocksWithoutPorts',include,'OptimizeBlockHeights',false, ...
    'OpenPreview',false,'OutputDir',out,varargin{:});
% The participation contract is observable even if the winning candidate
% elects not to move a particular eligible block. Ignore order, not duplicates.
requested = string(selection(:));
if isempty(requested), requested = f.names; end
excluded = requested(~include & ismember(requested,f.anchors));
eligible = requested(~ismember(requested,excluded));
assert(strcmp(r.mode,mode) && ~r.optimizeBlockHeights && ...
    isequal(sort(reshape(string(r.eligibleBlocks),[],1)),sort(eligible)) && ...
    isequal(sort(reshape(string(r.excludedBlocks),[],1)),sort(excluded)), ...
    'Report did not apply the requested mode, height policy or portless filter.');
end

function obs = layoutCase(f,base,mode,selection,include)
out = tempname(f.folder);
r = preview(f,mode,selection,include,out);
checkSource(f,base);
assert(r.accepted && ~r.cancelled && isfile(r.file), ...
    '%s (selection size %d, include=%d): no published improvement. %s', ...
    char(mode),numel(selection),include,strjoin([{char(r.reason)}, {r.trials.reason}],'; '));
files = dir(fullfile(out,'**','*.slx'));
assert(numel(files)==1 && strcmpi(fullfile(files(1).folder,files(1).name),r.file), ...
    'Expected exactly the reported SLX in this case''s new OutputDir.');
[~,name] = fileparts(char(r.file)); copyScope = [name f.scope(numel(f.mdl)+1:end)];
assert(~strcmp(name,f.mdl) && ~bdIsLoaded(name) && strcmp(r.previewScope,copyScope), ...
    'OpenPreview=false must leave a separate, closed copy of the requested layer.');
copy = load_system(r.file); closeCopy = onCleanup(@() close_system(copy,0)); %#ok<NASGU>
[sem,geo] = simunanju.layout.diagramSignature(copyScope);
assert(isequaln(base.semantic,sem),'Reopened copy changed relative blocks, signals, ports or branches.');
% diagramSignature orders rectangles by the same relative names in both models.
a = double(base.geometry.positions); b = double(geo.positions);
moved = any(a~=b,2); anchors = ismember(f.names,f.anchors);
allowed = isempty(selection) | ismember(f.names,selection);
if ~include, allowed(anchors) = false; end
assert(~any(moved & ~allowed),'A fixed reference or an unselected block moved.');
heightDelta = (b(:,4)-b(:,2)) - (a(:,4)-a(:,2));
assert(all(heightDelta==0),'OptimizeBlockHeights=false changed a block height.');
stillOverlapping = anchorOverlap(b(anchors,:));
if isequal(selection,f.anchors)
    assert(~stillOverlapping,'The two explicitly included, overlapping portless blocks were not separated.');
end % Do not demand gratuitous anchor motion in a mixed or whole-layer case.
q = simunanju.metrics.layoutMetrics(copyScope);
[pass,why] = simunanju.metrics.qualityGate(f.baseMetrics,q);
assert(pass,'Reopened copy did not pass the source quality gate: %s',why);
obs = struct('strategy',char(r.strategy),'includePortless',include,'selectionCount',numel(selection), ...
    'eligibleBlocks',numel(r.eligibleBlocks),'excludedBlocks',numel(r.excludedBlocks), ...
    'movedBlocks',nnz(moved),'movedAnchors',nnz(moved & anchors),'anchorOverlapAfter',stillOverlapping, ...
    'maxAbsHeightDelta',max(abs(heightDelta)),'overlaps',[f.baseMetrics.numBlockOverlaps q.numBlockOverlaps], ...
    'crossings',[f.baseMetrics.numCrossings q.numCrossings],'bends',[f.baseMetrics.numBends q.numBends]);
end

function obs = noEligibleCase(f,base,mode)
out = tempname(f.folder);
r = preview(f,mode,f.anchors,false,out); % nonempty input, EMPTY after filtering
checkSource(f,base); reason = char(r.reason);
assert(~r.accepted && ~r.cancelled && strlength(string(r.file))==0 && strlength(string(r.previewScope))==0, ...
    'A filtered-empty selection was treated as whole-layer, cancelled, or published.');
assert(isempty(r.trials) && ~isempty(strtrim(reason)), ...
    'Expected a diagnostic for zero eligible blocks before trying any layout.');
obs = struct('eligibleBlocks',numel(r.eligibleBlocks),'excludedBlocks',numel(r.excludedBlocks), ...
    'reason',reason,'publishedFiles',checkEmptyOutput(out));
end

function obs = interruptedCase(f,base,mode,action)
out = tempname(f.folder); fired = false; completed = 0; stop = false;
expected = base; errorId = ''; r = [];
try
    r = preview(f,mode,f.anchors,true,out,'OnProgress',@atProgress,'IsCancelled',@wasStopped);
catch err
    if strcmp(action,'cancel') || ~strcmp(err.identifier,'simunanju:preview:SourceChanged'), rethrow(err); end
    errorId = err.identifier;
end
assert(fired && completed>0,'Did not reach the final pre-publication callback.');
if strcmp(action,'cancel')
    assert(r.cancelled && ~r.accepted && strlength(string(r.file))==0 && strlength(string(r.previewScope))==0 && ...
        strlength(string(r.strategy))==0 && any([r.trials.accepted]),'Late cancellation did not discard a passing candidate.');
else
    assert(strcmp(errorId,'simunanju:preview:SourceChanged'),'Source change did not block stale publication.');
end
checkSource(f,expected); % compare to the callback's state, not just the old input
fileChanged = ~isequal(base.bytes,expected.bytes);
signatureChanged = ~isequaln(base.semantic,expected.semantic);
if strcmp(action,'save')
    assert(fileChanged && ~signatureChanged && isequaln(base.geometry,expected.geometry) && ...
        strcmp(expected.dirty,'off') && strcmp(expected.stopTime,'3.75'), ...
        'Expected a different saved SLX but a clean, indistinguishable target layer.');
elseif strcmp(action,'edit')
    assert(~fileChanged && signatureChanged && strcmp(expected.dirty,'on'), ...
        'The user''s live change must remain dirty and must not be written to disk.');
end
obs = struct('mode',char(mode),'atCompleted',completed,'cancelled',stop,'errorId',errorId, ...
    'sourceFileChanged',fileChanged,'scopeSignatureChanged',signatureChanged, ...
    'sourceDirty',expected.dirty,'publishedFiles',checkEmptyOutput(out));

    function atProgress(done,total,~)
        if fired || total<1 || done~=total, return; end % after trials, before publish
        fired = true; completed = done;
        switch action
            case 'cancel'
                stop = true;
            case 'save'
                % Outside the selected layer. Dirty goes back to off; a check
                % of Dirty or of the layout signature alone cannot catch this.
                set_param(f.mdl,'StopTime','3.75'); save_system(f.mdl,f.file);
                expected = snapshot(f);
            case 'edit'
                set_param([f.scope '/Drive_c01_s01'],'Gain','2.25');
                expected = snapshot(f);
        end
    end
    function tf = wasStopped()
        tf = stop;
    end
end

function s = snapshot(f)
[s.semantic,s.geometry] = simunanju.layout.diagramSignature(f.scope);
s.dirty = get_param(f.mdl,'Dirty'); s.stopTime = get_param(f.mdl,'StopTime');
fid = fopen(f.file,'rb'); assert(fid>=0,'Cannot read saved fixture.');
reader = onCleanup(@() fclose(fid)); %#ok<NASGU>
s.bytes = fread(fid,inf,'*uint8');
end

function checkSource(f,expected)
assert(isequaln(expected,snapshot(f)), ...
    'Preview changed source bytes, live block/line geometry, signal signature, StopTime or Dirty.');
checkHistory(f);
end

function checkHistory(f)
s = f.stack;
assert(s.depth()==1 && s.canUndo() && s.canRedo() && ...
    s.peekUndoName()=="existing undo" && s.peekRedoName()=="existing redo", ...
    'Preview replaced, added to or cleared the source layer''s menu history.');
end

function forgetStack(reg,key)
if isKey(reg,key), remove(reg,key); end % only this freshly generated model's stack
end

function n = checkFeedback(scope)
p = @(name) get_param([scope '/' name],'PortHandles');
dest = @(ports) get_param(get_param(ports.Outport(1),'Line'),'DstPortHandle');
z = p('State_c01_s01'); next = p('Next_c01_s01'); err = p('Error_c01_s01'); law = p('RateLaw_c01_s01');
fan = dest(z); n = numel(fan);
assert(all(ismember([err.Inport(3) next.Inport(2)],fan)) && ismember(law.Inport(1),dest(err)) && ...
    ismember(next.Inport(1),dest(law)) && ismember(z.Inport(1),dest(next)), ...
    'Fixture selection no longer contains the branched, closed delay loop.');
end

function yes = anchorOverlap(rect)
assert(isequal(size(rect),[2 4]));
yes = all(min(rect(:,3:4),[],1) > max(rect(:,1:2),[],1)); % touching is not overlap
end

function n = checkEmptyOutput(folder)
items = dir(folder); n = nnz(~ismember({items.name},{'.','..'}));
assert(~isfile(folder) && n==0,'An unpublished preview left files or scratch directories in %s.',folder);
end

